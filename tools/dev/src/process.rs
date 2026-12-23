//! Locating tools, running checks with bounded output and waiting on children.
use anyhow::{bail, Context, Result};
use std::{
    env,
    ffi::OsStr,
    fs::{self, File},
    io::Write,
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

pub fn qemu_dir() -> PathBuf {
    env::var_os("QEMU_DIR")
        .filter(|path| !path.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(r"C:\Program Files\qemu"))
}

/// Run a command and return its UTF-8 stdout. Fails with stderr on nonzero exit.
pub fn stdout(command: &mut Command) -> Result<String> {
    let program = command.get_program().to_string_lossy().into_owned();
    let output = command
        .output()
        .with_context(|| format!("cannot start {program}"))?;
    if !output.status.success() {
        let error = String::from_utf8_lossy(&output.stderr);
        bail!("{program} failed ({}): {}", output.status, error.trim());
    }
    String::from_utf8(output.stdout).with_context(|| format!("{program} output is not UTF-8"))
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
    check_within(CHECK_LIMIT, label, command, marker)
}

/// The same for a stage that can take longer than most.
pub fn check_within(
    limit: Duration,
    label: &str,
    command: &mut Command,
    marker: &str,
) -> Result<()> {
    let log = Path::new(LOCAL).join(format!("{label}.log"));
    let (status, text) = logged(command, &log, limit).with_context(|| format!("{label} failed"))?;
    if !passed(status, &text, marker) {
        let diag = diagnostics(&text);
        for line in &diag {
            println!("{line}");
        }
        emit_github_annotations(label, &diag);
        println!("Full output in .local/{label}.log");
        bail!("{label} failed ({status})");
    }
    println!("{label} OK");
    Ok(())
}

fn passed(status: ExitStatus, text: &str, marker: &str) -> bool {
    status.success()
        && !text.contains("ERROR:")
        && !text.contains("SCRIPT ERROR:")
        && !text.contains("Parse Error:")
        && text.contains(marker)
}

fn emit_github_annotations(label: &str, lines: &[String]) {
    if env::var_os("GITHUB_ACTIONS").is_none() {
        return;
    }
    let mut emitted = 0;
    for line in lines {
        if is_error_line(line) {
            println!("{}", format_github_error(label, line));
            emitted += 1;
            if emitted >= 10 {
                break;
            }
        }
    }
    if emitted == 0 {
        if let Some(last) = lines.last() {
            println!("{}", format_github_error(label, last));
        }
    }
}

fn format_github_error(label: &str, line: &str) -> String {
    let clean = line
        .replace('%', "%25")
        .replace('\r', "")
        .replace('\n', "%0A");
    format!("::error title={label}::{clean}")
}

fn is_error_line(line: &str) -> bool {
    line.contains("ERROR:")
        || line.contains("Error:")
        || line.contains("SCRIPT ERROR:")
        || line.contains("Parse Error:")
        || line.contains("panicked at")
        || line.contains("FAILED")
}

fn diagnostics(text: &str) -> Vec<String> {
    const MAX_LINES: usize = 25;
    const TAIL_LINES: usize = 15;
    let lines: Vec<&str> = text.lines().collect();
    let mut keep = vec![false; lines.len()];
    let mut any_error = false;
    for (i, line) in lines.iter().enumerate() {
        if is_error_line(line) {
            any_error = true;
            let start = i.saturating_sub(1);
            let end = (i + 4).min(lines.len());
            for slot in &mut keep[start..end] {
                *slot = true;
            }
        }
    }
    let chosen: Vec<&str> = if any_error {
        lines
            .iter()
            .enumerate()
            .filter_map(|(i, line)| keep[i].then_some(*line))
            .collect()
    } else {
        lines[lines.len().saturating_sub(TAIL_LINES)..].to_vec()
    };
    chosen
        .iter()
        .take(MAX_LINES)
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

/// Keep a background child from holding the caller's output pipes open.
///
/// Cargo and shells pass on inheritable handles that this program never sees by name, so clear
/// the flag on every handle. Command duplicates the handles it needs and is not affected.
#[cfg(windows)]
pub fn detach(command: &mut Command) -> Result<()> {
    use std::{os::windows::process::CommandExt, ptr::without_provenance_mut};
    use windows_sys::Win32::{
        Foundation::{GetHandleInformation, SetHandleInformation, HANDLE_FLAG_INHERIT},
        System::Threading::{GetCurrentProcess, GetProcessHandleCount, CREATE_NO_WINDOW},
    };
    const LAST_HANDLE: usize = 1 << 20;
    let mut left = 0;
    // SAFETY: the pseudo handle is always valid and the count outlives the call.
    if unsafe { GetProcessHandleCount(GetCurrentProcess(), &mut left) } == 0 {
        return Err(std::io::Error::last_os_error()).context("cannot count handles");
    }
    // Handle values are multiples of four.
    for value in (4..LAST_HANDLE).step_by(4) {
        if left == 0 {
            break;
        }
        let handle = without_provenance_mut(value);
        let mut flags = 0;
        // SAFETY: both calls accept any value and report one that is not an open handle. Only
        // the inherit flag changes, so every handle stays usable by its owner.
        unsafe {
            if GetHandleInformation(handle, &mut flags) == 0 {
                continue;
            }
            left -= 1;
            if flags & HANDLE_FLAG_INHERIT != 0
                && SetHandleInformation(handle, HANDLE_FLAG_INHERIT, 0) == 0
            {
                return Err(std::io::Error::last_os_error()).context("cannot isolate child");
            }
        }
    }
    command.creation_flags(CREATE_NO_WINDOW);
    Ok(())
}

#[cfg(not(windows))]
pub fn detach(_command: &mut Command) -> Result<()> {
    Ok(())
}

/// Replace a file in one step, so a failed run never leaves a partial result.
pub fn publish(path: &Path, data: &[u8]) -> Result<()> {
    let folder = path
        .parent()
        .filter(|folder| !folder.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let mut staged = tempfile::NamedTempFile::new_in(folder)?;
    staged.write_all(data)?;
    staged
        .persist(path)
        .with_context(|| format!("cannot write {}", path.display()))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    /// detach changes handles that another spawn in this process may be passing on.
    static SPAWNING: Mutex<()> = Mutex::new(());

    /// Reproduces cargo dev debug start | cat, which hung while the game ran.
    #[cfg(windows)]
    #[test]
    fn detached_child_releases_inherited_pipes() {
        use std::{io::Read, os::windows::io::AsRawHandle, sync::mpsc, thread};
        use windows_sys::Win32::Foundation::{SetHandleInformation, HANDLE_FLAG_INHERIT};
        let _guard = SPAWNING.lock().unwrap();
        let (mut reader, writer) = std::io::pipe().unwrap();
        let handle = writer.as_raw_handle();
        // SAFETY: writer owns this open handle for the whole call.
        let set = unsafe {
            SetHandleInformation(handle.cast(), HANDLE_FLAG_INHERIT, HANDLE_FLAG_INHERIT)
        };
        assert_ne!(set, 0);
        let mut command = Command::new("ping");
        command.args(["-n", "60", "127.0.0.1"]);
        command
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        detach(&mut command).unwrap();
        let mut child = command.spawn().unwrap();
        drop(writer);
        let (sender, closed) = mpsc::channel();
        thread::spawn(move || sender.send(reader.read(&mut [0]).unwrap()));
        let result = closed.recv_timeout(Duration::from_secs(5));
        let running = child.try_wait().unwrap().is_none();
        child.kill().unwrap();
        child.wait().unwrap();
        assert!(running, "child ended too early to prove anything");
        assert_eq!(result, Ok(0), "child still holds the pipe");
    }

    #[test]
    fn publish_replaces_whole_files() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("a.json");
        publish(&path, b"first version").unwrap();
        publish(&path, b"second").unwrap();
        assert_eq!(fs::read(&path).unwrap(), b"second");
        assert_eq!(fs::read_dir(folder.path()).unwrap().count(), 1);
        assert!(publish(&folder.path().join("gone/a.json"), b"").is_err());
    }

    #[test]
    fn diagnostics_prefer_errors_and_stay_bounded() {
        let trace = "setup\nUSER ERROR: bad\n   at: check (office_check.gd:20)\n   [0] check_bar (inventory.gd:51)\nafter\ntrailing";
        assert_eq!(
            diagnostics(trace),
            [
                "setup",
                "USER ERROR: bad",
                "   at: check (office_check.gd:20)",
                "   [0] check_bar (inventory.gd:51)",
                "after",
            ]
        );
        let panic = "running 1 test\nthread 'x' panicked at src/a.rs:1:\nassertion `left == right` failed\n  left: 1\n right: 2";
        assert!(diagnostics(panic)
            .iter()
            .any(|line| line.contains("right: 2")));
        assert_eq!(diagnostics(&"line\n".repeat(50)).len(), 15);
        assert_eq!(diagnostics(&"ERROR: x\n".repeat(50)).len(), 25);
        assert_eq!(diagnostics(&"é".repeat(400))[0].chars().count(), 300);
    }

    #[test]
    fn checks_need_success_and_a_marker() {
        let folder = tempfile::tempdir().unwrap();
        let _guard = SPAWNING.lock().unwrap();
        let log = folder.path().join("x.log");
        let run = |arg: &str| logged(Command::new("cargo").arg(arg), &log, CHECK_LIMIT).unwrap();
        let (status, text) = run("--version");
        assert!(passed(status, &text, "cargo"));
        assert!(!passed(status, &text, "MISSING"));
        assert!(!passed(status, "ERROR: engine", ""));
        assert!(!passed(status, "SCRIPT ERROR: bad call", ""));
        assert!(!passed(status, "Parse Error: unexpected token", ""));
        assert_eq!(
            format_github_error("physics_deep", "ERROR: 50% failed\nnext"),
            "::error title=physics_deep::ERROR: 50%25 failed%0Anext"
        );
        let (status, text) = run("no-such-command");
        assert!(!passed(status, &text, ""));
        assert!(logged(&mut Command::new("no-such-program"), &log, CHECK_LIMIT).is_err());
    }
}
