//! Apply a list of exact text replacements. Nothing is written unless every one fits.
use crate::process::publish;
use anyhow::{bail, ensure, Context, Result};
use serde::Deserialize;
use std::{
    collections::BTreeMap,
    fs,
    path::{Component, Path, PathBuf},
};

#[derive(clap::Args)]
pub struct Args {
    /// JSON list of {"file", "old", "new", "count"}. count is how often old must occur, normally 1
    plan: PathBuf,
    /// Check every replacement without writing
    #[arg(long)]
    dry_run: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Edit {
    file: String,
    old: String,
    new: String,
    #[serde(default = "once")]
    count: usize,
}

fn once() -> usize {
    1
}

/// Plans use plain line breaks. Match whichever kind the file has.
fn endings(text: &str, windows: bool) -> String {
    let plain = text.replace("\r\n", "\n");
    if windows {
        plain.replace('\n', "\r\n")
    } else {
        plain
    }
}

/// Work out the new text of each file, or report every replacement that does not fit.
fn prepare(root: &Path, edits: &[Edit]) -> Result<BTreeMap<String, String>> {
    ensure!(!edits.is_empty(), "the plan holds no replacements");
    let mut texts: BTreeMap<String, String> = BTreeMap::new();
    let mut wrong = Vec::new();
    for (index, edit) in edits.iter().enumerate() {
        let number = index + 1;
        let inside = Path::new(&edit.file)
            .components()
            .all(|part| matches!(part, Component::Normal(_)));
        ensure!(
            inside && !edit.file.is_empty(),
            "edit {number}: {} is not a path inside the repository",
            edit.file
        );
        ensure!(!edit.old.is_empty(), "edit {number}: old is empty");
        ensure!(edit.count > 0, "edit {number}: count must be at least 1");
        if !texts.contains_key(&edit.file) {
            let text = fs::read_to_string(root.join(&edit.file))
                .with_context(|| format!("edit {number}: cannot read {}", edit.file))?;
            texts.insert(edit.file.clone(), text);
        }
        let text = texts.get_mut(&edit.file).context("file was just read")?;
        let windows = text.contains("\r\n");
        let old = endings(&edit.old, windows);
        let found = text.matches(&old).count();
        if found == edit.count {
            *text = text.replace(&old, &endings(&edit.new, windows));
        } else {
            wrong.push(format!(
                "edit {number}: {} holds the old text {found} times, expected {}",
                edit.file, edit.count
            ));
        }
    }
    if !wrong.is_empty() {
        bail!("nothing written\n{}", wrong.join("\n"));
    }
    Ok(texts)
}

pub fn main(args: &Args) -> Result<()> {
    let plan = fs::read(&args.plan)
        .with_context(|| format!("cannot read plan {}", args.plan.display()))?;
    let edits: Vec<Edit> = serde_json::from_slice(&plan).context("the plan is not valid")?;
    let root = Path::new(".");
    let texts = prepare(root, &edits)?;
    if !args.dry_run {
        for (file, text) in &texts {
            publish(&root.join(file), text.as_bytes())?;
        }
    }
    println!(
        "{} {} replacements in {} files",
        if args.dry_run { "Checked" } else { "Made" },
        edits.len(),
        texts.len()
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn run(text: &str, plan: serde_json::Value) -> (Result<()>, String) {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("a.txt");
        fs::write(&path, text).unwrap();
        let edits: Vec<Edit> = serde_json::from_value(plan).unwrap();
        let result = prepare(folder.path(), &edits).map(|texts| {
            for (file, text) in texts {
                publish(&folder.path().join(file), text.as_bytes()).unwrap();
            }
        });
        (result, fs::read_to_string(&path).unwrap())
    }

    #[test]
    fn edits_apply_in_order() {
        let plan = json!([
            {"file": "a.txt", "old": "one", "new": "two"},
            {"file": "a.txt", "old": "two", "new": "six", "count": 2},
        ]);
        let (result, text) = run("one two", plan);
        result.unwrap();
        assert_eq!(text, "six six");
    }

    #[test]
    fn a_wrong_count_writes_nothing() {
        let plan = json!([
            {"file": "a.txt", "old": "one", "new": "1"},
            {"file": "a.txt", "old": "gone", "new": "x"},
            {"file": "a.txt", "old": "two", "new": "2"},
        ]);
        let (result, text) = run("one two two", plan);
        let error = result.unwrap_err().to_string();
        assert!(
            error.contains("edit 2") && error.contains("edit 3"),
            "{error}"
        );
        assert_eq!(text, "one two two");
    }

    #[test]
    fn line_endings_stay() {
        let plan = json!([{"file": "a.txt", "old": "a\nb", "new": "c\nd"}]);
        let (result, text) = run("a\r\nb\r\n", plan);
        result.unwrap();
        assert_eq!(text, "c\r\nd\r\n");
    }

    #[test]
    fn unsafe_plans_are_refused() {
        for file in ["../a.txt", "/a.txt", "", "none.txt"] {
            let plan = json!([{"file": file, "old": "one", "new": "1"}]);
            assert!(run("one", plan).0.is_err(), "{file}");
        }
        let plan = json!([{"file": "a.txt", "old": "", "new": "1"}]);
        assert!(run("one", plan).0.is_err());
        assert!(run("one", json!([])).0.is_err());
    }
}
