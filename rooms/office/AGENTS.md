# Office room

The main demo. Work only on this room.

1. Read [progress](progress.md) first. It states the current stage and next task.
2. Read only the [brief](brief.md) sections that stage needs. Edit the brief only when the user asks or decides something.
3. Work only on the current stage. Only the user approves a stage or starts the next.
4. Update progress before finishing. Replace old facts, do not keep a diary.

## Modular workflow and delete-before-add

- Before writing room code, run `cargo dev functions rooms/office` and `rg` for existing prop, control, sound and layout helpers. Reuse and widen `OfficeProp.of`, `Finish`, `OfficeControl`, `LayoutBlock.fit` and `loosen`, `Synth`, and shared `gameplay` components instead of building room-local duplicates.
- When replacing a layout block, placeholder prop or old behaviour, port every reference and delete the old block, helper or branch in the same change. Never leave two versions of a prop or interaction active.
- Follow [GDScript standards](../../docs/gdscript.md): typed scripts, small composed scenes and one responsibility per file. Move any reusable system out of rooms/office into gameplay/FEATURE rather than copying it.

## Where things go

Create folders here as needed, in snake_case.

- Room scenes, scripts, materials and lighting: here.
- User reference pictures: reference. Never ship them.
- Licensed models, textures and sounds: assets/office, registered through [Assets](../../docs/assets.md).
- Systems other rooms could use, such as the player or computer: gameplay/FEATURE.
- Tests: the tests folder.

Never use assets/demo art in this room, except as layout blocks in stage 1. Keep props solid through release. Follow [collision checks](progress.md#collision-checks).
