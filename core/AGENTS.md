# Core

Core holds authoritative simulation owners, persistence, definitions and shared registries. Every change here must preserve single ownership and modular boundaries.

## Modular workflow and delete-before-add

- Run `cargo dev functions core` and `rg` before writing code. Identify the existing authoritative owner, command, query or registry method in [Simulation](../docs/simulation.md) and [Content](../docs/content.md) and widen it instead of creating a parallel manager, helper or state store.
- Never keep two representations of the same state or two lookup paths for the same definition. When changing a schema, command or query, update every caller and test, then delete the superseded field, helper or branch in the same change.
- Keep state classification explicit: persistent, transient or derived. Follow [Persistence](../docs/persistence.md) for identities, schema migrations, checkpoints and restore tests.
- Query existing definitions with `cargo dev content find TERM`. Keep demo definitions in tests/content/.

## GDScript standards for core

- Follow [GDScript standards](../docs/gdscript.md): static typing everywhere, typed collections and explicit conversion at save/parse boundaries.
- Use `Resource` for definitions and schemas, `RefCounted` for pure logic and state models, and `Node` only when scene-tree lifecycle is required.
- Core must not depend on gameplay, ui or tests. Test rejection, correlated outcomes and restore for every simulation change, and update the interface index in [Simulation](../docs/simulation.md).
