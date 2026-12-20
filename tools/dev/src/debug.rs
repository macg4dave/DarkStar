//! Bounded, one-request-per-connection client for the developer console.
use crate::process::{self, read_lossy, wait, LOCAL};
use anyhow::{anyhow, bail, ensure, Context, Result};
use serde_json::{json, Map, Value};
use std::{
    fs::{self, File, OpenOptions},
    io::{BufRead, BufReader, Read, Write},
    net::{Ipv4Addr, SocketAddr, TcpStream},
    path::{Path, PathBuf},
    process::{Child, ExitStatus, Stdio},
    thread::sleep,
    time::{Duration, Instant},
};

const REQUEST_LIMIT: usize = 4096;
const RESPONSE_LIMIT: u64 = 49153;
const POLL: Duration = Duration::from_millis(80);
/// The console answers between frames, and loading the office holds one frame for about four seconds.
const REPLY: Duration = Duration::from_secs(15);

pub struct Session {
    pub port: u16,
    pub token: String,
}

fn session_path() -> PathBuf {
    Path::new(LOCAL).join("debug.json")
}

impl Session {
    fn saved() -> Result<Self> {
        let text = fs::read(session_path()).context("no session, run cargo dev debug start")?;
        let (port, token) = serde_json::from_slice(&text)?;
        Ok(Self { port, token })
    }

    fn save(&self) -> Result<()> {
        let mut options = OpenOptions::new();
        options.write(true).create_new(true);
        #[cfg(unix)]
        std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
        let file = options.open(session_path())?;
        Ok(serde_json::to_writer(file, &(self.port, &self.token))?)
    }

    pub fn request(&self, words: &Value) -> Result<Value> {
        let data = format!("{} {words}\n", self.token);
        ensure!(
            data.len() <= REQUEST_LIMIT,
            "request exceeds {REQUEST_LIMIT} bytes"
        );
        let limit = Duration::from_secs(3);
        let address = SocketAddr::from((Ipv4Addr::LOCALHOST, self.port));
        let mut stream = TcpStream::connect_timeout(&address, limit)?;
        stream.set_read_timeout(Some(REPLY))?;
        stream.set_write_timeout(Some(limit))?;
        stream.write_all(data.as_bytes())?;
        let mut line = Vec::new();
        BufReader::new(stream.take(RESPONSE_LIMIT)).read_until(b'\n', &mut line)?;
        serde_json::from_slice(&line).context("invalid console response")
    }

    pub fn call<S: AsRef<str>>(&self, words: &[S]) -> Result<Value> {
        let words = strings(words);
        let mut result = self.request(&json!(words))?;
        if result["ok"] != true {
            let error = &result["error"];
            let error = error
                .as_str()
                .map_or_else(|| error.to_string(), str::to_owned);
            bail!("{words:?}: {error}");
        }
        Ok(result["data"].take())
    }
}

fn strings<S: AsRef<str>>(words: &[S]) -> Vec<&str> {
    words.iter().map(AsRef::as_ref).collect()
}

/// A small window for AI sessions, so that screenshots cost few tokens. The last argument tells the
/// game to ignore the saved full screen setting.
pub const SMALL: [&str; 5] = ["--windowed", "--resolution", "960x540", "--", "--small"];

pub fn launch(graphical: bool, log: &Path) -> Result<(Child, Session)> {
    let mut secret = [0u8; 32];
    getrandom::fill(&mut secret).map_err(|error| anyhow!("no random source: {error}"))?;
    let token: String = secret.iter().map(|byte| format!("{byte:02x}")).collect();
    let mut command = process::godot(["--max-fps", "120", "--script", "tests/dev/launch.gd"]);
    if graphical {
        command.args(SMALL);
    } else {
        command.arg("--headless");
    }
    let output = File::create(log)?;
    command.env("DARKSTAR_SESSION", &token).stdin(Stdio::null());
    command.stdout(output.try_clone()?).stderr(output);
    process::detach(&mut command)?;
    let mut child = command.spawn().context("cannot start Godot")?;
    match connect(&mut child, &token, log) {
        Ok(session) => Ok((child, session)),
        Err(error) => {
            let _ = child.kill();
            let _ = child.wait();
            Err(error)
        }
    }
}

fn connect(child: &mut Child, token: &str, log: &Path) -> Result<Session> {
    let deadline = Instant::now() + Duration::from_secs(12);
    while child.try_wait()?.is_none() && Instant::now() < deadline {
        let text = read_lossy(log)?;
        // Only complete lines, so a partly written port is never used.
        for line in text
            .split_inclusive('\n')
            .filter(|line| line.ends_with('\n'))
        {
            if let Some(port) = line.strip_prefix("DEBUG_PORT ") {
                let session = Session {
                    port: port.trim().parse()?,
                    token: token.to_owned(),
                };
                session.call(&["status"])?;
                return Ok(session);
            }
        }
        sleep(POLL);
    }
    bail!("launch failed, see {}", log.display())
}

/// Stop a launched session and make sure that its process ends.
pub fn finish(child: &mut Child, session: &Session) -> Result<ExitStatus> {
    if let Some(status) = child.try_wait()? {
        return Ok(status);
    }
    let stopped = session.call(&["stop"]);
    if stopped.is_ok() {
        if let Some(status) = wait(child, Duration::from_secs(5))? {
            return Ok(status);
        }
    }
    child.kill()?;
    child.wait()?;
    stopped?;
    bail!("session did not stop")
}

/// Structural equality where 1 equals 1.0. Godot writes every number as a float.
pub fn same(a: &Value, b: &Value) -> bool {
    match (a, b) {
        (Value::Number(a), Value::Number(b)) => a == b || a.as_f64() == b.as_f64(),
        (Value::Array(a), Value::Array(b)) => {
            a.len() == b.len() && a.iter().zip(b).all(|(a, b)| same(a, b))
        }
        (Value::Object(a), Value::Object(b)) => {
            a.len() == b.len()
                && a.iter()
                    .all(|(key, a)| b.get(key).is_some_and(|b| same(a, b)))
        }
        _ => a == b,
    }
}

pub struct Expectation<'a> {
    pub field: &'a str,
    pub value: &'a Value,
    pub op: &'a str,
    pub tolerance: f64,
}

fn matches(actual: &Value, expected: &Value, op: &str, tolerance: f64) -> Result<bool> {
    match (op, actual, expected) {
        ("eq", _, _) => return Ok(same(actual, expected)),
        ("contains", Value::String(a), Value::String(b)) => return Ok(a.contains(b.as_str())),
        ("contains", Value::Array(a), b) => return Ok(a.iter().any(|a| same(a, b))),
        ("contains", Value::Object(a), Value::String(b)) => return Ok(a.contains_key(b)),
        ("contains", _, _) => bail!("contains needs text, a list or an object"),
        ("near", Value::String(a), Value::Array(b)) => return near(a, b, tolerance),
        _ => {}
    }
    let (Some(a), Some(b)) = (actual.as_f64(), expected.as_f64()) else {
        bail!("expected numeric operands");
    };
    Ok(match op {
        "near" => (a - b).abs() <= tolerance,
        "le" => a <= b,
        "ge" => a >= b,
        _ => bail!("unknown comparison {op}"),
    })
}

/// Compare a Godot vector string such as (1.0, 2.0, 3.0).
fn near(actual: &str, expected: &[Value], tolerance: f64) -> Result<bool> {
    let actual = actual
        .trim_matches(['(', ')'])
        .split(',')
        .map(|part| part.trim().parse::<f64>())
        .collect::<Result<Vec<_>, _>>()?;
    let expected = expected
        .iter()
        .map(Value::as_f64)
        .collect::<Option<Vec<_>>>()
        .context("expected numeric operands")?;
    Ok(actual.len() == expected.len()
        && actual
            .iter()
            .zip(&expected)
            .all(|(a, b)| (a - b).abs() <= tolerance))
}

fn select<'a>(data: &'a Value, field: &str) -> Result<&'a Value> {
    let mut value = data;
    for key in field.split('.').filter(|key| !key.is_empty()) {
        value = match value {
            Value::Array(rows) => key.parse().ok().and_then(|index: usize| rows.get(index)),
            _ => value.get(key),
        }
        .with_context(|| format!("no field {key}"))?;
    }
    Ok(value)
}

fn wait_for<S: AsRef<str>>(
    session: &Session,
    words: &[S],
    want: &Expectation,
    timeout: f64,
) -> Result<Value> {
    ensure!(
        timeout > 0.0 && timeout <= 30.0,
        "timeout must be within (0,30]"
    );
    let words = strings(words);
    if timeout > 0.001 {
        let command = words.first().context("expected a command")?;
        let spec = session.call(&["help", command])?;
        ensure!(spec["writes"] == false, "wait requires a read-only command");
    }
    let deadline = Instant::now() + Duration::from_secs_f64(timeout);
    loop {
        let data = session.call(&words)?;
        let actual = select(&data, want.field)?;
        if matches(actual, want.value, want.op, want.tolerance)? {
            return Ok(data);
        }
        if Instant::now() >= deadline {
            let got: String = actual.to_string().chars().take(480).collect();
            let Expectation {
                field,
                value,
                op,
                tolerance,
            } = want;
            bail!("{words:?} {field}: expected {op} {value} tolerance {tolerance}, got {got}");
        }
        sleep(POLL);
    }
}

pub fn read_plan(name: &str) -> Result<Value> {
    ensure!(
        !name.is_empty()
            && !name.starts_with(|c: char| c.is_ascii_digit())
            && name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_'),
        "expected scenario identifier"
    );
    let path = Path::new("tests/dev/scenarios").join(format!("{name}.json"));
    let text = fs::read(&path).with_context(|| format!("no scenario {name}"))?;
    serde_json::from_slice(&text).with_context(|| path.display().to_string())
}

pub fn steps(plan: &Value) -> Result<&Vec<Value>> {
    plan["steps"].as_array().context("expected steps")
}

pub fn graphical(plan: &Value) -> bool {
    let captures = |steps: &Vec<Value>| steps.iter().any(|step| step["run"][0] == "capture");
    plan["graphics"] == true || plan["steps"].as_array().is_some_and(captures)
}

fn empty(value: &Value) -> bool {
    match value {
        Value::Array(rows) => rows.is_empty(),
        Value::Object(rows) => rows.is_empty(),
        _ => false,
    }
}

pub fn is_clean(status: &Value) -> bool {
    empty(&status["held"]) && empty(&status["temporary"])
}

pub fn scenario(name: &str, session: &Session, plan: &Value) -> Result<Value> {
    let budget = plan.get("timeout").map_or(Some(20.0), Value::as_f64);
    let budget = budget.context("bad timeout")?;
    let seed = plan["seed"].as_u64().filter(|seed| *seed <= 999_999_999);
    let seed = seed.context("expected integer seed 0..999999999")?;
    let steps = steps(plan)?;
    ensure!(
        budget > 0.0 && budget <= 120.0 && !steps.is_empty(),
        "expected steps and timeout within (0,120]"
    );
    ensure!(steps.len() <= 128, "too many steps");
    let deadline = Instant::now() + Duration::from_secs_f64(budget);
    let original = session.call(&["status"])?;
    ensure!(
        original["display"] != "headless" || !graphical(plan),
        "graphical session required"
    );
    ensure!(is_clean(&original), "reset session before scenario");
    let body = || -> Result<Value> {
        session.call(&["seed", &seed.to_string()])?;
        let started = Instant::now();
        session.call(&["scene", plan["scene"].as_str().context("expected scene")?])?;
        let suffix = json!(".tscn");
        let loaded = Expectation {
            field: "scene",
            value: &suffix,
            op: "contains",
            tolerance: 0.0,
        };
        wait_for(session, &["status"], &loaded, 3.0)?;
        let load_ms = started.elapsed().as_secs_f64() * 1000.0;
        let mut schemas = Map::new();
        for (index, step) in steps.iter().enumerate() {
            let number = index + 1;
            let remaining = deadline
                .saturating_duration_since(Instant::now())
                .as_secs_f64();
            ensure!(remaining > 0.0, "{name} step {number} exceeded {budget}s");
            run_step(session, step, remaining, &mut schemas)
                .with_context(|| format!("{name} step {number}"))?;
        }
        let live = session.call(&["metrics"])?;
        ensure!(Instant::now() <= deadline, "{name} exceeded {budget}s");
        Ok(
            json!({"live": live, "load_roundtrip_ms": (load_ms * 100.0).round() / 100.0,
                  "scenario": name, "passed": steps.len(), "seed": seed}),
        )
    };
    let result = body();
    let reset = session.call(&["reset"]);
    let cleaned = reset.and_then(|_| session.call(&["scene", "main"]));
    let result = result?;
    cleaned?;
    Ok(result)
}

fn run_step(
    session: &Session,
    step: &Value,
    remaining: f64,
    schemas: &mut Map<String, Value>,
) -> Result<()> {
    const KEYS: [&str; 6] = ["run", "field", "expect", "timeout", "op", "tolerance"];
    let fields = step.as_object().context("invalid step")?;
    let expected = fields.get("expect");
    ensure!(
        fields.keys().all(|key| KEYS.contains(&key.as_str()))
            && (fields.len() == 1 || expected.is_some()),
        "invalid step"
    );
    let words: Option<Vec<&str>> = step["run"]
        .as_array()
        .and_then(|words| words.iter().map(Value::as_str).collect());
    let words = words
        .filter(|words| !words.is_empty())
        .context("invalid command")?;
    let command = words[0];
    ensure!(command != "stop", "scenario cannot stop session");
    let Some(value) = expected else {
        session.call(&words)?;
        return Ok(());
    };
    let number = |key: &str, default: f64| {
        let value = fields.get(key).map_or(Some(default), Value::as_f64);
        value.with_context(|| format!("bad {key}"))
    };
    let word = |key: &str, default: &'static str| {
        let value = fields.get(key).map_or(Some(default), Value::as_str);
        value.with_context(|| format!("bad {key}"))
    };
    if !fields.contains_key("timeout") {
        if !schemas.contains_key(command) {
            schemas.insert(command.to_owned(), session.call(&["help", command])?);
        }
        let query = schemas[command]["writes"] == false;
        ensure!(query || command == "input", "assertions require a query");
        ensure!(
            command != "input" || words.last() == Some(&"read"),
            "assert input using read"
        );
    }
    let want = Expectation {
        field: word("field", "")?,
        value,
        op: word("op", "eq")?,
        tolerance: number("tolerance", 0.0)?,
    };
    wait_for(
        session,
        &words,
        &want,
        remaining.min(number("timeout", 0.001)?),
    )?;
    Ok(())
}

fn sample(session: &Session, seconds: f64) -> Result<Value> {
    ensure!(
        (0.1..=30.0).contains(&seconds),
        "sample duration 0.1..30 seconds"
    );
    let start = Instant::now();
    let mut rows = Vec::new();
    while start.elapsed().as_secs_f64() < seconds {
        rows.push(session.call(&["metrics"])?);
        sleep(Duration::from_millis(100));
    }
    let mean = numeric(&rows, |values| {
        values.iter().sum::<f64>() / values.len() as f64
    });
    Ok(json!({"samples": rows.len(), "seconds": start.elapsed().as_secs_f64(), "mean": mean}))
}

/// Reduce each field that is numeric in every row.
pub fn numeric(rows: &[Value], reduce: impl Fn(&mut Vec<f64>) -> f64) -> Map<String, Value> {
    let Some(first) = rows.first().and_then(Value::as_object) else {
        return Map::new();
    };
    let column = |key: &String| {
        let mut values = rows
            .iter()
            .map(|row| row[key].as_f64())
            .collect::<Option<Vec<_>>>()?;
        Some((key.clone(), json!(reduce(&mut values))))
    };
    first.keys().filter_map(column).collect()
}

fn start(graphical: bool) -> Result<Value> {
    let running = Session::saved().and_then(|session| session.call(&["status"]));
    ensure!(running.is_err(), "session already running");
    let (child, session) = launch(graphical, &Path::new(LOCAL).join("debug.log"))?;
    let _ = fs::remove_file(session_path());
    let open = session.call(&["scene", "office"]);
    if let Err(error) = open.and_then(|_| session.save()) {
        let _ = session.call(&["stop"]);
        return Err(error);
    }
    Ok(json!({"pid": child.id(), "port": session.port}))
}

fn dispatch(words: &[&str]) -> Result<Value> {
    match words {
        ["start"] => start(false),
        ["start", "--window"] => start(true),
        ["start", ..] => bail!("start accepts only --window"),
        ["scenario", name] => scenario(name, &Session::saved()?, &read_plan(name)?),
        ["scenario", ..] => bail!("expected scenario NAME"),
        ["sample", seconds] => sample(&Session::saved()?, seconds.parse()?),
        ["sample", ..] => bail!("expected sample SECONDS"),
        ["wait", field, value, seconds, words @ ..] if !words.is_empty() => {
            let value = serde_json::from_str(value)?;
            let want = Expectation {
                field,
                value: &value,
                op: "eq",
                tolerance: 0.0,
            };
            wait_for(&Session::saved()?, words, &want, seconds.parse()?)
        }
        ["wait", ..] => bail!("expected wait FIELD JSON SECONDS COMMAND"),
        [] => Session::saved()?.call(&["help"]),
        _ => {
            let data = Session::saved()?.call(words)?;
            if words[0] == "stop" {
                let _ = fs::remove_file(session_path());
            }
            Ok(data)
        }
    }
}

pub fn main(words: &[String]) -> Result<()> {
    match dispatch(&strings(words)) {
        Ok(data) => println!("{}", json!({"ok": true, "data": data})),
        Err(error) => {
            println!("{}", json!({"ok": false, "error": format!("{error:#}")}));
            std::process::exit(1);
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::panic::{catch_unwind, resume_unwind, AssertUnwindSafe};

    #[test]
    fn comparisons() {
        let ok =
            |a: Value, b: Value, op: &str, tolerance: f64| matches(&a, &b, op, tolerance).unwrap();
        assert!(!ok(json!(false), json!(0), "eq", 0.0));
        assert!(ok(
            json!([1.0, {"a": 2}]),
            json!([1, {"a": 2.0}]),
            "eq",
            0.0
        ));
        assert!(!ok(json!([1]), json!([1, 2]), "eq", 0.0));
        assert!(!ok(json!("(1,2,3)"), json!([1, 2, 3.1]), "near", 0.001));
        assert!(ok(json!("(1.0, 2.0, 3.0)"), json!([1, 2, 3]), "near", 0.0));
        assert!(ok(json!(3.001), json!(3), "near", 0.002));
        assert!(ok(json!(2), json!(3), "le", 0.0));
        assert!(!ok(json!(2), json!(3), "ge", 0.0));
        assert!(ok(json!("main.tscn"), json!(".tscn"), "contains", 0.0));
        assert!(matches(&json!(true), &json!(1), "le", 0.0).is_err());
        assert!(matches(&json!(1), &json!(1), "other", 0.0).is_err());
    }

    #[test]
    fn fields_and_names() {
        let data = json!({"rows": [{"id": 4}]});
        assert_eq!(select(&data, "rows.0.id").unwrap(), 4);
        assert_eq!(select(&data, "").unwrap(), &data);
        assert!(select(&data, "rows.1").is_err());
        assert!(read_plan("../main").is_err());
    }

    /// Uses an isolated process, never the user's interactive session.
    #[test]
    #[ignore = "needs Godot, run by cargo dev test"]
    fn live_session() {
        std::env::set_current_dir(concat!(env!("CARGO_MANIFEST_DIR"), "/../..")).unwrap();
        let log = Path::new(".local/debug_test.log");
        let (mut child, session) = launch(false, log).unwrap();
        let outcome = catch_unwind(AssertUnwindSafe(|| exercise(&session)));
        let status = finish(&mut child, &session);
        if let Err(panic) = outcome {
            resume_unwind(panic);
        }
        assert!(status.unwrap().success());
        assert!(!read_lossy(log).unwrap().contains("ERROR:"));
    }

    fn exercise(session: &Session) {
        let words = |line: &str| line.split(' ').map(str::to_owned).collect::<Vec<_>>();
        let run = |line: &str| session.call(&words(line)).unwrap();
        let shows = |line: &str, part: &str| {
            let data = run(line).to_string();
            assert!(data.contains(part), "{line}: {data}");
        };
        let intruder = Session {
            port: session.port,
            token: "x".repeat(64),
        };
        assert_eq!(intruder.request(&json!(["stop"])).unwrap()["ok"], false);
        assert_eq!(session.request(&json!([null])).unwrap()["ok"], false);
        assert_eq!(run("help spawn")["system"], "world");
        shows("help node", "inspect");
        assert_eq!(run("scene lab"), "lab");
        shows("find StaticBody3D", "/root/Lab/Block");
        assert_eq!(
            run("distance /root/Lab/Block /root/Lab/Other").as_f64(),
            Some(3.0)
        );
        assert_eq!(run("ray -2,0,0 2,0,0")["hit"], "/root/Lab/Block");
        assert_eq!(run("spawn box subject"), "/root/Lab/subject");
        run("transform subject position 0,2,0");
        shows("overlap 0,2,0", "subject");
        assert_eq!(run("bounds subject")["size"], "(1.0, 1.0, 1.0)");
        assert_eq!(run("inspect subject")["visible"], true);
        assert_eq!(run("set subject visible false"), false);
        assert_eq!(run("inspect subject visible")["visible"], false);
        let cursor = run("logs")["cursor"].as_f64().unwrap();
        for line in [
            "remove /root/Lab/Block",
            "speed 0",
            "spawn box subject",
            "scene ../main",
            "capture",
            "set subject visible 1",
            "transform subject scale 1,0,1",
            "input bogus press",
        ] {
            assert!(session.call(&words(line)).is_err(), "{line}");
        }
        let errors = run(&format!("logs {cursor} error commands 2"));
        let rows = errors["rows"].as_array().unwrap();
        assert_eq!(rows.len(), 2);
        for row in rows {
            assert!(row["seq"].as_f64().unwrap() > cursor && row["level"] == "error");
        }
        assert_eq!(run("pause"), true);
        let ticks = || {
            let data = run("inspect /root/Lab simulation_ticks");
            data["simulation_ticks"].as_f64().unwrap()
        };
        let before = ticks();
        run("step");
        assert_eq!(ticks() - before, 1.0);
        assert_eq!(run("status")["paused"], true);
        let value = json!(false);
        let want = Expectation {
            field: "paused",
            value: &value,
            op: "eq",
            tolerance: 0.0,
        };
        let error = wait_for(session, &["status"], &want, 0.1)
            .unwrap_err()
            .to_string();
        assert!(error.contains("expected eq false"), "{error}");
        run("input ui_accept press");
        run("reset");
        assert_eq!(run("input ui_accept read"), false);
        assert!(empty(&run("find subject")));
        assert!(run("metrics")["nodes"].as_f64().unwrap() > 0.0);
        let mut bad = read_plan("placement").unwrap();
        bad["steps"][8]["expect"] = json!(false);
        for _ in 0..2 {
            let error = format!("{:#}", scenario("negative", session, &bad).unwrap_err());
            for part in ["step 9", "expected eq false", "got true"] {
                assert!(error.contains(part), "{error}");
            }
            assert_eq!(run("input ui_accept read"), false);
            assert_eq!(run("status")["temporary"], json!([]));
        }
        assert!(run("status")["scene"]
            .as_str()
            .unwrap()
            .ends_with("/main.tscn"));
    }
}
