//! Asset catalogue. See docs/assets.md for the evidence and review contract.
use crate::{
    discover::{agent, search, Source},
    process::publish,
};
use anyhow::{bail, ensure, Context, Result};
use clap::Subcommand;
use regex::Regex;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    collections::{BTreeMap, BTreeSet},
    fs::{self, File, OpenOptions},
    io::{self, Read},
    path::{Path, PathBuf},
    time::Duration,
};

pub const CATALOGUE: &str = "source_assets/catalogue.json";
const ORIGINALS: &str = "source_assets/originals";
const FORMATS: [&str; 11] = [
    "glb", "png", "jpg", "webp", "exr", "hdr", "ogg", "wav", "mp3", "otf", "ttf",
];
const LICENSES: [&str; 6] = [
    "CC0-1.0",
    "CC-BY-3.0",
    "CC-BY-4.0",
    "MIT",
    "BSD-2-Clause",
    "BSD-3-Clause",
];
const MEMBER_LIMIT: u64 = 512 * 1024 * 1024;

#[derive(Subcommand)]
pub enum Action {
    /// Search the catalogue or an online source
    Search {
        query: String,
        #[arg(long, value_enum, default_value = "local")]
        source: Source,
    },
    /// Download a file with a known digest
    Fetch { url: String, sha256: String },
    /// Extract one exact reviewed member
    Extract {
        archive: PathBuf,
        member: String,
        output: PathBuf,
    },
    /// Register a reviewed asset
    Add {
        manifest: PathBuf,
        original: PathBuf,
        evidence: PathBuf,
        #[arg(long)]
        prepared: Option<PathBuf>,
    },
    /// Check coverage and file integrity
    Check,
    /// Print attribution for every asset
    Credits,
}

fn encode(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

pub fn hex(data: &[u8]) -> String {
    encode(&Sha256::digest(data))
}

pub fn digest(path: &Path) -> Result<String> {
    let mut hash = Sha256::new();
    let mut file = File::open(path).with_context(|| path.display().to_string())?;
    let mut buffer = [0; 64 * 1024];
    loop {
        let count = file.read(&mut buffer)?;
        if count == 0 {
            break;
        }
        hash.update(&buffer[..count]);
    }
    Ok(encode(&hash.finalize()))
}

pub fn text<'a>(row: &'a Value, key: &str) -> Result<&'a str> {
    let value = row[key].as_str().filter(|value| !value.trim().is_empty());
    value.with_context(|| format!("missing {key}"))
}

fn strings<'a>(row: &'a Value, key: &str) -> Result<Vec<&'a str>> {
    let values = row[key].as_array();
    values
        .and_then(|values| values.iter().map(Value::as_str).collect())
        .with_context(|| format!("expected a list of text in {key}"))
}

fn matches(pattern: &str, value: &str) -> bool {
    Regex::new(pattern)
        .expect("constant pattern")
        .is_match(value)
}

fn https(url: &str) -> Result<()> {
    ensure!(
        matches(r"^https://[^\s/?#@]+(?:[/?#]\S*)?$", url),
        "expected HTTPS source"
    );
    Ok(())
}

fn download(url: &str, expected: &str) -> Result<()> {
    ensure!(
        matches("^[0-9a-f]{64}$", expected),
        "supply the expected SHA-256"
    );
    let cache = Path::new(".local/downloads");
    fs::create_dir_all(cache)?;
    let target = cache.join(expected);
    if !target.exists() {
        https(url)?;
        let mut response = agent(Duration::from_secs(60)).get(url).call()?;
        let mut part = tempfile::NamedTempFile::new_in(cache)?;
        io::copy(&mut response.body_mut().as_reader(), &mut part)?;
        ensure!(
            digest(part.path())? == expected,
            "download checksum mismatch"
        );
        part.persist(&target)?;
    }
    ensure!(digest(&target)? == expected, "bad cached download");
    println!("{}", target.display());
    Ok(())
}

/// Check the reviewed fields and return the runtime path.
fn review(root: &Path, row: &Value) -> Result<String> {
    for field in [
        "id",
        "source",
        "license",
        "license_url",
        "author",
        "attribution",
        "fit",
        "changes",
        "path",
        "original_sha256",
    ] {
        text(row, field)?;
    }
    ensure!(matches("^[a-z][a-z0-9_]*$", text(row, "id")?), "invalid id");
    https(text(row, "source")?)?;
    https(text(row, "license_url")?)?;
    let license = text(row, "license")?;
    ensure!(
        LICENSES.contains(&license),
        "unsupported or unverified license"
    );
    ensure!(row["verified"] == true, "verify file rights before import");
    let credit = text(row, "attribution")?.trim().to_lowercase();
    ensure!(
        license == "CC0-1.0" || !["none", "n/a"].contains(&credit.as_str()),
        "credit required"
    );
    let tags = strings(row, "tags")?;
    ensure!(
        !tags.is_empty() && tags.iter().all(|tag| !tag.trim().is_empty()),
        "missing search tags"
    );
    let path = text(row, "path")?;
    let format = path.rsplit_once('.').map_or("", |(_, format)| format);
    ensure!(
        matches(r"^assets/(?:[a-z0-9_]+/)*[a-z0-9_]+\.[a-z0-9]+$", path)
            && FORMATS.contains(&format)
            && inside(&root.join("assets"), &root.join(path))?,
        "invalid runtime path or format"
    );
    Ok(path.to_owned())
}

/// A link below assets must not lead a runtime path outside it.
fn inside(folder: &Path, path: &Path) -> Result<bool> {
    if !folder.exists() {
        return Ok(true);
    }
    let existing = path.ancestors().find(|path| path.exists());
    let existing = existing.context("no existing parent")?;
    Ok(existing.canonicalize()?.starts_with(folder.canonicalize()?))
}

fn files(folder: &Path, found: &mut Vec<PathBuf>) -> Result<()> {
    if !folder.exists() {
        return Ok(());
    }
    for entry in fs::read_dir(folder)? {
        let path = entry?.path();
        if path.is_dir() {
            files(&path, found)?;
        } else {
            found.push(path);
        }
    }
    Ok(())
}

fn validate(root: &Path, rows: &[Value]) -> Result<()> {
    let mut ids = BTreeSet::new();
    let mut paths = BTreeSet::new();
    let mut pending = BTreeMap::new();
    for row in rows {
        let path = review(root, row)?;
        let id = text(row, "id")?;
        ensure!(
            ids.insert(id) && paths.insert(root.join(&path)),
            "duplicate id or path"
        );
        ensure!(
            row["scale"].as_f64().is_some_and(|scale| scale > 0.0),
            "bad scale"
        );
        for field in ["variants", "capabilities", "materials"] {
            strings(row, field)?;
        }
        pending.insert(id, strings(row, "dependencies")?);
        let folder = root.join(ORIGINALS).join(id);
        for (file, field) in [
            (root.join(&path), "sha256"),
            (folder.join("license.txt"), "evidence_sha256"),
            (folder.join("original"), "original_sha256"),
        ] {
            let size = fs::metadata(&file).map_or(0, |info| info.len());
            ensure!(
                size > 0 && digest(&file)? == text(row, field)?,
                "missing or changed: {}",
                file.display()
            );
        }
    }
    for row in rows {
        let known = strings(row, "variants")?.iter().all(|id| ids.contains(id));
        ensure!(known, "unknown variant: {}", text(row, "id")?);
    }
    while !pending.is_empty() {
        let waiting: BTreeSet<_> = pending.keys().copied().collect();
        let before = pending.len();
        pending.retain(|_, needs| {
            needs
                .iter()
                .any(|id| waiting.contains(id) || !ids.contains(id))
        });
        if pending.len() == before {
            let stuck: Vec<_> = pending.keys().take(5).collect();
            bail!("missing or cyclic dependencies: {stuck:?}");
        }
    }
    let mut found = Vec::new();
    files(&root.join("assets"), &mut found)?;
    for file in found {
        let name = file.file_name().unwrap_or_default().to_string_lossy();
        let ignored = name == ".gitkeep"
            || [".import", ".uid", ".md"]
                .iter()
                .any(|end| name.ends_with(end));
        let file = root.join(
            file.strip_prefix(root)?
                .to_string_lossy()
                .replace('\\', "/"),
        );
        ensure!(
            ignored || paths.contains(&file),
            "uncatalogued: {}",
            file.display()
        );
    }
    Ok(())
}

fn title(id: &str) -> String {
    let capital = |word: &str| {
        let (first, rest) = word.split_at(word.len().min(1));
        first.to_uppercase() + rest
    };
    id.split('_').map(capital).collect::<Vec<_>>().join(" ")
}

fn add(
    root: &Path,
    rows: &[Value],
    mut row: Value,
    original: &Path,
    evidence: &Path,
    prepared: Option<&Path>,
) -> Result<()> {
    validate(root, rows)?;
    let path = review(root, &row)?;
    let target = root.join(&path);
    let id = text(&row, "id")?.to_owned();
    let folder = root.join(ORIGINALS).join(&id);
    ensure!(
        !target.exists() && !folder.exists() && rows.iter().all(|other| other["id"] != id),
        "already registered or destination exists"
    );
    ensure!(
        digest(original)? == text(&row, "original_sha256")?,
        "wrong original"
    );
    ensure!(
        !fs::read_to_string(evidence)?.trim().is_empty(),
        "empty license evidence"
    );
    let payload = prepared.unwrap_or(original);
    ensure!(
        fs::metadata(payload)?.len() > 0 && fs::metadata(original)?.len() > 0,
        "empty asset"
    );
    row["sha256"] = json!(digest(payload)?);
    row["evidence_sha256"] = json!(digest(evidence)?);
    let defaults = json!({
        "name": title(&id), "description": row["fit"], "category": "uncategorised",
        "dimensions": [], "scale": 1.0, "variants": [], "materials": [], "capabilities": [],
        "dependencies": [], "optimisation": "unreviewed", "status": "registered"
    });
    let fields = row.as_object_mut().context("expected one asset record")?;
    for (key, value) in defaults.as_object().into_iter().flatten() {
        fields.entry(key).or_insert_with(|| value.clone());
    }
    fs::create_dir_all(&folder)?;
    let mut created = false;
    let store = || -> Result<()> {
        fs::copy(original, folder.join("original"))?;
        fs::copy(evidence, folder.join("license.txt"))?;
        fs::create_dir_all(target.parent().context("no asset folder")?)?;
        let mut output = OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&target)?;
        created = true;
        io::copy(&mut File::open(payload)?, &mut output)?;
        let mut updated = rows.to_vec();
        updated.push(row);
        updated.sort_by(|a, b| a["id"].as_str().cmp(&b["id"].as_str()));
        validate(root, &updated)?;
        let catalogue = root.join(CATALOGUE);
        let text = serde_json::to_string_pretty(&updated)? + "\n";
        publish(&catalogue, text.as_bytes())
    };
    if let Err(error) = store() {
        if created {
            let _ = fs::remove_file(&target);
        }
        fs::remove_dir_all(&folder)?;
        return Err(error);
    }
    println!("Registered {path}");
    Ok(())
}

/// Extract one exact reviewed member. Never trust archive paths.
fn extract(archive: &Path, member: &str, output: &Path) -> Result<()> {
    let mut pack = zip::ZipArchive::new(File::open(archive)?)?;
    let mut source = pack.by_name(member)?;
    ensure!(
        !source.is_dir() && source.size() > 0 && source.size() <= MEMBER_LIMIT,
        "invalid member size"
    );
    let folder = output.parent().filter(|path| !path.as_os_str().is_empty());
    let mut target = tempfile::NamedTempFile::new_in(folder.unwrap_or(Path::new(".")))?;
    io::copy(&mut source, &mut target)?;
    target.persist_noclobber(output)?;
    Ok(())
}

fn read(root: &Path) -> Result<Vec<Value>> {
    let data = fs::read(root.join(CATALOGUE)).context(CATALOGUE)?;
    Ok(serde_json::from_slice(&data)?)
}

/// Returns the number of registered assets.
pub fn check(root: &Path) -> Result<usize> {
    let rows = read(root)?;
    validate(root, &rows)?;
    Ok(rows.len())
}

pub fn main(action: Action) -> Result<()> {
    let root = Path::new(".");
    match action {
        Action::Extract {
            archive,
            member,
            output,
        } => extract(&archive, &member, &output)?,
        Action::Fetch { url, sha256 } => download(&url, &sha256)?,
        Action::Search { query, source } => {
            for hit in search(&query, source, &read(root)?)? {
                println!("{}", hit.join(" | "));
            }
        }
        Action::Add {
            manifest,
            original,
            evidence,
            prepared,
        } => {
            let row = serde_json::from_slice(&fs::read(manifest)?)?;
            add(
                root,
                &read(root)?,
                row,
                &original,
                &evidence,
                prepared.as_deref(),
            )?;
        }
        Action::Check => println!("Catalogue OK ({})", check(root)?),
        Action::Credits => {
            check(root)?;
            for row in read(root)? {
                let fields = [
                    "id",
                    "author",
                    "source",
                    "license",
                    "license_url",
                    "attribution",
                    "changes",
                ];
                let values = fields.map(|key| text(&row, key));
                let values = values.into_iter().collect::<Result<Vec<_>>>()?;
                println!("{}", values.join(" | "));
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    struct Fixture {
        folder: tempfile::TempDir,
        row: Value,
    }

    impl Fixture {
        fn new() -> Self {
            let folder = tempfile::tempdir().unwrap();
            fs::write(folder.path().join("source.wav"), "fixture").unwrap();
            fs::write(folder.path().join("license.txt"), "Synthetic test record").unwrap();
            let row = json!({
                "id": "tone", "source": "https://example.org/tone", "author": "Fixture",
                "license": "CC0-1.0", "license_url": "https://example.org/license",
                "attribution": "none", "fit": "test only", "changes": "none", "verified": true,
                "tags": ["beep", "test"], "path": "assets/audio/tone.wav",
                "original_sha256": hex(b"fixture")
            });
            Self { folder, row }
        }

        fn path(&self, name: &str) -> PathBuf {
            self.folder.path().join(name)
        }

        fn add(&self, rows: &[Value], patch: Value) -> Result<()> {
            let mut row = self.row.clone();
            for (key, value) in patch.as_object().unwrap() {
                row[key] = value.clone();
            }
            let (original, evidence) = (self.path("source.wav"), self.path("license.txt"));
            add(self.folder.path(), rows, row, &original, &evidence, None)
        }

        fn rows(&self) -> Vec<Value> {
            read(self.folder.path()).unwrap()
        }

        fn rejects(&self, rows: &[Value], part: &str) {
            let error = validate(self.folder.path(), rows).unwrap_err().to_string();
            assert!(error.contains(part), "{error}");
        }
    }

    #[test]
    fn reject_before_copy() {
        let fixture = Fixture::new();
        for patch in [
            json!({"verified": false}),
            json!({"license": "CC-BY-NC-4.0"}),
            json!({"license": "CC-BY-4.0"}),
            json!({"path": "assets/../bad.wav"}),
            json!({"original_sha256": hex(b"other")}),
            json!({"source": "http://example.org/tone"}),
            json!({"source": "https://user@example.org/tone"}),
        ] {
            assert!(fixture.add(&[], patch.clone()).is_err(), "{patch}");
            assert!(!fixture.path("assets").exists());
        }
    }

    #[test]
    fn reuse_and_drift() {
        let fixture = Fixture::new();
        fixture.add(&[], json!({})).unwrap();
        let rows = fixture.rows();
        let hits = search("BEEP tone", Source::Local, &rows).unwrap();
        assert_eq!(hits[0][0], "assets/audio/tone.wav");
        assert!(fixture.add(&rows, json!({})).is_err());
        fs::write(fixture.path("assets/audio/tone.wav"), "modified").unwrap();
        fixture.rejects(&rows, "changed");
    }

    #[test]
    fn untracked() {
        let fixture = Fixture::new();
        fs::create_dir(fixture.path("assets")).unwrap();
        fs::write(fixture.path("assets/other.png"), "").unwrap();
        fixture.rejects(&[], "uncatalogued");
    }

    #[test]
    fn license_preservation() {
        let fixture = Fixture::new();
        let credit = json!({"license": "CC-BY-3.0", "attribution": "Fixture by Test Author"});
        fixture.add(&[], credit.clone()).unwrap();
        let saved = fixture.rows();
        for key in ["author", "source", "license_url"] {
            assert_eq!(saved[0][key], fixture.row[key]);
        }
        for key in ["license", "attribution"] {
            assert_eq!(saved[0][key], credit[key]);
        }
        let evidence = fixture.path("source_assets/originals/tone/license.txt");
        fs::write(evidence, "different").unwrap();
        fixture.rejects(&saved, "license.txt");
    }

    #[test]
    fn archive_and_dependencies() {
        let fixture = Fixture::new();
        let archive = fixture.path("pack.zip");
        let mut pack = zip::ZipWriter::new(File::create(&archive).unwrap());
        let options = zip::write::SimpleFileOptions::default();
        for (name, data) in [("audio/tone.wav", "fixture"), ("../unrelated", "extra")] {
            pack.start_file(name, options).unwrap();
            pack.write_all(data.as_bytes()).unwrap();
        }
        pack.finish().unwrap();
        let output = fixture.path("selected.wav");
        extract(&archive, "audio/tone.wav", &output).unwrap();
        assert_eq!(fs::read(&output).unwrap(), b"fixture");
        assert!(extract(&archive, "audio/tone.wav", &output).is_err());
        let error = fixture
            .add(&[], json!({"dependencies": ["missing"]}))
            .unwrap_err();
        assert!(error.to_string().contains("dependencies"), "{error}");
        assert!(!fixture.path("assets/audio/tone.wav").exists());
        assert!(!fixture.path("source_assets/originals/tone").exists());
    }

    #[test]
    fn dependency_order_and_cycles() {
        let fixture = Fixture::new();
        fixture.add(&[], json!({})).unwrap();
        let second =
            json!({"id": "chime", "path": "assets/audio/chime.wav", "dependencies": ["tone"]});
        fixture.add(&fixture.rows(), second).unwrap();
        let mut rows = fixture.rows();
        assert_eq!(rows[0]["name"], "Chime");
        rows[1]["dependencies"] = json!(["chime"]);
        fixture.rejects(&rows, "cyclic");
    }
}
