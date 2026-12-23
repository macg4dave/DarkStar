//! Builds the game as one folder that runs on any Windows PC, and a zip of it. See
//! docs/application.md
use crate::process::{cargo, check_within, godot, publish, qemu_dir, stdout, tools_home};
use crate::release::Version;
use crate::{assets, image};
use anyhow::{ensure, Context, Result};
use serde_json::Value;
use std::{
    collections::{BTreeMap, BTreeSet},
    env,
    fmt::Write as _,
    fs::{self, File},
    io,
    path::{Path, PathBuf},
    process::Command,
    time::Duration,
};

const ROOT: &str = ".local/package";
pub const NAME: &str = "DarkStar";
/// Says inside the package which version and commit it is.
pub const VERSION: &str = "VERSION.txt";
pub const SUMS: &str = "SHA256SUMS.txt";
const SYSTEM: &str = "continuity";
/// The only parts of the project that reach players.
const SHIPPED: [&str; 10] = [
    "addons/xpbd_sim",
    "assets/office",
    "assets/sound",
    "core",
    "gameplay",
    "resources",
    "rooms",
    "ui",
    "project.godot",
    "tools/pack_textures.gd",
];
const XPBD_DEV_DLL: &str = "res://tools/xpbd_sim/target/release/darkstar_xpbd.dll";
const XPBD_SHIPPED_DLL: &str = "res://addons/xpbd_sim/darkstar_xpbd.dll";
/// Firmware that QEMU opens by name. keymaps comes along whole.
const FIRMWARE: [&str; 4] = [
    "bios-256k.bin",
    "vgabios-stdvga.bin",
    "kvmvapic.bin",
    "linuxboot_dma.bin",
];
const PRESET: &str = r#"[preset.0]
name="Windows"
platform="Windows Desktop"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter="tools/*"
script_export_mode=2
[preset.0.options]
custom_template/release="TEMPLATE"
binary_format/architecture="x86_64"
binary_format/embed_pck=false
texture_format/s3tc_bptc=true
texture_format/etc2_astc=false
application/modify_resources=true
application/file_version="NUMBERS"
application/product_version="NUMBERS"
application/product_name="DarkStar"
application/file_description="DarkStar"
"#;
const README: &str = "DarkStar

Unpack the whole folder, then start DarkStar.exe. Keep the files together.

The computer in the game is a real virtual machine. It works on any 64-bit PC with Windows 10 or 11.
It can use less of your processor when the Windows feature called Windows Hypervisor Platform is on.

Saves and settings are in %APPDATA%\\Godot\\app_userdata\\DarkStar.
Licences and credits are in the licences folder.
";

pub fn main() -> Result<()> {
    ensure!(cfg!(windows), "The game is packaged on Windows");
    let template = template()?;
    let version = Version::current()?;
    let commit = commit()?;
    let root = std::path::absolute(ROOT)?;
    let target = root.join(NAME);
    fs::create_dir_all(&root)?;
    if target.exists() {
        fs::remove_dir_all(&target).context("the last package is in use. Close the game")?;
    }
    let computer = target.join("computer");
    let licences = target.join("licences");
    fs::create_dir_all(computer.join("images"))?;
    fs::create_dir(&licences)?;
    fs::write(target.join("README.txt"), README)?;
    fs::write(target.join(VERSION), stamp(&version, &commit))?;

    service(&root, &computer)?;
    image::release(SYSTEM, &computer.join("images").join(SYSTEM))?;
    qemu(&qemu_dir(), &computer.join("qemu"))?;
    let project = root.join("project");
    stage(&root, &project, &template, &version)?;
    notices(&project, &licences)?;
    export(&project, &target)?;
    try_out(&project, &target)?;

    let archive = root.join(archive(&version));
    pack(&target, &archive)?;
    publish(&root.join(SUMS), sum(&archive)?.as_bytes())?;
    let size = |files: &BTreeMap<String, u64>| files.values().sum::<u64>() / 1_000_000;
    println!("Folder {} ({} MB)", target.display(), size(&list(&target)?));
    let zipped = fs::metadata(&archive)?.len() / 1_000_000;
    println!("Zip {} ({zipped} MB)", archive.display());
    println!("PACKAGED");
    Ok(())
}

pub fn archive(version: &Version) -> String {
    format!("{NAME}-{}-windows.zip", version.text)
}

pub fn stamp(version: &Version, commit: &str) -> String {
    format!("{NAME} {}\nCommit {commit}\n", version.text)
}

/// The line that sha256sum checks.
pub fn sum(archive: &Path) -> Result<String> {
    let name = archive.file_name().context("no name")?.to_string_lossy();
    Ok(format!("{}  {name}\n", assets::digest(archive)?))
}

/// The commit being packaged. Anything uncommitted is marked, and a release refuses it.
fn commit() -> Result<String> {
    let git = |args: &[&str]| -> Result<String> {
        let mut command = Command::new("git");
        command.args(args);
        Ok(stdout(&mut command)?.trim().to_owned())
    };
    let head = git(&["rev-parse", "HEAD"])?;
    let clean = git(&["status", "--porcelain"])?.is_empty();
    Ok(if clean { head } else { head + " with changes" })
}

fn template() -> Result<PathBuf> {
    let path = env::var_os("GODOT_RELEASE_TEMPLATE")
        .filter(|path| !path.is_empty())
        .map_or_else(
            || tools_home().join("windows_release_x86_64.exe"),
            PathBuf::from,
        );
    ensure!(
        path.is_file(),
        "no Godot release template at {}. See docs/application.md",
        path.display()
    );
    Ok(std::path::absolute(path)?)
}

/// The service with the C runtime inside, because a player's PC may not have it.
fn service(root: &Path, computer: &Path) -> Result<()> {
    let folder = root.join("service");
    let mut build = cargo("build", crate::VM, &["--release", "--target-dir"]);
    build
        .arg(&folder)
        .env("RUSTFLAGS", "-C target-feature=+crt-static");
    let limit = Duration::from_secs(600);
    check_within(limit, "package_service", &mut build, "Finished")?;
    fs::copy(
        folder.join("release/darkvm.exe"),
        computer.join("darkvm.exe"),
    )?;
    Ok(())
}

/// The XPBD GDExtension with the C runtime inside, staged next to its .gdextension file.
fn xpbd(root: &Path, project: &Path) -> Result<()> {
    let folder = root.join("xpbd");
    let mut build = cargo("build", crate::XPBD, &["--release", "--target-dir"]);
    build
        .arg(&folder)
        .env("RUSTFLAGS", "-C target-feature=+crt-static");
    let limit = Duration::from_secs(600);
    check_within(limit, "package_xpbd", &mut build, "Finished")?;
    let addon = project.join("addons/xpbd_sim");
    fs::copy(
        folder.join("release/darkstar_xpbd.dll"),
        addon.join("darkstar_xpbd.dll"),
    )?;
    let descriptor = addon.join("xpbd_sim.gdextension");
    let updated = rewrite_gdextension(&fs::read_to_string(&descriptor)?)?;
    fs::write(&descriptor, updated)?;
    Ok(())
}

fn rewrite_gdextension(text: &str) -> Result<String> {
    let updated = text.replace(XPBD_DEV_DLL, XPBD_SHIPPED_DLL);
    ensure!(
        updated != text,
        "xpbd_sim.gdextension did not name {XPBD_DEV_DLL}"
    );
    Ok(updated)
}

/// Copy the QEMU programs the service starts and only the libraries they can load.
fn qemu(from: &Path, to: &Path) -> Result<()> {
    let mut libraries = BTreeMap::new();
    for entry in fs::read_dir(from).context("QEMU is not installed")? {
        let name = entry?.file_name().into_string().unwrap_or_default();
        if name.to_ascii_lowercase().ends_with(".dll") {
            libraries.insert(name.to_ascii_lowercase(), name);
        }
    }
    fs::create_dir_all(to.join("share/keymaps"))?;
    let mut left = vec![
        "qemu-system-x86_64.exe".to_owned(),
        "qemu-img.exe".to_owned(),
    ];
    let mut known = BTreeSet::new();
    while let Some(name) = left.pop() {
        let data = fs::read(from.join(&name)).with_context(|| name.clone())?;
        for library in mentioned(&data)? {
            if let Some(file) = libraries.get(&library) {
                if known.insert(library) {
                    left.push(file.clone());
                }
            }
        }
        fs::write(to.join(&name), data)?;
    }
    for name in ["COPYING", "COPYING.LIB", "VERSION"] {
        fs::copy(from.join(name), to.join(name))?;
    }
    for name in FIRMWARE {
        fs::copy(from.join("share").join(name), to.join("share").join(name))
            .with_context(|| name)?;
    }
    for entry in fs::read_dir(from.join("share/keymaps"))? {
        let entry = entry?;
        fs::copy(
            entry.path(),
            to.join("share/keymaps").join(entry.file_name()),
        )?;
    }
    println!("qemu OK ({} libraries)", known.len());
    Ok(())
}

/// Every library named in a program. This also finds those it loads only when needed.
fn mentioned(program: &[u8]) -> Result<BTreeSet<String>> {
    let name = regex::bytes::Regex::new(r"(?i-u)[a-z0-9_.+-]+\.dll")?;
    Ok(name
        .find_iter(program)
        .map(|found| String::from_utf8_lossy(found.as_bytes()).to_ascii_lowercase())
        .collect())
}

/// A copy of the project with nothing but the shipped parts, so tests and tools cannot get into a
/// release and an open editor is left alone. Its import cache stays for the next time.
fn stage(root: &Path, project: &Path, template: &Path, version: &Version) -> Result<()> {
    fs::create_dir_all(project)?;
    for entry in fs::read_dir(project)? {
        let entry = entry?;
        if entry.file_name() == ".godot" {
            continue;
        }
        if entry.file_type()?.is_dir() {
            fs::remove_dir_all(entry.path())?;
        } else {
            fs::remove_file(entry.path())?;
        }
    }
    let options = ["--cached", "--others", "--exclude-standard"];
    for path in image::git_files(&options, &SHIPPED)? {
        // Git still lists a file that was deleted but not committed.
        if path.ends_with(".md") || !Path::new(&path).is_file() {
            continue;
        }
        let copy = project.join(&path);
        fs::create_dir_all(copy.parent().context("no folder")?)?;
        fs::copy(&path, copy).with_context(|| path.clone())?;
    }
    xpbd(root, project)?;
    fs::copy("tools/notices.gd", project.join("tools/notices.gd"))?;
    let template = template.to_string_lossy().replace('\\', "/");
    fs::write(
        project.join("export_presets.cfg"),
        PRESET
            .replace("TEMPLATE", &template)
            .replace("NUMBERS", &version.windows()),
    )?;
    let mut import = godot(["--headless", "--path"]);
    import.arg(project).arg("--import");
    // The first import compresses every picture.
    check_within(Duration::from_secs(1800), "package_import", &mut import, "")
}

fn export(project: &Path, target: &Path) -> Result<()> {
    let mut build = godot(["--headless", "--path"]);
    build
        .arg(project)
        .args(["--export-release", "Windows"])
        .arg(target.join(format!("{NAME}.exe")));
    let limit = Duration::from_secs(600);
    check_within(limit, "package_export", &mut build, "")?;
    ensure!(
        target.join(format!("{NAME}.pck")).is_file(),
        "Godot exported no game data. See .local/package_export.log"
    );
    Ok(())
}

/// Start the packaged game, then the packaged computer from a second export that runs the check.
/// Neither may depend on this PC's tools or write into the folder.
fn try_out(project: &Path, target: &Path) -> Result<()> {
    let before = list(target)?;
    let game = target.join(format!("{NAME}.exe"));
    let start = |program: &Path, args: &[&str]| {
        let mut command = Command::new(program);
        let windows = env::var("SystemRoot").unwrap_or_else(|_| r"C:\Windows".into());
        command
            .args(args)
            .env("PATH", format!(r"{windows}\System32;{windows}"))
            .env_remove("DARKVM_HOME");
        command
    };
    let limit = Duration::from_secs(300);
    let mut room = start(&game, &["--headless", "--quit-after", "30"]);
    check_within(limit, "package_start", &mut room, "Godot Engine")?;

    let settings = project.join("project.godot");
    let text = fs::read_to_string(&settings)?;
    let check = text.replacen(
        "[application]\n",
        "[application]\nrun/main_loop_type=\"PackageCheck\"\n",
        1,
    );
    ensure!(check != text, "project.godot has no application section");
    fs::write(&settings, check)?;
    fs::copy("tests/package_check.gd", project.join("package_check.gd"))?;
    let (program, data) = (target.join("check.exe"), target.join("check.pck"));
    let mut build = godot(["--headless", "--path"]);
    build
        .arg(project)
        .args(["--export-pack", "Windows"])
        .arg(&data);
    check_within(
        Duration::from_secs(600),
        "package_check_export",
        &mut build,
        "",
    )?;
    fs::copy(&game, &program)?;
    let mut computer = start(&program, &["--headless"]);
    let result = check_within(limit, "package_computer", &mut computer, "PACKAGE_READY");
    fs::remove_file(program)?;
    fs::remove_file(data)?;
    result?;
    ensure!(
        list(target)? == before,
        "the game wrote into its own folder"
    );
    Ok(())
}

/// Licence texts and credits for everything inside.
fn notices(project: &Path, to: &Path) -> Result<()> {
    let mut engine = godot(["--headless", "--path"]);
    engine
        .arg(project)
        .args(["--script", "tools/notices.gd", "--"])
        .arg(to.join("godot.txt"));
    let limit = Duration::from_secs(60);
    check_within(limit, "package_notices", &mut engine, "NOTICES_READY")?;

    let rows: Value = serde_json::from_slice(&fs::read(assets::CATALOGUE)?)?;
    fs::write(to.join("assets.txt"), credits(&rows)?)?;
    let service = crates("DARKVM", crate::VM, "x86_64-pc-windows-msvc")?;
    fs::write(to.join("darkvm.txt"), service)?;
    let sim = crates("XPBD_SIM", crate::XPBD, "x86_64-pc-windows-msvc")?;
    fs::write(to.join("xpbd.txt"), sim)?;
    let mut program = String::from(
        "YellowWire is based in part on the work of the FLTK project (https://www.fltk.org).\n\n",
    );
    program += &crates("YELLOWWIRE", crate::YELLOWWIRE, "x86_64-unknown-linux-musl")?;
    fs::write(to.join("yellowwire.txt"), program)?;

    let version = fs::read_to_string(qemu_dir().join("VERSION"))?;
    let mut linux = format!(
        "QEMU {}\nLicence: GNU GPL version 2, in computer/qemu/COPYING. Unmodified Windows build.\n\
         Source: https://www.qemu.org/download/ and https://repo.or.cz/qemu/ar7.git\n\
         Its libraries are packages of MSYS2. Source: https://packages.msys2.org\n\n\
         LINUX IN THE VIRTUAL COMPUTERS\n\
         Alpine Linux packages, each under its own licence. Names, versions, licences and\n\
         source: https://pkgs.alpinelinux.org and https://gitlab.alpinelinux.org/alpine/aports\n\n\
         NetSurf 3.11, GNU GPL version 2, is changed so that it can print. Its source is\n\
         https://download.netsurf-browser.org/netsurf/releases/source-full/ with this change:\n\n{}\n\n",
        version.trim(),
        fs::read_to_string("tools/vm/core/netsurf-print.patch")?
    );
    linux += &image::packages(SYSTEM)?;
    fs::write(to.join("computer.txt"), linux)?;
    Ok(())
}

fn credits(rows: &Value) -> Result<String> {
    let mut text = String::from("MODELS, PICTURES, SOUNDS AND FONTS\n");
    for row in rows.as_array().context("the catalogue is not a list")? {
        let path = assets::text(row, "path")?;
        if !path.starts_with("assets/office/") && !path.starts_with("assets/sound/") {
            continue;
        }
        let part = |key| assets::text(row, key);
        write!(
            text,
            "\n{} by {}\n  Licence: {} {}\n  Source: {}\n",
            part("name")?,
            part("author")?,
            part("license")?,
            part("license_url")?,
            part("source")?
        )?;
        if let Some(changes) = row["changes"].as_str() {
            writeln!(text, "  Changes: {changes}")?;
        }
    }
    Ok(text)
}

/// Licence files of the Rust libraries in one of our programs.
fn crates(name: &str, manifest: &str, target: &str) -> Result<String> {
    let options = ["--format-version", "1", "--filter-platform"];
    let mut command = cargo("metadata", manifest, &options);
    command.arg(target);
    let data: Value = serde_json::from_str(&stdout(&mut command)?)?;
    let mut text = format!("RUST LIBRARIES IN {name}\n");
    for package in data["packages"].as_array().context("no packages")? {
        if package["source"].is_null() {
            continue;
        }
        let part = |key: &str| package[key].as_str().unwrap_or("not stated");
        write!(
            text,
            "\n\n{} {}\nLicence: {}\n",
            part("name"),
            part("version"),
            part("license")
        )?;
        let folder = Path::new(part("manifest_path"))
            .parent()
            .context("no folder")?;
        for entry in fs::read_dir(folder)? {
            let entry = entry?;
            let name = entry.file_name().to_string_lossy().to_ascii_uppercase();
            let legal = ["LICENSE", "LICENCE", "COPYING", "NOTICE"];
            if entry.file_type()?.is_file() && legal.iter().any(|word| name.starts_with(word)) {
                let licence = fs::read(entry.path())?;
                write!(text, "\n{}\n", String::from_utf8_lossy(&licence))?;
            }
        }
    }
    Ok(text)
}

/// Paths and sizes of every file in a folder, with forward slashes.
fn list(root: &Path) -> Result<BTreeMap<String, u64>> {
    let mut found = BTreeMap::new();
    let mut left = vec![root.to_owned()];
    while let Some(folder) = left.pop() {
        for entry in fs::read_dir(folder)? {
            let entry = entry?;
            if entry.file_type()?.is_dir() {
                left.push(entry.path());
            } else {
                let path = entry.path();
                let name = path.strip_prefix(root)?.to_string_lossy();
                found.insert(name.replace('\\', "/"), entry.metadata()?.len());
            }
        }
    }
    Ok(found)
}

fn pack(folder: &Path, archive: &Path) -> Result<()> {
    let parent = archive.parent().context("no folder")?;
    let mut staged = tempfile::NamedTempFile::new_in(parent)?;
    let mut zip = zip::ZipWriter::new(staged.as_file_mut());
    let options = zip::write::SimpleFileOptions::default()
        .compression_method(zip::CompressionMethod::Deflated);
    for path in list(folder)?.keys() {
        zip.start_file(format!("{NAME}/{path}"), options)?;
        io::copy(&mut File::open(folder.join(path))?, &mut zip)?;
    }
    zip.finish()?;
    staged.persist(archive)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn libraries_are_found_by_name() {
        let found = mentioned(b"\0KERNEL32.dll\0\x01libglib-2.0-0.dll\0libstdc++-6.dll\0").unwrap();
        let names: Vec<_> = found.iter().map(String::as_str).collect();
        assert_eq!(
            names,
            ["kernel32.dll", "libglib-2.0-0.dll", "libstdc++-6.dll"]
        );
    }

    #[test]
    fn credits_cover_shipped_assets_only() {
        let row = |path: &str, name: &str| {
            json!({"path": path, "name": name, "author": "A", "license": "CC-BY-3.0",
                "license_url": "https://example.com", "source": "https://example.com/a"})
        };
        let rows = json!([
            row("assets/office/a.glb", "Rack"),
            row("assets/sound/foley/click.ogg", "Click"),
            row("assets/demo/b.glb", "Crate")
        ]);
        let text = credits(&rows).unwrap();
        assert!(
            text.contains("Rack by A") && text.contains("Click by A") && !text.contains("Crate")
        );
        assert!(credits(&json!([{"path": "assets/office/a.glb"}])).is_err());
    }

    #[test]
    fn gdextension_paths_point_to_addon_folder() {
        let dev = format!(
            "windows.debug.x86_64 = \"{XPBD_DEV_DLL}\"\nwindows.release.x86_64 = \"{XPBD_DEV_DLL}\"\n"
        );
        let shipped = rewrite_gdextension(&dev).unwrap();
        assert!(!shipped.contains("tools/xpbd_sim"));
        assert!(shipped.contains(XPBD_SHIPPED_DLL));
        assert!(rewrite_gdextension("windows.release.x86_64 = \"other.dll\"").is_err());
    }

    #[test]
    fn a_zip_holds_one_folder() {
        let folder = tempfile::tempdir().unwrap();
        fs::create_dir_all(folder.path().join("game/computer")).unwrap();
        fs::write(folder.path().join("game/computer/a.txt"), "x").unwrap();
        let archive = folder.path().join("a.zip");
        pack(&folder.path().join("game"), &archive).unwrap();
        let zip = zip::ZipArchive::new(File::open(archive).unwrap()).unwrap();
        let names: Vec<_> = zip.file_names().map(Result::unwrap).collect();
        assert_eq!(names, ["DarkStar/computer/a.txt"]);
    }
}
