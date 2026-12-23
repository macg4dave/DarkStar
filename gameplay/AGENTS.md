# Gameplay

Gameplay systems are built by composing shared components and widening existing owners—never by inventing per-object interaction, raycast, drag, prompt or inventory systems.

## Modular workflow and delete-before-add

- Run `cargo dev functions gameplay` and `rg` before designing or editing. Check the shared owners in [work with what exists](../docs/assets.md#work-with-what-exists) (`ItemShape`, `InteractionAction.make`, `Interactable.make`, `TouchPart.add`, `ItemSlot`, `HeldUse`, `InteractionPointer`, `HeldItem`, `PauseScreen`).
- For interactive objects follow [Interaction](../docs/interaction.md) in order: search existing behaviours, reuse a prefab or asset, then configure actions and requirements. Add new behaviour only for genuinely unmet needs.
- For anything the player touches, holds or carries, follow the [add-interaction skill](../.agents/skills/add-interaction/SKILL.md). It holds the user's rules for names, colours, gestures and the inventory.
- Reuse the common interaction system. Never write a custom per-item input handler, prompt widget or second slot/hold mechanism. When replacing custom logic with a shared component, migrate all callers and delete the old code in the same change.
- Register new capabilities in the catalogue and validate through programmatic input.

## Structure and GDScript standards

- Put each reusable feature in gameplay/FEATURE with its typed definition and small single-responsibility scripts. Follow [GDScript standards](../docs/gdscript.md) (static typing, composition over inheritance, calls down, past-tense signals up, no cross-tree paths).
- Follow [core rules](../core/AGENTS.md) for state, events and definitions. Keep demo content in tests/ or prefabs/demo.
