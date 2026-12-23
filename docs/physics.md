# Physical object simulation

**Owner** — [project.godot](../project.godot) (`[physics]` Jolt tabletop settings), [MaterialSpec](../gameplay/physics/material_spec.gd), [ItemShape](../gameplay/interaction/item_shape.gd), [PropHandle](../gameplay/interaction/prop_handle.gd) and [LooseProp](../rooms/office/loose.gd).

DarkStar takes place in one detailed room with ~40–50 loose objects, so every object is treated as a first-class physical simulation entity rather than a decorative prop.

## Architecture (5-pillar plan)

Decided 2026-12-23: nothing in the early room physics is locked in. Replace simplified box colliders, velocity-overriding drags, rigid paper and non-colliding cables with the five-pillar stack below.

1. **Precision Jolt rigid bodies + CoACD collision hulls** *(Phase 1 — active)*
   - Run Godot 4.8's native **Jolt Physics** at **120 Hz** (`common/physics_ticks_per_second=120`) with increased solver iterations (`velocity_iterations=16`, `position_iterations=6`) and tightened millimeter-scale contact slop (`penetration_slop=0.0005`, `speculative_contact_distance=0.002`) so thin objects and 100:1 mass ratios (e.g. a 2 g receipt under an 800 g tray or a 350 g mug on an overhanging notepad) remain solid, never clip through the table, and transfer torque cleanly.
   - Give every prop a typed [MaterialSpec](../gameplay/physics/material_spec.gd) (`density`, `friction`, `bounce`, `angular_damp`, `linear_damp`, `acoustic_class`) and real mass distribution (volume/density or explicit weighted base) with **no blanket high `angular_damp`** that suppresses tipping or rocking.
   - Replace single-AABB `BoxShape3D` proxies with **CoACD** ([SarahWeiii/CoACD](https://github.com/SarahWeiii/CoACD), MIT) or multi-part convex decomposition hulls baked into `.glb` assets (`-convcolonly` / explicit child shapes) via `tools/prepare.py` and `tools/export.py`, preserving cavities, bevels and overhangs.
2. **Force-based point-of-contact manipulation** *(Phase 2 — active)*
   - Upgrade [PropHandle](../gameplay/interaction/prop_handle.gd) from raw velocity overrides to a **force-limited PD spring-damper servo** applying real forces and torques (with surface-contact compliance) at the grabbed point.
   - Holding an object by an off-center corner lets gravity pitch it; pushing an object into the desk compresses the virtual grip instead of shoving meshes through the table; placing a heavy object on the overhanging corner of a notepad transfers real downward force and torque to flip it off the edge.
   - Put drawers, lids, casement and lamp arms on physical joints/limits with friction so contents shift and obstruct closing.
3. **Rust `gdext` XPBD solver for paper & colliding cables** *(Phase 3 — planned)*
   - Add one small Rust GDExtension crate (via [godot-rust/gdext](https://github.com/godot-rust/gdext)) implementing Matthias Müller's **XPBD** ([PositionBasedDynamics](https://github.com/InteractiveComputerGraphics/PositionBasedDynamics), MIT):
     - **Thin-shell paper:** inextensible distance constraints + dihedral bending constraints + optional crease plasticity + aerodynamic drag + two-way contact coupling with Jolt rigid bodies. Replaces rigid [PaperSheet](../gameplay/interaction/paper_sheet.gd) meshes so sheets bend, drape over table edges, peel when lifted by a corner, and stay pinned under heavy objects.
     - **Cosserat elastic rods:** replaces non-colliding `lead.gd` routes with colliding desk/floor cables that bend, drape and pull taut.
4. **Contact-driven systemic audio & surface coupling** *(Phase 4 — planned)*
   - One canonical contact observer reading Jolt's `_integrate_forces` contact impulses and tangential slip velocity to drive material-pair impact thuds, clinks, taps, scrapes and paper rustles (integrating with [Danikakes/spatial_audio_player_3d](https://github.com/Danikakes/spatial_audio_player_3d) or `Synth`).
5. **Room-wide hero model & close-up detail pass** *(Phase 5 — planned)*
   - Upgrade primitive procedural props in `source_assets/office/models.py` to hero-prop fidelity (chamfers, seams, fasteners, recessed vents, real page stacks, coiled cords, 4K CC0 PBR maps from Poly Haven / ambientCG) exported with matching multi-hull collisions.

**Status and open work** — Phase 1 (Jolt 120 Hz tabletop tuning, `MaterialSpec`, `ItemShape.adopt_hulls`, `tools/prepare.py --coacd`) and Phase 2 (force-limited PD gripping in `PropHandle`) are implemented and tested. Open: baking CoACD hulls for existing props, physical joints for drawers/lids, Phase 3 (Rust `gdext` XPBD paper and colliding cables), Phase 4 (contact-driven material audio), and Phase 5 (room-wide hero model detail pass).

## Engine choice

- **Kept Jolt Physics (Godot 4.8 native):** First-party, multithreaded, fast CCD and warm-started impulse solver with full `PhysicsServer3D` integration.
- **Ruled out MuJoCo (`gstohl/godot-mujoco`)** as the whole-room engine: runs an isolated `MjWorld` separate from Godot raycasts, `CharacterBody3D`, triggers and editor workflows.
- **Ruled out Rapier3D (`appsinacup/godot-rapier-physics`)** as a Jolt replacement: third-party GDExtension that lags engine versions without beating Jolt on rigid-body performance.
- **Ruled out Godot `SoftBody3D` for paper:** Jolt's Godot `SoftBody3D` lacks dihedral bending stiffness and self-collision (confirmed during curtain work in [office progress](../rooms/office/progress.md#choices)).

## Verification

- `godot_console --headless --fixed-fps 120 --script tests/ui/physics_deep.gd` — verifies Jolt 120 Hz settings, zero table clipping under load, overhanging notepad tipping/flipping under a heavy mug, and multi-hull resting stability.
- `godot_console --headless --fixed-fps 120 --script tests/ui/handling.gd` — verifies real office mug, loaded pen cup, pen extraction, vertical lift and lamp handling.
- `godot_console --headless --script tests/office_fittings.gd` and `tests/office_storage.gd` — verifies no starting overlaps, sleeping props and furniture clearance.
