# Rust

- Purpose and entry — standards for DarkStar's Rust. [tools/dev](../tools/dev/src/main.rs) holds every command-line tool, [tools/layout](../tools/layout/src/main.rs) builds scenes and [tools/vm](../tools/vm/src/main.rs) is the computer service.
- Checks — cargo dev lint runs rustfmt and Clippy with warnings denied. docs, fast and test include it.

## Language boundaries

- **GDScript** — the game and tools that need engine APIs. Follow the [GDScript standards](gdscript.md).
- **Rust** — services, command-line tools, validation, automation and their tests.
- **Python** — only tools/export.py and tools/prepare.py and asset generators, because Blender accepts nothing else.
- **Shell** — only small steps whose format another system sets, such as CI steps and the guest operating system installs in tools/vm. No validation or state handling. Do not wrap a Rust program in a script.

Coordinate established tools such as Godot, Blender, QEMU and Git rather than reimplementing them. Validate their output and report their failures.

## Replacing code

Port the behaviour and tests, including failure paths. Update every caller, workflow, task and note, then delete the old version in the same change. Never keep parallel versions.

## Code

- Add context to errors and exit nonzero with a clear message. No unwrap or expect on external input or I/O outside tests. Constant patterns and embedded files may use expect.
- Parse external data such as JSON, GLB chunks, archives and command output with explicit bounds and checked arithmetic.
- No silent fallbacks, ignored exit statuses, blind retries or fixed sleeps in place of a condition. Run external commands through process.rs, which checks status and keeps stderr.
- Own temporary files so that they are removed on every path. Write to a temporary file and rename it, so a failed run never leaves something that looks finished.
- Prefer no unsafe. Otherwise justify it in a SAFETY comment and test the behaviour it provides.
- Keep modules small with one responsibility. Add a mode to tools/dev rather than a crate. A new crate needs a different deployment target, as with the service. No speculative traits.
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
