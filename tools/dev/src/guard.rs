//! Exercise the actual launch guard in an isolated release export.
use crate::process::{godot, logged, LOCAL};
use anyhow::{ensure, Result};
use std::{env, fs, path::Path, process::Command, time::Duration};

const PROJECT: &str = r#"config_version=5
[application]
config/name="DebugGate"
run/main_scene="res://main.tscn"
run/main_loop_type="DevLaunch"
"#;

const PRESET: &str = r#"[preset.0]
name="Guard"
platform="PLATFORM"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter=""
script_export_mode=1
[preset.0.options]
binary_format/architecture="x86_64"
"#;

pub fn main(template: &Path) -> Result<()> {
    let platform = if cfg!(windows) {
        "Windows Desktop"
    } else {
        "Linux"
    };
    let folder = tempfile::tempdir_in(LOCAL)?;
    let root = std::path::absolute(folder.path())?;
    let program = root.join(format!("guard{}", env::consts::EXE_SUFFIX));
    fs::copy(template, &program)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        fs::set_permissions(&program, fs::Permissions::from_mode(0o700))?;
    }
    let project = root.join("project");
    fs::create_dir_all(project.join("tests/dev"))?;
    fs::copy("tests/dev/launch.gd", project.join("tests/dev/launch.gd"))?;
    fs::copy("core/main.tscn", project.join("main.tscn"))?;
    fs::write(project.join("project.godot"), PROJECT)?;
    let preset = PRESET.replace("PLATFORM", platform);
    fs::write(project.join("export_presets.cfg"), preset)?;
    let mut export = godot(["--headless", "--path"]);
    export
        .arg(&project)
        .args(["--export-pack", "Guard", "../guard.pck"]);
    let log = root.join("export.log");
    let (status, text) = logged(&mut export, &log, Duration::from_secs(60))?;
    ensure!(status.success(), "export failed ({status})\n{text}");
    let mut game = Command::new(&program);
    game.args(["--headless", "--quit-after", "5"]);
    game.env("DARKSTAR_SESSION", "a".repeat(64));
    let (status, text) = logged(&mut game, &root.join("guard.log"), Duration::from_secs(10))?;
    ensure!(
        status.code() == Some(1) && text.contains("DEBUG_DISABLED") && !text.contains("DEBUG_PORT"),
        "guard did not refuse ({status})\n{text}"
    );
    println!("RELEASE_DISABLED");
    Ok(())
}
