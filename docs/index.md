# Project index

| Task | Read | Entry | Focused check |
| --- | --- | --- | --- |
| Game vision, scope limits and brief status | [Overview](overview.md) | Promts to be made | dev.py docs |
| Definitions, components, identity and lookup | [Content](content.md) | core/content_registry.gd | dev.py unit content |
| First-person actions, targeting and input ownership | [Interaction](interaction.md) | gameplay/interaction/interactor.gd | dev.py unit interaction, play.py run interaction |
| Simulation owners, signals, traces and scheduling | [Simulation](simulation.md) | core/sim_scope.gd | dev.py unit simulation, play.py run simulation |
| World state, saves, migrations and checkpoints | [Persistence](persistence.md) | core/save_store.gd | dev.py unit persistence, play.py run persistence |
| Virtual computers, guest images and displays | [Computers](computers.md) | tools/vm, tests/vm | [Manual office check](computers.md#build-and-check) |
| Startup, project settings, packaging | [Application](application.md) | project.godot | dev.py test |
| Rooms, placement, prefab search and assembly | [Environments](environments.md) | tools/layout, source_assets/suite.json | dev.py layout check source_assets/suite.json, dev.py unit suite |
| Asset discovery, licensing, import or export | [Assets](assets.md) | tools/assets.py | dev.py import |
| Live commands, logs, spatial queries and scenarios | [Developer console](console.md) | tools/debug.py | dev.py unit commands |
| Gameplay scenarios, replay, performance and soak | [Testing](testing.md) | tools/play.py | play.py run NAME |
| Tests, MCP, debugging, profiling or CI | [Verification](verification.md) | tools/dev.py | dev.py docs |

Run checks from the root with the tools/ prefix, e.g. python tools/dev.py unit content.

Add a row and a short note when a subsystem acquires real responsibilities. Each note covers purpose and owner, entry points, interfaces and dependencies, status and open work, checks, and decisions. Run python tools/dev.py docs after editing notes or instructions. Link shared interfaces to their owner. Keep only current facts and significant open work.
