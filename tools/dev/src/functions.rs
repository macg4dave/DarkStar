//! Lists the functions that exist, and finds copies and those nobody calls. See
//! docs/assets.md#work-with-what-exists
use crate::image::git_files;
use anyhow::{bail, Result};
use regex::Regex;
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
    path::Path,
};

/// Shortest body that counts as a copy when it is the same, and when only names and numbers differ.
const SAME: usize = 3;
const ALIKE: usize = 6;
/// Longest function, in lines of code. One longer than this does several jobs.
const LONG: usize = 100;
/// Godot calls these itself.
const ENGINE: [&str; 23] = [
    "_can_drop_data",
    "_draw",
    "_drop_data",
    "_enter_tree",
    "_exit_tree",
    "_finalize",
    "_get_configuration_warnings",
    "_get_drag_data",
    "_gui_input",
    "_init",
    "_initialize",
    "_input",
    "_integrate_forces",
    "_log_error",
    "_log_message",
    "_notification",
    "_physics_process",
    "_post_import",
    "_process",
    "_ready",
    "_static_init",
    "_unhandled_input",
    "_unhandled_key_input",
];

struct Function {
    place: String,
    name: String,
    /// The comment above it.
    says: String,
    body: Vec<String>,
}

fn regex(pattern: &str) -> Regex {
    Regex::new(pattern).expect("constant pattern")
}

fn functions(file: &str, text: &str) -> Vec<Function> {
    let script = file.ends_with(".gd");
    let head = regex(if script {
        r"^()(?:static )?func (\w+)\("
    } else {
        r"^(\s*)(?:pub(?:\(\w+\))? )?(?:const )?(?:unsafe )?fn (\w+)"
    });
    let (doc, note) = if script { ("##", "#") } else { ("///", "//") };
    let lines: Vec<&str> = text.lines().collect();
    let mut found = Vec::new();
    for (at, line) in lines.iter().enumerate() {
        let Some(parts) = head.captures(line) else {
            continue;
        };
        let end = format!("{}}}", &parts[1]);
        let inside = |line: &&&str| {
            if script {
                line.is_empty() || line.starts_with(['\t', ')'])
            } else {
                **line != end
            }
        };
        let body = lines[at + 1..]
            .iter()
            .take_while(inside)
            .map(|line| line.trim())
            .filter(|line| !line.is_empty() && !line.starts_with(note))
            .map(str::to_owned)
            .collect();
        let above = lines[..at]
            .iter()
            .rev()
            .take_while(|line| line.trim_start().starts_with(doc));
        found.push(Function {
            place: format!("{file}:{}", at + 1),
            name: parts[2].to_owned(),
            says: above
                .last()
                .map(|line| line.trim().trim_start_matches(doc).trim().to_owned())
                .unwrap_or_default(),
            body,
        });
    }
    found
}

/// Copies, and GDScript functions whose name appears nowhere but where they are written. Clippy finds
/// unused Rust.
fn problems(files: &BTreeMap<String, String>) -> Vec<String> {
    let word = regex(r"\w+");
    let literal = regex(r#""[^"]*"|\b\d+(?:\.\d+)?"#);
    let name = regex(r"[A-Za-z_]\w*");
    let mut uses: BTreeMap<&str, usize> = BTreeMap::new();
    let mut all = Vec::new();
    for (file, text) in files {
        for line in text.lines() {
            let code = line.split("##").next().unwrap_or_default();
            for word in word.find_iter(code) {
                *uses.entry(word.as_str()).or_default() += 1;
            }
        }
        if file.ends_with(".gd") || file.ends_with(".rs") {
            all.extend(functions(file, text));
        }
    }
    let mut found: Vec<_> = all
        .iter()
        .filter(|function| function.body.len() > LONG)
        .map(|one| format!("over {LONG} lines, split it: {} {}", one.place, one.name))
        .collect();
    let mut told = BTreeSet::new();
    let shape = |body: &str| {
        name.replace_all(&literal.replace_all(body, "0"), "x")
            .into_owned()
    };
    for least in [SAME, ALIKE] {
        let mut groups: BTreeMap<String, Vec<&Function>> = BTreeMap::new();
        for function in all.iter().filter(|function| function.body.len() >= least) {
            let body = function.body.join("\n");
            let key = if least == SAME { body } else { shape(&body) };
            groups.entry(key).or_default().push(function);
        }
        for group in groups.values().filter(|group| group.len() > 1) {
            let places: Vec<_> = group
                .iter()
                .map(|one| format!("{} {}", one.place, one.name))
                .collect();
            let line = format!("copies, merge them: {}", places.join(", "));
            if told.insert(line.clone()) {
                found.push(line);
            }
        }
    }
    let mut written: BTreeMap<&str, usize> = BTreeMap::new();
    for function in &all {
        *written.entry(&function.name).or_default() += 1;
    }
    for function in all
        .iter()
        .filter(|function| function.place.contains(".gd:"))
    {
        let name = function.name.as_str();
        if uses.get(name) <= written.get(name) && !ENGINE.contains(&name) {
            found.push(format!("nobody calls {} {name}", function.place));
        }
    }
    found
}

fn read(folders: &[&str]) -> Result<BTreeMap<String, String>> {
    let mut files = BTreeMap::new();
    for path in git_files(&["--cached", "--others", "--exclude-standard"], folders)? {
        let kind = path.rsplit('.').next().unwrap_or_default();
        let holds_code = ["gd", "rs", "tscn", "tres", "godot", "json"].contains(&kind);
        if holds_code && Path::new(&path).is_file() {
            let text = fs::read_to_string(&path)?.replace("\r\n", "\n");
            files.insert(path, text);
        }
    }
    Ok(files)
}

/// Returns the number of files checked.
pub fn check() -> Result<usize> {
    let files = read(&[])?;
    let found = problems(&files);
    for line in &found {
        println!("ERROR: {line}");
    }
    if !found.is_empty() {
        bail!("functions failed. See docs/assets.md#work-with-what-exists");
    }
    Ok(files.len())
}

/// Print every function in some files or folders, with the first line that explains it.
pub fn list(paths: &[String]) -> Result<()> {
    let folders: Vec<&str> = paths.iter().map(String::as_str).collect();
    let mut count = 0;
    for (file, text) in read(&folders)? {
        if !file.ends_with(".gd") && !file.ends_with(".rs") {
            continue;
        }
        for one in functions(&file, &text) {
            println!(
                "{} {} ({}) {}",
                one.place,
                one.name,
                one.body.len(),
                one.says
            );
            count += 1;
        }
    }
    if count == 0 {
        bail!("no functions in {}", paths.join(", "));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn found(files: &[(&str, &str)]) -> Vec<String> {
        let files = files
            .iter()
            .map(|(name, text)| ((*name).to_owned(), (*text).to_owned()));
        problems(&files.collect())
    }

    #[test]
    fn copies_are_found() {
        let one = "## Waits.\nfunc _ready() -> void:\n\ta()\n\t# Why.\n\tb()\n\n\tc()\n";
        let two = "func _init() -> void:\n\ta()\n\tb()\n\tc()\n";
        let problems = found(&[("a.gd", one), ("b.gd", two)]);
        assert_eq!(
            problems,
            ["copies, merge them: a.gd:2 _ready, b.gd:1 _init"]
        );
        let short = "func _init() -> void:\n\ta()\n\tb()\n";
        assert!(found(&[("a.gd", short), ("b.gd", short)]).is_empty());
    }

    #[test]
    fn long_copies_are_found_under_other_names() {
        let write = |word: &str| {
            let body: String = (0..ALIKE).map(|i| format!("    {word}({i});\n")).collect();
            format!("fn {word}() {{\n{body}}}\n")
        };
        assert_eq!(
            found(&[("a.rs", &write("up")), ("b.rs", &write("down"))]).len(),
            1
        );
    }

    #[test]
    fn uncalled_functions_are_found() {
        let script =
            "## Says lost.\nfunc lost() -> void:\n\tpass\n\n\nfunc used() -> void:\n\tused()\n";
        assert_eq!(found(&[("a.gd", script)]), ["nobody calls a.gd:2 lost"]);
        let scene = "[connection signal=\"pressed\" method=\"lost\"]";
        assert!(found(&[("a.gd", script), ("a.tscn", scene)]).is_empty());
    }

    #[test]
    fn long_functions_are_found() {
        let write = |lines: usize| {
            let body: String = (0..lines).map(|i| format!("    a({i});\n")).collect();
            found(&[("a.rs", &format!("fn one() {{\n    // Why.\n{body}}}\n"))])
        };
        assert!(write(LONG).is_empty());
        assert_eq!(write(LONG + 1), ["over 100 lines, split it: a.rs:1 one"]);
    }

    #[test]
    fn a_listing_has_the_first_comment_line() {
        let script = "## First.\n## Second.\nstatic func a() -> int:\n\treturn 1\n";
        let listed = functions("a.gd", script);
        assert_eq!(
            (listed[0].says.as_str(), listed[0].body.len()),
            ("First.", 1)
        );
    }
}
