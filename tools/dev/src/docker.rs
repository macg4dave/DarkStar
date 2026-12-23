//! Local Docker runner that mirrors GitHub Actions ubuntu-24.04 jobs.
//! Keeps Linux build caches in named Docker volumes so Windows targets stay untouched.
use crate::process::{cargo, check, check_within, interactive, stdout};
use anyhow::{bail, ensure, Context, Result};
use std::{env, path::Path, process::Command, time::Duration};

const IMAGE: &str = "darkstar-ci:ubuntu-24.04";
const DOCKERFILE: &str = "tools/ci/Dockerfile";
const STAGES: [&str; 5] = [
    "advisories",
    "linux-test",
    "vm-images",
    "windows-test",
    "package",
];
const VOLUMES: [&str; 5] = [
    "darkstar-ci-cargo:/usr/local/cargo/registry",
    "darkstar-ci-dev-target:/workspace/tools/dev/target",
    "darkstar-ci-layout-target:/workspace/tools/layout/target",
    "darkstar-ci-xpbd-target:/workspace/tools/xpbd_sim/target",
    "darkstar-ci-godot:/workspace/.godot",
];

pub fn parse_stages(requested: &[String]) -> Result<Vec<String>> {
    if requested.is_empty() {
        return Ok(STAGES.iter().map(|s| (*s).to_owned()).collect());
    }
    let mut selected = Vec::new();
    for name in requested {
        ensure!(
            STAGES.contains(&name.as_str()),
            "unknown stage {name:?}; expected one of {}",
            STAGES.join(", ")
        );
        if !selected.contains(name) {
            selected.push(name.clone());
        }
    }
    Ok(selected)
}

pub fn run_local(only: &[String], stability: bool, rebuild_image: bool) -> Result<()> {
    let stages = parse_stages(only)?;
    let needs_docker = stages
        .iter()
        .any(|s| matches!(s.as_str(), "advisories" | "linux-test" | "vm-images"));
    if needs_docker {
        ensure_docker()?;
        build_image(rebuild_image)?;
    }
    for stage in &stages {
        println!("=== release local: {stage} ===");
        match stage.as_str() {
            "advisories" => run_container(
                false,
                "for c in dev layout vm xpbd_sim; do \
                   cargo deny --manifest-path tools/$c/Cargo.toml check advisories --all-features --locked; \
                 done",
            )?,
            "linux-test" => {
                let cmd = if stability {
                    "cargo dev test && cargo dev play random --count 50 --seed 100 && cargo dev play soak --count 300 --seconds 600"
                } else {
                    "cargo dev test"
                };
                run_container(false, cmd)?;
            }
            "vm-images" => run_container(true, "cargo dev image continuity")?,
            "windows-test" => windows_test()?,
            "package" => crate::package::main()?,
            _ => bail!("unhandled stage {stage}"),
        }
    }
    println!("LOCAL_RELEASE_OK");
    Ok(())
}

fn ensure_docker() -> Result<()> {
    let mut cmd = Command::new("docker");
    cmd.args(["info", "--format", "{{.OSType}}"]);
    let os = stdout(&mut cmd).context(
        "Docker daemon is not running. Start Docker Desktop (Linux containers) and retry",
    )?;
    ensure!(
        os.trim() == "linux",
        "Docker must be in Linux container mode, got {:?}",
        os.trim()
    );
    Ok(())
}

fn build_image(rebuild: bool) -> Result<()> {
    ensure!(Path::new(DOCKERFILE).is_file(), "missing {DOCKERFILE}");
    let mut cmd = Command::new("docker");
    cmd.args(["build", "-t", IMAGE, "-f", DOCKERFILE]);
    if rebuild {
        cmd.arg("--no-cache");
    }
    cmd.arg("tools/ci");
    interactive(&mut cmd)
}

fn run_container(privileged: bool, script: &str) -> Result<()> {
    let root = env::current_dir()?;
    let mount = format!("{}:/workspace", root.display());
    let mut cmd = Command::new("docker");
    cmd.args(["run", "--rm"]);
    if privileged {
        cmd.arg("--privileged");
    }
    cmd.args(["-v", &mount]);
    for volume in VOLUMES {
        cmd.args(["-v", volume]);
    }
    cmd.args([IMAGE, "bash", "-euo", "pipefail", "-c", script]);
    interactive(&mut cmd)
}

fn windows_test() -> Result<()> {
    ensure!(cfg!(windows), "windows-test must run on Windows");
    let mut lint = crate::process::this(["lint"])?;
    check_within(
        Duration::from_secs(600),
        "local_windows_lint",
        &mut lint,
        "",
    )?;
    check(
        "local_vm_test",
        &mut cargo("test", crate::VM, &[]),
        "test result: ok",
    )?;
    check(
        "local_xpbd_test",
        &mut cargo("test", crate::XPBD, &[]),
        "test result: ok",
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stages_default_to_full_pipeline_and_reject_unknown() {
        let all = parse_stages(&[]).unwrap();
        assert_eq!(all, STAGES);
        let subset = parse_stages(&["linux-test".into(), "package".into()]).unwrap();
        assert_eq!(subset, vec!["linux-test", "package"]);
        assert!(parse_stages(&["nope".into()]).is_err());
    }
}
