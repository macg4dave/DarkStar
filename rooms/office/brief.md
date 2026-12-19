# Office demo brief

## Objective

Build one small, highly detailed, lived-in home office, set at dusk in 2002, that the player can walk around in first person, with a real working computer on the desk.

This is the main DarkStar demo. It sets the visual and interaction quality for everything built later. We keep working on this one room until it looks right and works properly. Do not start other rooms, NPCs or missions as part of this brief.

When the room needs a system, process or tool we do not have, build it or adopt a suitable open-source project. Build it to be reused by later rooms, but only as far as this room needs.

Status: draft. Current progress is in [progress](progress.md). Section 12 lists the settled choices and what is still open.

## 1. Starting point

Already working in test scenes, to be reused:

- Interaction: targeting, timed actions, opening and sliding parts, carrying small props, and focusing on a screen.
- Virtual computer: a real Debian desktop in QEMU, shown on an in-game monitor with keyboard and mouse input.
- World state and saves, developer console, automated play scenarios, asset catalogue and licence checks.

Missing, and needed for this room:

- A production player. Only test-room controls exist.
- Realistic art. Current demo props are simple low-poly models and must not appear in this room.
- Realistic lighting, materials, a window view and sound.
- A production computer prefab. The current one exists only in tests.
- A smoother guest display. It runs at 12 frames per second. Its 1024 x 768, 4:3 picture already suits a 2002 CRT monitor.

## 2. The room

A spare room in an ordinary home, used as an office by one person. Roughly 3 x 4 metres with a 2.4 metre ceiling. It should feel slightly cramped and domestic, not like a showroom or a company office.

Everything in the room must plausibly exist in 2002. Older items are welcome, since homes keep old things. Nothing newer: no flat widescreen monitors, smartphones, USB-C, LED bulbs or modern logos.

- One desk facing into the room or side-on to the window, with the computer on it.
- One shelf unit filled with office objects.
- One window with a believable view outside, a frame, a sill and a blind.
- One door. It is closed and locked, and marks the edge of the demo.
- A home office chair, a waste bin, a wall clock, curtains or a blind, and a ceiling light with a domestic shade.
- Carpet or worn wooden floor, and painted or papered walls.
- Construction detail: skirting, door frame, wall sockets, phone socket, light switch, a radiator or vent, and visible cables from the desk to the wall.

Settle the layout with plain blocks at real-world size before any detailed art is added.

## 3. Objects

Desk:

- Beige or grey CRT monitor, tower case with CD and floppy drives, wired keyboard and mouse, mouse mat, small speakers and their cables.
- A dial-up modem, or a phone line running to the computer.
- Adjustable desk lamp.
- Corded home phone with handset and coiled cord.
- Mug, pens in a holder, notepad, sticky notes, loose papers, stapler and a paper tray.
- At least one drawer containing small objects.

Shelf:

- Ring binders, paperbacks and computer manuals of varied size, some leaning or stacked flat.
- CDs in jewel cases, recordable discs, floppy disks and software boxes.
- An inkjet printer, on the shelf or beside the desk.
- Storage boxes, a plant, a small framed picture and a few personal objects.

All writing, labels, pictures and logos must be generic and fictional. Do not invent story, named characters or organisations to fill the room.

## 4. Lived-in quality

The room must look used, not arranged.

- Nothing perfectly aligned. Vary rotation, spacing, height and colour between repeated objects.
- Wear where hands and feet go: desk edge, keyboard, mouse area, door handle, light switch and the floor under the chair.
- Dust on high and unused surfaces, fingerprints on glass and the screen, a ring mark near the mug, and scuffs on walls and skirting.
- Evidence of work in progress: an open notepad, a half-full bin, a chair pushed back.
- Every object rests properly on its surface. No floating, sinking or clipping.

## 5. Visual quality

Target: realistic, with consistent materials and scale across all objects.

- Use physically based materials with colour, roughness and normal detail. Roughness variation matters most.
- Bevel visible edges. No razor-sharp corners on anything the player can approach.
- Keep texture sharpness consistent. Anything the player can examine closely must hold up at 30 centimetres, with readable printed text.
- Light comes from the dusk window, the ceiling light, the desk lamp and the CRT. Each must affect the room believably.
- The contrast of fading blue daylight against warm incandescent lamp light is the main look of the room. Keep dark areas readable without flattening them.
- The CRT needs curved glass, a soft glow, subtle scan lines and reflections. Text must stay readable.
- Lamp and ceiling light must switch on and off with correct bounced light. Compare Godot's LightmapGI, VoxelGI and SDFGI in this room, then choose using image quality and measured cost.
- Use reflection probes, contact shadows, restrained bloom and filmic tone mapping. Avoid heavy film grain, strong vignette, chromatic aberration or motion blur that hides poor detail.
- The window view needs depth and correct brightness against the interior.

## 6. The computer

The computer is the centre of the demo. It must be the real virtual machine, never a scripted imitation.

- Press its power button to start it. The power light, fan, hard disk and CRT warm-up sounds and boot picture follow the real machine state. The monitor has its own power button.
- Sit or lean in to use it, with the real keyboard and mouse. Leave with one clear key, with no stuck keys or lost mouse.
- The live screen stays visible from anywhere in the room and casts light.
- Keep the guest display at 1024 x 768, filling the 4:3 CRT. Raise the frame rate until mouse movement feels responsive, and measure the delay.
- Provide a desktop that looks like 2002, with a file manager, text editor, terminal and simple web browser, plus a few generic files so it looks used. Use an original or openly licensed theme, never copied Windows or Mac artwork.
- The guest clock and file dates show 2002. Check that this does not break saves, certificates or the isolation checks.
- The machine shuts down cleanly and its files survive a save and reload.
- Keep the existing isolation: no host files, devices, credentials or external network.
- If the virtual machine cannot start, show a believable screen fault in the room and a clear error in the developer log.

Move the computer out of the test folder into a reusable prefab.

## 7. Things that work

| Object | Behaviour |
| --- | --- |
| Computer | Full use, as in section 6 |
| Desk lamp | Switch on and off. Adjusting the arm is a later improvement |
| Ceiling light | Wall switch by the door |
| Desk phone | Lift and replace the handset, dial tone, working keypad tones. No calls or dialogue yet |
| Drawers | Each slides independently to its stops. Loose contents ride inside, can shift and can be removed. Obstructions prevent closing through objects. |
| Plugs and sockets | Insert and remove plugs. Switched outlets control their own supply. Leads limit movement at full extension. |
| Blind | Raise and lower, changing the light in the room |
| Chair | Sit at the desk and stand up again |
| Papers, books, notepad | Pick up and read or examine |
| Mug, stapler, small props | Pick up, carry, rotate and put down |
| Door | Handle moves and it reports that it is locked |

Every visible control should perform its real function. Switches move and retain their position. Test each powered device with its own switch on and off, the outlet on and off and the plug removed and reinserted. Cutting monitor power leaves the tower running. Cutting tower power must affect the real guest. Check direct and bounced light when switching lights.

Use the existing interaction system for all of them. Add a behaviour only when no existing one fits. Object state must save and reload, including drawer positions, loose contents, connections and switch positions.

## 8. Player

- First-person walking with mouse look, at a natural eye height and an unhurried indoor speed.
- Smooth collision with furniture. The player must never get stuck in this small space.
- Lean or crouch to look under the desk and at low shelves.
- A small, quiet prompt for the targeted object. No other permanent interface.
- Compare established open-source Godot first-person controllers with a small native one before choosing.

## 9. Sound

- Quiet room tone, muffled evening neighbourhood sound through the window, computer fan, hard disk and wall clock.
- A specific sound for every interaction in section 7.
- Footsteps that match the floor.
- Sounds come from the correct place and suit a small furnished room.

## 10. Assets and reused projects

Follow docs/assets.md for searching, licence checks and registration. Prefer CC0.

Every finished object must match the look-test corner at the closest distance the player can inspect it. Apply the [interactive model checks](../../docs/assets.md#inspect-interactive-models) before choosing a model. In stage 4, check full travel and exposed surfaces before dressing the room. In stage 5, test assembled objects together under physics, including a loaded drawer and a tethered device. Measure against the frame budget with the computer running.

Poly Haven has listings worth assessing first. None has been inspected for quality or fit yet:

- Metal Office Desk (may look too industrial for a home), Desk Lamp Arm 01, Stationery Supplies, Clipboard, Binder Notebook.
- Shelf 01, Steel Frame Shelves 01 and 02, Drawer Cabinet, Book Encyclopedia Set 01, Decorative Book Set 01.
- Wall Clock, Anthurium Botany 01, Calathea Orbifolia 01.

A first search there found no suitable monitor, computer case, keyboard, mouse, home phone, desk chair, mug, window or radiator. Search other approved sources for these, then model them in Blender if nothing is good enough. The computer set and phone are seen closest, so give them the most care.

Search with period terms such as CRT, beige PC and retro computer. Check that each item fits 2002.

Use Poly Haven and ambientCG for surface materials and the outdoor view. Adjust imported assets so they look like they belong together.

Record any adopted code project with its pinned version, licence and the reason it was chosen.

## 11. Stages

Finish and review each stage with the user before starting the next.

1. Layout: room and furniture as plain blocks, player walking, scale agreed.
2. Look test: one finished corner with the desk, lamp, monitor, window light and final materials. This sets the quality bar for the rest.
3. Computer: working prefab on the finished desk, with improved display and power behaviour.
4. Full room: all furniture, shelf contents and construction detail.
5. Interactions and sound: everything in sections 7 and 9.
6. Lived-in pass: wear, clutter, small imperfections and final lighting.
7. Polish: repeat review and fixes until the user accepts the room.

Review with screenshots from the same fixed camera positions each time: doorway, seated at the desk, shelf close-up, window, and desk surface close-up. Keep a short list of the worst remaining problems and fix the worst first.

## 12. Setting and open decisions

Settled by the user:

- Year: 2002.
- Place: a home office.
- Time: evening dusk. Fixed, not changing.
- Performance: 60 frames per second at 1920 x 1080 on the development PC (RTX 5060, 8 GB) with the virtual machine running.

| Still open | Default |
| --- | --- |
| Country, which sets sockets, switches, plugs, phone and window style | United Kingdom |
| View from window | Upstairs, over a quiet residential street with lit windows and street lamps coming on |
| Weather | Dry, with scattered cloud |
| Phone | Dial tone and keypad tones only, no calls |

## 13. Finished when

- The user accepts the fixed-camera screenshots and a free walk around the room.
- No placeholder or low-poly demo art remains.
- A new player can enter, turn on the lamp, start the computer, create and save a file, shut it down, open a drawer, use the phone and reload a save without help or errors.
- That sequence also passes as an automated play scenario.
- The performance target is met while the computer is running.
- Every asset has a verified licence and is in the catalogue.
- The affected notes in docs describe what was built.
