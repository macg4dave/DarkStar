@AGENTS.md

Use the shared [prefab workflow](docs/environments.md) before [external discovery](docs/assets.md). Query only the relevant entries.
For typed variants, see the [content workflow](docs/content.md) and inspect the template with python tools/dev.py content --demo show beta.
Use [console commands](docs/console.md) for targeted runtime queries. Prefer bounded waits, incremental filtered diagnostics and scenario assertions.
Follow the [gameplay testing workflow](docs/testing.md) from reproduction through targeted regression checks. Run long checks alongside independent work.

## Interactive objects

Follow [Interaction](docs/interaction.md) in order. Search existing behaviours, reuse a prefab or asset, then configure actions and requirements. Add behaviour only for unmet needs. Register capabilities in the catalogue, validate through programmatic input and add regression tests where needed. Reuse the common interaction system.

Classify new gameplay state as persistent, transient or derived. Follow [Persistence](docs/persistence.md) for identities, schema migrations, checkpoints and restore tests.

Use the [simulation interface index](docs/simulation.md) and its scoped tracing workflow for cross-system changes.
