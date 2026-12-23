//! Builds computer images. One frozen core holds the operating system. Each system is a thin
//! layer of its own files over that core. See docs/computers.md
mod media;
use crate::assets::digest;
use crate::package::sum;
use crate::process::{cargo, check, check_within, godot, logged, publish, qemu_dir, stdout};
use crate::VM;
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};
use std::{
    collections::HashSet,
    fmt::Write,
    fs, io,
    path::{Path, PathBuf},
    process::Command,
    time::Duration,
};

const CORE: &str = "tools/vm/core";
const SYSTEMS: &str = "tools/vm/systems";
const MEDIA: &str = "tools/vm/media";
const YELLOWWIRE: &str = "tools/vm/yellowwire";
const IMAGES: &str = ".local/images";
/// The files of every system that never change once it is built.
const FROZEN: [&str; 4] = ["core.qcow2", "base.qcow2", "server.kernel", "server.initrd"];
const CORE_DATE: &str = "2002-01-15T12:00:00";
/// Where the only partition starts on the disk, as tools/vm/core/build.sh makes it.
const PARTITION: &str = "disk.raw?offset=1048576";

#[derive(clap::Args)]
pub struct Args {
    /// A folder in tools/vm/systems, core for the shared operating system, or yellowwire
    name: String,
}

pub fn main(args: &Args) -> Result<()> {
    ensure!(
        cfg!(any(windows, target_os = "linux")),
        "Images need a Windows host with WSL or Linux"
    );
    let name = args.name.as_str();
    ensure!(plain(name), "bad system name {name}");
    if name == "core" {
        return core();
    }
    if name == "yellowwire" {
        return yellowwire().map(drop);
    }
    ensure!(
        Path::new(SYSTEMS).join(name).is_dir(),
        "no folder {SYSTEMS}/{name}"
    );
    if !folder("core").is_dir() {
        core()?;
    }
    system(name)?;
    if cfg!(windows) {
        boot(name)
    } else {
        println!("Built {name} on Linux (skipping Windows boot check)");
        Ok(())
    }
}

pub(super) fn linux_command(program: &str) -> Command {
    if cfg!(windows) {
        let mut command = Command::new("wsl");
        command.args(["--exec", program]);
        command
    } else {
        Command::new(program)
    }
}

/// Start the finished image twice and use it. The image is frozen, so this leaves no trace in it.
fn boot(name: &str) -> Result<()> {
    let mut service = cargo("build", VM, &["--release"]);
    check("vm_build", &mut service, "Finished")?;
    let mut start = godot(["--headless", "--path", ".", "--script", "tests/vm/home.gd"]);
    start.env("DARKVM_HOME", ready(name)?);
    check("image_boot", &mut start, "HOME_READY")?;
    println!("Inspect .local/desktop.png");
    Ok(())
}

/// The absolute folder of a built system, for DARKVM_HOME.
pub fn ready(name: &str) -> Result<PathBuf> {
    let folder = folder(name);
    ensure!(
        plain(name) && folder.join("machine.json").is_file(),
        "{name} is not built. Run cargo dev image {name}"
    );
    Ok(std::path::absolute(folder)?)
}

/// Copy a built system for other people. Its discs are built again without the files that Git
/// ignores, because saved copies of real sites belong to their owners.
pub fn release(name: &str, target: &Path) -> Result<()> {
    let built = ready(name)?;
    let local = ignored(&[MEDIA, SYSTEMS, CORE])?;
    if let Some(path) = local.iter().find(|path| !path.starts_with(MEDIA)) {
        bail!("{path} is ignored by Git but may be in the image");
    }
    let text = fs::read_to_string(Path::new(SYSTEMS).join(name).join("system.json"))?;
    let settings = Settings::parse(&text)?;
    let manifest = fs::read_to_string(built.join("images.sha256"))?;
    let stage = tempfile::Builder::new()
        .prefix(".release-")
        .tempdir_in(IMAGES)?;
    for file in FROZEN {
        fs::copy(built.join(file), stage.path().join(file))?;
        ensure!(
            manifest.contains(&sum(&stage.path().join(file))?),
            "{file} changed"
        );
    }
    fs::copy(
        built.join("machine.json"),
        stage.path().join("machine.json"),
    )?;
    let expected = media::expected()?;
    if local.is_empty() && copy_verified_media(&built, stage.path(), &manifest, &expected)? {
        let files = FROZEN
            .into_iter()
            .chain(expected.iter().map(String::as_str));
        let sums: String = files
            .map(|file| sum(&stage.path().join(file)))
            .collect::<Result<_>>()?;
        fs::write(stage.path().join("images.sha256"), sums)?;
    } else {
        finish(stage.path(), &settings, &local)?;
    }
    fs::rename(stage.keep(), target)?;
    Ok(())
}

/// Copy prebuilt media files when every expected disc is present and matches images.sha256.
fn copy_verified_media(
    built: &Path,
    stage: &Path,
    manifest: &str,
    expected: &[String],
) -> Result<bool> {
    for file in expected {
        let source = built.join(file);
        if !source.is_file() || !manifest.contains(&sum(&source)?) {
            return Ok(false);
        }
    }
    for file in expected {
        fs::copy(built.join(file), stage.join(file))?;
    }
    Ok(true)
}

/// Add the discs to a system, and the list of sums that the computer service checks.
fn finish(stage: &Path, settings: &Settings, local: &HashSet<String>) -> Result<()> {
    let discs = media::build(stage, seconds(&settings.clock)?, local)?;
    let files = FROZEN.into_iter().chain(discs.iter().map(String::as_str));
    let sums: String = files
        .map(|file| sum(&stage.join(file)))
        .collect::<Result<_>>()?;
    fs::write(stage.join("images.sha256"), sums)?;
    Ok(())
}

/// Names and versions of the Linux packages in the core of a built system.
pub fn packages(name: &str) -> Result<String> {
    let core = folder("core");
    let built = ready(name)?;
    if core.join("core.qcow2").is_file() {
        ensure!(
            digest(&core.join("core.qcow2"))? == digest(&built.join("core.qcow2"))?,
            "{name} uses an older core. Run cargo dev image {name}"
        );
        return Ok(fs::read_to_string(core.join("versions"))?);
    }
    let bundled = built.join("versions");
    ensure!(
        bundled.is_file(),
        "no package list in {} or {}",
        core.display(),
        built.display()
    );
    Ok(fs::read_to_string(bundled)?)
}

fn ignored(folders: &[&str]) -> Result<HashSet<String>> {
    let options = ["--others", "--ignored", "--exclude-standard"];
    Ok(git_files(&options, folders)?.into_iter().collect())
}

/// Paths that git ls-files gives.
pub fn git_files(options: &[&str], folders: &[&str]) -> Result<Vec<String>> {
    let mut command = Command::new("git");
    command
        .args(["ls-files", "-z"])
        .args(options)
        .arg("--")
        .args(folders);
    let text = stdout(&mut command)?;
    Ok(text.split_terminator('\0').map(str::to_owned).collect())
}

/// Where a finished image lives.
fn folder(name: &str) -> PathBuf {
    Path::new(IMAGES).join(name)
}

fn plain(name: &str) -> bool {
    !name.is_empty() && name.bytes().all(|c| c.is_ascii_lowercase() || c == b'_')
}

/// A folder that only takes its final name once it is complete.
fn staged(name: &str, fill: impl FnOnce(&Path) -> Result<()>) -> Result<()> {
    fs::create_dir_all(IMAGES)?;
    let stage = tempfile::Builder::new()
        .prefix(".building-")
        .tempdir_in(IMAGES)?;
    fill(stage.path())?;
    let (target, old) = (folder(name), folder(&format!(".old-{name}")));
    if old.exists() {
        fs::remove_dir_all(&old)?;
    }
    if target.exists() {
        fs::rename(&target, &old)
            .with_context(|| format!("{} is in use. Switch the computer off", target.display()))?;
    }
    fs::rename(stage.keep(), &target)?;
    if old.exists() {
        fs::remove_dir_all(&old)?;
    }
    println!("Built {}", target.display());
    Ok(())
}

fn core() -> Result<()> {
    staged("core", |stage| {
        let mut build = linux_command("bash");
        build.arg("tools/vm/core/build.sh");
        let place = stage.file_name().context("unnamed folder")?;
        build.arg(format!("{IMAGES}/{}", place.to_string_lossy()));
        // It also downloads and compiles the browser.
        let limit = Duration::from_secs(1200);
        check_within(limit, "image_core", &mut build, "CORE_READY")?;
        let mut tree = tree(&fs::read_to_string(stage.join("tree"))?)?;
        let os = stage.join("os.qcow2");
        let raw = stage.join("disk.raw");
        qemu_img(&["convert", "-O", "raw"], &[&os, &raw])?;
        let files = Path::new(CORE).join("files");
        apply(stage, &files, &mut tree, &|_| seconds(CORE_DATE))?;
        qemu_img(
            &["convert", "-c", "-f", "raw", "-O", "qcow2"],
            &[&raw, &stage.join("core.qcow2")],
        )?;
        fs::remove_file(raw)?;
        fs::remove_file(os)?;
        let mut listing: Vec<_> = tree
            .iter()
            .map(|(path, folder)| format!("{} {path}\n", if *folder { 'd' } else { 'f' }))
            .collect();
        listing.sort();
        fs::write(stage.join("tree"), listing.concat())?;
        Ok(())
    })
}

/// Build YellowWire for the guest, unless what is built is newer than its source.
fn yellowwire() -> Result<PathBuf> {
    let program = folder("yellowwire").join("yellowwire");
    let source = Path::new(YELLOWWIRE);
    let mut files: Vec<PathBuf> = ["Cargo.toml", "Cargo.lock", "build.sh", "files.txt"]
        .map(|name| source.join(name))
        .into();
    for entry in fs::read_dir(source.join("src"))? {
        files.push(entry?.path());
    }
    if program.is_file() {
        let built = fs::metadata(&program)?.modified()?;
        let mut current = true;
        for file in files {
            current &= fs::metadata(file)?.modified()? < built;
        }
        if current {
            return Ok(program);
        }
    }
    staged("yellowwire", |stage| {
        let mut build = linux_command("bash");
        build.arg("tools/vm/yellowwire/build.sh");
        let place = stage.file_name().context("unnamed folder")?;
        build.arg(format!("{IMAGES}/{}", place.to_string_lossy()));
        let limit = Duration::from_secs(1200);
        check_within(limit, "image_yellowwire", &mut build, "YELLOWWIRE_READY")
    })?;
    Ok(program)
}

fn system(name: &str) -> Result<()> {
    let source = Path::new(SYSTEMS).join(name);
    let path = source.join("system.json");
    let text = fs::read_to_string(&path).with_context(|| path.display().to_string())?;
    let settings = Settings::parse(&text).with_context(|| path.display().to_string())?;
    let core = folder("core");
    let program = yellowwire()?;
    staged(name, |stage| {
        // A link shares the space, and keeps this system working when the core is rebuilt.
        for file in ["core.qcow2", "server.kernel", "server.initrd"] {
            fs::hard_link(core.join(file), stage.join(file))?;
        }
        fs::copy(core.join("versions"), stage.join("versions"))?;
        let raw = stage.join("disk.raw");
        let parent = stage.join("core.qcow2");
        qemu_img(&["convert", "-O", "raw"], &[&parent, &raw])?;
        let mut tree = tree(&fs::read_to_string(core.join("tree"))?)?;
        let dates = |path: &str| settings.date(path);
        let used = apply(stage, &source.join("files"), &mut tree, &dates)?;
        let boot = tempfile::tempdir()?;
        let programs = boot.path().join("usr/local/bin");
        fs::create_dir_all(&programs)?;
        fs::copy(&program, programs.join("yellowwire"))?;
        fs::create_dir_all(boot.path().join("boot/grub"))?;
        fs::write(boot.path().join("boot/grub/grub.cfg"), settings.loader())?;
        apply(stage, boot.path(), &mut tree, &dates)?;
        for path in settings.dates.keys() {
            ensure!(used.contains(path), "date for missing file {path}");
        }
        // Keep only what differs from the core.
        let layer = stage.join("base.qcow2");
        let create = ["create", "-q", "-f", "qcow2", "-F", "raw", "-b", "disk.raw"];
        qemu_img(&create, &[&layer])?;
        let rebase = ["rebase", "-f", "qcow2", "-F", "qcow2", "-b", "core.qcow2"];
        qemu_img(&rebase, &[&layer])?;
        fs::remove_file(raw)?;
        publish(
            &stage.join("machine.json"),
            settings.machine().to_string().as_bytes(),
        )?;
        finish(stage, &settings, &HashSet::new())?;
        let size = fs::metadata(layer)?.len() / 1024;
        println!("{} files, {size} KB over the core", used.len());
        Ok(())
    })
}

fn qemu_img(words: &[&str], paths: &[&Path]) -> Result<()> {
    let mut command = if cfg!(windows) {
        Command::new(qemu_dir().join("qemu-img.exe"))
    } else {
        Command::new("qemu-img")
    };
    command.args(words).args(paths);
    stdout(&mut command)?;
    Ok(())
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct Settings {
    /// Clock at every start.
    clock: String,
    keyboard: String,
    boot_text: bool,
    /// Length of the start-up screen that counts the memory and finds the drives.
    #[serde(default)]
    bios_seconds: usize,
    /// Most kilobytes and seeks each second for each drive, and modem_kb for the Internet. darkvm checks them.
    speed: Option<Value>,
    /// Date of every file without one of its own.
    date: String,
    /// Dates by path, for files that should look older or newer.
    #[serde(default)]
    dates: std::collections::BTreeMap<String, String>,
}

impl Settings {
    fn parse(text: &str) -> Result<Self> {
        let settings: Self = serde_json::from_str(text)?;
        let now = seconds(&settings.clock)?;
        for date in settings.dates.values().chain([&settings.date]) {
            ensure!(seconds(date)? <= now, "{date} is after the clock");
        }
        Ok(settings)
    }
    fn date(&self, path: &str) -> Result<i64> {
        seconds(self.dates.get(path).unwrap_or(&self.date))
    }
    /// What the boot loader on the disk runs.
    fn loader(&self) -> String {
        let console = if self.boot_text {
            "console=tty0"
        } else {
            "console=ttyS0 quiet"
        };
        let mut steps: Vec<String> = (1..=8)
            .map(|part| format!("echo -n -e \"\\rMemory Test : {}K\"", part * 98304))
            .collect();
        steps[7] += "\necho \" OK\"\necho";
        steps.extend(
            [
                "Detecting IDE drives ...",
                "  Primary Master   : Hard Disk",
                "  Secondary Master : CD-ROM Drive",
                "  Floppy Drive A   : 1.44 MB, 3.5 in.",
                "Keyboard and mouse : Detected",
                "",
                "Starting from hard disk ...",
            ]
            .map(|line| format!("echo \"{line}\"")),
        );
        let mut script = String::from("clear\necho \"PC BIOS  Release 2.04\"\necho\n");
        let count = steps.len();
        for (i, step) in steps.iter().enumerate() {
            script += step;
            script += "\n";
            // GRUB only sleeps whole seconds, so spread them over the lines.
            for _ in i * self.bios_seconds / count..(i + 1) * self.bios_seconds / count {
                script += "sleep 1\n";
            }
        }
        if self.bios_seconds == 0 {
            script.clear();
        }
        script
            + &format!("linux /boot/kernel {console} video=1024x768\ninitrd /boot/initrd\nboot\n")
    }
    /// What the computer service reads. Changes are not kept, so every start is the same.
    fn machine(&self) -> Value {
        let mut machine = json!({
            "stations": ["home"],
            "clock": self.clock,
            "keyboard": self.keyboard,
            "disk_boot": true,
            "server": true,
        });
        if let Some(speed) = &self.speed {
            machine["speed"] = speed.clone();
        }
        machine
    }
}

/// Seconds since 1970 of an exact YYYY-MM-DDTHH:MM:SS date.
fn seconds(date: &str) -> Result<i64> {
    let shape = regex::Regex::new(r"^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)$")?;
    let parts = shape
        .captures(date)
        .with_context(|| format!("bad date {date}"))?;
    let mut n = [0i64; 6];
    for (i, value) in n.iter_mut().enumerate() {
        *value = parts[i + 1].parse()?;
    }
    let [year, month, day, hour, minute, second] = n;
    let leap = |y: i64| y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);
    let february = if leap(year) { 29 } else { 28 };
    let months = [31, february, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    ensure!(
        (1970..2038).contains(&year)
            && (1..=12).contains(&month)
            && (1..=months[month as usize - 1]).contains(&day)
            && hour < 24
            && minute < 60
            && second < 60,
        "bad date {date}"
    );
    let days = (1970..year).map(|y| 365 + i64::from(leap(y))).sum::<i64>()
        + months[..month as usize - 1].iter().sum::<i64>()
        + day
        - 1;
    Ok(days * 86400 + hour * 3600 + minute * 60 + second)
}

/// Paths on a disk, and whether each is a folder.
type Tree = std::collections::BTreeMap<String, bool>;

fn tree(text: &str) -> Result<Tree> {
    text.lines()
        .map(|line| match line.split_once(' ') {
            Some(("d", path)) => Ok((path.to_owned(), true)),
            Some(("f", path)) => Ok((path.to_owned(), false)),
            _ => bail!("bad line in the file list: {line}"),
        })
        .collect()
}

/// Write a folder of files into disk.raw. Files under home belong to the operator, the rest to
/// root. Scripts are executable. Returns the paths written.
fn apply(
    stage: &Path,
    files: &Path,
    tree: &mut Tree,
    date: &dyn Fn(&str) -> Result<i64>,
) -> Result<HashSet<String>> {
    let mut found = Vec::new();
    walk(files, "", &mut found)?;
    let parts = stage.join("parts");
    fs::create_dir(&parts)?;
    let mut script = String::new();
    let mut used = HashSet::new();
    for (path, is_folder) in found {
        let (parent, name) = path.rsplit_once('/').unwrap_or(("", &path));
        match tree.get(&path) {
            Some(old) => ensure!(*old == is_folder, "{path} is a file and a folder"),
            None if is_folder => {
                // debugfs takes the folder it is in as the parent of a top-level name.
                writeln!(script, "cd \"/{parent}\"\nmkdir \"{name}\"")?;
            }
            None => (),
        }
        let old = tree.insert(path.clone(), is_folder);
        let mut mode = 0o040755;
        if !is_folder {
            let data = fs::read(files.join(&path))?;
            mode = if data.starts_with(b"#!") || data.starts_with(b"\x7fELF") {
                0o100755
            } else {
                0o100644
            };
            let part = format!("{}", used.len());
            fs::write(parts.join(&part), data)?;
            if old.is_some() {
                writeln!(script, "rm \"/{path}\"")?;
            }
            writeln!(script, "cd \"/{parent}\"\nwrite parts/{part} \"{name}\"")?;
            used.insert(path.clone());
        } else if old.is_some() && !path.starts_with("home/operator") {
            continue;
        }
        let owner = if path.starts_with("home/operator") {
            1000
        } else {
            0
        };
        let time = date(&path)?;
        for (field, value) in [
            ("mode", format!("0{mode:o}")),
            ("uid", owner.to_string()),
            ("gid", owner.to_string()),
            ("mtime", format!("@{time}")),
            ("ctime", format!("@{time}")),
            ("atime", format!("@{time}")),
        ] {
            writeln!(script, "sif \"/{path}\" {field} {value}")?;
        }
    }
    // Writing a file changes the date of its folder, so set those again last.
    for (path, is_folder) in tree.iter() {
        if *is_folder && path.starts_with("home/operator") {
            writeln!(script, "sif \"/{path}\" mtime @{}", date(path)?)?;
        }
    }
    fs::write(stage.join("script"), script)?;
    let mut write = linux_command("bash");
    write
        .current_dir(stage)
        .arg("-c")
        // debugfs always exits with success, so anything on stderr but its version is a failure.
        .arg(format!(
            "PATH=$PATH:/usr/sbin:/sbin; debugfs -w -f script '{PARTITION}' 2>errors >/dev/null; \
             if grep -v '^debugfs [0-9]' errors; then exit 1; fi; \
             e2fsck -fn '{PARTITION}' && echo DISK_READY"
        ));
    let log = Path::new(crate::process::LOCAL).join("image_files.log");
    let (status, text) = logged(&mut write, &log, Duration::from_secs(120))?;
    ensure!(
        status.success() && text.contains("DISK_READY"),
        "writing the files failed: {text}"
    );
    fs::remove_dir_all(parts)?;
    fs::remove_file(stage.join("script"))?;
    fs::remove_file(stage.join("errors"))?;
    Ok(used)
}

/// Folders come before what is inside them.
fn walk(root: &Path, below: &str, found: &mut Vec<(String, bool)>) -> Result<()> {
    let mut entries = fs::read_dir(root.join(below))
        .with_context(|| format!("cannot read {}", root.join(below).display()))?
        .collect::<io::Result<Vec<_>>>()?;
    entries.sort_by_key(fs::DirEntry::file_name);
    for entry in entries {
        let name = entry.file_name();
        let name = name.to_str().context("file name is not text")?;
        ensure!(
            allowed(name),
            "use only letters, digits, spaces and . - _ in {name}"
        );
        let path = if below.is_empty() {
            name.to_owned()
        } else {
            format!("{below}/{name}")
        };
        let kind = entry.file_type()?;
        ensure!(kind.is_dir() || kind.is_file(), "{path} is a link");
        found.push((path.clone(), kind.is_dir()));
        if kind.is_dir() {
            walk(root, &path, found)?;
        }
    }
    Ok(())
}

/// Names go into a debugfs script, so quotes and line breaks must not get through.
fn allowed(name: &str) -> bool {
    name != "."
        && name != ".."
        && name
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b" .-_".contains(&c))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn dates_are_exact() {
        assert_eq!(seconds("1970-01-01T00:00:00").unwrap(), 0);
        assert_eq!(seconds("2000-03-01T00:00:00").unwrap(), 951_868_800);
        assert_eq!(seconds("2002-10-17T17:42:00").unwrap(), 1_034_876_520);
        for bad in [
            "2002-02-29T00:00:00",
            "2002-13-01T00:00:00",
            "2002-1-1",
            "x",
        ] {
            assert!(seconds(bad).is_err(), "accepted {bad}");
        }
    }
    #[test]
    fn names_cannot_leave_the_script() {
        assert!(allowed("Site 9 - notes_2.txt") && allowed(".jwmrc"));
        for bad in ["..", "a\"b", "a\nb", "a/b", "é"] {
            assert!(!allowed(bad), "accepted {bad}");
        }
        assert!(!plain("../core") && !plain("") && plain("continuity"));
    }
    #[test]
    fn settings_are_strict() {
        let parse = |date: &str, extra: &str| {
            Settings::parse(&format!(
                r#"{{"clock":"2002-11-08T08:52:00","keyboard":"en-gb","boot_text":true,"date":"{date}"{extra}}}"#
            ))
        };
        let settings = parse(
            "2002-10-01T09:00:00",
            r#","dates":{"etc/issue":"2001-01-01T00:00:00"}"#,
        )
        .unwrap();
        assert_eq!(settings.date("etc/issue").unwrap(), 978_307_200);
        assert_eq!(settings.date("other").unwrap(), 1_033_462_800);
        assert!(parse("2003-01-01T00:00:00", "").is_err());
        assert!(parse("2002-10-01T09:00:00", r#","x":1"#).is_err());
    }
    #[test]
    fn every_system_is_valid() {
        let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
        for entry in fs::read_dir(root.join(SYSTEMS)).unwrap() {
            let path = entry.unwrap().path();
            assert!(plain(path.file_name().unwrap().to_str().unwrap()));
            let settings =
                Settings::parse(&fs::read_to_string(path.join("system.json")).unwrap()).unwrap();
            let mut found = Vec::new();
            walk(&path.join("files"), "", &mut found).unwrap();
            for dated in settings.dates.keys() {
                assert!(found.contains(&(dated.clone(), false)), "no file {dated}");
            }
        }
    }
    #[test]
    fn prebuilt_media_is_verified_before_reuse() {
        let built = tempfile::tempdir().unwrap();
        let stage = tempfile::tempdir().unwrap();
        let disc = built.path().join("cd1.iso");
        fs::write(&disc, b"iso-bytes").unwrap();
        let manifest = sum(&disc).unwrap();
        let expected = vec!["cd1.iso".to_owned()];
        assert!(copy_verified_media(built.path(), stage.path(), &manifest, &expected).unwrap());
        assert_eq!(
            fs::read(stage.path().join("cd1.iso")).unwrap(),
            b"iso-bytes"
        );
        assert!(!copy_verified_media(built.path(), stage.path(), "wrong", &expected).unwrap());
    }
}
