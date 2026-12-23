use anyhow::{ensure, Result};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io,
    path::{Path, PathBuf},
    process::Command,
};
const INSTALLED: &str = r"C:\Program Files\qemu";
const CORE: &str = "core.qcow2";
/// Windows may lack its hypervisor feature, which needs an administrator to turn on. QEMU then takes
/// the next one, which emulates the processor in software.
pub const ACCELERATORS: [&str; 4] = ["-accel", "whpx", "-accel", "tcg"];

/// A QEMU program. A packaged game brings its own beside this service.
pub fn qemu(program: &str) -> Result<PathBuf> {
    let service = std::env::current_exe()?;
    Ok(tools(service.parent().unwrap_or(Path::new("."))).join(program))
}
fn tools(service: &Path) -> PathBuf {
    let bundled = service.join("qemu");
    if bundled.is_dir() {
        bundled
    } else {
        INSTALLED.into()
    }
}

/// What differs between sets of computers. Read from machine.json in the image folder,
/// which only the host can write.
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Profile {
    /// Computers whose disks are saved and restored together.
    pub stations: Vec<String>,
    /// Date and time shown by the clock at every start.
    pub clock: Option<String>,
    pub keyboard: Option<String>,
    /// The BIOS starts the boot loader on the disk. Otherwise kernel and initrd come from the folder.
    #[serde(default)]
    pub disk_boot: bool,
    /// Show kernel messages on the display while starting. A disk that boots itself decides this.
    #[serde(default)]
    pub boot_text: bool,
    /// Keep what the guest writes, in an overlay that saves can seal. Otherwise every start is
    /// the frozen image again.
    #[serde(default)]
    pub keep_changes: bool,
    /// The image has a hidden server, which the modem can call.
    #[serde(default)]
    pub server: bool,
    /// Without this the drives are as fast as the host.
    pub speed: Option<Speed>,
}
/// The most a drive does each second. Real drives of the period were this slow.
#[derive(Clone, Copy, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Pace {
    /// Kilobytes.
    pub kb: u32,
    /// Separate requests, which stand for moving the heads.
    pub seeks: u32,
}
#[derive(Clone, Copy, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Speed {
    pub disk: Pace,
    pub cd: Pace,
    pub floppy: Pace,
    /// Kilobytes over the telephone line.
    pub modem_kb: u32,
}
impl Profile {
    pub fn load() -> Result<Self> {
        let path = Path::new("machine.json");
        if !path.try_exists()? {
            return Ok(Self {
                stations: vec!["east".into(), "west".into()],
                clock: None,
                keyboard: None,
                disk_boot: false,
                boot_text: false,
                keep_changes: true,
                server: false,
                speed: None,
            });
        }
        Self::parse(&fs::read_to_string(path)?)
    }
    fn parse(text: &str) -> Result<Self> {
        let profile: Self = serde_json::from_str(text)?;
        let names = &profile.stations;
        ensure!(
            (1..=4).contains(&names.len())
                && names.iter().all(|n| {
                    (1..=16).contains(&n.len()) && n.bytes().all(|c| c.is_ascii_lowercase())
                })
                && (1..names.len()).all(|i| !names[..i].contains(&names[i])),
            "bad station names"
        );
        ensure!(
            profile.speed.is_none_or(|s| [s.disk, s.cd, s.floppy]
                .iter()
                .all(|p| (1..=1_000_000).contains(&p.kb) && (1..=100_000).contains(&p.seeks))),
            "bad drive speed"
        );
        ensure!(
            profile
                .speed
                .is_none_or(|s| (1..=1000).contains(&s.modem_kb)),
            "bad modem speed"
        );
        // Both values become QEMU arguments, so accept only exact shapes.
        ensure!(
            profile.clock.as_deref().is_none_or(|clock| {
                clock.len() == 19
                    && clock
                        .bytes()
                        .zip(*b"0000-00-00T00:00:00")
                        .all(|(c, shape)| {
                            if shape == b'0' {
                                c.is_ascii_digit()
                            } else {
                                c == shape
                            }
                        })
            }),
            "bad clock"
        );
        ensure!(
            matches!(
                profile.keyboard.as_deref(),
                None | Some("en-gb") | Some("en-us")
            ),
            "bad keyboard"
        );
        Ok(profile)
    }
    /// Claim one computer. Two processes must never write to the same disk.
    /// A frozen disk is never written, so it needs no lock and its folder can be read-only.
    pub fn lock(&self, id: &str) -> Result<Option<File>> {
        ensure!(self.stations.iter().any(|n| n == id), "unknown station");
        if !self.keep_changes {
            return Ok(None);
        }
        let file = File::options()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .open(format!("{id}.lock"))?;
        file.try_lock().map_err(|_| anyhow::anyhow!("{id} busy"))?;
        Ok(Some(file))
    }
    /// This is the computer with removable drives.
    pub fn home(&self) -> bool {
        self.stations == ["home"]
    }
    /// Check the frozen files it starts from. The digest of the list names the image.
    pub fn verify(&self) -> Result<String> {
        let mut names = vec!["base.qcow2"];
        if !self.disk_boot {
            names.extend(["kernel", "initrd"]);
        }
        // Layered images rest on a shared core, which must be just as frozen.
        if Path::new(CORE).try_exists()? {
            names.push(CORE);
        }
        Ok(format!("{:x}", Sha256::digest(verify(&names)?)))
    }
}
/// Check that files are still exactly as the image was built, and return the list of sums.
pub fn verify(names: &[&str]) -> Result<String> {
    let manifest = fs::read_to_string("images.sha256")?;
    for name in names {
        regular(name)?;
        let mut hash = Sha256::new();
        io::copy(&mut File::open(name)?, &mut hash)?;
        let expected = format!("{:x}  {name}", hash.finalize());
        ensure!(
            manifest.lines().any(|line| line == expected),
            "bad dependency {name}"
        );
    }
    Ok(manifest)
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
    let output = Command::new(qemu("qemu-img.exe")?)
        .args([
            "create", "-q", "-f", "qcow2", "-F", "qcow2", "-b", parent, file,
        ])
        .output()?;
    ensure!(
        output.status.success(),
        "overlay creation failed: {}",
        String::from_utf8_lossy(&output.stderr).trim()
    );
    Ok(())
}
fn regular(file: &str) -> Result<()> {
    ensure!(
        fs::symlink_metadata(file)?.is_file(),
        "not a regular file {file}"
    );
    Ok(())
}
/// The disk to start a computer from.
pub fn disk(profile: &Profile, id: &str, dep: &str) -> Result<String> {
    if profile.keep_changes {
        head(id, dep)
    } else {
        Ok("base.qcow2".into())
    }
}
fn head(id: &str, dep: &str) -> Result<String> {
    let token = current(dep)?;
    let file = name(id, dep, &token);
    if token == dep[..32] && !Path::new(&file).try_exists()? {
        create(&file, "base.qcow2")?
    }
    regular(&file)?;
    Ok(file)
}
pub fn branch(profile: &Profile, dep: &str, restore: Option<&str>) -> Result<String> {
    ensure!(profile.keep_changes, "this computer keeps no changes");
    let _locks = profile
        .stations
        .iter()
        .map(|id| profile.lock(id))
        .collect::<Result<Vec<_>>>()?;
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
    for id in &profile.stations {
        let source = if restore.is_none() {
            head(id, dep)?
        } else {
            name(id, dep, parent)
        };
        regular(&source)?;
        create(&name(id, dep, &next), &source)?;
    }
    if restore.is_none() {
        write_atomic(&format!("{parent}.sealed"), dep)?;
    }
    write_atomic(&format!("{dep}.head"), &next)?;
    Ok(parent.to_string())
}

fn write_atomic(target: &str, contents: &str) -> Result<()> {
    let temp = format!("{target}.pending");
    let result = (|| -> Result<()> {
        fs::write(&temp, contents)?;
        File::options().write(true).open(&temp)?.sync_all()?;
        fs::rename(&temp, target)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temp);
    }
    result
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
    fn a_bundled_qemu_is_used_before_the_installed_one() {
        let folder = std::env::temp_dir().join(format!("darkvm_qemu_{}", std::process::id()));
        assert_eq!(tools(&folder), Path::new(INSTALLED));
        let bundled = folder.join("qemu");
        fs::create_dir_all(&bundled).unwrap();
        let found = tools(&folder);
        fs::remove_dir_all(&folder).unwrap();
        assert_eq!(found, bundled);
    }
    #[test]
    fn unknown_station_has_no_lock() {
        let profile = Profile::parse(
            r#"{"stations":["home"],"clock":null,"keyboard":null,"boot_text":true}"#,
        )
        .unwrap();
        assert!(profile.lock("home").unwrap().is_none());
        assert!(profile.lock("../home").is_err());
        assert!(profile.lock("east").is_err());
    }
    #[test]
    fn profiles_are_strict() {
        let accepts = |stations: &str, clock: &str, keyboard: &str| {
            Profile::parse(&format!(
                r#"{{"stations":{stations},"clock":"{clock}","keyboard":"{keyboard}","boot_text":false}}"#
            ))
            .is_ok()
        };
        let time = "2002-10-17T17:42:00";
        assert!(accepts(r#"["home"]"#, time, "en-gb"));
        for stations in ["[]", r#"["../x"]"#, r#"["a","a"]"#, r#"["Home"]"#] {
            assert!(!accepts(stations, time, "en-gb"), "accepted {stations}");
        }
        assert!(!accepts(r#"["home"]"#, "2002-10-17T17:42,x=1", "en-gb"));
        assert!(!accepts(r#"["home"]"#, time, "../en-gb"));
        assert!(Profile::parse(r#"{"stations":["home"],"boot_text":true,"x":1}"#).is_err());
    }
    #[test]
    fn drive_speeds_are_limited() {
        let accepts = |disk: &str| {
            let pace = r#"{"kb":30,"seeks":60}"#;
            Profile::parse(&format!(
                r#"{{"stations":["home"],"speed":{{"disk":{disk},"cd":{pace},"floppy":{pace},"modem_kb":5}}}}"#
            ))
            .is_ok()
        };
        assert!(accepts(r#"{"kb":12000,"seeks":200}"#));
        assert!(!accepts(r#"{"kb":0,"seeks":200}"#));
        assert!(!accepts(r#"{"kb":12000}"#));
    }
    #[test]
    fn frozen_computers_use_the_image_and_cannot_be_saved() {
        let profile = Profile::parse(include_str!("../home/machine.json")).unwrap();
        let dep = "a".repeat(64);
        assert_eq!(disk(&profile, "home", &dep).unwrap(), "base.qcow2");
        assert!(branch(&profile, &dep, None).is_err());
        assert!(branch(&profile, &dep, Some(&dep[..32])).is_err());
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
