# Project index

| Task | Read | Entry |
| --- | --- | --- |
| Game vision, scope limits and brief status | [Overview](overview.md) | Promts to be made |
| Definitions, components, identity and lookup | [Content](content.md) | core/content_registry.gd |
| First-person actions, targeting and input ownership | [Interaction](interaction.md) | gameplay/interaction/interactor.gd |
| Simulation owners, signals, traces and scheduling | [Simulation](simulation.md) | core/sim_scope.gd |
| World state, saves, migrations and checkpoints | [Persistence](persistence.md) | core/save_store.gd |
| Virtual computers, guest images and displays | [Computers](computers.md) | tools/vm, tests/vm |
| Startup, project settings, packaging | [Application](application.md) | project.godot |
| Rooms, placement, prefab search and assembly | [Environments](environments.md) | tools/layout, source_assets/suite.json |
| Asset discovery, licensing, import or export | [Assets](assets.md) | tools/assets.py |
| Live commands, logs, spatial queries and scenarios | [Developer console](console.md) | tools/debug.py |
| Gameplay scenarios, replay, performance and soak | [Testing](testing.md) | tools/play.py |
| Tests, MCP, debugging, profiling or CI | [Verification](verification.md) | tools/dev.py |

Add a row and a short note when a subsystem acquires real responsibilities. Use the same fields as the existing notes. Link shared interfaces to their owner. Keep only current facts and significant open work.
