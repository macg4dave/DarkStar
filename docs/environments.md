# Environments

- Purpose and entry — [tools/layout](../tools/layout/src/main.rs) is a Rust CLI that searches prefabs and compiles a JSON plan into Godot scenes. [source_assets/suite.json](../source_assets/suite.json) is the working example.
- Ownership — plans own generated scenes and their index. Never hand-edit generated files in prefabs/GROUP. Change the plan and rebuild. Scenes listed under existing, such as functional/open_door.tscn, are hand-authored.
- Status and open work — the office is the canonical production room and the demo suite remains a layout fixture. Open: the layout suite has no other production environments, and walking routes are tested separately from the compiler.

## Workflow

1. Search prefabs and local assets. Combine words to narrow results. Filter fields with key=value.
2. Inspect the dimensions, dependencies and capabilities of a match. Capabilities are named markers such as Use, Power or Interact.
3. Reuse it, or add an assembly or module to a plan from existing parts.
4. If nothing fits, follow [Assets](assets.md) to find and register an open asset, then add its ID to the plan.
5. Build, then run the checks. Inspect images only when the question is visual.

| Command | Purpose |
| --- | --- |
| cargo dev layout find desk category=assemblies | Up to ten matches as ID, category, dimensions and path |
| cargo dev layout show workstation | Full record for one ID |
| cargo dev layout build source_assets/suite.json | Write scenes and index.json |
| cargo dev layout check source_assets/suite.json | Fail if committed scenes differ from the plan |
| cargo dev unit suite | Colliders, seat access, connected rooms and doors |
| cargo dev demo | Open the demo suite in a window |
| cargo dev office | Walk around the [office room](../rooms/office/progress.md) in full screen. AI sessions add --small. --system NAME puts a [built computer](computers.md#building-images) on the desk |

## Plan format

Units are metres, Y is up and north is negative Z. Unknown fields are rejected. IDs and slot names use letters, digits and underscores.

| Field | Meaning |
| --- | --- |
| output | prefabs/GROUP |
| assets, solid | Imported catalogue IDs, and those that get a box collider |
| existing | Hand-authored scenes with path, size, category, tags and dependencies |
| doorway | Prefab used in every wall opening |
| grid, clearance | Room placement snap, and depth kept free each side of a door (minimum 1.1) |
| prefabs | Ordered list. An entry can use only earlier entries. Category is functional, assemblies, modules or environments |

Prefab entries accept:

- room [width, height, depth], ceiling, and walls mapping each side to the centres of its door openings. Openings are 1.2 wide and 2.47 high.
- slots with name, prefab, at, yaw in steps of 90, and repeat [count, step]. Use on to rest an item on an earlier slot, wall and gap to place it against a wall, or ceiling to hang it.
- routes [x, z, width, depth] that must stay clear, markers, lights [x, y, z, energy] and camera [x, y, z, width].

The compiler rejects overlaps, overhangs, items outside the room, blocked doors or routes and unresolved prefabs. It uses bounding boxes, so test real walking routes separately. Build does not delete scenes removed from a plan.
