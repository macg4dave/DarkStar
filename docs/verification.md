# Verification

- Purpose and entry — cargo dev runs [tools/dev](../tools/dev/src/main.rs), which orchestrates validation from the root. It needs Rust stable with Cargo and Godot 4.8 (GODOT_PATH or PATH). Pull Git LFS files first. .cargo/config.toml defines the alias. The first run compiles the tool.
- Contract — cargo dev MODE returns nonzero for failed checks. Search .local/MODE.log by stage, e.g. rg -n -m 5 'ERROR|failed' .local/tests.log.
- Status and open work — GitHub Actions runs only when started by hand (`ci.yml`, `release.yml`, `publish.yml`); nothing runs automatically on push or pull request. See [releases](releases.md) and [testing](testing.md).
- Decision — command-line tools are Rust and in-engine tools are GDScript, so the project needs no Python. The only exceptions run inside Blender, which offers just a Python API. docs checks this.
- Checks and decisions — choose one sufficient mode. Fixture, runtime and visual run every unit suite but not the scenarios, placement or measurement checks in test. Runtime and visual include fixture.

| Mode | Coverage |
| --- | --- |
| lint | rustfmt and Clippy for every Rust crate, with warnings denied |
| docs | Lint and offline tool tests, then agent instruction pairs and size, note links, named paths, index coverage, open work and scripts in other languages. No engine needed |
| unit NAME | Named suites only, e.g. unit simulation. Needs an earlier import |
| check TARGETS | Focused mix of unit suites, office checks (parallel), scenarios, or `--changed` from git status. Use `--only STAGE` to filter office check stages |
| syntax [PATHS] | Fast GDScript parse and type check without booting scenes |
| fast | Docs plus the command and content suites |
| import | Headless resource import |
| test | Docs, catalogue, Rust placement and deterministic demo files, then import, measurements, every unit suite including [content validation](content.md), headless scenarios and a startup smoke test |
| vm | Rust service tests, build and a headless guest boot. Windows with [images](computers.md#build-and-check) |
| functions PATHS | Lists the functions that exist, to [work with them](assets.md#work-with-what-exists). docs fails on copies, on those over 100 lines and on those nobody calls |
| package | Builds the Windows folder and zip, then starts the game and its computer from them. See [packaging](application.md#packaging) |
| release check VERSION | The version in project.godot, and notes for it in the changelog. See [releases](releases.md) |
| fixture | Blender GLB generation and headless tests/probe.tscn bounds check |
| runtime | GoPeak tree before and after Space, log markers and metrics. No images |
| visual | Explicit visual investigation of the cube only. Inspect .local/probe.png |

Not checks: script runs a single Rust file and replace applies a list of exact edits. [Never write throwaway scripts](rust.md#no-throwaway-scripts).

For an unchanged imported fixture, cargo dev probe runs just the MCP step. For actual feature checks target the affected scene instead. Use run-project, inspect-runtime-tree, node properties, inject-action or inject-key (press and release), then verify changed state and get-debug-output. Always stop-project. Run one game at a time.

Use editor for LSP 6005 and DAP 6006 with VS Code F5, run for interactive execution and profile for FPS and script profiling. Compare get-runtime-metrics under equivalent conditions. Use --gpu-profile for rendering bottlenecks.

## Starting the game

| Who | Command | Window |
| --- | --- | --- |
| The user | cargo dev office | Full screen at the full resolution of the monitor |
| AI, to look only | cargo dev office --small | 960 x 540 |
| AI, to control and capture | cargo dev debug start --window | 960 x 540 |
| AI, own script | godot --path . --windowed --resolution 960x540 --script FILE -- --small | 960 x 540 |

A small screenshot costs about a quarter of the tokens of a full one. Prefer runtime data to any picture, and headless runs when no picture is needed. Both parts of the last command matter: without --small the saved full screen setting wins. Never change full screen in controls.cfg for an AI session, because that file belongs to the user. Use 1920x1080 only for performance measurements and for detail that the small picture cannot show, then crop the picture before reading it.

## Hangs and crashes

A time limit says that something is slow, not why. Make work observable before starting it, then act on evidence.

**Start**

- Run anything longer than about a minute in the background with its output in .local/NAME.log and stdin closed. Split chains of steps so one stall cannot hide finished work.
- Print a marker as each stage starts and one final success or failure marker. Stop at the first failed stage.
- A Godot script run with --script keeps running after a script error. Make every path reach quit, including failed loads and awaited signals that may never fire. Treat SCRIPT ERROR or Parse Error in the log as a failure at once and stop that process.
- Keep the process ID. Set a limit from the expected duration as the last safety net.
- Stop your own earlier runs first, with the Godot, darkvm and QEMU processes they started. Stop a run as soon as its result no longer matters. Never stop the user's editor or game.
- Tell the user what starts and how long it should take. Report when it passes that time, before they have to ask. The user asked for this on 2026-12-20, after runs that looked hung.
- Never loop a slow check to collect results. Repeat a failure once at most, with logging or pictures that explain it. cargo dev vm takes about five minutes and its vm_room stage about one, so rerun only the stage that failed.

**Watch**

- Check for progress, not elapsed time: new log lines, growing or newly written output files, and processor time still rising.
- Investigate when nothing has changed for about twice the expected time of that stage. Do not keep waiting and do not simply raise the limit.

**Diagnose**

| Evidence | Meaning | Action |
| --- | --- | --- |
| Final marker or output present, process gone | Finished, but the command did not report back | Verify the output and carry on |
| Process gone, no final marker | Crashed | Read the end of the log and the exit code, then fix the cause |
| Process alive, error in the log | Script stopped before quit | Stop it, fix the error |
| Process alive, no processor use | Waiting on input, a lock, a port, a dialog or another Godot session | Find what it waits for |
| Process alive and busy, no output | Slow or looping | Inspect the current stage, then decide |

**Recover**

- Stop only processes you started, by ID. The user's editor and other sessions may be open.
- Check for half-written files before continuing. Resume from the last good stage.
- Never rerun the same command unchanged. After two failures of the same kind, change the approach or tell the user.
- Tell the user promptly what stalled, what was finished and what you are doing about it.

## Every failure leaves a rule

The user asked on 2026-12-20 that no failure happens twice. A bug in the game gets a test. Anything else that went wrong, such as a misleading check, a wasted run or a correction from the user, gets a rule in the same change:

1. Find the cause first. A rule about a symptom does not help.
2. Let a tool enforce it when it can, as cargo dev docs does for copies and long functions. Otherwise write one line in the note of that subsystem, or in the nearest AGENTS.md when most tasks need it.
3. Say what to do and why. Widen an existing rule before adding one, and delete a rule that a tool now enforces.

Rules from past failures that have no other home:

- Without a window, Godot keeps the first image of an ImageTexture, so get_image returns an old picture. Set VirtualMachine.texture to null and wait for a new one before saving what a guest shows.
- Read where a button is after the press that can move it. The inventory bar makes room when something is picked up.
- One failed stage must not hide the next. Run independent checks to the end and list every failure together.
- Compare with the old version once before blaming or clearing a change. Build it from git archive HEAD outside the project.
- cargo dev replace cannot build from broken Rust source. Put all edits that must agree in one plan.

## Local MCP

Codex, Claude Code and Antigravity use darkstar_godot ([GoPeak 2.4.1](https://github.com/HaD0Yun/Doyunha-Gopeak/releases/tag/v2.4.1), Bun running build/cli.js with GODOT_PATH). Claude uses compact discovery and bridge 16506, Antigravity uses compact discovery and bridge 16507, and Codex uses 6505. Enable runtime/testing via manage-tool-groups when needed. The standalone probe uses 16505 and the Windows DarkStarTools installation or the Codex stdio configuration. Keep machine paths outside Git.

Copy build/addon/godot_mcp_runtime/mcp_runtime_autoload.gd to .local/runtime.gd and set MCPRuntime="*res://.local/runtime.gd" under [autoload] in ignored override.cfg for loopback port 7777. Remove this entry to disable. Never ship this listener.

## Developer console

See [console](console.md). Test launches an isolated headless session, checks the CLI and stops it. Set GODOT_RELEASE_TEMPLATE to an x86_64 release template executable for the additional isolated release guard export.
