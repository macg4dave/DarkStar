# Verification

- Purpose and entry — cargo dev runs [tools/dev](../tools/dev/src/main.rs), which orchestrates validation from the root. It needs Rust stable with Cargo and Godot 4.8 (GODOT_PATH or PATH). Pull Git LFS files first. .cargo/config.toml defines the alias. The first run compiles the tool.
- Contract — cargo dev MODE returns nonzero for failed checks. Search .local/MODE.log by stage, e.g. rg -n -m 5 'ERROR|failed' .local/tests.log.
- Status and open work — .github/workflows/check.yml runs test without local integrations. Manual Linux builds await a Linux preset. See [testing](testing.md) for focused suites and CI lanes.
- Decision — command-line tools are Rust and in-engine tools are GDScript, so the project needs no Python. The exceptions are tools/export.py and tools/prepare.py, because Blender only offers a Python API.
- Checks and decisions — choose one sufficient mode. Fixture, runtime and visual run every unit suite but not the scenarios, placement or measurement checks in test. Runtime and visual include fixture.

| Mode | Coverage |
| --- | --- |
| lint | rustfmt and Clippy for every Rust crate, with warnings denied |
| docs | Lint and offline tool tests, then agent instruction pairs and size, note links, named paths, index coverage and open work. No engine needed |
| unit NAME | Named suites only, e.g. unit simulation. Needs an earlier import |
| fast | Docs plus the command and content suites |
| import | Headless resource import |
| test | Docs, catalogue, Rust placement and deterministic demo files, then import, measurements, every unit suite including [content validation](content.md), headless scenarios and a startup smoke test |
| vm | Rust service tests, build and a headless guest boot. Windows with [images](computers.md#build-and-check) |
| fixture | Blender GLB generation and headless tests/probe.tscn bounds check |
| runtime | GoPeak tree before and after Space, log markers and metrics. No images |
| visual | Explicit visual investigation of the cube only. Inspect .local/probe.png |

For an unchanged imported fixture, cargo dev probe runs just the MCP step. For actual feature checks target the affected scene instead. Use run-project, inspect-runtime-tree, node properties, inject-action or inject-key (press and release), then verify changed state and get-debug-output. Always stop-project. Run one game at a time.

Use editor for LSP 6005 and DAP 6006 with VS Code F5, run for interactive execution and profile for FPS and script profiling. Compare get-runtime-metrics under equivalent conditions. Use --gpu-profile for rendering bottlenecks.

## Local MCP

Codex and Claude Code use darkstar_godot ([GoPeak 2.4.1](https://github.com/HaD0Yun/Doyunha-Gopeak/releases/tag/v2.4.1), Bun running build/cli.js with GODOT_PATH). Claude uses compact discovery and bridge 16506. Enable runtime/testing via manage-tool-groups when needed. Codex uses 6505. The standalone probe uses 16505 and the Windows DarkStarTools installation or the Codex stdio configuration. Keep machine paths outside Git.

Copy build/addon/godot_mcp_runtime/mcp_runtime_autoload.gd to .local/runtime.gd and set MCPRuntime="*res://.local/runtime.gd" under [autoload] in ignored override.cfg for loopback port 7777. Remove this entry to disable. Never ship this listener.

## Developer console

See [console](console.md). Test launches an isolated headless session, checks the CLI and stops it. Set GODOT_RELEASE_TEMPLATE to an x86_64 release template executable for the additional isolated release guard export.
