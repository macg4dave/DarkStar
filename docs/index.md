# Project index

| Task | Read | Entry | Focused check |
| --- | --- | --- | --- |
| Game vision, scope limits and brief status | [Overview](overview.md) | rooms/office/brief.md | cargo dev docs |
| Shared names for interactions, UI, props and processes | [Glossary](glossary.md) | docs/glossary.md | cargo dev docs |
| Definitions, components, identity and lookup | [Content](content.md) | core/content_registry.gd | cargo dev unit content |
| First-person actions, targeting, key map and settings menu | [Interaction](interaction.md) | gameplay/interaction/interactor.gd | cargo dev unit interaction, cargo dev play run interaction |
| Physical object simulation, Jolt tuning, CoACD, XPBD paper/cables | [Physics](physics.md) | gameplay/physics/material_spec.gd | godot_console --headless --fixed-fps 120 --script tests/ui/physics_deep.gd |
| Scripted conversations in text pop-ups | [Dialogue](dialogue.md) | gameplay/dialogue/dialogue_popup.gd | cargo dev unit dialogue |
| Simulation owners, signals, traces and scheduling | [Simulation](simulation.md) | core/sim_scope.gd | cargo dev unit simulation |
| World state, saves, migrations and checkpoints | [Persistence](persistence.md) | core/save_store.gd | cargo dev unit persistence |
| Virtual computers, guest images and displays | [Computers](computers.md) | tools/vm, tests/vm | cargo dev vm, or cargo dev image NAME for one image |
| YellowWire, the made-up file-sharing program in the computer | [YellowWire](../tools/vm/yellowwire/README.md) | tools/vm/yellowwire | cargo dev image yellowwire |
| Startup, project settings, packaging | [Application](application.md) | project.godot | cargo dev test |
| Versions, betas, releases, GitHub Actions and issues | [Releases](releases.md) | .github/workflows/release.yml | cargo dev release check VERSION |
| The office room, our canonical demo and interaction testbed | [Office progress](../rooms/office/progress.md) | rooms/office | cargo dev unit home_office, or the one that fits in [office progress](../rooms/office/progress.md) |
| Rooms, placement, prefab search and assembly | [Environments](environments.md) | tools/layout, source_assets/suite.json | cargo dev layout check source_assets/suite.json, cargo dev unit suite |
| Model and code repositories, licensing, import or export | [Assets](assets.md) · [Repository shortlist](assets.md#repository-shortlist) | tools/dev/src/assets.rs | cargo dev import |
| Live commands, logs, spatial queries and scenarios | [Developer console](console.md) | tools/dev/src/debug.rs | cargo dev unit commands |
| Gameplay scenarios, replay, performance and soak | [Testing](testing.md) | tools/dev/src/play.rs | cargo dev play run NAME |
| GDScript standards, typing and structure | [GDScript](gdscript.md) | project.godot | cargo dev unit NAME |
| Rust standards, language choice and dependencies | [Rust](rust.md) | tools/dev/src/process.rs | cargo dev lint |
| Tests, MCP, debugging, profiling or CI | [Verification](verification.md) | tools/dev/src/main.rs | cargo dev docs |

Run checks from the root, e.g. cargo dev unit content. cargo dev help lists every mode.

Add a row and a short note when a subsystem acquires real responsibilities. Each note covers purpose and owner, entry points, interfaces and dependencies, status and open work, checks, and decisions. Run cargo dev docs after editing notes or instructions. Link shared interfaces to their owner. Keep only current facts and significant open work.
