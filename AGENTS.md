# DarkStar

First-person 3D espionage RPG in Godot 4.8 with real virtual computers and a persistent, event-driven world. Read the [overview](docs/overview.md) for vision, scope limits and status before starting a feature. Do not invent story, characters, organisations or missions.

## Context

- Use [the index](docs/index.md) to select only the subsystem notes the task needs. Read the AGENTS.md in each directory you change, since not every agent loads it automatically.
- Search definitions and references with rg, then read narrow ranges. Do not reread unchanged files or notes.
- Filter logs and command output to the failure. Avoid complete scene trees and whole log files.
- Keep replies and notes short and factual. Omit routine narration, session histories and anything Git already records.

## Work

- Work autonomously within scope. Check Git status, preserve unrelated changes and ask only for missing decisions or access. Publish or open issues only with approval.
- Trace the execution path, reproduce the issue and fix the root cause narrowly. No workarounds or compatibility layers that hide it.
- Write GDScript for the game and tools that need engine APIs, and Rust for everything else and bulk edits. [Never write throwaway scripts](docs/rust.md#no-throwaway-scripts). Python is only for code inside Blender. Follow the [Rust standards](docs/rust.md). Add no other languages without approval.
- Follow the [GDScript standards](docs/gdscript.md) for every script. Prefer small composed scenes and native Godot 4.8 APIs. Avoid speculative abstractions and dependencies.
- Add to what exists, or delete. Before writing code, list the functions in the files and folder you will touch. Use, widen, merge or remove them. No helper per problem. Follow [work with what exists](docs/assets.md#work-with-what-exists).
- Look before you make. Search our project, then Godot 4.8, then online for free open-source work. Use the best and improve it for us. Follow [find before making](docs/assets.md#find-before-making).
- Update the affected note when behaviour, interfaces, status or decisions change.

## Verification

- Use the cheapest decisive check: source, then a focused suite, then a scenario, then live console or MCP queries of properties, input and metrics. The index lists the check for each subsystem.
- Write a [failing test](tests/AGENTS.md) for every bug and a [rule](docs/verification.md#every-failure-leaves-a-rule) for every other failure.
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
