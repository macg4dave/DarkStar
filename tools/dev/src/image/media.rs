//! One source directory per disc. The system and removable images publish together.
use super::{digest, logged, walk};
use anyhow::{ensure, Context, Result};
use std::{collections::HashSet, fmt::Write, fs, path::Path, process::Command, time::Duration};

fn extension(id: &str) -> Result<&'static str> {
    for (prefix, extension) in [("floppy", "img"), ("cd", "iso"), ("web", "iso")] {
        if let Some(number) = id.strip_prefix(prefix) {
            let n: u8 = number.parse()?;
            ensure!(n > 0 && n.to_string() == number, "invalid disk id {id}");
            return Ok(extension);
        }
    }
    anyhow::bail!("expected cdN, floppyN or webN, got {id}")
}

/// local holds the files that Git ignores, which a release leaves out.
pub(super) fn build(
    stage: &Path,
    sums: &mut String,
    clock: i64,
    local: &HashSet<String>,
) -> Result<()> {
    let modified = std::time::UNIX_EPOCH + Duration::from_secs(clock.try_into()?);
    for entry in fs::read_dir(super::MEDIA)? {
        let entry = entry?;
        let id = entry
            .file_name()
            .into_string()
            .map_err(|_| anyhow::anyhow!("bad disk name"))?;
        let ext = extension(&id)?;
        ensure!(entry.file_type()?.is_dir(), "expected directory for {id}");
        let mut files = Vec::new();
        walk(&entry.path(), "", &mut files)?;
        if !local.is_empty() {
            leave_out(&mut files, &format!("{}/{id}", super::MEDIA), local);
        }
        ensure!(files.iter().any(|(_, dir)| !dir), "empty disk {id}");
        if id.starts_with("web") {
            check_sites(&files)?;
        }
        let file = format!("{id}.{ext}");
        let target = stage.join(&file);
        let dir = stage
            .file_name()
            .and_then(|s| s.to_str())
            .context("invalid image path")?;
        let output = format!("{}/{dir}/{file}", super::IMAGES);
        let label = id.to_ascii_uppercase();
        // Keep real host dates off the period desktop. The source folder stays untouched.
        let staging = tempfile::tempdir_in(stage)?;
        let leaf = staging
            .path()
            .file_name()
            .and_then(|s| s.to_str())
            .context("bad temporary path")?;
        let source = format!("{}/{dir}/{leaf}", super::IMAGES);
        for (path, folder) in &files {
            let copy = staging.path().join(path);
            if *folder {
                fs::create_dir(&copy)?;
            } else {
                fs::copy(entry.path().join(path), &copy)?;
                fs::File::options()
                    .write(true)
                    .open(copy)?
                    .set_modified(modified)?;
            }
        }
        let marker = staging.path().join("ID.TXT");
        if marker.exists() {
            ensure!(
                fs::read_to_string(&marker)?.lines().next() == Some(&id),
                "bad ID.TXT for {id}"
            );
        } else {
            fs::write(&marker, format!("{id}\n"))?;
            fs::File::options()
                .write(true)
                .open(marker)?
                .set_modified(modified)?;
        }
        // The guest reports the ID to the host. The leading dot hides it from the player.
        fs::rename(staging.path().join("ID.TXT"), staging.path().join(".id"))?;
        files.retain(|(path, _)| path != "ID.TXT");
        files.push((".id".to_owned(), false));
        println!("Building {file}");
        if ext == "iso" {
            tool(
                "genisoimage",
                &["-quiet", "-r", "-J", "-V", &label, "-o", &output, &source],
            )?;
            ensure!(
                fs::metadata(&target)?.len() <= 700 * 1024 * 1024,
                "{file} exceeds 700 MiB"
            );
        } else {
            tool(
                "mformat",
                &["-i", &output, "-C", "-f", "1440", "-v", &label, "::"],
            )?;
            let paths: Vec<_> = files
                .iter()
                .filter(|(p, _)| !p.contains('/'))
                .map(|(p, _)| format!("{source}/{p}"))
                .collect();
            let mut args = vec!["-i", &output, "-s", "-m"];
            args.extend(paths.iter().map(String::as_str));
            args.push("::");
            tool("mcopy", &args)?;
            ensure!(fs::metadata(&target)?.len() == 1_474_560, "bad floppy size");
        }
        writeln!(sums, "{}  {file}", digest(&target)?)?;
    }
    Ok(())
}

/// Drop local files, and the folders that only held those.
fn leave_out(files: &mut Vec<(String, bool)>, root: &str, local: &HashSet<String>) {
    files.retain(|(path, folder)| *folder || !local.contains(&format!("{root}/{path}")));
    let kept: Vec<String> = files
        .iter()
        .filter(|(_, folder)| !folder)
        .map(|(path, _)| path.clone())
        .collect();
    files.retain(|(path, folder)| {
        !folder
            || kept
                .iter()
                .any(|file| file.starts_with(&format!("{path}/")))
    });
}

/// A folder for each site, named after its address, with a first page.
fn check_sites(files: &[(String, bool)]) -> Result<()> {
    let address = regex::Regex::new(r"^[a-z0-9-]+(\.[a-z0-9-]+)+$")?;
    let mut sites = 0;
    for (path, folder) in files.iter().filter(|(path, _)| !path.contains('/')) {
        ensure!(
            *folder && address.is_match(path),
            "{path} is not a site folder such as www.example.com"
        );
        let page = format!("{path}/index.html");
        ensure!(
            files.iter().any(|(file, dir)| !dir && *file == page),
            "{path} has no index.html"
        );
        sites += 1;
    }
    ensure!(sites <= 250, "too many sites");
    Ok(())
}

fn tool(name: &str, args: &[&str]) -> Result<()> {
    let mut cmd = Command::new("wsl");
    cmd.arg("--exec");
    let local = format!(".local/media-tools/usr/bin/{name}");
    if Path::new(&local).is_file() {
        cmd.args([
            "env",
            "LD_LIBRARY_PATH=.local/media-tools/usr/lib/x86_64-linux-gnu",
            &local,
        ]);
    } else {
        cmd.arg(name);
    }
    let log = format!(".local/{name}.log");
    let (status, _) = logged(cmd.args(args), Path::new(&log), Duration::from_secs(90))?;
    ensure!(
        status.success(),
        "{name} failed, see {log}. WSL needs genisoimage and mtools"
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_release_leaves_out_local_sites() {
        let mut files = vec![];
        for (path, folder) in [
            ("a.com", true),
            ("a.com/index.html", false),
            ("b.com", true),
            ("b.com/index.html", false),
        ] {
            files.push((path.to_owned(), folder));
        }
        let expected = files[..2].to_vec();
        let local = ["web1/b.com/index.html".to_owned()].into();
        super::leave_out(&mut files, "web1", &local);
        assert_eq!(files, expected);
    }
    #[test]
    fn sites_are_folders_with_a_first_page() {
        let check = |paths: &[(&str, bool)]| {
            let files: Vec<_> = paths.iter().map(|(p, d)| (p.to_string(), *d)).collect();
            super::check_sites(&files).is_ok()
        };
        assert!(check(&[("a.com", true), ("a.com/index.html", false)]));
        assert!(!check(&[("a.com", true)]));
        assert!(!check(&[("a com", true), ("a com/index.html", false)]));
        assert!(!check(&[("index.html", false)]));
    }
    #[test]
    fn only_numbered_media() {
        assert_eq!(super::extension("cd3").unwrap(), "iso");
        assert_eq!(super::extension("floppy10").unwrap(), "img");
        assert_eq!(super::extension("web1").unwrap(), "iso");
        for name in [
            "cd0", "cd01", "cd256", "floppy", "../cd1", "cd1.iso", "web0",
        ] {
            assert!(super::extension(name).is_err());
        }
    }
}
