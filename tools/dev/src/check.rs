//! Focused check selection, changed-file mapping, fast syntax checks and parallel office runs.
use crate::{docs, process, DEV, LAYOUT, OFFICE, VM, XPBD, YELLOWWIRE};
use anyhow::{bail, Result};
use clap::Args as ClapArgs;
use std::{
    collections::{BTreeSet, VecDeque},
    fs,
    path::Path,
    process::Command,
    sync::Mutex,
    thread,
};

#[derive(ClapArgs)]
pub struct Args {
    /// Unit suites, office checks, play scenarios, or groups (office, unit, rust, syntax, docs)
    pub targets: Vec<String>,
    /// Run only matching check_* stage(s) inside office checks (comma-separated substrings)
    #[arg(long)]
    pub only: Option<String>,
    /// Auto-select checks from git status changes
    #[arg(long)]
    pub changed: bool,
    /// Maximum parallel office check workers
    #[arg(long, default_value_t = 4)]
    pub jobs: usize,
}

#[derive(Default, Debug, PartialEq, Eq)]
struct Plan {
    rust_crates: BTreeSet<String>,
    docs: bool,
    syntax_all: bool,
    syntax_files: BTreeSet<String>,
    units: BTreeSet<String>,
    offices: BTreeSet<String>,
    plays: BTreeSet<String>,
    only: Option<String>,
}

impl Plan {
    fn is_empty(&self) -> bool {
        self.rust_crates.is_empty()
            && !self.docs
            && !self.syntax_all
            && self.syntax_files.is_empty()
            && self.units.is_empty()
            && self.offices.is_empty()
            && self.plays.is_empty()
    }

    fn summary(&self) -> String {
        let mut parts = Vec::new();
        if !self.rust_crates.is_empty() {
            parts.push(format!("rust({})", join_set(&self.rust_crates)));
        }
        if self.docs {
            parts.push("docs".into());
        }
        if self.syntax_all {
            parts.push("syntax(all)".into());
        } else if !self.syntax_files.is_empty() {
            parts.push(format!("syntax({} files)", self.syntax_files.len()));
        }
        if !self.units.is_empty() {
            parts.push(format!("unit({})", join_set(&self.units)));
        }
        if !self.offices.is_empty() {
            let names: Vec<_> = self.offices.iter().map(|s| office_label(s)).collect();
            let suffix = self
                .only
                .as_deref()
                .map(|only| format!(" --only {only}"))
                .unwrap_or_default();
            parts.push(format!("office({}){suffix}", names.join(",")));
        }
        if !self.plays.is_empty() {
            parts.push(format!("play({})", join_set(&self.plays)));
        }
        parts.join(" + ")
    }
}

fn join_set(set: &BTreeSet<String>) -> String {
    set.iter().cloned().collect::<Vec<_>>().join(",")
}

pub fn office_label(script: &str) -> &str {
    script.rsplit('/').next().unwrap_or(script)
}

pub fn main(args: &Args) -> Result<()> {
    let mut plan = if args.changed || args.targets.is_empty() {
        plan_for_paths(&changed_files()?)
    } else {
        Plan::default()
    };
    plan.only = args.only.clone();
    for raw in &args.targets {
        resolve_target(raw, &mut plan)?;
    }
    if plan.is_empty() {
        println!("check: no matching checks to run");
        return Ok(());
    }
    println!("check plan: {}", plan.summary());
    execute(&plan, args.jobs)
}

/// Fast GDScript parse/type check without instantiating scenes or running tests.
pub fn syntax(paths: &[String]) -> Result<()> {
    let mut command = process::godot([
        "--headless",
        "--path",
        ".",
        "--script",
        "tests/run.gd",
        "--",
        "--syntax",
    ]);
    for path in paths {
        let normalized = path.replace('\\', "/");
        let res = if normalized.starts_with("res://") {
            normalized
        } else {
            format!("res://{normalized}")
        };
        command.arg(res);
    }
    process::check("syntax", &mut command, "SYNTAX_OK")
}

/// Run office checks in parallel with a bounded worker pool.
pub fn run_offices(scripts: &[&str], only: Option<&str>, jobs: usize) -> Result<()> {
    if scripts.is_empty() {
        return Ok(());
    }
    let workers = jobs
        .max(1)
        .min(scripts.len())
        .min(thread::available_parallelism().map_or(4, usize::from));
    let queue = Mutex::new(scripts.iter().copied().collect::<VecDeque<&str>>());
    let failed = Mutex::new(Vec::<String>::new());
    thread::scope(|scope| {
        for _ in 0..workers {
            scope.spawn(|| loop {
                let Some(script) = queue.lock().unwrap().pop_front() else {
                    break;
                };
                if let Err(error) = run_one_office(script, only) {
                    println!("{error:#}");
                    failed.lock().unwrap().push(office_label(script).to_owned());
                }
            });
        }
    });
    let mut failed = failed.into_inner().unwrap();
    if !failed.is_empty() {
        failed.sort();
        bail!("office checks failed: {}", failed.join(", "));
    }
    Ok(())
}

fn run_one_office(script: &str, only: Option<&str>) -> Result<()> {
    let label = office_label(script);
    let steady: &[&str] = match label {
        "handling" | "reach" | "physics_deep" | "office_lived" => &["--fixed-fps", "60"],
        _ => &[],
    };
    let mut command = process::godot(["--headless", "--path", "."]);
    command
        .args(steady)
        .args(["--script", &format!("tests/{script}.gd")]);
    if let Some(stage) = only {
        command.args(["--", "--only", stage]);
    }
    let marker = format!("{}_READY", label.to_uppercase());
    process::check(label, &mut command, &marker)
}

fn execute(plan: &Plan, jobs: usize) -> Result<()> {
    for name in &plan.rust_crates {
        run_rust_crate(name)?;
    }
    if plan.docs {
        println!("docs OK ({} notes)", docs::main()?);
    }
    if plan.syntax_all {
        syntax(&[])?;
    } else if !plan.syntax_files.is_empty() {
        let existing: Vec<String> = plan
            .syntax_files
            .iter()
            .filter(|path| Path::new(path).is_file())
            .cloned()
            .collect();
        if !existing.is_empty() {
            syntax(&existing)?;
        }
    }
    if !plan.units.is_empty() {
        let names: Vec<String> = plan.units.iter().cloned().collect();
        let mut command = process::godot(["--headless", "--script", "tests/run.gd", "--"]);
        process::check("unit", command.args(&names), "CHECKS_COMPLETE failures=0")?;
    }
    if !plan.offices.is_empty() {
        let scripts: Vec<&str> = plan.offices.iter().map(String::as_str).collect();
        run_offices(&scripts, plan.only.as_deref(), jobs)?;
    }
    for name in &plan.plays {
        let mut command = process::this(["play", "run", name])?;
        process::check(&format!("play_{name}"), &mut command, "\"ok\":true")?;
    }
    Ok(())
}

fn run_rust_crate(name: &str) -> Result<()> {
    let manifest = match name {
        "dev" => DEV,
        "layout" => LAYOUT,
        "vm" => VM,
        "yellowwire" => YELLOWWIRE,
        "xpbd" => XPBD,
        _ => bail!("unknown Rust crate '{name}'"),
    };
    let mut format = Command::new("cargo");
    format.args(["fmt", "--check", "--manifest-path", manifest]);
    process::check(&format!("format_{name}"), &mut format, "")?;
    if !matches!(name, "vm" | "yellowwire") || cfg!(windows) {
        let args = ["--quiet", "--all-targets", "--", "-D", "warnings"];
        process::check(
            &format!("clippy_{name}"),
            &mut process::cargo("clippy", manifest, &args),
            "",
        )?;
        process::check(
            &format!("{name}_tests"),
            &mut process::cargo("test", manifest, &[]),
            "test result: ok",
        )?;
    }
    Ok(())
}

fn resolve_target(raw: &str, plan: &mut Plan) -> Result<()> {
    match raw {
        "syntax" => plan.syntax_all = true,
        "docs" => plan.docs = true,
        "rust" => {
            for name in ["dev", "layout", "xpbd"] {
                plan.rust_crates.insert(name.into());
            }
        }
        "office" => {
            for script in OFFICE {
                plan.offices.insert(script.into());
            }
        }
        "unit" => {
            for name in discover_units()? {
                plan.units.insert(name);
            }
        }
        _ if raw.starts_with("play:") => {
            let name = raw.trim_start_matches("play:");
            if !Path::new(&format!("tests/dev/scenarios/{name}.json")).is_file() {
                bail!("unknown play scenario '{name}'");
            }
            plan.plays.insert(name.into());
        }
        _ => {
            if let Some(script) = find_office(raw) {
                plan.offices.insert(script.into());
            } else if Path::new(&format!("tests/test_{raw}.gd")).is_file() {
                plan.units.insert(raw.into());
            } else if Path::new(&format!("tests/dev/scenarios/{raw}.json")).is_file() {
                plan.plays.insert(raw.into());
            } else {
                bail!(
                    "unknown check target '{raw}'. Expected a unit suite, office check, play scenario, or syntax/office/unit/rust/docs"
                );
            }
        }
    }
    Ok(())
}

fn find_office(name: &str) -> Option<&'static str> {
    let trimmed = name.trim_start_matches("tests/").trim_end_matches(".gd");
    OFFICE
        .iter()
        .copied()
        .find(|script| *script == trimmed || office_label(script) == trimmed)
}

fn discover_units() -> Result<Vec<String>> {
    let mut names = Vec::new();
    for entry in fs::read_dir("tests")? {
        let name = entry?.file_name().to_string_lossy().into_owned();
        if let Some(stem) = name
            .strip_prefix("test_")
            .and_then(|s| s.strip_suffix(".gd"))
        {
            names.push(stem.to_owned());
        }
    }
    names.sort();
    Ok(names)
}

fn changed_files() -> Result<Vec<String>> {
    let out = process::stdout(Command::new("git").args(["status", "--porcelain", "-uall"]))?;
    Ok(parse_git_status(&out))
}

fn parse_git_status(text: &str) -> Vec<String> {
    text.lines()
        .filter_map(|line| {
            let rest = line.get(3..)?.trim();
            let path = rest.rsplit_once(" -> ").map_or(rest, |(_, new)| new);
            let clean = path.trim_matches('"').replace('\\', "/");
            (!clean.is_empty()).then_some(clean)
        })
        .collect()
}

fn plan_for_paths(paths: &[String]) -> Plan {
    let mut plan = Plan::default();
    for raw in paths {
        let path = raw.replace('\\', "/");
        map_path(&path, &mut plan);
    }
    plan
}

fn map_path(path: &str, plan: &mut Plan) {
    if path.starts_with("tools/dev/") {
        plan.rust_crates.insert("dev".into());
    } else if path.starts_with("tools/xpbd_sim/") {
        plan.rust_crates.insert("xpbd".into());
        plan.offices.insert("ui/physics_deep".into());
    } else if path.starts_with("tools/layout/") {
        plan.rust_crates.insert("layout".into());
        plan.units.insert("suite".into());
    } else if path.starts_with("tools/vm/yellowwire/") {
        plan.rust_crates.insert("yellowwire".into());
    } else if path.starts_with("tools/vm/") {
        plan.rust_crates.insert("vm".into());
    }

    if path.starts_with("docs/") || path.ends_with("AGENTS.md") || path.ends_with("CLAUDE.md") {
        plan.docs = true;
    }

    if path.ends_with(".gd") {
        plan.syntax_files.insert(path.into());
    }

    if let Some(stem) = path
        .strip_prefix("tests/test_")
        .and_then(|s| s.strip_suffix(".gd"))
    {
        plan.units.insert(stem.into());
    } else if path == "tests/ui/office_check.gd" {
        for script in OFFICE {
            plan.offices.insert(script.into());
        }
    } else if let Some(script) = find_office(path) {
        plan.offices.insert(script.into());
    } else if path == "tests/run.gd" {
        plan.units.insert("content".into());
        plan.units.insert("commands".into());
    } else if let Some(name) = path
        .strip_prefix("tests/dev/scenarios/")
        .and_then(|s| s.strip_suffix(".json"))
    {
        plan.plays.insert(name.into());
    } else if path.starts_with("tests/dev/") {
        plan.units.insert("commands".into());
    } else if path.starts_with("gameplay/physics/") {
        plan.offices.insert("ui/physics_deep".into());
        plan.offices.insert("ui/handling".into());
    } else if path.starts_with("gameplay/interaction/paper")
        || path.starts_with("gameplay/interaction/printer")
    {
        plan.units.insert("interaction".into());
        plan.offices.insert("ui/physics_deep".into());
        plan.offices.insert("ui/writing".into());
        plan.offices.insert("ui/inventory".into());
    } else if path.starts_with("gameplay/interaction/") {
        plan.units.insert("interaction".into());
        for office in ["ui/action", "ui/handling", "ui/inventory", "ui/reach"] {
            plan.offices.insert(office.into());
        }
    } else if path.starts_with("gameplay/dialogue/") {
        plan.units.insert("dialogue".into());
        plan.offices.insert("ui/dialogue".into());
    } else if path.starts_with("core/content") || path.starts_with("resources/") {
        plan.units.insert("content".into());
    } else if path.starts_with("core/sim") {
        plan.units.insert("simulation".into());
    } else if path.starts_with("core/save") || path.starts_with("core/world") {
        plan.units.insert("persistence".into());
    } else if path.starts_with("core/") {
        plan.units.insert("content".into());
        plan.units.insert("simulation".into());
    } else if path.starts_with("ui/") {
        plan.offices.insert("ui/menu".into());
        plan.offices.insert("ui/inventory".into());
    } else if path.starts_with("rooms/office/") {
        plan.units.insert("home_office".into());
        for office in ["office_fittings", "office_lived", "office_storage"] {
            plan.offices.insert(office.into());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_gdscript_changes_without_rust_crates() {
        let plan = plan_for_paths(&["gameplay/interaction/paper_sheet.gd".into()]);
        assert!(plan.rust_crates.is_empty());
        assert!(plan
            .syntax_files
            .contains("gameplay/interaction/paper_sheet.gd"));
        assert!(plan.units.contains("interaction"));
        assert!(plan.offices.contains("ui/physics_deep"));
        assert!(plan.offices.contains("ui/writing"));
        assert!(plan.offices.contains("ui/inventory"));
    }

    #[test]
    fn maps_rust_and_docs_changes_narrowly() {
        let plan = plan_for_paths(&["tools/xpbd_sim/src/lib.rs".into(), "docs/physics.md".into()]);
        assert_eq!(plan.rust_crates, BTreeSet::from(["xpbd".into()]));
        assert!(plan.docs);
        assert_eq!(plan.offices, BTreeSet::from(["ui/physics_deep".into()]));
        assert!(plan.units.is_empty());
    }

    #[test]
    fn parses_git_status_including_renames() {
        let status = " M gameplay/interaction/paper_sheet.gd\nR  old.gd -> tests/ui/inventory.gd\n?? docs/new.md\n";
        assert_eq!(
            parse_git_status(status),
            [
                "gameplay/interaction/paper_sheet.gd",
                "tests/ui/inventory.gd",
                "docs/new.md",
            ]
        );
    }

    #[test]
    fn resolves_office_short_and_full_names() {
        assert_eq!(find_office("inventory"), Some("ui/inventory"));
        assert_eq!(find_office("ui/physics_deep"), Some("ui/physics_deep"));
        assert_eq!(find_office("tests/ui/action.gd"), Some("ui/action"));
        assert_eq!(find_office("office_fittings"), Some("office_fittings"));
        assert_eq!(find_office("nope"), None);
    }
}
