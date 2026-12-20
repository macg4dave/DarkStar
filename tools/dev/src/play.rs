//! Bounded gameplay checks over the console client.
use crate::{
    debug::{self, graphical, read_plan, Session},
    process::{publish, read_lossy, LOCAL},
};
use anyhow::{bail, ensure, Context, Result};
use clap::ValueEnum;
use serde_json::{json, Map, Value};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::Command,
    time::Instant,
};

#[derive(Clone, Copy, PartialEq, ValueEnum)]
enum Mode {
    List,
    Run,
    Random,
    Soak,
    Baseline,
    Perf,
    Replay,
}

#[derive(clap::Args)]
pub struct Args {
    mode: Mode,
    /// Scenario for run
    name: Option<String>,
    #[arg(long, default_value_t = 42)]
    seed: u64,
    #[arg(long, default_value_t = 20)]
    count: usize,
    #[arg(long, default_value_t = 300)]
    seconds: u64,
    #[arg(long)]
    window: bool,
}

type Report = Map<String, Value>;

fn local(name: &str) -> PathBuf {
    Path::new(LOCAL).join(name)
}

fn save(name: &str, data: &Value) -> Result<()> {
    publish(
        &local(name),
        (serde_json::to_string_pretty(data)? + "\n").as_bytes(),
    )
}

fn load(name: &str) -> Result<Value> {
    let path = local(name);
    let data = fs::read(&path).with_context(|| format!("no {}", path.display()))?;
    Ok(serde_json::from_slice(&data)?)
}

/// SplitMix64. Plans must repeat for a seed on every platform and release.
struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    fn range(&mut self, low: i64, high: i64) -> i64 {
        low + (self.next() % (high - low + 1) as u64) as i64
    }
}

fn generated(mut plan: Value, seed: u64) -> Result<Value> {
    let mut rng = Rng(seed);
    plan["seed"] = json!(seed);
    let steps = plan["steps"].as_array_mut().context("expected steps")?;
    for index in 0..rng.range(2, 5) {
        let key = format!("box{index}");
        let path = format!("/root/Lab/{key}");
        let point = format!(
            "{},{},{}",
            rng.range(-4, 4),
            index * 3 + 3,
            rng.range(-4, 4)
        );
        let angle = rng.range(0, 2) * 30;
        steps.extend([
            json!({"run": ["overlap", point], "field": "clear", "expect": true}),
            json!({"run": ["spawn", "box", key]}),
            json!({"run": ["transform", key, "position", point]}),
            json!({"run": ["transform", key, "rotation_degrees", format!("0,{angle},0")]}),
            json!({"run": ["inspect", key, "rotation_degrees"], "field": "rotation_degrees",
                   "op": "near", "expect": [0, angle, 0], "tolerance": 0.01}),
            json!({"run": ["overlap", point], "field": "blockers", "expect": [path]}),
        ]);
        if rng.range(0, 1) == 1 {
            steps.extend([
                json!({"run": ["input", "ui_accept", "release"]}),
                json!({"run": ["pause"]}),
                json!({"run": ["step"]}),
                json!({"run": ["pause", "false"]}),
                json!({"run": ["inspect", "/root/Lab", "accepting"], "field": "accepting",
                       "expect": false}),
            ]);
        }
    }
    Ok(plan)
}

fn median(rows: &[Value]) -> Value {
    Value::Object(debug::numeric(rows, |values| {
        values.sort_by(f64::total_cmp);
        let middle = values.len() / 2;
        let value = if values.len() % 2 == 1 {
            values[middle]
        } else {
            (values[middle - 1] + values[middle]) / 2.0
        };
        (value * 1e6).round() / 1e6
    }))
}

/// Timings need both relative and absolute growth. Retained objects need only the latter.
fn regressions(before: &Value, after: &Value) -> Map<String, Value> {
    const FLOORS: [(&str, f64, bool); 8] = [
        ("nodes", 0.0, true),
        ("resources", 2.0, true),
        ("objects", 20.0, true),
        ("bytes", 8.0 * 1024.0 * 1024.0, false),
        ("frame_interval_ms", 4.0, false),
        ("physics_s", 0.002, false),
        ("process_s", 0.004, false),
        ("load_roundtrip_ms", 100.0, false),
    ];
    let mut failures = Map::new();
    for (key, floor, retained) in FLOORS {
        let (Some(old), Some(new)) = (before[key].as_f64(), after[key].as_f64()) else {
            continue;
        };
        let allowed = if retained {
            floor
        } else {
            floor.max(old * 0.35)
        };
        if new - old > allowed {
            let failure = json!({"expected_max": old + allowed, "actual": new});
            failures.insert(key.into(), failure);
        }
    }
    failures
}

fn stems(folder: &str, prefix: &str, suffix: &str) -> Result<Vec<String>> {
    let mut names = Vec::new();
    for entry in fs::read_dir(folder)? {
        let name = entry?.file_name().to_string_lossy().into_owned();
        let stem = name
            .strip_prefix(prefix)
            .and_then(|name| name.strip_suffix(suffix));
        names.extend(stem.map(str::to_owned));
    }
    names.sort();
    Ok(names)
}

fn scenarios() -> Result<Vec<String>> {
    stems("tests/dev/scenarios", "", ".json")
}

fn host() -> String {
    env::var("COMPUTERNAME")
        .or_else(|_| fs::read_to_string("/proc/sys/kernel/hostname"))
        .unwrap_or_default()
        .trim()
        .to_owned()
}

fn revision() -> String {
    let output = Command::new("git")
        .args(["rev-parse", "--short", "HEAD"])
        .output();
    output
        .map(|output| String::from_utf8_lossy(&output.stdout).trim().to_owned())
        .unwrap_or_default()
}

fn list(report: &mut Report) -> Result<()> {
    let mut rows = Map::new();
    for name in scenarios()? {
        let plan = read_plan(&name)?;
        let row = json!({"scene": plan["scene"], "graphics": graphical(&plan)});
        rows.insert(name, row);
    }
    report.insert("suites".into(), json!(stems("tests", "test_", ".gd")?));
    report.insert("scenarios".into(), rows.into());
    Ok(())
}

fn select(args: &Args, replay: Option<&Value>) -> Result<Vec<String>> {
    let repeat = |name: &str, count: usize| vec![name.to_owned(); count];
    ensure!(args.count <= 5000, "expected 1..5000 scenarios");
    let names = match (args.mode, &args.name) {
        (Mode::Run, Some(name)) => {
            let ready = args.window || !graphical(&read_plan(name)?);
            ensure!(ready, "graphical scenario requires --window");
            repeat(name, 1)
        }
        (Mode::Run, None) => {
            let mut names = Vec::new();
            for name in scenarios()? {
                // A window can run every scenario, a headless session only some.
                if args.window || !graphical(&read_plan(&name)?) {
                    names.push(name);
                }
            }
            names
        }
        (_, Some(_)) => bail!("only run accepts a scenario name"),
        (Mode::Replay, _) => {
            let name = replay.and_then(|report| report["scenario"].as_str());
            repeat(name.context("no scenario to replay")?, 1)
        }
        (Mode::Random, _) => repeat("random", args.count),
        (Mode::Soak, _) => repeat("spatial", args.count),
        _ => repeat("spatial", 7),
    };
    ensure!(
        !names.is_empty() && args.seed <= 999_990_000,
        "expected 1..5000 scenarios and valid seed"
    );
    Ok(names)
}

struct Batch<'a> {
    args: &'a Args,
    names: Vec<String>,
    replay: Option<Value>,
}

impl Batch<'_> {
    fn plan(&self, index: usize) -> Result<Value> {
        match &self.replay {
            Some(replay) => Ok(replay["plan"].clone()),
            None if self.args.mode == Mode::Random => {
                generated(read_plan("input")?, self.args.seed + index as u64)
            }
            None => read_plan(&self.names[index]),
        }
    }

    fn run(&self, session: &Session, report: &mut Report) -> Result<()> {
        let status = session.call(&["status"])?;
        let environment = json!([
            status["engine"],
            status["display"],
            host(),
            env::consts::ARCH
        ]);
        report.insert("environment".into(), environment);
        report.insert("revision".into(), json!(revision()));
        let start = Instant::now();
        let mut rows = Vec::new();
        let mut assertions = 0;
        for (index, name) in self.names.iter().enumerate() {
            report.remove("plan");
            report.insert("scenario".into(), json!(name));
            report.insert("completed".into(), json!(index));
            let mut plan = self.plan(index)?;
            report.insert("seed".into(), plan["seed"].clone());
            report.insert("plan".into(), plan.clone());
            let remaining = self.args.seconds as f64 - start.elapsed().as_secs_f64();
            ensure!(remaining > 0.0, "run exceeded time budget");
            let limit = plan.get("timeout").map_or(Some(20.0), Value::as_f64);
            plan["timeout"] = json!(limit.context("bad timeout")?.min(remaining));
            let mut result = debug::scenario(name, session, &plan)?;
            verify_clean(session)?;
            let mut metrics = if self.args.mode == Mode::Soak {
                session.call(&["metrics"])?
            } else {
                result["live"].take()
            };
            metrics["load_roundtrip_ms"] = result["load_roundtrip_ms"].take();
            let steps = debug::steps(&plan)?;
            assertions += steps
                .iter()
                .filter(|step| step.get("expect").is_some())
                .count();
            let completed = index + 1;
            report.insert("completed".into(), json!(completed));
            report.insert("assertions".into(), json!(assertions));
            if completed % 25 == 0 {
                let total = self.names.len();
                let progress = json!({"completed": completed, "total": total, "metrics": metrics});
                save("progress.json", &progress)?;
            }
            rows.push(metrics);
        }
        // The first two loads warm caches.
        let metrics = median(if rows.len() > 2 { &rows[2..] } else { &rows });
        let seconds = (start.elapsed().as_secs_f64() * 100.0).round() / 100.0;
        report.insert("metrics".into(), metrics.clone());
        report.insert("seconds".into(), json!(seconds));
        let failures = match self.args.mode {
            Mode::Perf => {
                let base = load("baseline.json")?;
                ensure!(
                    base["environment"] == report["environment"],
                    "baseline requires same host, display and engine, run cargo dev play baseline"
                );
                regressions(&base["metrics"], &metrics)
            }
            Mode::Soak => {
                ensure!(rows.len() >= 12, "soak requires at least 12 cycles");
                regressions(&median(&rows[2..7]), &median(&rows[rows.len() - 5..]))
            }
            _ => return Ok(()),
        };
        let clean = failures.is_empty();
        let failures = Value::Object(failures);
        report.insert("regressions".into(), failures.clone());
        ensure!(clean, "regressions: {failures}");
        Ok(())
    }
}

fn verify_clean(session: &Session) -> Result<()> {
    let current = session.call(&["status"])?;
    let main = |scene: &str| scene.ends_with("/main.tscn");
    ensure!(
        debug::is_clean(&current)
            && current["paused"] == false
            && current["speed"].as_f64() == Some(1.0)
            && current["scene"].as_str().is_some_and(main),
        "expected clean Main, got {current}"
    );
    let errors = session.call(&["logs", "0", "error", "*", "3"])?;
    let rows = errors["rows"].to_string();
    ensure!(
        rows == "[]",
        "{}",
        rows.chars().take(800).collect::<String>()
    );
    Ok(())
}

fn diagnostics(session: &Session) -> Result<Value> {
    let mut found = Vec::new();
    for level in ["error", "warning"] {
        found.push(session.call(&["logs", "0", level, "*", "3"])?["rows"].take());
    }
    Ok(found.into())
}

fn run(args: &Args, report: &mut Report) -> Result<()> {
    if args.mode == Mode::List {
        return list(report);
    }
    let replay = match args.mode {
        Mode::Replay => Some(load("failure.json")?),
        _ => None,
    };
    let names = select(args, replay.as_ref())?;
    let batch = Batch {
        args,
        names,
        replay,
    };
    let log = local("play.log");
    let (mut child, session) = debug::launch(args.window, &log)?;
    let outcome = batch.run(&session, report);
    if outcome.is_err() {
        if let Ok(found) = diagnostics(&session) {
            report.insert("diagnostics".into(), found);
        }
    }
    let status = debug::finish(&mut child, &session);
    outcome?;
    let clean = status?.success() && !read_lossy(&log)?.contains("ERROR:");
    ensure!(clean, "runtime failure, see {}", log.display());
    report.remove("plan");
    if args.mode == Mode::Baseline {
        let base = json!({"environment": report["environment"], "metrics": report["metrics"],
                          "revision": report["revision"]});
        save("baseline.json", &base)?;
    }
    Ok(())
}

pub fn main(args: &Args) -> Result<()> {
    let mode = args.mode.to_possible_value().context("unknown mode")?;
    let command: Vec<String> = env::args().skip(1).collect();
    let mut report = Map::new();
    report.insert("mode".into(), json!(mode.get_name()));
    report.insert("command".into(), json!(command));
    let outcome = run(args, &mut report);
    report.insert("ok".into(), json!(outcome.is_ok()));
    if let Err(error) = &outcome {
        let text: String = format!("{error:#}").chars().take(1000).collect();
        report.insert("error".into(), json!(text));
        if report.contains_key("plan") && args.mode != Mode::Replay {
            save("failure.json", &report.clone().into())?;
        }
    }
    if args.mode != Mode::List {
        save("play.json", &report.clone().into())?;
    }
    report.remove("plan");
    report.remove("diagnostics");
    println!("{}", Value::Object(report));
    if outcome.is_err() {
        std::process::exit(1);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn growth_limits() {
        let grew = |a: Value, b: Value| !regressions(&a, &b).is_empty();
        assert!(grew(json!({"nodes": 14}), json!({"nodes": 15})));
        assert!(!grew(
            json!({"frame_interval_ms": 8}),
            json!({"frame_interval_ms": 8.4})
        ));
        assert!(!grew(json!({"physics_s": 1.0}), json!({"physics_s": 1.3})));
        assert!(grew(json!({"physics_s": 1.0}), json!({"physics_s": 1.4})));
    }

    #[test]
    fn medians_skip_text() {
        let rows = [1, 4, 2].map(|a| json!({"a": a, "b": "x"}));
        assert_eq!(median(&rows), json!({"a": 2.0}));
        assert_eq!(median(&rows[..2]), json!({"a": 2.5}));
    }

    #[test]
    fn generated_plans_repeat() {
        let plan = |seed| generated(json!({"steps": []}), seed).unwrap();
        assert_eq!(plan(4), plan(4));
        assert_ne!(plan(4)["steps"], plan(5)["steps"]);
        for seed in 0..200 {
            let count = plan(seed)["steps"].as_array().unwrap().len();
            assert!((12..=55).contains(&count), "{count}");
        }
    }
}
