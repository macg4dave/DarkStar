# Releases

- Purpose and entry — how a beta or a full version reaches players. Ask for the [prepare-release skill](../.agents/skills/prepare-release/SKILL.md) to be followed.
- Contract — config/version in project.godot is the only place the version is set. [CHANGELOG.md](../CHANGELOG.md) holds what players will notice. tools/dev/src/release.rs checks both.
- Status and open work — `.github/workflows/ci.yml` runs tests on every push/PR and builds the Windows package on `main`, tags and manual runs. `release.yml` packages and drafts a release on GitHub Actions. The program is not signed.
- Checks — cargo dev release check VERSION, and the tests in release.rs.

## Versions

| Version | Meaning |
| --- | --- |
| 0.1.0-beta.1 | First test of what becomes 0.1.0. Fixes go in beta.2 and so on |
| 0.1.0 | The beta that proved good, packaged again under its final name |
| 0.1.1 | Only fixes |
| 0.2.0 | Something new to play |
| 1.0.0 | The first full version. Until then every release is marked as a pre-release |

Never change the files of a published version. Make the next one.

## Steps

1. **Prepare** — on the working branch set config/version, and rename Unreleased in the changelog to the version with a new empty Unreleased above it. Run cargo dev release check VERSION, cargo dev test and cargo dev vm.
2. **Merge** — commit, merge to main and push. Releases are only made from main.
3. **Check, package and draft** — gh workflow run release.yml -f version=VERSION. It refuses a used version, runs every check, builds the VM images on Ubuntu and the Windows package on Windows, and creates a draft release with the zip and SHA256SUMS.txt attached. If it fails, fix the cause on main and start it again.
4. **Play** — download the zip from the draft and play it on a PC without Godot or QEMU: start, use the computer, dial up, save, load and quit.
5. **Publish** — gh workflow run publish.yml -f version=VERSION. It refuses a package with a wrong checksum, or one built from another commit or with uncommitted changes.

If the draft turns out bad, delete it, fix the fault and go back to step 1 with the same version. Once published, use the next beta number.

## Local GitHub-mirror release build

Run `cargo dev release local` to mirror GitHub Actions locally using Docker ([tools/ci/Dockerfile](../tools/ci/Dockerfile), Ubuntu 24.04 with Rust, `cargo-deny`, VM image tools and Godot 4.8 Linux) plus native Windows lint, tests and packaging. Named Docker volumes cache Cargo, Linux targets and `.godot` so Windows builds stay untouched and fast. Use `--only advisories,linux-test,vm-images,windows-test,package` to run individual stages, or `--stability` to include the 10-minute soak. Routine day-to-day testing stays native (`cargo dev fast`, `cargo dev check --changed`, `cargo dev unit NAME`).

## When GitHub is used

- **CI (`ci.yml`)** runs Rust lint/tests and Godot headless tests on every push and pull request. On pushes to `main`, `v*` tags and manual runs, Ubuntu also builds and caches the VM images (`core`, `yellowwire`, `continuity`) and Windows runs `cargo dev package` to upload the playable zip as a workflow artifact.
- **Releases (`release.yml`, `publish.yml`)** run by hand from `main`.
- **Issues** are only for big things that need a plan. Fix small bugs and changes directly, and record open work in the note of its subsystem. Agents do not open issues unless asked.
- Actions are pinned by commit. Look for newer ones when preparing a release.

Decided by the user on 2026-12-20. The draft first, then publish steps follow TillyOS.
