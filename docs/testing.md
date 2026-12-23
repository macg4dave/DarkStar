# Automated gameplay checks

**Workflow** — trace the changed feature and nearby tests, reproduce before editing, establish the cause and fix narrowly. Run focused checks followed by relevant integrated scenarios. Add a regression for uncovered behaviour and confirm it catches the defect. Investigate failures before rerunning. Keep useful source work moving during extended runs.

Run from the root after cargo dev import on a clean checkout. See [verification](verification.md) for prerequisites. Exit zero means success. Prefer the smallest relevant scope.

| Command | Coverage |
| --- | --- |
| cargo dev play list | Discover suites, scenario scenes and graphical requirements |
| cargo dev fast | Docs, command and resource checks without game startup |
| cargo dev syntax [PATHS] | Fast GDScript parse and static-type check without booting scenes |
| cargo dev check --changed | Auto-select only checks affected by git status (skips unchanged Rust crates) |
| cargo dev check NAME --only STAGE | Run one office check (with automatic `--fixed-fps 60`) or unit/play target, optionally filtered to one stage |
| cargo dev unit suite | Collider clearance, connected rooms and a blocked doorway. Accepts multiple suite names |
| cargo dev play run interaction | [Room actions](interaction.md). Use interaction_limits for occlusion, screen input and scaling |
| cargo dev play run input | Isolated input transitions. Other names include spatial and placement |
| cargo dev play run | All headless scenarios. Add --window to run every scenario in a small window |
| cargo dev test | Full routine checks including integration |
| cargo dev play replay | Execute the last saved failing plan |
| cargo dev play random --seed 111 --count 20 | Generate bounded rotations, placements and input sequences |
| cargo dev play baseline | Record a known-good local spatial run before changes |
| cargo dev play perf | Compare against that baseline on the same machine, engine and display |
| cargo dev play soak --count 300 --seconds 600 | Reload scenes and compare retained resources and timings |

**Ownership** — tests/run.gd loads synchronous test_NAME.gd suites. Use tests/test_content.gd for typed definitions and isolated components. tests/dev/lab.tscn observes real action polling during physics updates. tools/dev/src/play.rs owns process lifetime and reporting. tools/dev/src/debug.rs executes the same scenario plans in the [console](console.md). [GUT](https://github.com/bitwes/Gut) and [GdUnit4](https://github.com/godot-gdunit-labs/gdUnit4) offer Godot unit testing and discovery. The existing synchronous runner and cargo test already cover those needs across 4.8 and CI. Reusing them avoids addon maintenance and a second runtime control protocol.

**Status and open work** — unit suites, scenarios, random exploration, replay, baseline comparison and soak all run. Open: no versioned resource budgets, and the full [computer check](computers.md#build-and-check) runs only on a local machine with images.

## Author a regression

Copy tests/dev/scenarios/input.json or spatial.json. Give the plan an allowlisted scene, integer seed, timeout in seconds (default 20, maximum 120) and up to 128 steps. Use graphics true for rendering. The common setup loads the scene and seeds the scenario RNG. Spawn and configure temporary entities with run arrays. Exercise the actual feature through mapped inputs or explicit feature commands. Verify independently observable effects before and after each transition.

- A query step uses expect, optional dotted field including list indices, and op eq, contains, ge, le or near. Use near with an explicit tolerance for numbers and three-element arrays against Godot vector strings. Use a step timeout up to 30 seconds to wait on a read-only query. A command already in flight has its own socket timeout.
- Use find for absence, inspect for flags, resources and animation, ray and overlap for geometry, and counters connected to signals for events. Exact path clearance cannot establish that a future player can walk a route. Add a realistic input scenario alongside each feature's unit tests. Keep save, VM and network fixtures disposable and game-owned.
- Each run launches a dedicated session. Each plan releases simulated actions, removes temporary nodes and reloads Main even on assertion failure. The same process is reused within a batch to expose leaks. Avoid concurrent runs sharing .local files. Use separate workspaces for independent jobs.
- Read .local/play.json first. .local/failure.json contains the plan, seed, command, engine and diagnostics for replay. Use --window for graphical replay. For aggregate failures repeat the original command with its baseline or count. Preserve useful failing steps as a short named regression. Physics and scheduling can vary despite seeded generation.

## Measurements and CI

Timing is in seconds except fields ending in ms. Load round trips include console transport and scene readiness. Performance compares five median samples after two warmups. See regressions() for noise floors and growth limits. Soak compares early and late five-cycle medians after cleanup and writes .local/progress.json every 25 cycles. Investigate sustained changes with Godot's profiler.

GitHub runs the full checks, seeded exploration, soak and Windows service checks only when a [release](releases.md) is started. A first import can take more than ten minutes there. Use a retained local baseline for cross-revision comparisons. Read the lane's uploaded JSON and logs on failure. No screenshots are automatic. For a future pinned renderer and reference image, Godot Image.compute_image_metrics can flag pixel changes for review. Neither pixel differences nor draw counts establish subjective quality.

See [Persistence](persistence.md#choices-and-checks) for disposable save commands and SAVE_PROFILE measurements.

See [simulation checks](simulation.md#inspection-and-verification) for scheduled work, event chains and SIM_PROFILE.
