# Living glossary

Shared names for DarkStar's player interactions, UI screens, room objects and background processes. Use these terms when writing issues, feature requests, docs and replies so the user and AI always mean the same thing.

## Keeping this glossary alive

- When adding a new player mode, interaction, UI screen, prop family or process, add its plain name and owner here in the same change.
- When renaming a concept, update this file and list the old word under [Aliases and disambiguation](#aliases-and-disambiguation) if it still appears in conversation.
- Run `cargo dev docs` after editing.

## View and input modes

| Name | What it is | Owner / Entry |
| --- | --- | --- |
| **Look mode** | Default first-person view with crosshair (`WASD` walk, `Ctrl` crouch, mouse look). Only orange targets answer `Space` or left-click. | gameplay/player/player.gd, gameplay/interaction/interactor.gd |
| **Free pointer** | `Alt` freezes the camera and unlocks a context-aware mouse cursor. Left-click operates action buttons, switches, plugs and `TouchPart`s, taps pick-up-able items to open Examine mode, drags movable objects, and clicks the Quick bar; Right-click taps to operate/use orange targets and drags to rotate the camera; Scroll wheel zooms camera in/out; moving to the screen edge pans the camera slowly; `Escape` cancels. | gameplay/interaction/interaction_pointer.gd, gameplay/player/player.gd |
| **Screen focus** | Clicking the CRT monitor leans the camera in and routes keyboard and mouse input to the virtual computer (`Escape` leaves). | gameplay/computer/desk_computer.gd |
| **Examine mode** | `E` (in Look mode, while holding an item, or from the Inventory window) opens the 3D close-up viewer to rotate, pan, zoom, click `TouchPart`s, read or write directly on a notepad. | gameplay/examine/item_inspector.gd |
| **Reader** | 2D reading overlay: **Book reader** (paged two-column book with contents) for books, and **Text sheet** for printouts and notes. | gameplay/reading/book_reader.gd |
| **Settings menu** | `Escape` pause screen for remapping keys, display settings and room save/load. | ui/settings_menu.gd, ui/pause_screen.gd |

## Player actions and visual feedback

| Name | What it is | Owner / Entry |
| --- | --- | --- |
| **Operate / Use** | `Space` or left-click on an **orange** target to trigger its action (switch, button, drawer, lid, slot, reading). | gameplay/interaction/interaction_action.gd |
| **Tap vs Hold** | Short press (`INSTANT`) vs held press (`TIMED`) on the same control, e.g. PC power button (tap = on/shutdown, hold = force off). | gameplay/interaction/interactor.gd |
| **Hold (in hand)** | Carrying one item in front of the player. `R` or middle-drag rotates, wheel adjusts distance, `Space` places or uses it on an orange target, `Q` stows it in inventory. | gameplay/interaction/held_item.gd |
| **Drag** | In **Free pointer**, holding left-click to move a loose prop, curtain, lamp arm or pendant shade with physics. | gameplay/interaction/prop_handle.gd, gameplay/interaction/move_handle.gd |
| **Touch part** | A specific clickable sub-area on an object (button, lever, drawer front, tape window, CD tray lip) with its own label and orange frame. | gameplay/interaction/touch_part.gd |
| **Target spot** | An orange-framed place that accepts the item currently in hand (drive bay, outlet, wall hook, writing surface, drawer slot). | gameplay/interaction/held_use.gd |
| **Orange vs Blue highlight** | **Orange** = readable, operable, or accepts the item in hand. **Blue** = loose/movable only (needs Free pointer). Nothing else is marked. | gameplay/interaction/interaction_highlight.gd |
| **Action prompt** | The on-screen label showing what the current click or key will do (follows the pointer in Free pointer, or sits beside the crosshair / bottom-right). | ui/interaction_prompt.gd |

## Inventory and containers

| Name | What it is | Owner / Entry |
| --- | --- | --- |
| **Inventory** | The player's carried items. Every tracked item exists in exactly one location at a time: `world`, `inventory`, `drive`, `storage` or `slot`. | gameplay/inventory/inventory.gd |
| **Quick bar** | Always-visible bottom bar (`1`–`9`) showing live-rendered thumbnails of up to nine carried items. Pressing a number takes the item in hand or puts it back. | gameplay/inventory/bar.gd, gameplay/inventory/item_picture.gd |
| **Inventory window** | Paused `I` overlay with a 3-column grid of item cards on the left and a focused detail/action panel on the right (`Hold`, `Examine`, `Drop`, plus item actions). | gameplay/inventory/picker.gd, gameplay/inventory/item_card.gd |
| **Item combine** | Dragging one carried item card onto another in the Inventory window to discover and run a paired action (e.g. cassette → player, pen → notepad). | gameplay/inventory/item_pair.gd |
| **Item slot** | A single-item socket built into a device (portable cassette bay, radio deck, drive). | gameplay/inventory/item_slot.gd |
| **Storage spot** | A multi-place physical container in the room (e.g. desk drawer compartments, shelf basket) sized by item kind (`CD`, `Floppy`, `small`). | gameplay/inventory/storage_spot.gd |

## Room objects and physical systems

| Name | What it is | Owner / Entry |
| --- | --- | --- |
| **Loose prop** | A small physics object that can be picked up, dragged, examined and carried in the inventory. | rooms/office/loose.gd, gameplay/inventory/prop_definition.gd |
| **Wall item** | A small removable hanging prop (framed pictures, clock, calendar) that snaps back to its wall hook. | rooms/office/furnishings.gd |
| **Fixed furniture / equipment** | Stationary room fittings (desk, shelves, filing cabinet, wipe board, notice board, computer, printer, radio, floor lamp, phone, modem) whose parts, slots and plugs still work. | rooms/office/furnishings.gd, rooms/office/equipment.gd |
| **Paper sheet** | Thin loose documents (`Bill`, `Printout`, `Receipt`, `Letter`, `OpenedPost`, printed pages) with aerodynamic flutter and soft non-bouncing landings. | gameplay/interaction/paper_sheet.gd |
| **Writing surface & tool** | Flat drawable surfaces (wipe board for markers/wiper, notepad for pens/pencils), usable in-world or in Examine mode. Marks save as PNG in state. | gameplay/writing/writing_surface.gd, gameplay/writing/writing_tool.gd |
| **Cassette & Tape player** | Audio cassettes played in the portable player or the radio's cassette deck; tracks wound position and keeps playing in the inventory. | gameplay/tape/tape_player.gd, gameplay/tape/tape_recording.gd |
| **Electrics / Outlets / Leads** | Wall outlets, power strip, movable plugs, cables (**leads**) and switches. Power flows from outlet to device (`tower_supply` and `monitor_supply` are independent). | rooms/office/electrics.gd, rooms/office/socket_board.gd, rooms/office/plug.gd, rooms/office/lead.gd |
| **Desk lamp & Pendant** | Articulated desk lamp (clamped to desk, bends by shade) and ceiling **pendant** (drag to swing on its cord with its light). | rooms/office/desk_lamp.gd, rooms/office/lamp_handle.gd, rooms/office/pendant.gd |
| **Curtains & Casement** | Cloth-strand **curtains** drawn by their leading edge, and the right-hand **casement** window (ajar or open wide) with rain sound attenuation and left-pane room mirror. | rooms/office/curtains.gd, rooms/office/casement.gd, rooms/office/window.gd |
| **Phone & Dialogue pop-up** | Desk telephone receiver and keypad tones, plus the scripted text conversation overlay opened when answering a call. | rooms/office/telephone.gd, gameplay/dialogue/dialogue_popup.gd |
| **Calculator** | Working desk calculator with clickable keypad parts. | rooms/office/calculator.gd |

## Virtual computer and network processes

| Name | What it is | Owner / Entry |
| --- | --- | --- |
| **Virtual computer / Guest** | A real Linux VM running in QEMU, managed by the Rust `darkvm` process. Guests are untrusted and isolated from host files and external networks. | gameplay/computer/virtual_machine.gd, tools/vm/src/main.rs |
| **Core & System images** | Frozen Alpine Linux base (`core`) plus a thin per-machine overlay (`systems/NAME`). Built with `cargo dev image NAME`. | [Computers](computers.md#building-images), tools/vm/core |
| **Continuity** | The office computer's guest system (`tools/vm/systems/continuity`), booting from its own virtual hard disk with 2002-era drive speed limits. | tools/vm/systems/continuity |
| **Removable media** | Physical CDs and floppies in the office paired with real `.iso` (ISO 9660) and `.img` (FAT12) images mounted inside the guest at `/media/CD-ROM` and `/media/Floppy`. | gameplay/computer/media_drives.gd, tools/vm/src/media.rs |
| **Print pipeline** | Guest print job → `darkvm` print queue → rear paper feeder → moving printhead carriage + progressive ink reveal → output tray stack of `Paper sheet`s. | rooms/office/printer.gd, tools/vm/src/printer.rs, gameplay/computer/printed_page.gd |
| **Modem & Dial-up** | Desk modem lamps (`PWR`, `CD`, `OH`, `RX`, `TX`) and dial-up audio connecting the guest to the hidden server over a 5 KB/s virtual phone line. | gameplay/computer/modem.gd, rooms/office/accessories.gd |
| **Made-up Internet** | Local HTML sites (`tools/vm/media/web1` → `web1.iso`) served by a hidden headless server VM (`search.local`, `start.local`) while dialled in. | tools/vm/src/server.rs, [Computers](computers.md#internet) |
| **YellowWire** | The made-up file-sharing program installed inside guest systems. | tools/vm/yellowwire/README.md |

## World state, simulation and dev processes

| Name | What it is | Owner / Entry |
| --- | --- | --- |
| **Room save** | Saves and restores office fittings, loose props, writing marks and media locations (currently while the computer is off, without VM disk snapshots). | rooms/office/room_save.gd |
| **Persistence / Checkpoint** | Authoritative world-state store, save migrations and checkpoint fences pairing world saves with VM disk overlays. | [Persistence](persistence.md), core/save_store.gd |
| **Simulation scope & clock** | Deterministic event-driven simulation owner (`SimScope`), millisecond `SimClock`, cause chains and scheduled jobs. | [Simulation](simulation.md), core/sim_scope.gd, core/sim_clock.gd |
| **Dev CLI (`cargo dev`)** | Unified Rust developer tool: `office --small` (launch office), `debug` (live console), `unit` (unit suites), `play run` (gameplay scenarios), `vm`, `image`, `docs`, `lint`. | tools/dev/src/main.rs, [Testing](testing.md) |

## Aliases and disambiguation

When these words come up in issues or chat, they map to the canonical term on the right:

- **Inspect / Inspection view** → **Examine mode** (`ItemInspector`)
- **Hotbar / Inventory bar** → **Quick bar** (`bar.gd`)
- **Picker / Bag / Backpack** → **Inventory window** (`picker.gd`)
- **Cursor mode / Pointer mode** → **Free pointer** (`Alt`)
- **Lean-in / Monitor mode / Using the PC** → **Screen focus** (`DeskComputer`)
- **Cable / Cord / Wire** → **Lead** (`lead.gd`)
- **Socket** → **Outlet** (for wall/strip electrical power) or **Item slot** (for inserting an item into a device)
- **Whiteboard** → **Wipe board** (`WritingSurface`)
- **VM / PC / Machine / Linux box** → **Virtual computer / Guest** (`darkvm` + QEMU)

## Status and open work

- **Status** — Active living reference covering the office room, first-person interaction, inventory, examine mode, writing, cassettes, reading, printer, electrics and virtual computer systems.
- **Open work** — Keep adding canonical names as new rooms, campaign saves, missions, NPC phone calls and in-guest programs are built.
