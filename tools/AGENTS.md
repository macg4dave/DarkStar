# Tooling

- Run from the repository root using Python 3.11+ and the standard library. Keep test usable on clean Linux CI without Blender, local MCP or user settings.
- Propagate tool errors and missing completion markers. Save full logs locally and print bounded diagnostics. Verify failure paths when changing checks. Add new dev.py modes to MODES and [verification](../docs/verification.md).
- Keep graphics and capture opt-in. Stop only processes started by the tool. See [verification](../docs/verification.md) or [assets](../docs/assets.md) for the relevant contract.
