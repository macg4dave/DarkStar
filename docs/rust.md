# Rust

- Purpose and entry — standards for DarkStar's Rust. [tools/dev](../tools/dev/src/main.rs) holds every command-line tool, [tools/layout](../tools/layout/src/main.rs) builds scenes and [tools/vm](../tools/vm/src/main.rs) is the computer service.
- Checks — cargo dev lint runs rustfmt and Clippy with warnings denied. docs, fast and test include it.

## Language boundaries

- **GDScript** — the game and tools that need engine APIs. Follow the [GDScript standards](gdscript.md).
- **Rust** — services, command-line tools, validation, automation and their tests.
- **Python** — only code that runs inside Blender: tools/export.py, tools/prepare.py and the asset generators in source_assets/office. Blender accepts nothing else.
- **Shell** — only small steps whose format another system sets, such as CI steps and the guest operating system installs in tools/vm. No validation or state handling. Do not wrap a Rust program in a script.

Coordinate established tools such as Godot, Blender, QEMU and Git rather than reimplementing them. Validate their output and report their failures.

## No throwaway scripts

The user ruled on 2026-12-20 that nothing is written to be thrown away. The more a script is called throwaway, the more it gets used again, by then without a home, a name or a check.

- Look for a mode, console command or check that nearly does the job, and widen it.
- Otherwise add a lasting one where it belongs: a mode in tools/dev, or GDScript in tests or tools when it needs the engine. Name it after its job, take what varies as arguments, end with a clear result and add it to the note of its subsystem.
- Never put a script in the session scratchpad or .local. Plans, logs and pictures may go there.
- A shell command that only looks something up is not a script.

- **Run a single Rust file** — `cargo dev script FILE.rs ARGS` remains for files that already exist. Do not write new ones for it. Start the file with a `---` block holding `[package]` with `edition = "2024"`, and `[dependencies]` if it needs crates. This uses the nightly toolchain, because stable Cargo 1.100 does not run single files.
- **Edit many places** — `cargo dev replace PLAN.json`. The plan is a list of `{"file", "old", "new", "count"}`, where count is how often the old text must occur and defaults to 1. Edits apply in order. If any count is wrong, nothing is written. Add `--dry-run` to check only. Line endings are kept.

Two guards support this. .claude/settings.json denies Python, Node and Perl commands to Claude, and cargo dev docs fails on a script in another language unless it is one of the four Blender scripts listed in tools/dev/src/docs.rs.

## Replacing code and modular development

Before adding Rust code, run `cargo dev functions PATHS` on the crate and `rg` for existing modes and helpers (such as `tools/dev/src/process.rs`, `tools/dev/src/package.rs`, `tools/vm/src/machine.rs`). Widen an existing mode or helper before creating a new module or `Mode` variant, and never build a second implementation of an existing check, launcher or parser.

When replacing behaviour, port every caller, test (including failure paths), workflow, task and note to the single canonical implementation, then delete the old version and any dead branches in the same change. Never keep parallel versions or compatibility wrappers.

For the four Blender Python scripts (`tools/export.py`, `tools/prepare.py`, `source_assets/office/foliage.py`, `source_assets/office/models.py`), follow the same modular rule: reuse and widen shared helpers inside those files, delete replaced branches in the same change and never add new Python scripts.

## Code

- Add context to errors and exit nonzero with a clear message. No unwrap or expect on external input or I/O outside tests. Constant patterns and embedded files may use expect.
- Parse external data such as JSON, GLB chunks, archives and command output with explicit bounds and checked arithmetic.
- No silent fallbacks, ignored exit statuses, blind retries or fixed sleeps in place of a condition. Run external commands through process.rs, which checks status and keeps stderr.
- Own temporary files so that they are removed on every path. Write to a temporary file and rename it, so a failed run never leaves something that looks finished.
- Prefer no unsafe. Otherwise justify it in a SAFETY comment and test the behaviour it provides.
- Run `cargo dev functions PATHS` first and [work with what exists](assets.md#work-with-what-exists).
- Keep modules small with one responsibility. Add or widen a mode in `tools/dev` rather than creating a crate or standalone script. A new crate needs a different deployment target, as with the service. No speculative traits or unnecessary wrapper types.
- Run `cargo dev lint` (rustfmt + Clippy with warnings denied) after Rust changes and audit `git diff` for dead code or parallel paths.
- Prefer the standard library. Otherwise use the latest stable release of a maintained, licence-compatible crate, commit the lock file and add the reason below.

## Dependencies of tools/dev

| Crate | Why |
| --- | --- |
| anyhow | Errors with context |
| clap, serde | Settings files and arguments and help for every mode |
| serde_json | Plans, catalogue, console and MCP messages. Key order is preserved so catalogue changes stay reviewable |
| toml | Codex configuration for the MCP probe |
| regex, percent-encoding | Markdown checks and search links |
| sha2, zip, ureq, tempfile | Verified downloads, archive members and atomic output |
| base64, getrandom | MCP screenshots and console session secrets |
| windows-sys | Stops a background game from holding the caller's pipes open |

## Status and open work

Adapted from the TillyOS standards on 2026-12-19, leaving out its Debian packaging, ARM64 and typed library error rules. Open: the three crates have separate lock files rather than one workspace, because the game loads the service from the build folder of tools/vm.
