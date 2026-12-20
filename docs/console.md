# Developer console

**Entry** — run cargo dev import once after checkout. From the root, prefix these commands with cargo dev debug. Start is headless by default. Use start --window, a [small window](verification.md#starting-the-game), for F10, Tab completion and arrow history. Commands use space-separated arguments, lowercase booleans and comma-separated vectors. The window remains responsive during pause.

| Command | Purpose |
| --- | --- |
| start | Launch dedicated debug process at Main |
| help space / help overlap | Search descriptions or get one schema. ? aliases help |
| scene office / status | Start opens the [office](interaction.md). Other choices are home (same office), vm (office with test stations), lab, suite, main (empty reset) and reload |
| find Mesh 0 | Search path, ID, class, script and groups, 16 rows from offset. ls aliases find |
| spawn box probe | Create a temporary entity. See help spawn for allowed prefabs |
| transform probe position 0,2,0 | Change local position. Rotation uses degrees |
| inspect probe position | Select one field. Try resources, children, signals or a scalar property |
| overlap 0,0,0 1,1,1 | Check a proposed world box against physics bodies and areas |
| ray -2,0,0 2,0,0 | Test line of sight against bodies. Use bounds for visual extents |
| overlay bounds true | Project bounds, ids or last ray independently. Requires a camera |
| input ui_accept press | Hold an InputMap action until release or reset |
| pause / step / pause false | Advance a paused scene by one physics tick |
| logs 0 error commands 5 | Use returned cursor next time. Quote * for any level or system |
| metrics / sample 2 | Snapshot or CLI mean over two seconds |
| reset | Remove temporary instances, release simulated actions and resume normal speed |
| scenario placement | Run the seeded JSON example and return to Main |
| stop | Quit the debug process |

**Workflow** — narrow help by subsystem before querying. Use paths from find or stable entity_id metadata. Avoid complete trees. Inspect selected fields and new errors after changes. Logs retain 256 entries, coalesce adjacent duplicates and return up to 32 per page. Compare oldest with your cursor for gaps. Use capture only for a visual question in a graphical session. It replaces .local/debug.png. For script timing use [the profiler](verification.md). Frame interval is wall time between process callbacks. Rendering monitors are omitted headlessly.

**Scenarios** — See [testing](testing.md) for isolated execution and failure replay. copy tests/dev/scenarios/placement.json. Use run arrays of strings with optional field and JSON expect. Add timeout in seconds to repeat a read-only check up to 30 seconds. CLI wait paused true 2 status uses the same check. Prefer one scenario to repeated polling. Sessions must have no held actions or temporary entities before scenario execution. Scene changes discard current runtime state. Cleanup runs on assertion failures too. Seed controls the dedicated scenario RNG. Input.action_press exercises action polling, without generating physical input events. Use mapped actions for gameplay tests and transform or look only for setup. The home scene has the [player](interaction.md). view NAME switches to one of its fixed review cameras and view Eyes returns.

**Status and open work** — console, CLI and scenarios share one registry covered by the live_session test in tools/dev/src/debug.rs and tests/test_commands.gd. Open: commands exist only for systems already built, so add a provider with each new subsystem.

**Ownership** — tests/dev/launch.gd selects a development-only SceneTree. host.gd dispatches console and loopback requests during physics processing. DevCommands.register accepts name, description, positional fields, result description, subsystem, mutation flag, callable and restriction text. Fields are [name, type, optional default string]. Types are text, bool, nonnegative int, vec3 or pipe-separated choices. Handlers enforce domain restrictions and return data or DevCommands.fail. Register explicit event handlers instead of arbitrary method calls. Attach providers in host.gd alongside controls, world and spatial. Keep providers alive for the session. Publish numeric subsystem measurements with Performance.add_custom_monitor and remove them at teardown.

**Decision** — [LimboConsole](https://github.com/limbonaut/limbo_console) covers interactive commands, [GdUnit4](https://github.com/godot-gdunit-labs/gdUnit4) covers testing and [GoPeak](https://github.com/HaD0Yun/Doyunha-Gopeak) remains available for editor and debugger operations. Native controls, Logger, physics APIs and the existing runner avoid another plugin lifecycle, command parser dependency and test framework. One registry provides validated results for both clients. Loopback TCP works with Godot and the Rust client on Windows and Linux without platform-specific pipe adapters.

**Boundary** — only the dedicated launcher creates this listener. Keep tests and override.cfg out of exports. A random port and per-session secret in ignored .local/debug.json authorize a single local client at a time. Keep that file private. This assumes a trusted local account. Requests are token-prefixed JSON string arrays limited to 4 KiB and 1.5 seconds for receipt. Responses are bounded to 48 KiB. No eval or arbitrary file paths. Save commands write only under user://dev_saves. The optional local MCP autoload has separate settings. Normal startup has no console. Run cargo dev test for coverage and see [release verification](verification.md).

See [Persistence](persistence.md#choices-and-checks) for disposable save commands, room scenarios and SAVE_PROFILE measurements.

Use help sim for the isolated [simulation and chain filters](simulation.md#inspection-and-verification).
