# First-person interaction

**Owner** — gameplay/interaction/interactor.gd runs on a Camera3D. The production entry remains empty. Open tests/interaction/room.tscn or use cargo dev debug start --window followed by cargo dev debug scene room. Right-drag to look, WASD to walk, Q to cycle, E to use or place, R to rotate and Escape to cancel. Release E to finish a hold. E finishes reading. Escape leaves a screen. Bindings live in Project Settings.

## Authoring contract

1. Search rg --files gameplay/interaction and cargo dev content --demo find interaction. Search production definitions without --demo.
2. Run cargo dev layout find TERM. Attach a visual prefab and CollisionShape3D to a PhysicsBody3D. Keep the imported model unchanged.
3. Add a Node3D named Interactable with interactable.gd directly under the body. Supply a durable unique entity_id, definition_id for the owning template, title, reach, plain initial state and ordered InteractionAction resources. Use the [content workflow](content.md). For example open.tres requires open and locked both false. Missing fields do not match. Marker3D entries select the nearest named point to the visible hit. Empty action.point matches all points. Use separate bodies for independently obstructed parts.
4. Reuse StateMotion on a sibling Node for a relative pivot rotation, slide or dial. Configure the field, travel, pivot and radians. Use CarryBody with a centered convex collider for small props. Optional socket_group names compatible static Marker3D anchors within snap_radius. Only add new behaviour for missing functionality.
5. Register behaviour capabilities in source_assets/catalogue.json and tag definitions. Run cargo dev assets check and confirm discovery.
6. Validate with the [console](console.md) and add regression coverage for new behaviour and failures. See [testing](testing.md).

## Integration

Set camera collision exclusions via player.probe.exclude and include solid occluders in mask. Five bounded rays use center depth as a limit, favor direct hits and give the previous target a small distance bias. Queries run on the physics tick. Only the target evaluates actions. Passive items do no work per frame.

Assign Interactor.policy a pure callable taking the item and action. Return a Dictionary with reason (empty permits), optional seconds and optional complete for focus or modal. Include permission classification, effectiveness or outcome data for listeners. Nonempty requirements fail closed without a policy. Use when for visible state conditions and policy for actor skills, equipment, ownership and access. Rechecked during use. Call cancel for external interruption or set suspended while another system owns control.

Listen to acquired and lifecycle for targeting and request results. Interactable.activity supplies start, updates and end for presentation. changed receives committed action and decision for effects, audio and downstream events. Only completion merges changes. Physical motion persists on release or cancellation. Use snapshot and restore on the owning body before entering the tree. Resolve IDs and validate the template with the spawning owner. Use [Persistence](persistence.md) for region capture and restoration.

Focus and modal own viewport events and restore mouse mode and FOV. Gate gameplay polling on captured because Godot Input retains global key state. Connect routed to the selected screen adapter. Mouse positions scale from the full viewport to surface_size. The room uses an event readout and a camera zoom. [Computers](computers.md) routes the same signals to a real guest display. F10 remains reserved for development.

## Verification

Prefix runtime commands with cargo dev debug. Use find interactable, aim drawer, item drawer, interaction, input interact press, input interact release, input interaction_cancel press and release, rays true and metrics. Aim only turns the room camera. The query shows the target, action decisions, last six stages, owner, ray count and microseconds. Inspect item for state and point coordinates.

Run cargo dev unit interaction, cargo dev play run interaction and cargo dev play run interaction_limits. The last scenario exercises occlusion, range, focus loss, mapped pointer and keyboard events and 100 then 1,000 extra bodies. interaction/us is a per-tick observation, not a benchmark threshold.

**Status and open work** — targeting, staged actions, carrying and state motion work in test scenes. Open: the production player in gameplay/player walks, looks and crouches but does not carry the Interactor yet, no production scene uses these features, and no inventory, skill or access system supplies a policy.

**Decisions and limits** — The player is a small native CharacterBody3D. The open-source controllers found, such as [Brackeys](https://github.com/Brackeys/brackeys-proto-controller) (CC0) and [Quality First Person Controller](https://github.com/ColormaticStudios/quality-godot-first-person-2) (MIT), were judged from their listings only, and a quiet indoor walk needs little code. [snddude](https://github.com/snddude/godot-interaction_system) uses a ray and signals. [MASSHUU12](https://github.com/MASSHUU12/godot-interaction-system) is archived. Both are MIT. The native Godot 4.8 implementation keeps that simple component pattern and integrates typed content, input ownership and physics tests without maintaining an addon. No third-party code imported. StateMotion sets discrete poses and needs authored sweep clearance. CarryBody supports static sockets and gravity drops, without stacking simulation or moving attachment parents. The test room uses simple collider proxies and development controls.
