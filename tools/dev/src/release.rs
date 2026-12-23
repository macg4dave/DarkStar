//! Versions, release notes and the last look at a package before it is published. See
//! docs/releases.md
use crate::{package, process::publish};
use anyhow::{bail, ensure, Context, Result};
use std::{fs, fs::File, io::Read, path::Path};

const NOTES: &str = ".local/release_notes.md";

#[derive(clap::Subcommand)]
pub enum Action {
    /// Check that project.godot and the changelog are ready, and write the release notes
    Check { version: String },
    /// Check that a folder holds the package of this version built from this commit
    Verify {
        version: String,
        commit: String,
        folder: std::path::PathBuf,
    },
    /// Mirror GitHub Actions locally using Docker (Ubuntu 24.04) and Windows packaging
    Local {
        /// Run only specific stages: advisories, linux-test, vm-images, windows-test, package
        #[arg(long, value_delimiter = ',')]
        only: Vec<String>,
        /// Also run the 10-minute stability soak (off by default to keep local runs fast)
        #[arg(long)]
        stability: bool,
        /// Rebuild the Docker image without cache
        #[arg(long)]
        rebuild_image: bool,
    },
}

/// A version is X.Y.Z, or X.Y.Z-beta.N for a test of what becomes X.Y.Z.
#[derive(Debug, PartialEq, Eq)]
pub struct Version {
    pub text: String,
    base: String,
    beta: Option<u16>,
}

impl Version {
    pub fn parse(text: &str) -> Result<Self> {
        let number = "(?:0|[1-9][0-9]{0,3})";
        let pattern = format!(r"^({number}\.{number}\.{number})(?:-beta\.([1-9][0-9]{{0,3}}))?$");
        let found = regex::Regex::new(&pattern)?
            .captures(text)
            .with_context(|| format!("{text:?} is not a version such as 0.1.0 or 0.1.0-beta.1"))?;
        Ok(Self {
            text: text.to_owned(),
            base: found[1].to_owned(),
            beta: found.get(2).map(|beta| beta.as_str().parse()).transpose()?,
        })
    }

    /// The version this project is at. project.godot is its only source.
    pub fn current() -> Result<Self> {
        Self::of(&fs::read_to_string("project.godot")?)
    }

    fn of(settings: &str) -> Result<Self> {
        let line = settings
            .lines()
            .find_map(|line| line.strip_prefix("config/version="));
        Self::parse(
            line.context("project.godot has no config/version")?
                .trim_matches('"'),
        )
    }

    /// Windows wants four plain numbers.
    pub fn windows(&self) -> String {
        format!("{}.{}", self.base, self.beta.unwrap_or(0))
    }

    /// Everything before 1.0.0 is a test version too.
    fn prerelease(&self) -> bool {
        self.beta.is_some() || self.base.starts_with("0.")
    }
}

pub fn main(action: &Action) -> Result<()> {
    match action {
        Action::Check { version } => {
            let version = Version::parse(version)?;
            let current = Version::current()?;
            ensure!(
                version == current,
                "project.godot is at {}, not {}",
                current.text,
                version.text
            );
            let notes = notes(&fs::read_to_string("CHANGELOG.md")?, &version.text)?;
            fs::create_dir_all(".local")?;
            publish(Path::new(NOTES), notes.as_bytes())?;
            // The release workflow reads these lines.
            println!("prerelease={}", version.prerelease());
            println!("archive={}", package::archive(&version));
        }
        Action::Verify {
            version,
            commit,
            folder,
        } => {
            verify(&Version::parse(version)?, commit, folder)?;
            println!("RELEASE_OK");
        }
        Action::Local {
            only,
            stability,
            rebuild_image,
        } => {
            crate::docker::run_local(only, *stability, *rebuild_image)?;
        }
    }
    Ok(())
}

/// The part of the changelog under the heading of this version.
fn notes(changelog: &str, version: &str) -> Result<String> {
    let heading = format!("## {version}");
    let text: Vec<&str> = changelog
        .lines()
        .skip_while(|line| *line != heading)
        .skip(1)
        .take_while(|line| !line.starts_with("## "))
        .collect();
    let text = text.join("\n").trim().to_owned();
    ensure!(!text.is_empty(), "CHANGELOG.md has nothing under {heading}");
    Ok(text + "\n")
}

fn verify(version: &Version, commit: &str, folder: &Path) -> Result<()> {
    let name = package::archive(version);
    let archive = folder.join(&name);
    let sums = fs::read_to_string(folder.join(package::SUMS)).context("no checksum file")?;
    let sum = package::sum(&archive)?;
    ensure!(
        sums.trim_end() == sum.trim_end(),
        "{name} does not match its checksum"
    );
    let mut zip = zip::ZipArchive::new(File::open(&archive)?)?;
    let mut built = String::new();
    zip.by_name(&format!("{}/{}", package::NAME, package::VERSION))
        .context("the package does not say what it was built from")?
        .read_to_string(&mut built)?;
    let expected = package::stamp(version, commit);
    if built != expected {
        bail!("the package is {built:?}, but the release is {expected:?}");
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;

    #[test]
    fn versions_are_strict() {
        let beta = Version::parse("0.1.0-beta.2").unwrap();
        assert_eq!(beta.windows(), "0.1.0.2");
        assert!(beta.prerelease());
        assert!(Version::parse("0.2.0").unwrap().prerelease());
        assert!(Version::parse("1.0.0-beta.1").unwrap().prerelease());
        assert!(!Version::parse("1.0.0").unwrap().prerelease());
        for bad in [
            "",
            "1.0",
            "v1.0.0",
            "1.0.0-beta",
            "1.0.0-beta.0",
            "01.0.0",
            "1.0.0\n",
        ] {
            assert!(Version::parse(bad).is_err(), "{bad:?}");
        }
    }

    #[test]
    fn the_version_comes_from_the_project() {
        let found = Version::of("config/name=\"A\"\nconfig/version=\"0.1.0-beta.1\"\n").unwrap();
        assert_eq!(found.text, "0.1.0-beta.1");
        assert!(Version::of("config/name=\"A\"\n").is_err());
    }

    #[test]
    fn notes_are_one_section() {
        let log = "# Changelog\n\n## Unreleased\n\n## 0.1.0-beta.1\n\n- New\n\n### Known issues\n\n- Old\n\n## 0.0.9\n\n- No\n";
        let found = notes(log, "0.1.0-beta.1").unwrap();
        assert_eq!(found, "- New\n\n### Known issues\n\n- Old\n");
        assert!(notes(log, "0.1.0").is_err());
        assert!(notes("## 0.1.0\n\n## 0.0.9\n- No\n", "0.1.0").is_err());
    }

    #[test]
    fn only_the_right_package_passes() {
        let folder = tempfile::tempdir().unwrap();
        let version = Version::parse("0.1.0-beta.1").unwrap();
        let path = folder.path().join(package::archive(&version));
        let mut zip = zip::ZipWriter::new(File::create(&path).unwrap());
        let options = zip::write::SimpleFileOptions::default();
        zip.start_file(format!("{}/{}", package::NAME, package::VERSION), options)
            .unwrap();
        zip.write_all(package::stamp(&version, "abc").as_bytes())
            .unwrap();
        zip.finish().unwrap();
        let sums = folder.path().join(package::SUMS);
        fs::write(&sums, package::sum(&path).unwrap()).unwrap();
        verify(&version, "abc", folder.path()).unwrap();
        assert!(verify(&version, "def", folder.path()).is_err());
        fs::write(&sums, "0  other.zip\n").unwrap();
        assert!(verify(&version, "abc", folder.path()).is_err());
    }
}
