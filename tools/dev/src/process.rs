//! Locating tools, running checks with bounded output and waiting on children.
use anyhow::{bail, Context, Result};
use std::{
    env,
    ffi::OsStr,
    fs::{self, File},
    path::{Path, PathBuf},
    process::{Child, Command, ExitStatus, Stdio},
    thread::sleep,
    time::{Duration, Instant},
};

pub const LOCAL: &str = ".local";
const CHECK_LIMIT: Duration = Duration::from_secs(180);

pub fn tools_home() -> PathBuf {
    PathBuf::from(env::var_os("LOCALAPPDATA").unwrap_or_else(|| ".".into())).join("DarkStarTools")
}

fn which(name: &str) -> Option<PathBuf> {
    let name = format!("{name}{}", env::consts::EXE_SUFFIX);
    env::split_paths(&env::var_os("PATH")?)
        .map(|folder| folder.join(&name))
        .find(|path| path.is_file())
}

pub fn engine() -> PathBuf {
    env::var_os("GODOT_PATH")
        .filter(|path| !path.is_empty())
        .map(PathBuf::from)
        .or_else(|| which("godot_console"))
        .or_else(|| which("godot"))
        .unwrap_or_else(|| tools_home().join("godot_console.exe"))
}

pub fn blender() -> PathBuf {
    which("blender").unwrap_or_else(|| {
        tools_home()
            .join("blender-5.3.1-windows-x64")
            .join("blender.exe")
    })
}

pub fn godot<S: AsRef<OsStr>>(args: impl IntoIterator<Item = S>) -> Command {
    let mut command = Command::new(engine());
    command.args(args);
    command
}

/// This program with other arguments, so a stage gets its own log and time limit.
pub fn this<S: AsRef<OsStr>>(args: impl IntoIterator<Item = S>) -> Result<Command> {
    let mut command = Command::new(env::current_exe()?);
    command.args(args);
    Ok(command)
}

pub fn cargo(action: &str, manifest: &str, args: &[&str]) -> Command {
    let mut command = Command::new("cargo");
    command
        .args([action, "--locked", "--manifest-path", manifest])
        .args(args);
    command
}

pub fn wait(child: &mut Child, limit: Duration) -> Result<Option<ExitStatus>> {
    let deadline = Instant::now() + limit;
    loop {
        if let Some(status) = child.try_wait()? {
            return Ok(Some(status));
        }
        if Instant::now() >= deadline {
            return Ok(None);
        }
        sleep(Duration::from_millis(10));
    }
}

/// Run to completion with both streams in a log. Kills the child at the limit.
pub fn logged(command: &mut Command, log: &Path, limit: Duration) -> Result<(ExitStatus, String)> {
    let output = File::create(log)?;
    let mut child = command
        .stdin(Stdio::null())
        .stdout(output.try_clone()?)
        .stderr(output)
        .spawn()
        .with_context(|| format!("cannot start {}", command.get_program().to_string_lossy()))?;
    let Some(status) = wait(&mut child, limit)? else {
        child.kill()?;
        child.wait()?;
        bail!(
            "timed out after {}s, see {}",
            limit.as_secs(),
            log.display()
        );
    };
    Ok((status, read_lossy(log)?))
}

pub fn read_lossy(path: &Path) -> Result<String> {
    Ok(String::from_utf8_lossy(&fs::read(path)?).into_owned())
}

/// Run one stage. A failed exit, an engine error or a missing marker fails it.
pub fn check(label: &str, command: &mut Command, marker: &str) -> Result<()> {
    let log = Path::new(LOCAL).join(format!("{label}.log"));
    let (status, text) =
        logged(command, &log, CHECK_LIMIT).with_context(|| format!("{label} failed"))?;
    if !passed(status, &text, marker) {
        for line in diagnostics(&text) {
            println!("{line}");
        }
        println!("Full output in .local/{label}.log");
        bail!("{label} failed ({status})");
    }
    println!("{label} OK");
    Ok(())
}

fn passed(status: ExitStatus, text: &str, marker: &str) -> bool {
    status.success() && !text.contains("ERROR:") && text.contains(marker)
}

fn diagnostics(text: &str) -> Vec<String> {
    let lines: Vec<&str> = text.lines().collect();
    let mut chosen: Vec<&str> = lines
        .iter()
        .copied()
        .filter(|line| line.contains("ERROR:") || line.contains("Error:"))
        .collect();
    if chosen.is_empty() {
        chosen = lines[lines.len().saturating_sub(10)..].to_vec();
    }
    chosen
        .iter()
        .take(10)
        .map(|line| line.chars().take(300).collect())
        .collect()
}

/// Run in the foreground and pass its exit code on.
pub fn interactive(command: &mut Command) -> Result<()> {
    let status = command
        .status()
        .with_context(|| format!("cannot start {}", command.get_program().to_string_lossy()))?;
    if !status.success() {
        std::process::exit(status.code().unwrap_or(1));
    }
    Ok(())
}

/// Keep a background child from holding this process's output pipes open.
#[cfg(windows)]
pub fn detach(command: &mut Command) {
    use std::os::windows::process::CommandExt;
    use windows_sys::Win32::{
        Foundation::{SetHandleInformation, HANDLE_FLAG_INHERIT},
        System::Console::{GetStdHandle, STD_ERROR_HANDLE, STD_INPUT_HANDLE, STD_OUTPUT_HANDLE},
    };
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    for id in [STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE] {
        // SAFETY: both calls accept any handle value and report failure by return code.
        unsafe { SetHandleInformation(GetStdHandle(id), HANDLE_FLAG_INHERIT, 0) };
    }
    command.creation_flags(CREATE_NO_WINDOW);
}

#[cfg(not(windows))]
pub fn detach(_command: &mut Command) {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn diagnostics_prefer_errors_and_stay_bounded() {
        assert_eq!(diagnostics("fine\nERROR: bad\nfine"), ["ERROR: bad"]);
        assert_eq!(diagnostics(&"line\n".repeat(50)).len(), 10);
        assert_eq!(diagnostics(&"é".repeat(400))[0].chars().count(), 300);
    }

    #[test]
    fn checks_need_success_and_a_marker() {
        let folder = tempfile::tempdir().unwrap();
        let log = folder.path().join("x.log");
        let run = |arg: &str| logged(Command::new("cargo").arg(arg), &log, CHECK_LIMIT).unwrap();
        let (status, text) = run("--version");
        assert!(passed(status, &text, "cargo"));
        assert!(!passed(status, &text, "MISSING"));
        assert!(!passed(status, "ERROR: engine", ""));
        let (status, text) = run("no-such-command");
        assert!(!passed(status, &text, ""));
        assert!(logged(&mut Command::new("no-such-program"), &log, CHECK_LIMIT).is_err());
    }
}
