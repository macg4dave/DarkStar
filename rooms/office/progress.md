# Office progress

Last updated 2026-12-19.

## Now

- Stage: 2, look test. Built and waiting for the user's review. The user approved stage 1 on 2026-12-19.
- Next task: adjust the desk corner from the review. Start stage 3, the working computer, only when the user approves.

## What exists

- office.tscn is the room. Open it with cargo dev office. WASD walks, the mouse looks, Ctrl crouches, Escape frees the mouse.
- corner.tscn places the finished models. prop.gd shows one model, or one item from a downloaded set.
- finish.gd holds every material by name. Models made in source_assets/office/models.py carry only the names.
- layout.tscn holds the walls and the remaining plain boxes. Boxes under finished models are hidden and only collide.
- The screen shows stand_in.png, a drawn picture, until stage 3. Nothing can be used yet.
- Still plain boxes for stage 4: chair, shelf and contents, printer, cabinet, bin, storage boxes, clock, pictures, door and light shade.
- Fixed review cameras are under Views: Doorway, Seat, Shelf, Window and Desk. The player is in gameplay/player.
- After moving walls or large furniture, rebuild the bounced light with bake.gd.

## Measured

On the RTX 5060 at 1920 x 1080 every view holds 60 frames per second and takes 6 to 9 ms of graphics time, without the virtual machine. Measure again in stage 3. The developer console session reports lower rates and is not a benchmark.

## Choices

- Bounced light is VoxelGI. SDFGI was 1 ms faster but lost the warm light from the lamp. LightmapGI was ruled out without a trial, because baked light cannot follow lamps being switched.
- Models come from Poly Haven, surfaces from Poly Haven and ambientCG, all CC0. The computer, phone, mug, desk, window and street are our own, because no suitable free ones were found.
- Godot Asset Store, searched 2026-12-19. Try [Spatial Audio Extended](https://store.godotengine.org/asset/danikakes/spatial-audio-extended/) (MIT) and [Footstepper](https://store.godotengine.org/asset/dragon1freak/footstepper/) (MIT) in stage 5. The 1980s room kits do not allow their files to be redistributed, so they cannot go in the repository.

## Stages

Status is one of: not started, in progress, waiting for review, approved. Details are in the [brief](brief.md#11-stages).

| Stage | Status |
| --- | --- |
| 1. Layout | Approved |
| 2. Look test | Waiting for review |
| 3. Computer | Not started |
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
- Text on the screen is hard to read from the chair. Check it with the real display in stage 3.
- The ceiling is a little too blue.
- The street is bare: no cars, garden detail or lit lamp in view.
