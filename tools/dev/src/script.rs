//! Run a one-off Rust file. A --- block at its top may name crates.
use crate::process::interactive;
use anyhow::{ensure, Result};
use std::{
    path::{Path, PathBuf},
    process::Command,
};

#[derive(clap::Args)]
pub struct Args {
    /// An existing .rs script file (legacy only; do not add new scripts)
    file: PathBuf,
    /// Passed on to the script
    #[arg(trailing_var_arg = true, allow_hyphen_values = true)]
    args: Vec<String>,
}

fn validate(file: &Path) -> Result<()> {
    ensure!(
        file.extension().is_some_and(|kind| kind == "rs"),
        "{} is not a .rs file",
        file.display()
    );
    ensure!(file.is_file(), "no file {}", file.display());
    Ok(())
}

pub fn main(args: &Args) -> Result<()> {
    validate(&args.file)?;
    // Single-file packages are still a nightly feature. Under cargo dev, plain cargo may be the
    // stable program itself, which does not accept +nightly, so ask rustup.
    let mut command = Command::new("rustup");
    command
        .args(["run", "nightly", "cargo", "--quiet", "-Zscript"])
        .arg(std::path::absolute(&args.file)?)
        .args(&args.args);
    interactive(&mut command)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_existing_rust_files() {
        let folder = tempfile::tempdir().unwrap();
        let path = |name: &str| folder.path().join(name);
        for name in ["a.rs", "a.py"] {
            std::fs::write(path(name), "fn main() {}").unwrap();
        }
        validate(&path("a.rs")).unwrap();
        assert!(validate(&path("a.py")).is_err());
        assert!(validate(&path("gone.rs")).is_err());
    }
}
