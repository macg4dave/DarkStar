# Gameplay

- For interactive objects follow [Interaction](../docs/interaction.md) in order. Search existing behaviours, reuse a prefab or asset, then configure actions and requirements. Add behaviour only for unmet needs.
- For anything the player touches, holds or carries, follow the [add-interaction skill](../.agents/skills/add-interaction/SKILL.md). It holds the user's rules for names, colours, gestures and the inventory.
- Reuse the common interaction system. Register new capabilities in the catalogue and validate through programmatic input.
- Put each feature in gameplay/FEATURE with its typed definition. Follow [core rules](../core/AGENTS.md) for state, events and definitions.
- Keep demo content in tests/ or prefabs/demo.
