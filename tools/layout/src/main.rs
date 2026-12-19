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
    let catalog = read("source_assets/catalogue.json")?;
    match args.first().map(String::as_str) {
        Some("build" | "check") if args.len() == 2 => {
            let plan: Plan = serde_json::from_value(read(&args[1])?)?;
            let files = scene::compile(
                &plan,
                catalog.as_array().ok_or("catalogue must be an array")?,
            )?;
            let check = args[0] == "check";
            for (path, data) in &files {
                if check {
                    if fs::read_to_string(path)?.replace("\r\n", "\n") != *data {
                        return Err(format!("stale {path}").into());
                    }
                } else {
                    fs::create_dir_all(Path::new(path).parent().unwrap())?;
                    if fs::read_to_string(path).ok().as_ref() != Some(data) {
                        fs::write(path, data)?;
                    }
                }
            }
            println!("{} {} files in {}", args[0], files.len(), plan.output);
        }
        Some("find" | "show") if args.len() > 1 => {
            let mut rows = Vec::new();
            if let Ok(groups) = fs::read_dir("prefabs") {
                let mut paths: Vec<_> = groups
                    .flatten()
                    .map(|g| g.path().join("index.json"))
                    .filter(|p| p.is_file())
                    .collect();
                paths.sort();
                for index in paths {
                    rows.extend(serde_json::from_slice::<Vec<Value>>(&fs::read(index)?)?);
                }
            }
            rows.sort_by_key(|r| (r["id"] != args[1], r["category"] == "objects"));
            rows.extend_from_slice(catalog.as_array().ok_or("invalid catalogue")?);
            let mut count = 0;
            for row in rows {
                let id = row["id"].as_str().unwrap_or_default();
                if args[0] == "show" {
                    if id == args[1] {
                        println!("{}", serde_json::to_string_pretty(&row)?);
                        return Ok(());
                    }
                    continue;
                }
                let text = [
                    "id",
                    "name",
                    "description",
                    "category",
                    "tags",
                    "capabilities",
                    "variants",
                ]
                .map(|k| row[k].to_string())
                .join(" ")
                .to_lowercase();
                if args[1..].iter().all(|arg| match arg.split_once('=') {
                    Some((key, val)) => {
                        row[key] == val
                            || row[key]
                                .as_array()
                                .is_some_and(|a| a.iter().any(|i| i == val))
                    }
                    None => text.contains(&arg.to_lowercase()),
                }) {
                    let dims = row["dimensions"]
                        .as_array()
                        .into_iter()
                        .flatten()
                        .filter_map(Value::as_f64)
                        .map(|n| format!("{n:.3}"))
                        .collect::<Vec<_>>()
                        .join("x");
                    println!(
                        "{} | {} | {} | {}",
                        id,
                        row["category"].as_str().unwrap_or_default(),
                        dims,
                        row["path"].as_str().unwrap_or_default()
                    );
                    count += 1;
                    if count == 10 {
                        break;
                    }
                }
            }
            if args[0] == "show" {
                return Err("unknown id".into());
            }
        }
        _ => {
            return Err(
                "layout find WORD [category=...] | show ID | build PLAN | check PLAN".into(),
            )
        }
    }
    Ok(())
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
