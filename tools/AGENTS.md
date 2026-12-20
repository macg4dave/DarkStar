# Tooling

- Command-line tools are modes of the Rust program in tools/dev, run from the root as cargo dev MODE. Add a module and a Mode variant there instead of a new script or crate. Tools that need engine APIs are GDScript. Only export.py and prepare.py are Python, because Blender requires it. Use cargo dev script and cargo dev replace for [one-off work](../docs/rust.md#one-off-scripts).
- Keep test usable on clean Linux CI without Blender, local MCP or user settings.
- Propagate tool errors and missing completion markers. Save full logs locally and print bounded diagnostics. Verify failure paths when changing checks. Document new modes in [verification](../docs/verification.md).
- Keep graphics and capture opt-in. Stop only processes started by the tool. See [verification](../docs/verification.md) or [assets](../docs/assets.md) for the relevant contract.
