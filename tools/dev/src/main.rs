//! DarkStar development tools. Run from the repository root with cargo dev.
mod assets;
mod debug;
mod discover;
mod docs;
mod guard;
mod image;
mod package;
mod play;
mod probe;
mod process;
mod replace;
mod script;
mod trim;

use anyhow::{bail, Result};
use clap::{Parser, Subcommand};
use process::{blender, cargo, check, check_within, godot, interactive, this, LOCAL};
use serde_json::Value;
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::Command,
    time::Duration,
};

const DEV: &str = "tools/dev/Cargo.toml";
const LAYOUT: &str = "tools/layout/Cargo.toml";
const VM: &str = "tools/vm/Cargo.toml";

/// DarkStar development tools. See docs/verification.md
#[derive(Parser)]
#[command(name = "cargo dev")]
struct Cli {
    #[command(subcommand)]
    mode: Option<Mode>,
}

#[derive(Subcommand)]
enum Mode {
    /// rustfmt and Clippy for every crate
    Lint,
    /// Lint, tool tests, then instruction and note checks
    Docs,
    /// Docs plus the command and content suites
    Fast,
    /// Named unit suites
    Unit {
        #[arg(required = true)]
        names: Vec<String>,
    },
    /// Query and check definitions
    Content {
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        args: Vec<String>,
    },
    /// Search prefabs and build scenes from a plan
    Layout {
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        args: Vec<String>,
    },
    /// Headless resource import
    Import,
    /// Every routine check (default)
    Test,
    /// Build the computer service and boot a guest
    Vm,
    /// Build a computer image from tools/vm/systems
    Image(image::Args),
    /// Import, then accept new asset measurements
    Sync,
    /// Blender fixture and its headless check
    Fixture,
    /// Fixture plus the MCP probe
    Runtime,
    /// Runtime with a window and one screenshot
    Visual,
    /// Run the game
    Run,
    /// Open the editor
    Editor,
    /// Run the game with profiling
    Profile,
    /// Walk around the office room, full screen unless the menu says otherwise
    Office {
        /// Use a small window, for AI sessions
        #[arg(long)]
        small: bool,
        /// Put a built system from tools/vm/systems on the desk
        #[arg(long)]
        system: Option<String>,
    },
    /// Open the demo suite
    Demo,
    /// Control a live development session
    Debug {
        #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
        words: Vec<String>,
    },
    /// Gameplay scenarios, replay, performance and soak
    Play(play::Args),
    /// Search, register and check assets
    Assets {
        #[command(subcommand)]
        action: assets::Action,
    },
    /// Run a one-off Rust file
    Script(script::Args),
    /// Apply a list of exact text replacements, or none of them
    Replace(replace::Args),
    /// Derive a smaller GLB
    Trim(trim::Args),
    /// Exercise the runtime fixture over MCP
    Probe {
        #[arg(long)]
        visual: bool,
    },
    /// Build the game as a folder and a zip for any Windows PC
    Package,
    /// Check that a release export refuses the developer console
    ReleaseGuard { template: PathBuf },
}

fn main() {
    let mode = Cli::parse().mode.unwrap_or(Mode::Test);
    if let Err(error) = run(mode) {
        eprintln!("Error: {error:#}");
        std::process::exit(1);
    }
}

fn run(mode: Mode) -> Result<()> {
    if !Path::new("project.godot").is_file() {
        bail!("run from the repository root");
    }
    fs::create_dir_all(LOCAL)?;
    match mode {
        Mode::Lint => lint(),
        Mode::Docs => docs_stage(),
        Mode::Fast => {
            docs_stage()?;
            unit(&["commands".into(), "content".into()])
        }
        Mode::Unit { names } => unit(&names),
        Mode::Content { args } => content(&args),
        Mode::Layout { args } => interactive(cargo("run", LAYOUT, &["--quiet", "--"]).args(args)),
        Mode::Import => {
            catalogue()?;
            import()
        }
        Mode::Test => test(),
        Mode::Vm => vm(),
        Mode::Image(args) => image::main(&args),
        Mode::Sync => {
            catalogue()?;
            import()?;
            measure()?;
            let measured = fs::read(".local/measured.json")?;
            process::publish(Path::new(assets::CATALOGUE), &measured)?;
            Ok(())
        }
        Mode::Fixture => fixture(),
        Mode::Runtime => {
            fixture()?;
            check("mcp", &mut this(["probe"])?, "MCP_OK")
        }
        Mode::Visual => {
            fixture()?;
            check("mcp", &mut this(["probe", "--visual"])?, "MCP_OK")?;
            println!("Inspect .local/probe.png");
            Ok(())
        }
        Mode::Run => project(&[]),
        Mode::Editor => project(&["--editor"]),
        Mode::Profile => project(&["--print-fps", "--profiling"]),
        Mode::Demo => project(&["prefabs/demo/environments/suite.tscn"]),
        Mode::Office { small, system } => {
            let mut options = vec!["rooms/office/office.tscn"];
            if small {
                options.extend(debug::SMALL);
            }
            let mut command = godot(&options);
            if let Some(name) = system {
                command.env("DARKVM_HOME", image::ready(&name)?);
            }
            catalogue()?;
            import()?;
            interactive(&mut command)
        }
        Mode::Debug { words } => debug::main(&words),
        Mode::Play(args) => play::main(&args),
        Mode::Assets { action } => assets::main(action),
        Mode::Script(args) => script::main(&args),
        Mode::Replace(args) => replace::main(&args),
        Mode::Trim(args) => trim::main(&args),
        Mode::Probe { visual } => probe::main(visual),
        Mode::Package => package::main(),
        Mode::ReleaseGuard { template } => guard::main(&template),
    }
}

fn lint() -> Result<()> {
    for (name, manifest) in [("dev", DEV), ("layout", LAYOUT), ("vm", VM)] {
        let mut format = Command::new("cargo");
        format.args(["fmt", "--check", "--manifest-path", manifest]);
        check(&format!("format_{name}"), &mut format, "")?;
        // The service builds only on Windows.
        if name != "vm" || cfg!(windows) {
            let args = ["--quiet", "--all-targets", "--", "-D", "warnings"];
            let mut clippy = cargo("clippy", manifest, &args);
            check(&format!("clippy_{name}"), &mut clippy, "")?;
        }
    }
    Ok(())
}

fn docs_stage() -> Result<()> {
    lint()?;
    check(
        "tool_tests",
        &mut cargo("test", DEV, &[]),
        "test result: ok",
    )?;
    println!("docs OK ({} notes)", docs::main()?);
    Ok(())
}

fn catalogue() -> Result<()> {
    println!("catalogue OK ({})", assets::check(Path::new("."))?);
    Ok(())
}

fn import() -> Result<()> {
    // A fresh checkout compresses the pictures of every model, which is slow on a small machine.
    let limit = Duration::from_secs(600);
    check_within(limit, "import", &mut godot(["--headless", "--import"]), "")
}

/// Open the project in the foreground.
fn project(options: &[&str]) -> Result<()> {
    catalogue()?;
    import()?;
    interactive(&mut godot(options))
}

fn unit(names: &[String]) -> Result<()> {
    let mut command = godot(["--headless", "--script", "tests/run.gd", "--"]);
    check("unit", command.args(names), "CHECKS_COMPLETE failures=0")
}

fn all_units() -> Result<()> {
    let args = ["--headless", "--script", "tests/run.gd"];
    check("tests", &mut godot(args), "CHECKS_COMPLETE failures=0")
}

fn smoke() -> Result<()> {
    check(
        "smoke",
        &mut godot(["--headless", "--quit-after", "30"]),
        "",
    )
}

fn measure() -> Result<()> {
    let args = [
        "--headless",
        "--script",
        "tools/measure.gd",
        "--quit-after",
        "1",
    ];
    check("measure", &mut godot(args), "MEASURED")
}

fn service_tests() -> Result<()> {
    check("vm_unit", &mut cargo("test", VM, &[]), "test result: ok")
}

fn content(args: &[String]) -> Result<()> {
    let options = [
        "--headless",
        "--script",
        "tools/content.gd",
        "--quit-after",
        "1",
        "--",
    ];
    check("content", godot(options).args(args), "CONTENT_OK ")?;
    for line in process::read_lossy(Path::new(".local/content.log"))?.lines() {
        if line.starts_with('{') || line.starts_with("CONTENT_OK ") {
            println!("{line}");
        }
    }
    Ok(())
}

fn fixture() -> Result<()> {
    fs::create_dir_all("tests/generated")?;
    let mut command = Command::new(blender());
    command.args(["-b", "--factory-startup", "--python-exit-code", "1"]);
    command.args([
        "-P",
        "tools/export.py",
        "--",
        "tests/generated/cube.glb",
        "--fixture",
    ]);
    check("blender", &mut command, "")?;
    catalogue()?;
    import()?;
    all_units()?;
    smoke()?;
    let args = ["--headless", "tests/probe.tscn", "--quit-after", "5"];
    check("fixture", &mut godot(args), "IMPORT_OK")
}

fn test() -> Result<()> {
    docs_stage()?;
    catalogue()?;
    if cfg!(windows) {
        service_tests()?;
    }
    check(
        "placement",
        &mut cargo("test", LAYOUT, &[]),
        "test result: ok",
    )?;
    let args = ["--quiet", "--", "check", "source_assets/suite.json"];
    check(
        "layout",
        &mut cargo("run", LAYOUT, &args),
        "files in prefabs/demo",
    )?;
    import()?;
    measure()?;
    let read = |path: &str| -> Result<Value> { Ok(serde_json::from_slice(&fs::read(path)?)?) };
    if !debug::same(&read(".local/measured.json")?, &read(assets::CATALOGUE)?) {
        bail!("Asset measurements changed. Review .local/measured.json then run cargo dev sync");
    }
    all_units()?;
    check(
        "menu",
        &mut godot(["--headless", "--path", ".", "--script", "tests/ui/menu.gd"]),
        "MENU_READY",
    )?;
    check(
        "dialogue",
        &mut godot([
            "--headless",
            "--path",
            ".",
            "--script",
            "tests/ui/dialogue.gd",
        ]),
        "DIALOGUE_READY",
    )?;
    check(
        "handling",
        &mut godot([
            "--headless",
            "--fixed-fps",
            "60",
            "--path",
            ".",
            "--script",
            "tests/ui/handling.gd",
        ]),
        "HANDLING_READY",
    )?;
    let reach = ["--headless", "--fixed-fps", "60", "--path", ".", "--script"];
    check(
        "reach",
        godot(reach).arg("tests/ui/reach.gd"),
        "REACH_READY",
    )?;
    for (label, script, marker) in [
        ("action", "tests/ui/action.gd", "ACTION_READY"),
        ("writing", "tests/ui/writing.gd", "WRITING_READY"),
        ("media", "tests/ui/media.gd", "MEDIA_READY"),
        ("inventory", "tests/ui/inventory.gd", "INVENTORY_READY"),
        (
            "office_fittings",
            "tests/office_fittings.gd",
            "OFFICE FITTINGS OK",
        ),
        ("office_lived", "tests/office_lived.gd", "LIVED OFFICE OK"),
        (
            "office_storage",
            "tests/office_storage.gd",
            "OFFICE STORAGE OK",
        ),
    ] {
        let args = ["--headless", "--path", ".", "--script", script];
        check(label, &mut godot(args), marker)?;
    }
    if let Some(template) = env::var_os("GODOT_RELEASE_TEMPLATE").filter(|path| !path.is_empty()) {
        let mut command = this(["release-guard"])?;
        check("release_guard", command.arg(template), "RELEASE_DISABLED")?;
    }
    let session = ["--", "--ignored", "live_session"];
    check(
        "debug_checks",
        &mut cargo("test", DEV, &session),
        "test result: ok. 1 passed",
    )?;
    check("scenarios", &mut this(["play", "run"])?, "\"ok\":true")?;
    smoke()
}

fn vm() -> Result<()> {
    if !cfg!(windows) {
        bail!("Virtual computers need a Windows host");
    }
    let atrium = ["kernel", "initrd", "base.qcow2", "images.sha256"];
    let home = [
        "core.qcow2",
        "base.qcow2",
        "images.sha256",
        "machine.json",
        "cd1.iso",
        "cd2.iso",
        "floppy1.img",
        "floppy2.img",
        "web1.iso",
        "server.kernel",
        "server.initrd",
    ];
    for (folder, files) in [
        (".local/vm", &atrium[..]),
        (".local/images/continuity", &home[..]),
    ] {
        let missing: Vec<_> = files
            .iter()
            .filter(|name| !Path::new(folder).join(name).exists())
            .copied()
            .collect();
        if !missing.is_empty() {
            bail!(
                "Missing {} in {folder}. See docs/computers.md",
                missing.join(", ")
            );
        }
    }
    service_tests()?;
    check(
        "vm_build",
        &mut cargo("build", VM, &["--release"]),
        "Finished",
    )?;
    let scene = ["res://tests/vm/office.tscn", "--", "--vm-test"];
    boot("vm", ".local/vm", &atrium, &scene, "VM_READY")?;
    let script = |path| ["--script", path];
    boot(
        "vm_home",
        ".local/images/continuity",
        &home,
        &script("tests/vm/home.gd"),
        "HOME_READY",
    )?;
    boot(
        "vm_web",
        ".local/images/continuity",
        &home,
        &script("tests/vm/web.gd"),
        "WEB_READY",
    )?;
    boot(
        "vm_disks",
        ".local/images/continuity",
        &home,
        &script("tests/vm/read_media.gd"),
        "MEDIA_READY",
    )?;
    boot(
        "vm_room",
        ".local/images/continuity",
        &home,
        &script("tests/vm/home_room.gd"),
        "ROOM_READY",
    )
}

/// Run a check on disposable disks, so the developer's own disks and saves stay unchanged.
fn boot(name: &str, images: &str, files: &[&str], args: &[&str], marker: &str) -> Result<()> {
    let home = std::path::absolute(".local/vm_test")?;
    if home.exists() {
        fs::remove_dir_all(&home)?;
    }
    fs::create_dir(&home)?;
    for file in files {
        fs::hard_link(Path::new(images).join(file), home.join(file))?;
    }
    let mut command = godot(["--headless", "--path", "."]);
    // The computers are as slow as real ones from 2002, and some checks start one twice.
    check_within(
        Duration::from_secs(420),
        name,
        command.args(args).env("DARKVM_HOME", &home),
        marker,
    )?;
    fs::remove_dir_all(&home)?;
    Ok(())
}
