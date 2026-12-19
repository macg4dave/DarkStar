//! Local-first asset search. Remote metadata is advisory only.
use crate::{
    assets::{hex, text},
    process::publish,
};
use anyhow::{Context, Result};
use clap::ValueEnum;
use percent_encoding::{utf8_percent_encode, AsciiSet, NON_ALPHANUMERIC};
use serde_json::Value;
use std::{fs, path::Path, time::Duration};

const CACHE: &str = ".local/discovery";
const CACHE_LIFE: Duration = Duration::from_secs(7 * 24 * 60 * 60);
const RESULTS: usize = 10;
const QUERY: &AsciiSet = &NON_ALPHANUMERIC
    .remove(b'-')
    .remove(b'_')
    .remove(b'.')
    .remove(b'~');

#[derive(Clone, Copy, ValueEnum)]
pub enum Source {
    Local,
    #[value(name = "polyhaven")]
    PolyHaven,
    #[value(name = "ambientcg")]
    AmbientCg,
    #[value(name = "github")]
    GitHub,
    Godot,
    Links,
}

/// HTTPS only, including redirects. The body has no overall time limit.
pub fn agent(limit: Duration) -> ureq::Agent {
    ureq::Agent::config_builder()
        .https_only(true)
        .timeout_connect(Some(limit))
        .timeout_recv_response(Some(limit))
        .user_agent("DarkStar/1.0 (local Godot asset discovery)")
        .build()
        .into()
}

fn metadata(url: &str) -> Result<Value> {
    fs::create_dir_all(CACHE)?;
    let path = Path::new(CACHE).join(hex(url.as_bytes()) + ".json");
    let modified = fs::metadata(&path).and_then(|info| info.modified());
    if modified.is_ok_and(|time| time.elapsed().unwrap_or_default() < CACHE_LIFE) {
        return Ok(serde_json::from_slice(&fs::read(&path)?)?);
    }
    let mut response = agent(Duration::from_secs(20)).get(url).call()?;
    let data: Value = serde_json::from_reader(response.body_mut().as_reader())?;
    publish(&path, data.to_string().as_bytes())?;
    Ok(data)
}

fn matches(query: &str, fields: &[&str]) -> bool {
    let text = fields.join(" ").to_lowercase();
    query
        .to_lowercase()
        .split_whitespace()
        .all(|word| text.contains(word))
}

fn list<'a>(row: &'a Value, key: &str) -> impl Iterator<Item = &'a str> {
    row[key]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
}

fn rows<'a>(data: &'a Value, key: &str) -> Result<&'a Vec<Value>> {
    data[key]
        .as_array()
        .with_context(|| format!("response has no {key}"))
}

/// Name or path, licence and link of the first matches.
pub fn search(query: &str, source: Source, catalogue: &[Value]) -> Result<Vec<[String; 3]>> {
    let percent = utf8_percent_encode(query, QUERY).to_string();
    let plus = percent.replace("%20", "+");
    let mut hits = Vec::new();
    let mut add = |name: &str, license: &str, link: &str| {
        hits.push([name, license, link].map(str::to_owned));
    };
    match source {
        Source::Local => {
            for row in catalogue {
                let (id, path) = (text(row, "id")?, text(row, "path")?);
                let mut fields = vec![id, path];
                fields.extend(list(row, "tags"));
                if matches(query, &fields) {
                    add(path, text(row, "license")?, text(row, "source")?);
                }
            }
        }
        Source::Links => {
            let google = "https://www.google.com/search?q=site%3A";
            for (name, link) in [
                ("Kenney", format!("https://kenney.nl/assets?q={plus}")),
                (
                    "Quaternius",
                    format!("{google}quaternius.com%2Fpacks+{plus}"),
                ),
                (
                    "OpenGameArt",
                    format!("https://opengameart.org/art-search-advanced?keys={plus}"),
                ),
                (
                    "Sketchfab",
                    format!(
                        "https://sketchfab.com/search?type=models&features=downloadable&q={plus}"
                    ),
                ),
                (
                    "Freesound",
                    format!("https://freesound.org/search/?q={plus}"),
                ),
                (
                    "Blend Swap",
                    format!("{google}blendswap.com%2Fblend+{plus}"),
                ),
                ("Poly Pizza", format!("https://poly.pizza/search/{percent}")),
            ] {
                add(name, "check item", &link);
            }
        }
        Source::PolyHaven => {
            let data = metadata("https://api.polyhaven.com/assets")?;
            for (key, item) in data.as_object().context("unexpected response")? {
                let name = text(item, "name")?;
                let mut fields = vec![key.as_str(), name];
                fields.extend(list(item, "tags").chain(list(item, "categories")));
                if matches(query, &fields) {
                    let link = format!("https://polyhaven.com/a/{key}");
                    add(&format!("Poly Haven / {name}"), "CC0", &link);
                }
            }
        }
        Source::AmbientCg => {
            let url = format!("https://ambientcg.com/api/v3/assets?q={plus}&limit=10");
            for item in rows(&metadata(&url)?, "assets")? {
                let id = text(item, "id")?;
                add(
                    id,
                    "check item",
                    &format!("https://ambientcg.com/view?id={id}"),
                );
            }
        }
        Source::GitHub => {
            let url = format!("https://api.github.com/search/repositories?q={plus}&per_page=10");
            for item in rows(&metadata(&url)?, "items")? {
                let license = item["license"]["spdx_id"].as_str().unwrap_or("None");
                add(text(item, "full_name")?, license, text(item, "html_url")?);
            }
        }
        Source::Godot => {
            let base = "https://godotengine.org/asset-library";
            let url =
                format!("{base}/api/asset?filter={plus}&godot_version=4.8&max_results={RESULTS}");
            for item in rows(&metadata(&url)?, "result")? {
                let id = item["asset_id"].to_string().replace('"', "");
                add(
                    text(item, "title")?,
                    text(item, "cost")?,
                    &format!("{base}/asset/{id}"),
                );
            }
        }
    }
    hits.truncate(RESULTS);
    Ok(hits)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn links_encode_the_query() {
        let hits = search("oak & chair", Source::Links, &[]).unwrap();
        assert_eq!(hits[0][2], "https://kenney.nl/assets?q=oak+%26+chair");
        assert_eq!(hits[6][2], "https://poly.pizza/search/oak%20%26%20chair");
    }
}
