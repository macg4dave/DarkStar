# Office progress

Last updated 2026-12-19.

## Now

- The user brought the full room and working fittings forward alongside the computer, then asked for the lived-in pass on 2026-12-19. Stages 3–6 are in progress.
- Next review: measure the furnished room with a running guest, check the close-up finishes and review the interaction gaps below.

## What exists

- office.tscn is the room. Open it with cargo dev office, or cargo dev office --small in an AI session. WASD walks, the mouse looks, Ctrl crouches and Escape opens settings. Hold Alt to interact with the room. Click to use, scroll to choose, hold middle mouse to rotate a held object and right-click to cancel.
- corner.tscn places the finished models. prop.gd shows one model, or one item from a downloaded set.
- finish.gd holds every material by name. Models made in source_assets/office/models.py carry only the names.
- layout.tscn supplies dimensions and collision. At runtime furnishings.gd fits the chair, cabinet, printer, door, pendant, shelf contents, art and clock. The editor still shows layout proxies.
- Wooden furniture has rubbed edges, uneven colour and faint scratches from wear.gdshader, placed in model space so they move with a drawer. cover.gdshader gives the paperbacks seven cloth colours. Drawers darken around their handles. surface.gdshader rubs the edges of plastic, paint and metal.
- Disc cases, software boxes and the shelf picture are separate loose things. Fourteen discs stand on edge, because the physics cannot hold up a pile of eighteen.
- Two bookshelves bow by 7 mm under their books, and furnishings.gd lowers what stands on them to match. The cork board carries written notes, a magazine lies on the boxes and the door has a strike plate and chipped paint.
- Loose things on the desk can be picked up: mug, pen cup, pens, pencils, eraser, notepad and sticky notes. loose.gd makes their shapes. The phone, keyboard, mouse and speakers stay fixed, because their leads are part of the models.
- The desk lamp bends by its shade and the light follows. Reduced lamp intensity, specular highlights and room reflections keep paper and disk labels legible. desk_lamp.gd takes the model apart at its pins. On 2026-12-19 the lamp and its light moved 16 cm along the desk edge, away from the wall, because the elbow was inside it.
- Two CDs and two floppies are on the desk. Use the CD button to open or close the tray. With Alt held, click a disk to store it or drag directly to a drive. The bottom-left Inventory button shows collected items. With Alt held, point to a disk and use its Add button, or drag it to the bar. Click the open tray or floppy slot to choose a matching disk. Open a loaded CD tray and take the disc, or press the floppy eject to return it to inventory. Room saves include locations and tray position. Older snapshots lack the new entities. The guest mounts real read-only ISO and FAT12 images, and each loaded drive is an icon on its desktop. See [building disks](../../docs/computers.md#removable-disks).
- The computer works and starts the continuity system. Its tower and monitor buttons switch it on and off. Clicking the screen leans in and Escape leaves. It starts from our frozen image each time, so changes are lost at power-off until saves attach snapshots. See [computers](../../docs/computers.md).
- controls.cfg is the key map and view settings, edited in the menu. See [settings](../../docs/interaction.md#settings-and-keys).
- Use the free pointer to open the six trays, operate the locked handle, draw the curtains or sit at the desk. Move to stand. Books, plant, bin and boxes use LooseProp. The top desk drawer contains sticky notes.
- electrics.gd connects the wall and lamp rockers, outlet switches and plugs. Click to drop a plug or reconnect it to its own outlet. Disconnecting the tower requests hard power-off. Unplugging just the monitor leaves the guest running.
- The hard disk spins up, hums, chatters and parks through gameplay/computer/disk_sound.gd. Its head sounds follow the same 200 ms count of real guest reads and writes as the light: a lone request knocks once, a burst rattles. The sounds are generated, because two searches on 2026-12-19 found no CC0 hard disk recording.
- The CD and floppy drives sound through gameplay/computer/media_sound.gd. The tray motor lasts as long as the tray moves. A disc spins up when the tray closes on it or the guest reads it, steps its laser during reads, and stops after 12 idle seconds, on opening or at power-off. The floppy clacks in and out and grinds while the guest runs its motor, which is a few seconds for each access. The floppy sounds are CC0 [Amiga 600 recordings](https://opengameart.org/content/amiga-600-floppy-drive-sounds). The CD sounds are generated: OpenGameArt, Freesound and BigSoundBank searches on 2026-12-19 gave only a hand-pushed DVD tray in CC0.
- telephone.gd lifts and replaces the receiver. The twelve keys play tones when the line is connected and the receiver is up. The phone rings 20 seconds after the room opens. Lifting the receiver answers and opens a [text pop-up](../../docs/dialogue.md), and the receiver goes back when the conversation ends or on Escape. An unplugged phone stays silent. A missed call stops after 30 seconds and is tried again 20 seconds later. The conversation is placeholder text in resources/definitions/office_phone_call.tres. Other events can call ring(dialogue). Calls are not saved.
- Checks, pick the one that covers the change: cargo dev unit home_office for layout, finishes and the computer setup. godot --headless --path . --script tests/office_lived.gd for loose objects, removable media, inventory, saves and drive sounds. The same with tests/office_fittings.gd for drawers, plugs, switches and phone. cargo dev play run office_switch or home_office for player input. cargo dev vm for the guest. The two scripts simulate a running computer without opening a guest disk. cargo dev test runs both.
- Fixed review cameras are under Views: Doorway, Seat, Shelf, Window and Desk. The player is in gameplay/player.
- After moving walls or large furniture, rebuild the bounced light with bake.gd.

## Measured

The furnished room at 1920 x 1080 on the RTX 5060 took 6.5–8.3 ms GPU time across the five fixed cameras and the doorway with the ceiling light on. Guest off, 32 sampled frames per view. This does not measure total frame time with the guest running.

Loading the room files took 2.8 s, and 0.85 s since 2026-12-19, when model pictures changed from Basis Universal to BPTC. Building the room adds 0.35 s. Measured headless with the files already in the disk cache.

Book colours, worn wood, separate shelf items and the fuller street added at most 0.3 ms to any of the five fixed views on 2026-12-19.

On 2026-12-19 the monitor in use turned out to be 3840 x 2160, which full screen now fills. There the room takes 23 to 30 ms, about 33 to 43 frames per second. Drawing the 3D view at 67% with FSR 1 takes 11 to 15 ms and 60 is reached. Not adopted: the user decides. All without the virtual machine.

## Choices

- Bounced light is VoxelGI. SDFGI was 1 ms faster but lost the warm light from the lamp. LightmapGI was ruled out without a trial, because baked light cannot follow lamps being switched.
- Godot 4.8 has no native hardware ray tracing setting in this build. Screen-space reflections cost 0.3–0.5 ms in the windowed comparison with little visible benefit. Keep the box projection probe. Layer 8 isolates the pendant from its own light. The wall switch controls emission on local bulb and fabric materials.
- Models come from Poly Haven, surfaces from Poly Haven and ambientCG, all CC0. The computer, phone, mug, desk, window and street are our own, because no suitable free ones were found.
- Poly Haven supplied the clock with separate hands, individual encyclopedia volumes, plant and cardboard box. Its 1.88 m drawer cabinet cannot fit the 0.6 m printer stand. Quaternius furniture is low poly. Use the existing Blender generator for matching fitted furniture and separate sliding trays.
- Magazine, drawing pin and shelf were searched for locally, and magazine and pushpin on Poly Haven, on 2026-12-19 without a match, so they are our own. The adopted cork board already has pins and two blank sheets, and our writing sits on those.
- Use Godot rigid bodies for falling plugs and a drawn cable with a length limit. Verlet Rope 4 requires .NET. The two-gang tevy switch does not match the single light control. Use native AudioStreamWAV for the phone tones. No matching GDScript phone implementation surfaced on GitHub. The ring is generated too: a search on 2026-12-19 gave no phone recording with a confirmed CC0 licence.
- Godot Asset Store, searched 2026-12-19. Try [Spatial Audio Extended](https://store.godotengine.org/asset/danikakes/spatial-audio-extended/) (MIT) and [Footstepper](https://store.godotengine.org/asset/dragon1freak/footstepper/) (MIT) in stage 5. The 1980s room kits do not allow their files to be redistributed, so they cannot go in the repository.

## Stages

Status is one of: not started, in progress, waiting for review, approved. Details are in the [brief](brief.md#11-stages).

| Stage | Status |
| --- | --- |
| 1. Layout | Approved |
| 2. Look test | Approved |
| 3. Computer | In progress |
| 4. Full room | In progress |
| 5. Interactions and sound | In progress |
| 6. Lived-in pass | In progress |
| 7. Polish | Not started |

## Waiting on the user

Until answered, the [defaults in the brief](brief.md#12-setting-and-open-decisions) apply.

- Country, for sockets, phone and window style
- Window view and weather
- Who calls on the phone and what they say. Calls were asked for on 2026-12-19 with placeholder text

## Decided

- Home office in 2002, at evening dusk.
- 60 frames per second at 1920 x 1080 on the RTX 5060, with the virtual machine running.
- One room only, worked on until the user accepts it.
- The computer is the real virtual machine.
- Systems we lack are built, or adopted from suitable open-source projects.

## Worst problems

- The room has no campaign save owner yet. Save room and Load room in the menu keep fittings and loose objects, but only while the computer is off and without its disk.
- Cables do not collide along their length. Plugs return to assigned sockets. The wired peripherals stay fixed. The printer feeds up to 30 blank sheets and does not print from the guest.
- The wall picture and shelf are fixed. The encyclopedia volumes still repeat.
- Curtain weave shimmers slightly at a distance.
- The street has no people or moving traffic, and its hedges and trees are plain shapes.
