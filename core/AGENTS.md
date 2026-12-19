# Core

- Before simulation changes identify the authoritative owner and its commands, queries and signals in [Simulation](../docs/simulation.md). Reuse them, update its interface index and test rejection, correlated outcomes and restore.
- Classify new state as persistent, transient or derived. Follow [Persistence](../docs/persistence.md) for identities, schema migrations, checkpoints and restore tests.
- For definitions, components or persistent identity follow [Content](../docs/content.md). Query with python tools/dev.py content find TERM. Keep demo definitions in tests/content/.
- Core must not depend on gameplay, ui or tests.
