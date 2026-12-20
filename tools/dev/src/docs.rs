//! Check that agent instructions and project notes agree with the repository.
use anyhow::{bail, ensure, Result};
use percent_encoding::percent_decode_str;
use regex::Regex;
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
    path::Path,
    process::Command,
};

const ROOT_WORDS: usize = 550;
const LOCAL_WORDS: usize = 150;
/// Blender accepts only Python. Everything else is GDScript or Rust, see docs/rust.md.
const BLENDER_SCRIPTS: [&str; 4] = [
    "source_assets/office/foliage.py",
    "source_assets/office/models.py",
    "tools/export.py",
    "tools/prepare.py",
];
const OTHER_LANGUAGES: [&str; 9] = ["py", "pyw", "js", "mjs", "cjs", "ts", "pl", "rb", "lua"];
const PATHS: &str = r"(?:^|[^\w/.-])((?:assets|core|docs|gameplay|prefabs|resources|rooms|source_assets|tests|tools|ui)/[\w./-]+)";

type Notes = BTreeMap<String, String>;

fn regex(pattern: &str) -> Regex {
    Regex::new(pattern).expect("constant pattern")
}

fn split(path: &str) -> (&str, &str) {
    path.rsplit_once('/').unwrap_or(("", path))
}

fn join(folder: &str, name: &str) -> String {
    if folder.is_empty() {
        name.to_owned()
    } else {
        format!("{folder}/{name}")
    }
}

fn normal(path: &str) -> String {
    let mut parts: Vec<&str> = Vec::new();
    for part in path.split('/') {
        match part {
            "" | "." => {}
            ".." if parts.last().is_some_and(|last| *last != "..") => {
                parts.pop();
            }
            _ => parts.push(part),
        }
    }
    if parts.is_empty() {
        ".".to_owned()
    } else {
        parts.join("/")
    }
}

fn anchors(text: &str) -> BTreeSet<String> {
    let symbols = regex(r"[^\w\- ]");
    regex(r"(?m)^#+ (.+)$")
        .captures_iter(text)
        .map(|heading| {
            let heading = heading[1].to_lowercase();
            symbols.replace_all(&heading, "").trim().replace(' ', "-")
        })
        .collect()
}

/// Scripts in a language the project does not use.
fn foreign(files: &BTreeSet<String>) -> Vec<String> {
    files
        .iter()
        .filter(|name| {
            let kind = name.rsplit_once('.').map_or("", |(_, kind)| kind);
            OTHER_LANGUAGES.contains(&kind.to_lowercase().as_str())
                && !BLENDER_SCRIPTS.contains(&name.as_str())
        })
        .map(|name| format!("{name}: write this in Rust or GDScript, see docs/rust.md"))
        .collect()
}

/// Notes map Markdown paths to text. Files hold every repository path.
fn problems(notes: &Notes, files: &BTreeSet<String>) -> Vec<String> {
    let links = regex(r"\]\(([^)\s]+)\)");
    let external = regex(r"^\w+:");
    let paths = regex(PATHS);
    // An all-capitals part such as GROUP or NAME.blend is a placeholder.
    let placeholder = regex(r"(^|/)[A-Z]+(\.|/|$)");
    let status = regex(r"(?i)\bopen work\b|\| Status \|");
    let mut found = Vec::new();
    let mut known = BTreeSet::from([".".to_owned()]);
    for name in files {
        let mut path = name.as_str();
        while !path.is_empty() {
            known.insert(path.to_owned());
            path = split(path).0;
        }
    }
    let mut linked = BTreeSet::new();
    for (name, text) in notes {
        let (folder, base) = split(name);
        for link in links.captures_iter(text) {
            let link = &link[1];
            if external.is_match(link) {
                continue;
            }
            let decoded = percent_decode_str(link).decode_utf8_lossy();
            let (path, anchor) = decoded.split_once('#').unwrap_or((&decoded, ""));
            let target = if path.is_empty() {
                name.clone()
            } else {
                normal(&join(folder, path))
            };
            let note = notes.get(&target);
            if !known.contains(&target) {
                found.push(format!("{name}: missing link {link}"));
            } else if !anchor.is_empty() && note.is_some_and(|note| !anchors(note).contains(anchor))
            {
                found.push(format!("{name}: missing heading {link}"));
            }
            if name == "docs/index.md" {
                linked.insert(target);
            }
        }
        let prose = links.replace_all(text, "]");
        let named: BTreeSet<_> = paths
            .captures_iter(&prose)
            .map(|path| path[1].trim_end_matches(['.', '/']).to_owned())
            .collect();
        for path in named {
            if !known.contains(&path) && !placeholder.is_match(&path) {
                found.push(format!("{name}: missing path {path}"));
            }
        }
        if base == "AGENTS.md" {
            let imports = |text: &String| text.split_whitespace().any(|word| word == "@AGENTS.md");
            if !notes.get(&join(folder, "CLAUDE.md")).is_some_and(imports) {
                found.push(format!(
                    "{name}: needs a CLAUDE.md beside it that imports @AGENTS.md"
                ));
            }
            let limit = if folder.is_empty() {
                ROOT_WORDS
            } else {
                LOCAL_WORDS
            };
            if text.split_whitespace().count() > limit {
                found.push(format!("{name}: over {limit} words, move detail to a note"));
            }
        }
        if base == "CLAUDE.md" && !notes.contains_key(&join(folder, "AGENTS.md")) {
            found.push(format!("{name}: needs an AGENTS.md beside it"));
        }
        if name.starts_with(".agents/skills/") && base == "SKILL.md" {
            let entry = notes.get(&name.replacen(".agents/", ".claude/", 1));
            if !entry.is_some_and(|text| text.contains(name.as_str())) {
                found.push(format!(
                    "{name}: needs a .claude/skills entry that points to it"
                ));
            }
        }
        if folder == "docs" && base != "index.md" && !status.is_match(text) {
            found.push(format!("{name}: state its status and open work"));
        }
    }
    for name in notes.keys() {
        if split(name).0 == "docs" && name != "docs/index.md" && !linked.contains(name) {
            found.push(format!("{name}: add it to docs/index.md"));
        }
    }
    found.sort();
    found
}

/// Returns the number of notes checked.
pub fn main() -> Result<usize> {
    let listing = Command::new("git")
        .args([
            "ls-files",
            "-z",
            "--cached",
            "--others",
            "--exclude-standard",
        ])
        .output()?;
    ensure!(listing.status.success(), "git ls-files failed");
    let files: BTreeSet<String> = String::from_utf8(listing.stdout)?
        .split('\0')
        .filter(|name| !name.is_empty() && Path::new(name).exists())
        .map(str::to_owned)
        .collect();
    let mut notes = Notes::new();
    for name in files.iter().filter(|name| name.ends_with(".md")) {
        let text = fs::read_to_string(name)?.replace("\r\n", "\n");
        notes.insert(name.clone(), text);
    }
    let mut found = problems(&notes, &files);
    found.extend(foreign(&files));
    for line in &found {
        println!("ERROR: {line}");
    }
    if !found.is_empty() {
        bail!("docs failed");
    }
    Ok(notes.len())
}

#[cfg(test)]
mod tests {
    use super::*;

    const GOOD: [(&str, &str); 6] = [
        ("AGENTS.md", "See [index](docs/index.md)."),
        ("CLAUDE.md", "@AGENTS.md"),
        ("docs/index.md", "# Index\n[Core](core.md#open-work)"),
        (
            "docs/core.md",
            "# Core\ncore/save.gd writes prefabs/GROUP and source_assets/NAME.blend\n## Open work\nNone",
        ),
        (".agents/skills/go/SKILL.md", "Steps"),
        (".claude/skills/go/SKILL.md", "Read .agents/skills/go/SKILL.md"),
    ];

    fn check(mut notes: Notes, message: &str) {
        notes.retain(|_, text| !text.is_empty());
        let mut files: BTreeSet<String> = notes.keys().cloned().collect();
        files.insert("core/save.gd".into());
        let found = problems(&notes, &files);
        assert_eq!(found.len(), usize::from(!message.is_empty()), "{found:?}");
        assert!(found.iter().all(|line| line.contains(message)), "{found:?}");
    }

    /// Replace notes in the valid set. Empty text removes one.
    fn expect(changes: &[(&str, &str)], message: &str) {
        let rows = GOOD.iter().chain(changes);
        check(
            rows.map(|(name, text)| ((*name).into(), (*text).into()))
                .collect(),
            message,
        );
    }

    #[test]
    fn valid() {
        expect(&[], "");
        let nested = [
            ("core/AGENTS.md", "[i](../docs/index.md)"),
            ("core/CLAUDE.md", "@AGENTS.md"),
        ];
        expect(&nested, "");
    }

    #[test]
    fn links_and_paths() {
        expect(&[("AGENTS.md", "[x](docs/gone.md)")], "missing link");
        expect(
            &[("docs/index.md", "[Core](core.md#gone)")],
            "missing heading",
        );
        expect(
            &[("AGENTS.md", "Run core/gone.gd.")],
            "missing path core/gone.gd",
        );
        expect(
            &[("AGENTS.md", "Edit rooms/gone.tscn.")],
            "missing path rooms/gone.tscn",
        );
    }

    #[test]
    fn agent_pairs() {
        expect(&[("core/AGENTS.md", "Rules")], "needs a CLAUDE.md");
        expect(&[("core/CLAUDE.md", "@AGENTS.md")], "needs an AGENTS.md");
        expect(
            &[(".claude/skills/go/SKILL.md", "")],
            "needs a .claude/skills entry",
        );
    }

    #[test]
    fn only_blender_scripts_in_python() {
        let files = |names: &[&str]| names.iter().map(|name| (*name).to_owned()).collect();
        assert!(foreign(&files(&BLENDER_SCRIPTS)).is_empty());
        assert!(foreign(&files(&["core/save.gd", "tools/dev/src/main.rs", "py"])).is_empty());
        let found = foreign(&files(&["tools/new.py", "tools/A.JS", "tools/export.py"]));
        assert_eq!(found.len(), 2, "{found:?}");
    }

    #[test]
    fn size() {
        expect(&[("AGENTS.md", &"word ".repeat(551))], "over 550 words");
    }

    #[test]
    fn note_index_and_status() {
        expect(
            &[("docs/extra.md", "Open work: none")],
            "add it to docs/index.md",
        );
        expect(
            &[("docs/core.md", "# Core\n## Open-work")],
            "state its status",
        );
    }
}
