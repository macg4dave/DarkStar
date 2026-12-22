//! The made-up files and how they are found. Star names are misspelt, so a search has to forgive.
use anyhow::{Context, Result, ensure};

/// One line of files.txt: a size in KB and a name. A third part, arrives, marks a file that the
/// story lets through.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct File {
    pub kb: u32,
    pub name: String,
    pub arrives: bool,
}

pub fn read(list: &str) -> Result<Vec<File>> {
    let mut files = Vec::new();
    for (number, line) in list.lines().enumerate() {
        if line.trim().is_empty() || line.starts_with('#') {
            continue;
        }
        let mut parts = line.split('\t');
        let mut next = || parts.next().map(str::trim).filter(|part| !part.is_empty());
        let place = || format!("files.txt line {}", number + 1);
        let kb = next().with_context(place)?.parse().with_context(place)?;
        let name = next().with_context(place)?.to_owned();
        let mark = next();
        ensure!(kb > 0, "{}: no size", place());
        ensure!(
            matches!(mark, None | Some("arrives")),
            "{}: {mark:?}",
            place()
        );
        files.push(File {
            kb,
            name,
            arrives: mark.is_some(),
        });
    }
    Ok(files)
}

/// The files in which every word asked for is found.
pub fn find<'a>(files: &'a [File], asked: &str) -> Vec<&'a File> {
    let asked = words(asked);
    let fits = |file: &&File| {
        let name = words(&file.name);
        asked
            .iter()
            .all(|word| name.iter().any(|other| alike(word, other)))
    };
    if asked.is_empty() {
        return Vec::new();
    }
    files.iter().filter(fits).collect()
}

fn words(text: &str) -> Vec<String> {
    text.to_lowercase()
        .split(|c: char| !c.is_alphanumeric())
        .filter(|word| !word.is_empty())
        .map(str::to_owned)
        .collect()
}

/// Long words may differ by a few letters. A beginning is enough, as when still typing.
fn alike(asked: &str, word: &str) -> bool {
    let allowed = match asked.chars().count() {
        0..=3 => 0,
        4..=5 => 1,
        6 => 2,
        _ => 3,
    };
    word.starts_with(asked) || distance(asked, word) <= allowed
}

/// Letters to change, add or drop to turn one word into the other.
fn distance(one: &str, other: &str) -> usize {
    let other: Vec<char> = other.chars().collect();
    let mut row: Vec<usize> = (0..=other.len()).collect();
    for (i, letter) in one.chars().enumerate() {
        let mut corner = row[0];
        row[0] = i + 1;
        for (j, against) in other.iter().enumerate() {
            let change = corner + usize::from(letter != *against);
            corner = row[j + 1];
            row[j + 1] = change.min(corner + 1).min(row[j] + 1);
        }
    }
    row[other.len()]
}

#[cfg(test)]
mod tests {
    use super::*;

    const LIST: &str = include_str!("../files.txt");

    #[test]
    fn right_spelling_finds_the_jokes() {
        let files = read(LIST).unwrap();
        for (asked, name) in [
            ("britney spears", "Brittany.Spears.MP3.exe"),
            (
                "BRITTANY",
                "Brittany Speers - Oops I Downlodded It Again.mp3",
            ),
            ("eminem", "Emenem - The Real Slim Shaky.mp3"),
            ("michael jackson", "Micheal Jaxon - Billy Jeans.mp3"),
            ("metallica", "Metalicar - Enter Sandwich.mp3"),
            ("photoshop", "Photoshoop 7 keygen.exe"),
        ] {
            let found = find(&files, asked);
            assert!(
                found.iter().any(|file| file.name == name),
                "{asked}: {found:?}"
            );
            assert!(found.len() < 20, "{asked} finds {}", found.len());
        }
    }

    #[test]
    fn nonsense_finds_nothing() {
        let files = read(LIST).unwrap();
        for asked in ["", " .-", "xqzzyk", "britney zzzzzz"] {
            assert!(find(&files, asked).is_empty(), "{asked}");
        }
    }

    #[test]
    fn a_bad_list_is_refused() {
        for line in [
            "big\tname.mp3",
            "0\tname.mp3",
            "12",
            "12\t",
            "12\tname.mp3\tmaybe",
        ] {
            assert!(read(line).is_err(), "{line}");
        }
        assert!(read("12\tname.mp3\tarrives").unwrap()[0].arrives);
    }
}
