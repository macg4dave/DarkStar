# Office progress

Last updated 2026-12-23.

## Now

- On 2026-12-23 the user approved a full deep-simulation overhaul for this room (nothing locked in): 5-pillar architecture in [docs/physics.md](../../docs/physics.md) — (1) Jolt 120 Hz tabletop tuning + `MaterialSpec` + CoACD multi-hull collisions, (2) force-based point-of-contact gripping & tipping, (3) Rust `gdext` XPBD deformable paper & colliding cables, (4) contact-driven material audio, and (5) room-wide hero model & detail pass.
- The inkjet printer (`inkjet.glb` from `models.py` and `printer.gd`) has a recessed print bay, moving printhead carriage with black and tri-colour cartridges, flexible data ribbon, spinning exit rollers, telescoping output tray and windowed hinged lid. The rear paper feeder starts empty (two blank A4 sheets sit in `FileDrawer1` under the printer); loading paper via the feeder feeds each sheet down into the throat, reveals ink progressively only after passing under the moving printhead (`print_reveal.gdshader`), continues printing with the lid open, and stacks finished pages directly onto the output tray without blocking the next page.
- All loose sheets in the room (`Bill`, `Printout`, `Receipt`, `Letter`, `OpenedPost` and printed pages) share `gameplay/interaction/paper_sheet.gd`: anisotropic air drag, gentle aerodynamic flutter and soft non-bouncing landings. Printed pages use the same curved A4 sheet geometry and paper finish as the desk documents.
- The pen cup carries its weight low. Held cups accelerate and brake below gravity. Since 2026-12-20 a held item lifts before it moves sideways and is set down on top of disks and paper, because a cup pressed on a floppy disk used to jam on it. tests/ui/handling.gd checks immediate release and a slow return around the near speaker with all four pens inside.
- Alt and wheel to Inspect a loose object. Drag to turn it, right drag to pan, wheel to zoom, Escape to return. The office saves first pickup position, last grip and guest-reported mounts. The highlighted print is simulated.
- Rain runs down the window. Closing the curtains softens its sound and opening the casement makes it louder. Screen-space indirect light runs at half resolution.
- The window, as the user asked on 2026-12-20: the left half is fixed, with a small light above it that never opens and so has no handle. The right half is a casement that always stands ajar and can be opened wide. casement.gd turns it, and anything on the sill in its way stops it.
- Outside is a deep solid sill for things that matter later. They can be seen through the glass and, with the casement wide, pointed at and taken. Unseen walls round the sill in window.gd keep things from falling into the street. The player never goes outside.
- The curtains are a heavy pair that hangs still, with no draught, as the user asked on 2026-12-20. The hand draws the leading edge: folds bunch up from there when opened, and open one after another when shut. Each fold hangs on two strands in curtain.gd, simulated as weighted chains, so the cloth trails, gives way to people and things, and then sleeps. A room opens or loads with them already at rest. curtain.gdshader folds the cloth between the strands.
- Play and cargo dev debug start open this office. The dialogue check answers its phone. The office_save scenario uses disposable saves.
- The user brought the full room and working fittings forward alongside the computer, then asked for the lived-in pass on 2026-12-19. Stages 3–6 are in progress.
- The user said on 2026-12-20 that the room still looked AI-made, and chose fixing that over saving time for 3840 x 2160. The light balance, lettering, books, notes and desk papers were redone for it.
- The user asked on 2026-12-20 for the whole room to be upgraded before gameplay and story, because it is the only player space. Notes, booking and more plug play come later. The bare side by the door got a side table, radio, floor lamp and wipe board for it, and every plug now fits every outlet.
- The user asked on 2026-12-20 for Space as the action button, and for highlights on what can be touched and on what an item in hand works with. tests/ui/action.gd checks both. See [highlights](../../docs/interaction.md#highlights).
- Next review: the highlight strength and colours, the side by the door and the new plugs, then whether the room still looks AI-made.

## What exists

- office.tscn is the room. Open it with cargo dev office, or cargo dev office --small in an AI session. WASD walks, the mouse looks, Ctrl crouches until pressed again and Escape opens settings. Space uses things and puts down. Press Alt for the mouse pointer, to see what can be touched and to pick things up. Click to use, scroll to choose, hold middle mouse to rotate a held object and right-click to cancel.
- corner.tscn places the finished models. prop.gd shows one model, or one item from a downloaded set.
- finish.gd holds every material by name. Models made in source_assets/office/models.py carry only the names.
- layout.tscn supplies dimensions and collision. At runtime furnishings.gd fits the chair, cabinet, printer, door, pendant, shelf contents, art and clock. The editor still shows layout proxies.
- Wooden furniture has rubbed edges, uneven colour and faint scratches from wear.gdshader, placed in model space so they move with a drawer. cover.gdshader gives the paperbacks seven cloth colours. Drawers darken around their handles. surface.gdshader rubs the edges of plastic, paint and metal. Computer, printer and phone plastic also has a fine moulded texture, finger shine and yellowing. Each prop sets its own age, so the monitor is the yellowest and the printer looks new.
- Outside, ground.gdshader draws the road, paving and lawns with uneven colour and damp patches. foliage.gdshader moves the trees and hedges in a light breeze, and their shadows follow. Set sways on an OfficeProp to use it.
- Leads are one smooth skin from lead.gd, which rounds every corner. Slack hangs in gaps, rests on the cabinet or desk and lies loosely on the floor. Use hang, laid and behind_desk for a route, never a level line in the air, which the fittings suite rejects. Keep their guide points at least 22 mm off the wall below 12 cm, because the skirting stands 16 mm out.
- Leads follow a plug in hand or falling. The engine sends no transform notice for physics movement, so plug.gd also compares its place each frame.
- The user asked on 2026-12-20 that anything that can be picked up can go into the inventory, and that held things work where they belong. Markers and the wiper work on the wipe board, pens and pencils on the notepad. See [writing](../../docs/interaction.md#writing). The eraser, batteries and headphones have no use yet. The user also asked for cassettes that play and books that can be read in the inventory screen. See [cassettes](../../docs/interaction.md#cassettes) and [reading](../../docs/interaction.md#reading).
- The shelf holds 21 titled books from volumes() in models.py, 16 encyclopedia volumes in order and 11 labelled ring binders. Four more books lie on the floor beside it. Titles and labels are general household subjects and real geometry, so they stay sharp close up. Change binder labels in bookshelf.gd.
- Six of the titled books can be read: chess, the night sky, cooking, gardening, touch typing and home networking. Their texts are plain reference matter and hold no story. The titles in bookshelf.gd must match VOLUMES in models.py.
- Lettering uses the nine files in assets/office whose names start with font. In models.py, text() takes a face and write() makes handwriting, where every letter differs. Two people write in this room: hand and cursive. In Godot use Finish.lettering.
- letters() in models.py makes the bill, letter, printout, receipt and envelopes. Their prop scenes set sheet, which uses a 1 mm flat support face below the curled corners. The eraser and sticky notes start on top. Held pens lift clear of the cup with collisions enabled.
- The lamp checks both rods and the shade along the joint motion. A wall can stop the lower rod while the wrist moves. The chair checks its seat and back before a height change and checks the back along the swivel arc.
- The 18 disc cases have readable spines and the three software boxes are printed on every side, from media() and software() in models.py. Titles name plain subjects, with no real brands.
- The lower floor carton is the printer's, the upper one holds old books and the shelf has an archive box, from cartons() in models.py. Only the box on top of the bookshelf is the adopted one. The wastebasket holds twelve sheets crumpled in three shapes.
- wear.gdshader draws the marks on walls, ceiling and carpet at fixed room positions: paper joints, the faint place of a picture that once hung by the door, filled screw holes and soft furniture rubs on the shelf wall, cracks, board joints and a faded leak overhead, and a trodden path from the door to the chair with dust along the skirting. Keep these faint: crisp edges looked like pasted shapes. Move them there if furniture moves.
- A framed seascape hangs above the bin and a folded ironing board leans on the back wall by the door. The seascape can be taken down. The daylight from the window is strong against the bounced light, so that the walls and floor fall off with distance. Stronger bounce with weak daylight looked evenly grey. bake.gd holds the bounce strength.
- The carpet is a greyed navy and the bookshelf has its own paler veneer tint, because one strong blue and one shared brown looked computer-made.
- Disc cases, software boxes and the shelf picture are separate loose things. Fourteen discs stand on edge, because the physics cannot hold up a pile of eighteen.
- Two bookshelves bow by 7 mm under their books, and bookshelf.gd lowers what stands on them to match. The cork board carries written notes, a magazine lies on the boxes and the door has a strike plate and chipped paint.
- clutter.tscn places the desk papers, disks, drawer contents and other small things. Each is a scene in props with a definition in resources/definitions/props, so move them in the editor. Still placed in code or other scenes: the pens, pad, mug, stapler, bin, books, boxes and equipment.
- Props are put to rest on the first physics step, because placing a body wakes it. Nothing but paper balls and pens may start inside something else. The physics tolerates small overlaps and lets thin paper sink, so place things exactly.
- The top desk drawer has three places that hold a CD and two smaller things. See [inventory](../../docs/interaction.md#inventory).
- A room save from before an object existed still loads. The new object returns to where it starts.
- loose.gd builds small props. equipment.gd and portable.gd give equipment its solid shape. Big and useful things are fixed, as the user decided on 2026-12-20. Only the two pictures, the clock and the calendar can be taken. Let go of one near its hook, or choose Hang up, to put it back. An older save that moved something fixed puts it back in its place.
- The desk lamp bends by its shade and the light follows. Reduced lamp intensity, specular highlights and room reflections keep paper and disk labels legible. desk_lamp.gd takes the model apart at its pins. On 2026-12-19 the lamp and its light moved 16 cm along the desk edge, away from the wall, because the elbow was inside it.
- Two CDs and two floppies are on the desk. Use the CD button to open or close the tray. With Alt held, click a disk to pick it up, or drag it to a drive or the bar. The bar and the I window show what is carried. Click the open tray or floppy slot to choose a matching disk. An open tray hides its button, so push the front of the tray to close it. Open a loaded CD tray and take the disc, or press the floppy eject. The disk comes into the hand. Room saves include locations and tray position. Older snapshots lack the new entities. The guest mounts real read-only ISO and FAT12 images, and each loaded drive is an icon on its desktop. See [building disks](../../docs/computers.md#removable-disks).
- The computer works and starts the continuity system. Its tower and monitor buttons switch it on and off. Clicking the screen leans in and Escape leaves. It starts from our frozen image each time, so changes are lost at power-off until saves attach snapshots. See [computers](../../docs/computers.md).
- controls.cfg is the key map and view settings, edited in the menu. See [settings](../../docs/interaction.md#settings-and-keys).
- Use the free pointer to open the six trays, operate the locked handle, draw the curtains or sit at the desk. Move to stand. Books, plant, bin and boxes use LooseProp. The top desk drawer contains sticky notes.
- electrics.gd connects the wall and lamp rockers, outlet switches and plugs. Click to drop a plug or reconnect it to its own outlet. Disconnecting the tower requests hard power-off. Unplugging just the monitor leaves the guest running.
- The hard disk spins up, hums, chatters and parks through gameplay/computer/disk_sound.gd. Its head sounds follow the same 200 ms count of real guest reads and writes as the light: a lone request knocks once, a burst rattles. The sounds are generated, because two searches on 2026-12-19 found no CC0 hard disk recording.
- The CD and floppy drives sound through gameplay/computer/media_sound.gd. The tray motor lasts as long as the tray moves. A disc spins up when the tray closes on it or the guest reads it, steps its laser during reads, and stops after 12 idle seconds, on opening or at power-off. The floppy clacks in and out and grinds while the guest runs its motor, which is a few seconds for each access. The floppy sounds are CC0 [Amiga 600 recordings](https://opengameart.org/content/amiga-600-floppy-drive-sounds). The CD sounds are generated: OpenGameArt, Freesound and BigSoundBank searches on 2026-12-19 gave only a hand-pushed DVD tray in CC0.
- Any plug goes into any free outlet within reach of its lead, on the wall or the extension strip. Drag it there, or click it to use the last outlet, or the nearest free one if that is taken. Aiming a held plug at a free outlet always wins over adjacent snap. socket_board.gd holds the outlets, and each plug saves its own in state.socket. Power follows the outlet, so a tower in the strip dies with the strip. An extension lead cannot feed itself. To add a device, give electrics.gd a TERMINALS entry, a place in _pair and a route in _wire, then ask live(DEVICE) when refreshed fires.
- The modem on the desk lights its lamps from the computer's Modem node, as the user asked on 2026-12-22: PWR with power, CD online, OH on the line, RX and TX with packets. accessories.gd shows them, sorted left to right from the model. The fittings stage modem_lamps checks them.
- appliances.gd runs the radio and the floor lamp from the two outlets by the bookshelf. Both start off. The radio has a working cassette deck with its bay and keys at the right. Its switch is at the left and the dial on top. The radio changes between two programmes that carry on while it is off. The floor lamp has its switch on the pole.
- The wipe board over the side table is fixed and blank, with three markers and the wiper in its tray, ready for later notes. The tray is 66 mm deep because the wiper is 46 mm wide. The basket on the bottom shelf is open, so small things can lie in it. Set tray on a LooseProp for that.
- telephone.gd lifts and replaces the receiver. The twelve keys play tones when the line is connected and the receiver is up. The phone does not ring by itself until it has real conversations, as the user decided on 2026-12-22: set first_call on the Telephone node to bring back a call 20 seconds after the room opens. Lifting the receiver answers and opens a [text pop-up](../../docs/dialogue.md), and the receiver goes back when the conversation ends or on Escape. An unplugged phone stays silent. A missed call stops after 30 seconds and is tried again 20 seconds later. The conversation is placeholder text in resources/definitions/office_phone_call.tres. Other events can call ring(dialogue). It waits while the [Internet](../../docs/computers.md#internet) has the line. Calls are not saved.
- Checks, pick the one that covers the change: cargo dev unit home_office for layout, finishes and the computer setup. godot --headless --path . --script tests/office_lived.gd for loose objects, removable media, inventory, saves and drive sounds. The same with tests/office_fittings.gd for drawers, plugs, switches and phone. cargo dev play run office_switch or home_office for player input. cargo dev vm for the guest. The two scripts simulate a running computer without opening a guest disk. cargo dev test runs both.
- Fixed review cameras are under Views: Doorway, Seat, Shelf, Window, Side, Desk and Bulb, which looks up into the pendant shade. Doorway moved 23 cm on 2026-12-20, because the floor lamp stood in front of it. The player is in gameplay/player.
- After moving walls or large furniture, rebuild the bounced light with bake.gd. Run it with a window: godot --path . --windowed --resolution 960x540 --script rooms/office/bake.gd -- --small.
- Lighting: the desk lamp is the main light, with dim blue daylight falling down from the window. The lamp bulb glows only when powered. Drag the lampshade with the free pointer and it leans after the hand on its cord, then swings when let go, light and all, from pendant.gd. The shade, cord and cap cast the ceiling light's shadows while the bulb glass does not, so the light leaves a halo on the ceiling and a pool below. The pendant holds a 60 mm pearl bulb under a screw cap, as the user asked on 2026-12-22. bulb.gdshader makes it milky glass when off, and when on brightest where it faces the eye, warmer at the rim, at Finish.BULB_GLOW so that it blooms. reflections.gd retakes the reflection probe when a lamp switches or the curtains stop. Lamp colours are paler than a real bulb, as a camera balanced for the lamp would show them, so that white paper looks white. Bloom is faint and saturation is 0.85. Stronger orange, bloom or colour looked like a filter.
- The air is a FogVolume, Lighting/Air, drawn by air.gdshader: thin haze with slow wisps that shows only where a light reaches it. Each light sets its share with light_volumetric_fog_energy. The air between the chair and the monitor is kept clear so that nothing veils the screen. Move clear_at if the monitor moves.
- The left panes reflect the room. window_mirror.gd draws it from the mirrored eyes, cut to the glass, at 480 lines, and stops while the window is out of view. The player has no body, so none shows. The casement turns, so it shows the reflection probe instead.

## Collision checks

Use the real office. Check held pens over the rim, quick and slow cup placement, paper under load, both lamp rods and shade, chair height and swivel, loaded drawers, obstructions and standing clearance. Avoid blanket collision exceptions or global solver changes for local fit problems.

| What changed | Focused check | Required marker |
|---|---|---|
| Mug, loaded pen cup, pen extraction, inspection or lamp movement | godot_console --headless --fixed-fps 60 --script tests/ui/handling.gd | HANDLING_READY |
| Chair clearance, lamp obstruction, paper height, drawers, switches or phone | godot_console --headless --script tests/office_fittings.gd | OFFICE_FITTINGS_READY |
| Loaded furniture, media, restored evidence, inventory or drive sounds | godot_console --headless --script tests/office_lived.gd | OFFICE_LIVED_READY |
| Anything loose added, moved or stacked, or a change to aiming or picking up. Takes every object in the room with the real pointer | godot_console --headless --fixed-fps 60 --script tests/ui/reach.gd | REACH_READY |
| Starting overlaps, sleeping props, inventory, storage spots or older saves | godot_console --headless --script tests/office_storage.gd | OFFICE_STORAGE_READY |
| Walking and crouching | cargo dev play run home_office | ok true |
| Light, haze, glass, materials or graphics time. Needs a window, run alone | godot_console --path . --windowed --resolution 1920x1080 --script tests/ui/views.gd -- --small --label=NAME | VIEWS_READY |
| Movement that has to look right, such as the curtains. Twelve moments in one picture | The same with --views=Pane --film --use=Curtains/LeftCurtain | VIEWS_READY |

Check exit status and errors as well as the marker. For frame-dependent failures use the same handling script with --windowed --resolution 960x540 in place of --headless --fixed-fps 60 and append -- --small. Preserve the failing input sequence and check physical outcomes, including the contents of containers.

## Measured

On 2026-12-23 at 1920 x 1080 on the RTX 5060 with 60 Hz Jolt physics, `voxel_gi/quality=0`, 4096 shadow atlas, Soft Low positional shadows, and half-size Medium SSAO/SSIL (guest off, 60 frames each): Doorway, Seat, Window, Desk, Middle and LampSide took 6.71–8.09 ms (worst 8.33 ms) with the desk lamp and 7.99–9.93 ms (worst 9.98 ms) with every light on (>100 FPS across all views, down from 11.20–13.68 ms mean / 37.17 ms worst).

Five fixed views on RTX 5060, 3840 × 2160 offscreen with 1080p internal render and guest off, 60 frames each. GPU time fell from 11.00–11.89 ms to 9.99–11.04 ms with rain and reduced SSIL resolution.

The furnished room at 1920 x 1080 on the RTX 5060 took 6.5–8.3 ms GPU time across the five fixed cameras and the doorway with the ceiling light on. Guest off, 32 sampled frames per view. This does not measure total frame time with the guest running.

After the lighting work on 2026-12-19, the five views in five lighting states took 8.6–11.6 ms at 1920 x 1080. Output to 3840 x 2160 took 12.6–13.3 ms in the three views tried. Both with a still picture on the monitor and no guest. Before the work the 1080 range was 6.3–9.6 ms. With the new plastics and bounce bake the 1080 range is 8.9–12.0 ms, and 12.5 ms close to the keyboard. The trees and hedges then added 0.8–1.1 ms to the Window view, and the ground and breeze another 0.5–0.6 ms. With all of that and the picture on the monitor, the five fixed views take 9.9–13.4 ms in three lighting states. Facing the chair and window together is the slowest view found, at 14.9 ms.

With the real guest running on 2026-12-20, all lights on: at 1920 x 1080 the five fixed views took 10.8–13.4 ms and leaning in to the screen 11.0 ms, the same as with the guest off to within 0.4 ms. 60 frames per second held with the guest idle, its pointer moving or its one processor fully loaded. The slowest standing view of 144 tried, from the middle of the room towards the window, took 15.1 ms. It dropped 13 of 175 frames while the guest was both loaded and moving its pointer. At 3840 x 2160 output the five views took 12.8–15.5 ms, and the Window, Doorway and close disc views ran at about 58 frames per second with the guest on or off.

After the new light balance and papers on 2026-12-20, with a still picture on the monitor and no guest, Doorway, Seat and Desk took 10.2–11.9 ms with the lamp and 10.9–12.9 ms with all lights, within 0.1 ms of before.

With the side table, radio and floor lamp on 2026-12-20, at 1920 x 1080 with the guest off, the five earlier views took 8.3–9.9 ms with the floor lamp off, within 0.2 ms of before, and 9.1–11.3 ms with it on.

With the haze on 2026-12-20, at 1920 x 1080 with the guest off, Seat, Desk, Doorway, Window, Middle and LampSide took 8.4–11.0 ms with the desk lamp and 10.0–13.4 ms with every light, at most 0.4 ms more than before. Use tests/ui/views.gd for such comparisons.

On 2026-12-20 the whole frame, not only the main viewport, took at most 13.7 ms at 1920 x 1080 with every light on and the guest off, and 10.8 ms with the desk lamp. Before, Middle took about 15.0 ms. The earlier figures here leave out the live bounced light, about 1.4 ms, which was drawn outside the timed viewport. Read FRAME from tests/ui/views.gd --stages. The mirror costs 0.9–1.6 ms with the window in view.

Loading the room files took 2.8 s, and 0.85 s since 2026-12-19, when model pictures changed from Basis Universal to BPTC. Building the room adds 0.35 s. Measured headless with the files already in the disk cache.

Book colours, worn wood, separate shelf items and the fuller street added at most 0.3 ms to any of the five fixed views on 2026-12-19.

On 2026-12-19 the monitor in use turned out to be 3840 x 2160, which full screen now fills. The user chose 1080 lines for the 3D view. settings_menu.gd sets that for any window and FSR 2 fills the screen, while menus and pop-up text stay at full resolution.

## Choices

- The native SubViewport shows copies of the actual meshes with no physics. The [glass shader](https://godotshaders.com/shader/raindrops-on-glass/) and [raindrop-fx](https://github.com/SardineFish/raindrop-fx) target background refraction or a web renderer. Use the existing glass surfaces, procedural highlights and the office sound generator.

- Bounced light is VoxelGI. SDFGI was 1 ms faster but lost the warm light from the lamp. LightmapGI was ruled out without a trial, because baked light cannot follow lamps being switched.
- Bounced light ignores render layers and walls. The street light reached into the room and tinted it orange, so keep its range short of the bounce volume. The bounce data needs interior on, or sky light soaks through the walls. With it on, ambient_light_energy has no effect inside.
- Shadows from area lights need divided meshes. Undivided shelf sides let window light through, so block.gd divides every box.
- FSR 2 made small print on the desk readable where FSR 1 and plain scaling smeared it. It also smooths edges, so MSAA is off. The time saved pays for full resolution ambient occlusion and indirect light.
- The highest soft shadow filter cost 4–5 ms and a finer shadow atlas up to 4 ms more, without a visible difference. Screen-space reflections again showed little.
- Things that move must not be baked into the bounced light. Loose things, drawers and the lamp only receive it. The chair and curtains only receive it too.
- The bounce baker reads colours only from standard materials and treated every shader surface as near white. bake.gd now swaps in average colours while it bakes. That darkened the room, so bounce energy, propagation and the lamp's indirect energy were raised to restore the level.
- Paper under the lamp must stay readable. Most of its brightness is bounced light, so lower light_indirect_energy before light_energy.
- A bounce bake with 256 cells cost 0.35 ms more than 128 with no visible gain. Multi-bounce occlusion and debanding are on. Contact shadows in 4.8 work only for directional lights, and the room has none.
- The brief rules out heavy grain, vignette and chromatic aberration, so none were added.
- The user rejected floating dust specks on 2026-12-20. They were unlit squares that crossed the screen and the seascape. Do not bring particles back. Strong daylight in the haze laid a blue veil over the room, and a strong lamp beam fogged the monitor, so both are kept low.
- The window panes take no direct highlight from lamps. A lamp has a size, so on smooth glass it showed as a hard white orb over the street. window_mirror.gd gives them the real reflection.
- The curtains use our own strands in GDScript. Placing each strand by corrections fed energy back, and single folds turned to and fro up to 49 times in one draw. Forces from tension and weight stay within 2. Keep the fastest swing below the limit named at _step. Godot's SoftBody3D on Jolt was tried first: folds went through each other, the hem stretched 5% and it never came to rest, as it has neither bending stiffness nor contact with itself. [gpu-cloth-sim](https://github.com/alien-life/gpu-cloth-sim) (MIT) does both on the graphics card, but only meets colliders of its own. Judged from its readme only.
- The user set 1080 lines as the target on 2026-12-20. Drawing 1440 lines cost 7–8 ms more.
- Bounced light at half resolution saved 1.8 ms but turned the curtain rail and catches into a twisted pattern. Full resolution with voxel_gi/quality 0 saved 1 ms without a visible difference.
- Nothing uses live bounced light. The chair and curtains had it redone every frame for no visible gain.
- Hedges lose detail early and cast no shadow. Trees keep theirs, because simplified ones became bare branches.
- The photographed surfaces already hold about as much detail as 1080 lines can show at desk distance, so larger pictures would be wasted. Waves added to paper in the shader made no visible difference and were removed.
- Godot 4.8 offers scripts no way to bake a LightmapGI, and code builds much of the room at start, so baked light was ruled out.
- Godot 4.8 has no native hardware ray tracing setting in this build. Screen-space reflections cost 0.3–0.5 ms in the windowed comparison with little visible benefit. Keep the box projection probe. Layer 8 isolates the pendant from its own light. The wall switch controls emission on local bulb and fabric materials.
- All wooden furniture uses Poly Haven oak_veneer_01, chosen on 2026-12-19 from their veneers and ambientCG's wood. It is smooth furniture veneer 1.83 m wide, so it hardly repeats. The earlier Wood049 looked weathered and is no longer used by any finish. Plain boxes such as the shelf have no useful UVs, so the veneer finish maps them by size and the along parameter sets the grain.
- Moulded plastic uses ambientCG Plastic004 for the pebbled texture and Plastic010 for finger marks, chosen on 2026-12-19. Their Plastic013A and Plastic018A are brushed stripes, and Poly Haven had no plastic that fitted.
- The trees and hedges outside are Poly Haven tree_small_02 and sprigs of shrub_04, chosen on 2026-12-19 from their trees and shrubs and ambientCG's leaf sets. The other trees were foreign species or many times heavier. source_assets/office/foliage.py thins them and enlarges the leaves that remain. The hedge leaves cover plain blocks in street.glb, so match the heights in corner.tscn if the street changes.
- The ground outside uses ambientCG Road013C and Grass004 and Poly Haven concrete_pavement, chosen on 2026-12-19 from about 190 road, paving and grass surfaces on both sites. Most ambientCG roads have foreign yellow lines. Lawn shine stays near zero, or the grass mirrors the sky and looks like gravel.
- The chair cushions use ambientCG Fabric030, a coarse office weave tinted navy, chosen on 2026-12-19 from about 130 fabrics on ambientCG and Poly Haven. The other blues were denim, velvet or too fine.
- The notice board is our own frame and notes with ambientCG Cork004, because the adopted board had an orange weave and shadows painted round blank sheets. That board and the worn paperback are no longer used in the room.
- Cartons use ambientCG Cardboard002 and the ceiling Plaster001, chosen on 2026-12-19 from their cardboard and plaster sets. The others are torn, flaking or bare concrete. Poly Haven has wicker baskets and a metal trash can but no office basket, and neither site has disc cases or software boxes, so those are our own.
- Fonts are CC0, chosen on 2026-12-20: Aileron, Vegur, Seshat and Ferrum from dotcolon, CMK Block Handwriting, and Erratic Cursive and Scabber from GGBotNet. The other 40 or so CC0 faces looked at were pixel or novelty designs. Most better-known free fonts use the OFL, which the catalogue does not accept.
- The magazine and guide covers use a picture of our own desk, print_computer.jpg. Retake it if the computer changes.
- The framed prints are Constable's Branch Hill Pond, Hampstead, Verelst's Flowers in a Vase and, since 2026-12-20, Boudin's The Coast at Trouville, all CC0 from the Cleveland Museum of Art. The ironing board is our own, because Poly Haven and ambientCG had none on 2026-12-20. The Met's API has closed and the Art Institute of Chicago refuses automated downloads.
- The side table, radio, basket and cassette player are Poly Haven side_table_01, boombox, wicker_basket_01 and portable_cassette_player, chosen on 2026-12-20 from about 16 of their models. Their armchair is an antique and their stools are rustic. The radio is scaled to 0.7 and its maker's name is covered. Their only lamps are lanterns and ceiling fans turned up for fan, so the floor lamp, wipe board and pens are our own.
- The radio plays [Shop Theme](https://opengameart.org/content/shop-theme) in its radio edit and [Midnight Cruiser](https://opengameart.org/content/midnight-cruiser), both CC0, chosen on 2026-12-20 from five searches on OpenGameArt.
- The three cassettes hold the Aria and first variation from the [Open Goldberg Variations](https://archive.org/details/The_Open_Goldberg_Variations-11823), [Love Song](https://opengameart.org/content/love-song-instrumental) and [80s Mysterywave music](https://opengameart.org/content/80s-mysterywave-music), all CC0, chosen on 2026-12-20 from three searches. One search found no CC0 cassette player sounds, so the buttons use our own clicks and the winding is generated. The radio has a tape painted in its deck and takes none.
- The encyclopedia spines use the 4K cover picture from the same Poly Haven set. The 1K one was unreadable.
- Models come from Poly Haven, surfaces from Poly Haven and ambientCG, all CC0. The computer, phone, mug, desk, window and street are our own, because no suitable free ones were found.
- Poly Haven supplied the clock with separate hands, individual encyclopedia volumes, plant and cardboard box. Its 1.88 m drawer cabinet cannot fit the 0.6 m printer stand. Quaternius furniture is low poly. Use the existing Blender generator for matching fitted furniture and separate sliding trays.
- Magazine, drawing pin and shelf were searched for locally, and magazine and pushpin on Poly Haven, on 2026-12-19 without a match, so they are our own. The adopted cork board already has pins and two blank sheets, and our writing sits on those.
- Use Godot rigid bodies for falling plugs and a drawn cable with a length limit. Rope add-ons, reviewed 2026-12-20: Verlet Rope 4 requires .NET, [Catenary](https://github.com/Ralane/godot4-catenary) (MIT) ignores furniture but suits string and overhead wires, RopeGenMesh3D still needs every point placed, and Rope3D is a chain of bodies with joint settings Jolt lacks. Routing was the fault, so our leads stay. The two-gang tevy switch does not match the single light control. Use native AudioStreamWAV for the phone tones. No matching GDScript phone implementation surfaced on GitHub. The ring is generated too: a search on 2026-12-19 gave no phone recording with a confirmed CC0 licence.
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
- One room only, worked on until the user accepts it. On 2026-12-19 the user decided the whole game stays in this room, so everything in it gets the highest quality, lighting first.
- The computer is the real virtual machine.
- Systems we lack are built, or adopted from suitable open-source projects.

## Worst problems

- The room has no campaign save owner yet. Save room and Load room in the menu keep fittings and loose objects, but only while the computer is off and without its disk.
- Leads do not collide along their length. Keyboard, mouse, far speaker and telephone remain movable without a tether; powered equipment with a tether is limited by its lead slack. The printer never runs out of paper, as the user decided on 2026-12-20. The room keeps the last 30 sheets, and blank ones left lying about go first.
- The desk, shelving, filing cabinet and building fittings stay fixed because they are heavy. The lamp slides along its clamped edge. Office equipment and both boards are fixed too. The chair still rolls and turns.
- Curtain weave shimmers slightly at a distance.
- The street has no people or moving traffic.
