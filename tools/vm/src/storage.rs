use anyhow::{ensure, Result};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io,
    path::Path,
    process::Command,
};
pub const BIN: &str = r"C:\Program Files\qemu";
pub fn verify() -> Result<String> {
    let manifest = fs::read_to_string("images.sha256")?;
    for name in ["kernel", "initrd", "base.qcow2"] {
        let mut hash = Sha256::new();
        io::copy(&mut File::open(name)?, &mut hash)?;
        ensure!(
            manifest
                .lines()
                .any(|l| l == format!("{:x}  {name}", hash.clone().finalize())),
            "bad dependency {name}"
        );
    }
    Ok(format!("{:x}", Sha256::digest(manifest)))
}
pub fn lock(id: &str) -> Result<File> {
    ensure!(matches!(id, "east" | "west"), "unknown station");
    let file = File::options()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(format!("{id}.lock"))?;
    file.try_lock().map_err(|_| anyhow::anyhow!("{id} busy"))?;
    Ok(file)
}
fn valid(s: &str) -> bool {
    s.len() == 32 && s.bytes().all(|c| c.is_ascii_hexdigit())
}
fn current(dep: &str) -> Result<String> {
    let path = format!("{}.head", dep);
    if !Path::new(&path).try_exists()? {
        return Ok(dep[..32].to_owned());
    }
    let token = fs::read_to_string(path)?;
    ensure!(valid(&token), "corrupt pair pointer");
    Ok(token)
}
fn name(id: &str, dep: &str, key: &str) -> String {
    format!("{id}-{}-{key}.qcow2", &dep[..16])
}
fn create(file: &str, parent: &str) -> Result<()> {
    ensure!(!Path::new(file).try_exists()?, "overlay already exists");
    let status = Command::new(Path::new(BIN).join("qemu-img.exe"))
        .args([
            "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b", parent, file,
        ])
        .status()?;
    ensure!(status.success(), "overlay creation failed");
    Ok(())
}
fn regular(file: &str) -> Result<()> {
    ensure!(fs::symlink_metadata(file)?.is_file(), "unsafe overlay");
    Ok(())
}
pub fn head(id: &str, dep: &str) -> Result<String> {
    let token = current(dep)?;
    let file = name(id, dep, &token);
    if token == dep[..32] && !Path::new(&file).try_exists()? {
        create(&file, "base.qcow2")?
    }
    regular(&file)?;
    Ok(file)
}
pub fn branch(dep: &str, restore: Option<&str>) -> Result<String> {
    let _east = lock("east")?;
    let _west = lock("west")?;
    let active = current(dep)?;
    let parent = restore.unwrap_or(&active);
    ensure!(valid(parent), "invalid checkpoint");
    if restore.is_some() {
        ensure!(
            active != parent && fs::read_to_string(format!("{parent}.sealed"))? == dep,
            "not sealed"
        );
    }
    let next = format!(
        "{:032x}",
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)?
            .as_nanos()
    );
    for id in ["east", "west"] {
        let source = if restore.is_none() {
            head(id, dep)?
        } else {
            name(id, dep, parent)
        };
        regular(&source)?;
        create(&name(id, dep, &next), &source)?;
    }
    if restore.is_none() {
        fs::write(format!("{parent}.sealed"), dep)?
    }
    let temp = format!("{next}.pending");
    fs::write(&temp, &next)?;
    File::options().write(true).open(&temp)?.sync_all()?;
    fs::rename(temp, format!("{dep}.head"))?;
    Ok(parent.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn keys_cannot_name_paths() {
        assert!(valid(&"0af9".repeat(8)));
        assert!(!valid(&"0af9".repeat(7)));
        assert!(!valid(&format!("../{}", "a".repeat(29))));
        assert!(!valid(&"g".repeat(32)));
    }
    #[test]
    fn unknown_station_has_no_lock() {
        assert!(lock("../east").is_err());
        assert!(lock("north").is_err());
    }
    #[test]
    fn overlays_differ_by_station_base_and_key() {
        let (a, b) = ("a".repeat(64), "b".repeat(64));
        let file = name("east", &a, &a[..32]);
        assert_ne!(file, name("west", &a, &a[..32]));
        assert_ne!(file, name("east", &b, &a[..32]));
        assert_ne!(file, name("east", &a, &b[..32]));
    }
}
