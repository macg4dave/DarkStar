mod scene;
use serde::Deserialize;
use serde_json::{json, Value};
use std::{collections::BTreeMap, env, fs, path::Path};

type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
fn read(path: &str) -> Result<Value> {
    Ok(serde_json::from_slice(&fs::read(path)?)?)
}
fn valid(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
}
fn run() -> Result<()> {
    let args: Vec<_> = env::args().skip(1).collect();
    let Value::Array(catalog) = read("source_assets/catalogue.json")? else {
        return Err("catalogue must be an array".into());
    };
    match args.first().map(String::as_str) {
        Some("build") if args.len() == 2 => build(&args[1], &catalog),
        Some("check") if args.len() == 2 => check(&args[1], &catalog),
        Some("find") if args.len() > 1 => {
            let rows = known(catalog, &args[1])?;
            let found = rows.iter().filter(|row| matches(row, &args[1..]));
            found.take(10).for_each(|row| println!("{}", line(row)));
            Ok(())
        }
        Some("show") if args.len() > 1 => {
            let rows = known(catalog, &args[1])?;
            let row = rows.iter().find(|row| row["id"] == args[1]);
            let text = serde_json::to_string_pretty(row.ok_or("unknown id")?)?;
            println!("{text}");
            Ok(())
        }
        _ => Err("layout find WORD [category=...] | show ID | build PLAN | check PLAN".into()),
    }
}

/// The files a plan makes, by path.
fn compiled(plan: &str, catalog: &[Value]) -> Result<(String, BTreeMap<String, String>)> {
    let plan: Plan = serde_json::from_value(read(plan)?)?;
    let files = scene::compile(&plan, catalog)?;
    Ok((plan.output, files))
}

fn build(plan: &str, catalog: &[Value]) -> Result<()> {
    let (output, files) = compiled(plan, catalog)?;
    for (path, data) in &files {
        let target = Path::new(path);
        let parent = target
            .parent()
            .ok_or_else(|| format!("no parent for {path}"))?;
        fs::create_dir_all(parent)?;
        if fs::read_to_string(target).ok().as_ref() != Some(data) {
            let temp = target.with_extension("tmp");
            fs::write(&temp, data)?;
            if let Err(err) = fs::rename(&temp, target) {
                let _ = fs::remove_file(&temp);
                return Err(err.into());
            }
        }
    }
    println!("build {} files in {output}", files.len());
    Ok(())
}

fn check(plan: &str, catalog: &[Value]) -> Result<()> {
    let (output, files) = compiled(plan, catalog)?;
    for (path, data) in &files {
        if fs::read_to_string(path)?.replace("\r\n", "\n") != *data {
            return Err(format!("stale {path}").into());
        }
    }
    println!("check {} files in {output}", files.len());
    Ok(())
}

/// Every prefab and asset. The one with this id comes first and plain objects come after prefabs.
fn known(catalog: Vec<Value>, id: &str) -> Result<Vec<Value>> {
    let mut rows = Vec::new();
    if let Ok(groups) = fs::read_dir("prefabs") {
        let mut paths: Vec<_> = groups
            .flatten()
            .map(|group| group.path().join("index.json"))
            .filter(|path| path.is_file())
            .collect();
        paths.sort();
        for index in paths {
            rows.extend(serde_json::from_slice::<Vec<Value>>(&fs::read(index)?)?);
        }
    }
    rows.sort_by_key(|row| (row["id"] != id, row["category"] == "objects"));
    rows.extend(catalog);
    Ok(rows)
}

/// Each word is in the text of the row, and each key=value is one of its values.
fn matches(row: &Value, words: &[String]) -> bool {
    let text = [
        "id",
        "name",
        "description",
        "category",
        "tags",
        "capabilities",
        "variants",
    ]
    .map(|key| row[key].to_string())
    .join(" ")
    .to_lowercase();
    words.iter().all(|word| match word.split_once('=') {
        Some((key, value)) => {
            let list = row[key].as_array();
            row[key] == value || list.is_some_and(|list| list.iter().any(|item| item == value))
        }
        None => text.contains(&word.to_lowercase()),
    })
}

fn line(row: &Value) -> String {
    let size: Vec<_> = row["dimensions"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_f64)
        .map(|length| format!("{length:.3}"))
        .collect();
    let text = |key: &str| row[key].as_str().unwrap_or_default();
    let size = size.join("x");
    format!(
        "{} | {} | {size} | {}",
        text("id"),
        text("category"),
        text("path")
    )
}
fn main() {
    if let Err(e) = run() {
        eprintln!("layout: {e}");
        std::process::exit(1)
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Plan {
    output: String,
    assets: Vec<String>,
    #[serde(default)]
    solid: Vec<String>,
    #[serde(default)]
    doorway: String,
    #[serde(default)]
    existing: BTreeMap<String, Existing>,
    prefabs: Vec<Prefab>,
    #[serde(default)]
    grid: f64,
    #[serde(default)]
    clearance: f64,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Prefab {
    id: String,
    category: String,
    #[serde(default)]
    tags: Vec<String>,
    #[serde(default)]
    slots: Vec<Slot>,
    #[serde(default)]
    room: Option<[f64; 3]>,
    #[serde(default)]
    ceiling: bool,
    #[serde(default)]
    walls: BTreeMap<String, Vec<f64>>,
    #[serde(default)]
    lights: Vec<[f64; 4]>,
    #[serde(default)]
    markers: BTreeMap<String, [f64; 3]>,
    #[serde(default)]
    routes: Vec<[f64; 4]>,
    #[serde(default)]
    camera: Option<[f64; 4]>,
}
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Slot {
    name: String,
    prefab: String,
    #[serde(default)]
    at: [f64; 3],
    #[serde(default)]
    yaw: i32,
    #[serde(default)]
    on: Option<String>,
    #[serde(default)]
    wall: Option<String>,
    #[serde(default)]
    gap: f64,
    #[serde(default)]
    repeat: Option<(usize, [f64; 3])>,
    #[serde(default)]
    ceiling: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Existing {
    path: String,
    size: [f64; 3],
    category: String,
    tags: Vec<String>,
    dependencies: Vec<String>,
}
