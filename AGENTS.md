# DarkStar

First-person 3D espionage RPG in Godot 4.8 with real virtual computers and a persistent, event-driven world. Read the [overview](docs/overview.md) for vision, scope limits and brief status before starting a feature. Do not invent story, characters, organisations or missions.

To work on a file from "Promts to be made", use the [implement-brief skill](.agents/skills/implement-brief/SKILL.md). Treat briefs as user-owned and do not edit them unless asked.

- For environments run `python tools/dev.py layout find TERM` first. Search [prefabs](docs/environments.md), search local assets, assemble or adapt components, then [discover and register](docs/assets.md) compatible open assets with verified rights. Create originals only as a last resort. Inspect transforms, bounds, routes and metrics before images.
- Prefer free open-source tools. Before building a major system, compare native features and established open implementations for compatibility, maintenance, licensing, performance and code quality. Record significant decisions in the owning note.

- Work autonomously within scope. Check Git status, preserve unrelated changes and ask only for missing decisions or access. Do not publish without approval.
- Use [the index](docs/index.md) to select only relevant subsystem notes. Check local AGENTS.md in affected directories. Search definitions and references with rg, read narrow ranges and trace execution before editing. Skip unchanged context.
- Fix root causes. Reuse existing components. Prefer small composed scenes, native Godot 4.8 APIs and typed GDScript with explicit signatures. Use snake_case paths and functions, PascalCase types and nodes, CONSTANT_CASE constants. Avoid speculative abstractions and dependencies.
- Verify the intended outcome and likely regressions with the cheapest decisive check. Use [gameplay checks](docs/testing.md) for affected suites and scenarios. Reserve python tools/dev.py test for broad changes and integration. Use focused logs, debugger, MCP trees, properties, input assertions and metrics for runtime questions. Filter failures and avoid repeating equivalent checks.
- Capture and inspect screenshots only for visual defects, significant appearance changes or questions code and runtime data cannot resolve.
- Update affected notes for meaningful changes to behavior, interfaces or decisions. Keep summaries short. Omit session histories and routine narration.
- For definitions, components or persistent identity, follow [Content](docs/content.md). Query with python tools/dev.py content find TERM. Keep demo definitions in tests/content/.
- For live debugging use the [console](docs/console.md). Search help TERM, inspect individual fields and filter logs by cursor. Batch repeatable work into bounded scenarios with assertions. Avoid continuous polling, repeated unchanged checks and routine captures.
- For gameplay changes trace the affected implementation and tests, reproduce the issue, identify the cause, fix it narrowly, run the cheapest relevant check and integrated scenario, add regression coverage and resolve failures. Continue independent work during long runs.

## Interactive objects

Follow [Interaction](docs/interaction.md) in order. Search existing behaviours, reuse a prefab or asset, then configure actions and requirements. Add behaviour only for unmet needs. Register capabilities in the catalogue, validate through programmatic input and add regression tests where needed. Reuse the common interaction system.

Classify new gameplay state as persistent, transient or derived. Follow [Persistence](docs/persistence.md) for identities, schema migrations, checkpoints and restore tests.

Before simulation changes identify the authoritative owner and existing commands, queries and signals in [Simulation](docs/simulation.md). Reuse those interfaces, update the index and test rejection, correlated outcomes and restore.

For virtual computers follow [Computers](docs/computers.md). Treat every guest as untrusted and preserve its isolation.
