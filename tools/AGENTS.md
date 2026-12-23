# Tooling

All command-line tooling, validation, automation and bulk edits live in Rust under `tools/dev` (plus `tools/layout` and `tools/vm`). Never build a second script, wrapper or parallel mode for a job an existing mode already owns.

## Modular Rust workflow and delete-before-add

- Before writing tool code, run `cargo dev functions tools/dev/src` (or the target crate) and `rg` for existing helpers (`tools/dev/src/process.rs`, `tools/dev/src/package.rs`, `tools/vm/src/machine.rs`).
- Widen an existing `cargo dev` mode or shared helper before adding a new module or `Mode` variant. Never create a standalone script or a new crate unless a separate deployment target requires it.
- [Never write a throwaway script](../docs/rust.md#no-throwaway-scripts). Use `cargo dev replace` for bulk edits.
- When replacing a tool path, mode or helper, update all callers, workflows and notes, then delete the old implementation in the same change.
- Follow [Rust standards](../docs/rust.md): single-responsibility modules, `anyhow` context, bounded parsing, no `unwrap`/`expect` on external I/O, atomic temp-file writes and `cargo dev lint` after edits.

## Language boundaries and CI contract

- Tools that need Godot engine APIs are typed GDScript ([GDScript standards](../docs/gdscript.md)). Only tools/export.py and tools/prepare.py are Python, because Blender requires it; widen them rather than adding new Python files.
- Keep `test` usable on clean Linux CI without Blender, local MCP or user settings.
- Propagate tool errors and missing completion markers. Save full logs locally and print bounded diagnostics. Verify failure paths when changing checks. Document new modes in [verification](../docs/verification.md).
- Keep graphics and capture opt-in. Stop only processes started by the tool. See [verification](../docs/verification.md) or [assets](../docs/assets.md) for the relevant contract.
