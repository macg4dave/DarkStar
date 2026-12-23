//! One source directory per disc. The system and removable images publish together.
use super::{logged, walk};
use anyhow::{ensure, Context, Result};
use std::{
    collections::HashSet,
    fs,
    path::Path,
    time::{Duration, SystemTime},
};

fn extension(id: &str) -> Result<&'static str> {
    for (prefix, extension) in [("floppy", "img"), ("cd", "iso"), ("web", "iso")] {
        if let Some(number) = id.strip_prefix(prefix) {
            let n: u8 = number.parse()?;
            ensure!(n > 0 && n.to_string() == number, "invalid disk id {id}");
            return Ok(extension);
        }
    }
    anyhow::bail!("expected cdN, floppyN or webN, got {id}")
}

/// Expected disc filenames from tools/vm/media, sorted.
pub(super) fn expected() -> Result<Vec<String>> {
    let mut names = Vec::new();
    for entry in fs::read_dir(super::MEDIA)? {
        let entry = entry?;
        let id = entry
            .file_name()
            .into_string()
            .map_err(|_| anyhow::anyhow!("bad disk name"))?;
        names.push(format!("{id}.{}", extension(&id)?));
    }
    names.sort();
    Ok(names)
}

/// local holds the files that Git ignores, which a release leaves out.
pub(super) fn build(stage: &Path, clock: i64, local: &HashSet<String>) -> Result<Vec<String>> {
    let modified = std::time::UNIX_EPOCH + Duration::from_secs(clock.try_into()?);
    let mut built = Vec::new();
    for entry in fs::read_dir(super::MEDIA)? {
        let entry = entry?;
        let id = entry
            .file_name()
            .into_string()
            .map_err(|_| anyhow::anyhow!("bad disk name"))?;
        let extension = extension(&id)?;
        ensure!(entry.file_type()?.is_dir(), "expected directory for {id}");
        let mut files = Vec::new();
        walk(&entry.path(), "", &mut files)?;
        if !local.is_empty() {
            leave_out(&mut files, &format!("{}/{id}", super::MEDIA), local);
        }
        ensure!(files.iter().any(|(_, dir)| !dir), "empty disk {id}");
        if id.starts_with("web") {
            check_sites(&files)?;
        }
        let staging = tempfile::tempdir_in(stage)?;
        fill(staging.path(), &entry.path(), &id, &files, modified)?;
        let file = format!("{id}.{extension}");
        println!("Building {file}");
        let target = stage.join(&file);
        let label = id.to_ascii_uppercase();
        if extension == "iso" {
            disc(staging.path(), &target, &label)?;
        } else {
            floppy(staging.path(), &target, &label)?;
        }
        built.push(file);
    }
    Ok(built)
}

/// Copy the files of a disk with the date of the period. The source folder stays untouched.
fn fill(
    staging: &Path,
    source: &Path,
    id: &str,
    files: &[(String, bool)],
    modified: SystemTime,
) -> Result<()> {
    for (path, folder) in files {
        if *folder {
            fs::create_dir(staging.join(path))?;
        } else {
            fs::copy(source.join(path), staging.join(path))?;
            date(&staging.join(path), modified)?;
        }
    }
    let marker = staging.join("ID.TXT");
    if marker.exists() {
        ensure!(
            fs::read_to_string(&marker)?.lines().next() == Some(id),
            "bad ID.TXT for {id}"
        );
    } else {
        fs::write(&marker, format!("{id}\n"))?;
        date(&marker, modified)?;
    }
    // The guest reports the ID to the host. The leading dot hides it from the player.
    fs::rename(marker, staging.join(".id"))?;
    Ok(())
}

fn date(path: &Path, modified: SystemTime) -> Result<()> {
    let file = fs::File::options().write(true).open(path)?;
    Ok(file.set_modified(modified)?)
}

/// The path as WSL sees it from the root of the project.
fn unix(path: &Path) -> Result<String> {
    let path = path.strip_prefix(std::env::current_dir()?).unwrap_or(path);
    let path = path.to_str().context("invalid image path")?;
    Ok(path.replace('\\', "/"))
}

fn disc(source: &Path, target: &Path, label: &str) -> Result<()> {
    let (source, output) = (unix(source)?, unix(target)?);
    tool(
        "genisoimage",
        &["-quiet", "-r", "-J", "-V", label, "-o", &output, &source],
    )?;
    ensure!(
        fs::metadata(target)?.len() <= 700 * 1024 * 1024,
        "{output} exceeds 700 MiB"
    );
    Ok(())
}

fn floppy(source: &Path, target: &Path, label: &str) -> Result<()> {
    let output = unix(target)?;
    tool(
        "mformat",
        &["-i", &output, "-C", "-f", "1440", "-v", label, "::"],
    )?;
    let mut paths = fs::read_dir(source)?
        .map(|entry| unix(&entry?.path()))
        .collect::<Result<Vec<_>>>()?;
    paths.sort();
    let mut args = vec!["-i", &output, "-s", "-m"];
    args.extend(paths.iter().map(String::as_str));
    args.push("::");
    tool("mcopy", &args)?;
    ensure!(fs::metadata(target)?.len() == 1_474_560, "bad floppy size");
    Ok(())
}

/// Drop local files, and the folders that only held those.
fn leave_out(files: &mut Vec<(String, bool)>, root: &str, local: &HashSet<String>) {
    files.retain(|(path, folder)| *folder || !local.contains(&format!("{root}/{path}")));
    let kept: Vec<String> = files
        .iter()
        .filter(|(_, folder)| !folder)
        .map(|(path, _)| path.clone())
        .collect();
    files.retain(|(path, folder)| {
        !folder
            || kept
                .iter()
                .any(|file| file.starts_with(&format!("{path}/")))
    });
}

/// A folder for each site, named after its address, with a first page.
fn check_sites(files: &[(String, bool)]) -> Result<()> {
    let address = regex::Regex::new(r"^[a-z0-9-]+(\.[a-z0-9-]+)+$")?;
    let mut sites = 0;
    for (path, folder) in files.iter().filter(|(path, _)| !path.contains('/')) {
        ensure!(
            *folder && address.is_match(path),
            "{path} is not a site folder such as www.example.com"
        );
        let page = format!("{path}/index.html");
        ensure!(
            files.iter().any(|(file, dir)| !dir && *file == page),
            "{path} has no index.html"
        );
        sites += 1;
    }
    ensure!(sites <= 250, "too many sites");
    Ok(())
}

fn tool(name: &str, args: &[&str]) -> Result<()> {
    let local = format!(".local/media-tools/usr/bin/{name}");
    let mut cmd = if Path::new(&local).is_file() {
        let mut c = super::linux_command("env");
        c.args([
            "LD_LIBRARY_PATH=.local/media-tools/usr/lib/x86_64-linux-gnu",
            &local,
        ]);
        c
    } else {
        super::linux_command(name)
    };
    let log = format!(".local/{name}.log");
    let (status, _) = logged(cmd.args(args), Path::new(&log), Duration::from_secs(90))?;
    ensure!(
        status.success(),
        "{name} failed, see {log}. Needs genisoimage and mtools"
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_release_leaves_out_local_sites() {
        let mut files = vec![];
        for (path, folder) in [
            ("a.com", true),
            ("a.com/index.html", false),
            ("b.com", true),
            ("b.com/index.html", false),
        ] {
            files.push((path.to_owned(), folder));
        }
        let expected = files[..2].to_vec();
        let local = ["web1/b.com/index.html".to_owned()].into();
        super::leave_out(&mut files, "web1", &local);
        assert_eq!(files, expected);
    }
    #[test]
    fn sites_are_folders_with_a_first_page() {
        let check = |paths: &[(&str, bool)]| {
            let files: Vec<_> = paths.iter().map(|(p, d)| (p.to_string(), *d)).collect();
            super::check_sites(&files).is_ok()
        };
        assert!(check(&[("a.com", true), ("a.com/index.html", false)]));
        assert!(!check(&[("a.com", true)]));
        assert!(!check(&[("a com", true), ("a com/index.html", false)]));
        assert!(!check(&[("index.html", false)]));
    }
    #[test]
    fn only_numbered_media() {
        assert_eq!(super::extension("cd3").unwrap(), "iso");
        assert_eq!(super::extension("floppy10").unwrap(), "img");
        assert_eq!(super::extension("web1").unwrap(), "iso");
        for name in [
            "cd0", "cd01", "cd256", "floppy", "../cd1", "cd1.iso", "web0",
        ] {
            assert!(super::extension(name).is_err());
        }
    }
}
