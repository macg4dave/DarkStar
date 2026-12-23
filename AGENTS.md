# DarkStar

First-person 3D espionage RPG in Godot 4.8 with real virtual computers and a persistent, event-driven world. Read the [overview](docs/overview.md) for vision, scope limits and status before starting a feature. Do not invent story, characters, organisations or missions.

## Context

- Use [the index](docs/index.md) to select only the subsystem notes the task needs, and [the glossary](docs/glossary.md) for the shared names of interactions, UI modes, props and processes. Read the AGENTS.md in each directory you change, since not every agent loads it automatically.
- Search definitions and references with rg, then read narrow ranges. Do not reread unchanged files or notes.
- Filter logs and command output to the failure. Avoid complete scene trees and whole log files.
- Keep replies and notes short and factual. Omit routine narration, session histories and anything Git already records.

## Modular System Mode (Required Before and After Every Edit)

Always work by evolving existing modular systems, never by inventing a second or third parallel way to do the same job. Follow this exact sequence on every task:

1. **Inventory existing code first.** Before designing or writing any code, run `cargo dev functions PATHS` on the files and folders you will touch, then `rg` across the repository for related types, helpers and callers. Check the shared owners table in [work with what exists](docs/assets.md#work-with-what-exists). Read the existing owner and its callers before proposing changes.
2. **Follow the strict reuse order.** Choose the first option that fits:
   - Reuse an existing function, component, scene or owner as-is.
   - Widen or parameterise an existing owner cleanly so one implementation serves both old and new callers.
   - Merge duplicate or overlapping implementations into a single shared owner.
   - Extract a cohesive, single-responsibility module or child scene only when an existing file genuinely gains a second reason to change.
   - Write a new function or module only as a last resort. When you do, state in your reply which existing functions or owners you inspected and why they could not be reused or widened.
3. **One canonical system per responsibility.** Never build a parallel helper, alternate pipeline, duplicate state machine, wrapper layer or per-feature copy of an existing mechanism. If a bug exists in copied or scattered code, consolidate the copies into the owning module and fix the root cause once.
4. **Delete and replace before adding.** When changing how a system works, port every caller, scene and test to the updated owner, then delete the old implementation, dead branches and unused helpers in the same change. Never leave old and new paths side by side or keep compatibility shims that hide the old design.
5. **Audit your own diff.** Before running final checks or reporting done, inspect `git diff` for every added function, file and branch. Verify that no existing owner could have handled it, no parallel system was introduced and no dead code remains. A bug fix that only adds lines needs a clear reason.

## Work and Language Standards

- Work autonomously within scope. Check Git status, preserve unrelated changes and ask only for missing decisions or access. Publish or open issues only with approval.
- Trace the execution path, reproduce the issue and fix the root cause narrowly. No workarounds or compatibility layers that hide it.
- Look before you make. Search our project, then Godot 4.8, then online for free open-source work. Use the best and improve it for us. Follow [find before making](docs/assets.md#find-before-making).
- Update the affected note when behaviour, interfaces, status or decisions change.

### Language Development Methods

- **GDScript (Godot 4.8)** — game code and tools needing engine APIs. Follow [GDScript standards](docs/gdscript.md). Use strict static typing everywhere (variables, parameters, returns, signals, typed collections). Prefer small composed scenes and child components over inheritance or monolithic scripts. Keep one responsibility per script: calls down to children, past-tense signals up to parents, no cross-tree paths. Use `Resource` for data/definitions, `RefCounted` for pure logic and `Node` only for tree, physics or frame behaviour. Avoid autoloads; keep state in its authoritative owner. Confirm Godot 4.8 APIs before writing.
- **Rust** — services, CLI tools, validation, automation and bulk edits. Follow [Rust standards](docs/rust.md). Add or widen a small single-responsibility module and `Mode` inside `tools/dev` instead of creating standalone scripts or new crates. [Never write throwaway scripts](docs/rust.md#no-throwaway-scripts); use `cargo dev replace` for bulk edits. Add `anyhow` error context, use checked/bounded parsing, avoid `unwrap`/`expect` on external I/O, write atomically via temp files and avoid speculative traits. Run `cargo dev lint` after Rust edits.
- **Python (Blender only)** — strictly limited to the four Blender scripts (`tools/export.py`, `tools/prepare.py`, `source_assets/office/foliage.py`, `source_assets/office/models.py`). Reuse and widen shared helpers inside those files; never create new Python scripts or use Python outside Blender. Add no other languages without approval.

## Verification & Test-Based Coding (Required Norm)

- **Test-based coding is the norm for every feature, subsystem, physics change, and bug fix** — not only bug fixes. Before or alongside writing production code, write automated tests covering positive, negative, and boundary cases (pure Rust `#[test]` for Rust logic, headless Godot suites for engine/physics behaviour). Every new crate or test suite must be wired into `cargo dev docs` / `cargo dev test` in the same change so nothing is orphaned.
- Use the cheapest decisive check: unit test / source, then a focused suite, then a scenario, then live console or MCP queries of properties, input and metrics. The index lists the check for each subsystem.
- Write a [failing test](tests/AGENTS.md) for every bug and every new behaviour, and a [rule](docs/verification.md#every-failure-leaves-a-rule) for every other failure.
- Test once. Finish related edits, then run only the check that covers them. Never repeat a passed check unless later edits could break it. Measure performance only when affected.
- Reserve cargo dev test for broad changes.
- Never leave old test runs going. Log long work, say how long it takes and repeat it once at most. Follow [hangs and crashes](docs/verification.md#hangs-and-crashes).
- Capture screenshots only for visual defects, significant appearance changes or questions code and runtime data cannot resolve.
- Start the game small: cargo dev office --small, or cargo dev debug start --window to control it. Full screen is for the user. See [starting the game](docs/verification.md#starting-the-game).

## Before you start on

- Office gameplay, visuals and clipping: follow [rooms/office/AGENTS.md](rooms/office/AGENTS.md).
- A feature brief, listed in [the overview](docs/overview.md#briefs): use the [implement-brief skill](.agents/skills/implement-brief/SKILL.md). Briefs are user-owned. Do not edit them unless asked.
- Rooms, props or assets: run cargo dev layout find TERM, then follow [source_assets/AGENTS.md](source_assets/AGENTS.md).
- Interactive objects, inventory or gameplay: follow [gameplay/AGENTS.md](gameplay/AGENTS.md).
- Game state, saves, events or definitions: follow [core/AGENTS.md](core/AGENTS.md).
- Virtual computers: follow [Computers](docs/computers.md). Treat every guest as untrusted and preserve its isolation.
