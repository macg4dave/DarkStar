# Office progress

Last updated 2026-12-19.

## Now

- Stage: 3, computer. On 2026-12-19 the user asked to leave graphics for a while and concentrate on interactions.
- Next task: interactions the user chooses. Still open for stage 3: measure the frame rate with the computer running, then review.

## What exists

- office.tscn is the room. Open it with cargo dev office, or cargo dev office --small in an AI session. WASD walks, the mouse looks, Ctrl crouches, E uses things and Escape opens the settings menu.
- corner.tscn places the finished models. prop.gd shows one model, or one item from a downloaded set.
- finish.gd holds every material by name. Models made in source_assets/office/models.py carry only the names.
- layout.tscn holds the walls and the remaining plain boxes. Boxes under finished models are hidden and only collide.
- Loose things on the desk can be picked up: mug, pen cup, pens, pencils, eraser, notepad and sticky notes. loose.gd makes their shapes. The phone, keyboard, mouse and speakers stay fixed, because their leads are part of the models.
- The desk lamp bends by its shade and the light follows. desk_lamp.gd takes the model apart at its pins. On 2026-12-19 the lamp and its light moved 16 cm along the desk edge, away from the wall, because the elbow was inside it.
- The computer works. Its tower and monitor buttons switch it on and off. E on the screen leans in and Escape leaves. See [computers](../../docs/computers.md).
- controls.cfg is the key map and view settings, edited in the menu. See [settings](../../docs/interaction.md#settings-and-keys).
- Still plain boxes for stage 4: chair, shelf and contents, printer, cabinet, bin, storage boxes, clock, pictures, door and light shade.
- Fixed review cameras are under Views: Doorway, Seat, Shelf, Window and Desk. The player is in gameplay/player.
- After moving walls or large furniture, rebuild the bounced light with bake.gd.

## Measured

On the RTX 5060 at 1920 x 1080 every view holds 60 frames per second and takes 6 to 9 ms of graphics time, without the virtual machine. Measure again in stage 3. The developer console session reports lower rates and is not a benchmark.

On 2026-12-19 the monitor in use turned out to be 3840 x 2160, which full screen now fills. There the room takes 23 to 30 ms, about 33 to 43 frames per second. Drawing the 3D view at 67% with FSR 1 takes 11 to 15 ms and 60 is reached. Not adopted: the user decides. All without the virtual machine.

## Choices

- Bounced light is VoxelGI. SDFGI was 1 ms faster but lost the warm light from the lamp. LightmapGI was ruled out without a trial, because baked light cannot follow lamps being switched.
- Models come from Poly Haven, surfaces from Poly Haven and ambientCG, all CC0. The computer, phone, mug, desk, window and street are our own, because no suitable free ones were found.
- Godot Asset Store, searched 2026-12-19. Try [Spatial Audio Extended](https://store.godotengine.org/asset/danikakes/spatial-audio-extended/) (MIT) and [Footstepper](https://store.godotengine.org/asset/dragon1freak/footstepper/) (MIT) in stage 5. The 1980s room kits do not allow their files to be redistributed, so they cannot go in the repository.

## Stages

Status is one of: not started, in progress, waiting for review, approved. Details are in the [brief](brief.md#11-stages).

| Stage | Status |
| --- | --- |
| 1. Layout | Approved |
| 2. Look test | Approved |
| 3. Computer | In progress |
| 4. Full room | Not started |
| 5. Interactions and sound | Not started |
| 6. Lived-in pass | Not started |
| 7. Polish | Not started |

## Waiting on the user

Until answered, the [defaults in the brief](brief.md#12-setting-and-open-decisions) apply.

- Country, for sockets, phone and window style
- Window view and weather
- What the phone does

## Decided

- Home office in 2002, at evening dusk.
- 60 frames per second at 1920 x 1080 on the RTX 5060, with the virtual machine running.
- One room only, worked on until the user accepts it.
- The computer is the real virtual machine.
- Systems we lack are built, or adopted from suitable open-source projects.

## Worst problems

- The phone lead and some cables end on the desk instead of reaching the wall.
- Curtain weave shimmers slightly at a distance.
- The ceiling is a little too blue.
- The street is bare: no cars, garden detail or lit lamp in view.
