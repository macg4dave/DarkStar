# First-person interaction

**Owner** — gameplay/interaction/interactor.gd runs on the office player's Camera3D. Play, cargo dev office --small and cargo dev debug start --window open the office. Use WASD to walk, mouse to look, Space to use things, Alt for the [free pointer](#the-use-key-and-free-pointer) and Escape to leave a screen. Change keys through [settings](#settings-and-keys).

## Authoring contract

1. Search rg --files gameplay/interaction and cargo dev content --demo find interaction. Search production definitions without --demo.
2. Run cargo dev layout find TERM. Attach a visual prefab and CollisionShape3D to a PhysicsBody3D. Keep the imported model unchanged.
3. Add a Node3D named Interactable with interactable.gd directly under the body. Supply a durable unique entity_id, definition_id for the owning template, title, reach, plain initial state and ordered InteractionAction resources. Use the [content workflow](content.md). For example open.tres requires open and locked both false. Missing fields do not match. Marker3D entries select the nearest named point to the visible hit. Empty action.point matches all points. Use separate bodies for independently obstructed parts.
4. Reuse StateMotion on a sibling Node for a relative pivot rotation, slide or dial. Configure the field, travel, pivot and radians. For things to pick up, give a RigidBody3D a [Handle](#moving-things). CarryBody with a centered convex collider is the older way, for props that snap to sockets. Optional socket_group names compatible static Marker3D anchors within snap_radius. Only add new behaviour for missing functionality.
5. Register behaviour capabilities in source_assets/catalogue.json and tag definitions. Run cargo dev assets check and confirm discovery.
6. Validate with the [console](console.md) and add regression coverage for new behaviour and failures. See [testing](testing.md).

## Integration

Set camera collision exclusions via player.probe.exclude and include solid occluders in mask. Five bounded rays use center depth as a limit and favor direct hits. A side ray wins only when it is more than 6 cm nearer. The previous target gets a small distance bias only while nothing usable is in the middle. Queries run on the physics tick. Only the target evaluates actions. Passive items do no work per frame.

Assign Interactor.policy a pure callable taking the item and action. Return a Dictionary with reason (empty permits), optional seconds and optional complete for focus or modal. Include permission classification, effectiveness or outcome data for listeners. Nonempty requirements fail closed without a policy. Use when for visible state conditions and policy for actor skills, equipment, ownership and access. Rechecked during use. Call cancel for external interruption or set suspended while another system owns control.

Listen to acquired and lifecycle for targeting and request results. Interactable.activity supplies start, updates and end for presentation. changed receives committed action and decision for effects, audio and downstream events. Only completion merges changes. Physical motion persists on release or cancellation. Use snapshot and restore on the owning body before entering the tree. Resolve IDs and validate the template with the spawning owner. Use [Persistence](persistence.md) for region capture and restoration.

Focus and modal own viewport events and restore mouse mode and FOV. Set in_place on an item that is used where it stands, such as the office computer. Its owner then moves the camera and the window pointer is hidden. Gate gameplay polling on captured because Godot Input retains global key state. Connect routed to the selected screen adapter. Mouse positions scale from the full viewport to surface_size. The screen input test records routed events. [Computers](computers.md) routes the same signals to a real guest display. F10 remains reserved for development.

## The use key and free pointer

Space is the action button. Look at a thing and press it to use it. Picking up and collecting need the free pointer, as the user asked on 2026-12-20, so Space never takes what the player happens to look at. Space does put down or use an item already in hand. R turns what is in hand. A thing with several uses has [parts](#parts-and-things-that-hold-an-item) to aim at. Press Alt to stop the view turning and show the mouse pointer, and again to look around. A screen, the menu or the inventory takes the mouse while it is open, and the free pointer comes back after it. Space acts on what is under the pointer, also on the inventory bar. Every key can be changed in the menu, and the user's own file may differ from these defaults. A captured computer keeps focus until Escape.

While looking around, left click does the same as Space, and nothing happens without the orange ring. In Free pointer mode, the pointer is context-aware:

- **Left click** adapts to what is under the pointer: operates action buttons, switches, plugs, `TouchPart`s and non-pick-up-able controls (including tap-vs-hold, and tap-to-plug / drag-to-move on loose plugs); taps a pick-up-able item to open **Examine mode**; drags any movable item until released; clicks Quick bar buttons; and places an item already in hand.
- **Right click** taps to operate and use orange targets (or use/write with a held item on an orange target spot). **Right click + drag** smoothly rotates the camera (except when drawing on a writing surface).
- **Scroll wheel** always zooms the camera in and out (resets smoothly when leaving Free pointer mode).
- **Edge panning** slowly turns the camera when moving the pointer or a held/dragged object into the outer screen border.
- **Escape** (`interaction_cancel`) cancels an active action or held item. Hold the middle button (or press R) to rotate movable props.
- Ending the free pointer keeps an item in hand, so it can be carried across the room. Space puts it down. It cancels a HOLD action begun with the mouse.
- With a storable item in hand, Q puts it straight into the inventory.
- An action begun with the pointer keeps its target until it ends, wherever the mouse or view goes. Distance and solid objects in the way still end it.
- Opening a screen, the menu or another window pauses pointing and returns the mouse mode. pointer.wanted remembers what the player asked for.
- Interactor owns this: pointing and pointer give the state. The prompt follows the pointer and the cursor becomes a hand over usable items.
- Choice, 2026-12-19: a web search found no addon that frees the pointer on a key. [Cogito](https://github.com/samaritan-sw/Cogito) is a full template. Judged from listings only. We extend our own targeting with the native project_ray_normal and confined mouse mode.

## Highlights

gameplay/interaction/interaction_highlight.gd marks what can be touched. The player makes it, so every room has it.

- Orange means that the thing can be read or operated. Things that can only be picked up, collected or inspected stay blue and need the free pointer, as the user asked on 2026-12-20. Interactor.key tells them apart.
- Pointer up: blue on everything with an available action in reach, stronger under the pointer, where a thing to read or operate turns orange. Looking around with empty hands: no marks on objects, only an orange ring round the crosshair over something to read or operate.
- Item in hand, with or without the pointer: orange frames on the places it can be used, stronger on the one aimed at, each with its name. The item itself is not coloured, and steps down to the right of a place it is aimed at, so that the place stays in view. The inventory bar turns orange round the item in hand.
- An item is outlined by its own meshes. Set Interactable.models when the visible model stands outside the body. Without meshes its collision boxes are framed.
- It uses material_overlay, so do not set that on a room object. The marks are depth tested and hidden things stay hidden.

To let a held item be used on something new, join the group held_uses and give a method held_uses(item) that returns [HeldUse](../gameplay/interaction/held_use.gd) places, each with a label, boxes to aim at and what to do. The frame, the prompt and Space then follow. Set keeps when the item stays in hand, as when a CD opens the shut tray. Drives, storage spots, plugs, wall hooks and writing surfaces do this.

Choice, 2026-12-20: native material_overlay with three small shaders of our own. The built-in stencil outline belongs to each material, so it would mean changing every material in the room. The outline shaders found on [Godot Shaders](https://godotshaders.com/shader/pixel-perfect-outline-shader/) were judged from a search listing only.

## Moving things

In the office press Alt and drag a loose prop or movable item. Mouse and mat, keyboard, calendar, pictures and clock are movable; big equipment and both boards stay fixed while their buttons, CRT screen, drives, plugs and telephone receiver retain their own actions. Aim a held plug at any free outlet its lead reaches, or use a loose plug to reconnect it. Aim a held wall item at its hook, or let go near it, to hang it again. Wheel to Slide clamp along desk on the lamp. The desk, shelving, filing cabinet and building fittings are heavy and remain fixed.

A MOVE action works on any body with a node named Handle beside its Interactable. The Handle extends MoveHandle, which the Interactor calls with the line of sight on each tick.

- PropHandle carries a RigidBody3D with a finite-time velocity servo so it still collides cleanly. It preserves the local grab offset on pickup, glides on a horizontal drag plane across gaps and desk edges so depth never lurches, and smoothly transfers height between surfaces (lifting over low loose things such as disks and paper). Hold **Shift** while dragging to switch to a vertical lift plane; once set, the object stays locked at that height while dragging horizontally instead of pulling back down to the table. Dragging a held item near a compatible insertion or attachment spot (such as a CD near an open CD-ROM tray, a floppy near its drive, a plug near an outlet, or a cassette near a deck) magnetically snaps and guides it onto the target. While dragging, InteractionHighlight draws a subtle landing ring and vertical plumb line onto the surface beneath the object for clear 3D depth perception. upright stands it up. draw_up lifts steep pens vertically before moving sideways, keeping collisions enabled.
- Fixed things are on physics layer 1, loose things on layer 2. Layer 3 holds boxes that only the pointer meets, such as those of the curtains. Project Settings names these and the render layers. The player walks through loose things and can target both.
- rooms/office/loose.gd shows a prop built this way, and rooms/office/lamp_handle.gd an arm with joints.
- The prompt stands in the bottom right corner.
- A body made of many shapes needs contact_monitor on. Without it Jolt merges their contacts and a cup with a handle stands at a slant.
- Check: tests/ui/handling.gd, which cargo dev test runs. Add --keep-pictures in a small window to see it.
- Choice, 2026-12-19: Jolt, which is built into Godot 4.8, replaces the older default engine. No add-on is needed. [First person prop pickup](https://github.com/cptfurball/basic-first-person-prop-pickup) (CC0) is for Godot 3. Its source was read and only the idea of steering by velocity is used. [Cogito](https://cogito.readthedocs.io/) (MIT) is a whole template and was judged from its documents only.

## Examine Mode

Press **E** (`examine`, remappable in settings) while looking at any item in normal first-person view—or while holding an item—to open [ItemInspector](../gameplay/examine/item_inspector.gd) without using the free pointer. You can also open it from **Examine** in the inventory window.

- **3D inspection** — drag to rotate in camera space, right-drag to pan, scroll to zoom. Hover and click highlighted `TouchPart`s directly on the 3D model to operate them (such as Play, Rewind, or Window on the cassette player).
- **Context-aware actions** — the bottom bar shows only what applies to the item itself: **Read** / **Read text** (opens [BookReader](../gameplay/reading/book_reader.gd) for books or a plain-text sheet for printouts/notes), item actions, **Add to inventory**, **Hold**, and **Drop**. When opened by dragging a pen or pencil onto a notepad in the inventory, left-dragging on the real 3D page writes directly onto the item's live `WritingSurface` while right-drag rotates it.
- Grip position is local to the prop and the first pickup position is in world coordinates. Examining alone leaves no mark.

Choice, 2026-12-22: studied open-source Godot 4 and Unity first-person puzzle/escape/immersive-sim projects—[COGITO](https://codeberg.org/Phazorknight/Cogito) (MIT), [ImmersiveSimGodotController](https://github.com/eucomoareia/ImmersiveSimGodotController) (MIT), [godot-immersive-first-person-toolkit](https://github.com/CrookedSmileStudios/godot-immersive-first-person-toolkit-dev), [BeforeOpeningTime](https://github.com/Witchoy/BeforeOpeningTime), and [Unity-FirstPersonInteractionToolkit](https://github.com/stevenharmongames/Unity-FirstPersonInteractionToolkit) (MPL-2.0, design reference only). Built natively in Godot 4.8 on top of `PauseScreen`, `SubViewport`, `Interactable`, `TouchPart`, and `ItemSlot` so it integrates directly with DarkStar's saved entity state and requires no external addon.

## Inventory

The office has one [inventory](../gameplay/inventory/inventory.gd), the Inventory node. An item is in one location at a time: world, inventory, drive, storage or slot. The same entity keeps that location in interaction state, and the room restores visibility and physics from it.

- **Definition** — a [PropDefinition](../gameplay/inventory/prop_definition.gd) in resources/definitions/props gives the title, weight, kind (CD, Floppy or small, which storage spots use) and tool. Every LooseProp can be collected, also without one. So can the small wall items that hang on a hook: the two pictures, clock and calendar. Big and useful things stay where they are, as the user decided on 2026-12-20: the wipe board, notice board, computer, printer, telephone, modem, speakers, power strip, radio, floor lamp and ironing board. Their buttons, plugs and slots still work. Give new fixed furniture a block in layout.tscn and fit a model to it in furnishings.gd.
- **Collecting** — a click picks up every loose thing the same way, or press **E** and click **Add to inventory**. Q, dropping it on the bar or the Add button beside the bar puts it away.
- **Quick bar** — the [bar](../gameplay/inventory/bar.gd) is always in view at the bottom and shows up to nine carried items as [pictures](../gameplay/inventory/item_picture.gd) taken from their own models. Keys 1 to 9 take one in hand, and the same key puts it back. With the free pointer, click them. An item keeps its number while it is in the hand. The line above names what is held and what it works with.
- **Window** — I or the Inventory button opens the [picker](../gameplay/inventory/picker.gd), which pauses play. A 3-column grid of [ItemCard](../gameplay/inventory/item_card.gd) tiles on the left shows each carried item with its hotbar number and active status (`PLAY`, `IN`); selecting an item opens its focused detail and action panel on the right (hero preview that opens 3D Examine on click, live status, the item's own actions, **Hold**, **Examine**, and **Drop**). No compatibility hints or spoiler buttons are shown—drag one item card onto another to discover what works together. Double-click a card to hold it, press **E** to examine the selected item, or press I / Escape to close.
- **Item-to-item framework (`ItemPair`)** — to let any two carried items interact inside the inventory without editing inventory code, join [ItemPair](../gameplay/inventory/item_pair.gd)`.GROUP` and implement `item_pairs(item: Interactable) -> Array[ItemPair]`. Bidirectional drag-and-drop discovers providers automatically. `ItemSlot` (cassette + player) and `WritingSurface` (pen/pencil + notepad) both use it.
- **Places** — a HeldUse has a plain name, set with named(). Its second argument does the job straight from the window.
- **Storage spots** — a [StorageSpot](../gameplay/inventory/storage_spot.gd) has places, each with a size. Let go of a fitting item over an empty place, or choose Put something in. The item is held still and moves with the spot. Give each spot a permanent id, because saves keep it. Set opened on a spot that can be shut. To add one, copy _compartments in rooms/office/furnishings.gd.
- Check: tests/ui/inventory.gd and tests/office_storage.gd.

Choice, reviewed 2026-12-20: native Resources for definitions and our own storage spots. [GLoot](https://github.com/peter-kish/gloot) (MIT) and [Inventory System](https://github.com/expressobits/inventory-system) bring separate item models beside our saved entities. The storage spot follows the idea of the [snap zone](https://godotvr.github.io/godot-xr-tools/docs/snap_zone) in Godot XR Tools, which depends on VR hands.

Choice, 2026-12-20, for the quick bar, with the source opened: [Inventory System](https://github.com/expressobits/inventory-system) (MIT) has its hotbar in a C++ extension on its own item stacks. [GLoot](https://github.com/peter-kish/gloot) (MIT) has slots but no bar, also on its own items. A 2024 copy of [Cogito](https://github.com/samaritan-sw/Cogito) (MIT) has a hotbar that needs a drawn icon for each item. The listed SwiftInv repository no longer exists. None makes pictures from models, and each would replace our saved entities, so ours is native Controls with a SubViewport for each picture. Numbered places come from them.

## Writing

A [WritingSurface](../gameplay/writing/writing_surface.gd) is an area that the right tools mark while the use key or left button is held. The wipe board takes markers and the wiper. All flat paper objects (notepad, sticky notes, bills, letters, printouts, receipts, envelopes, folded notes, weekly planner, printer paper, books/notebooks and the wall calendar) take pens and pencils; on curved or XPBD-deforming [PaperSheet](../gameplay/interaction/paper_sheet.gd) props, `WritingSurface.sync_sheet` conforms the ink overlay to the live paper mesh. Anywhere else the tool is only carried, and Space puts it down.

- **Tools** — a [WritingTool](../gameplay/writing/writing_tool.gd) in a PropDefinition gives the kind, colour, width and the point that touches. A tool with wipes set cleans instead.
- **A new surface** — add the node with X right, Y up and Z out, set size and tools, and call belong with its Interactable. A LooseProp does that for its direct children.
- **In the hand** — a surface offers a HeldUse with draw set. The Interactor calls it on each tick that it is aimed at. PropHandle.present holds the tool against the surface, and a marker shows its Open part instead of its capped Model.
- **Let go** — a tool with a home() on the surface goes back to it when it is let go there, if the place is free. The three markers and the wiper lie end to end in the tray of the wipe board, so that none hides another.
- **In the inventory** — when both a `WritingSurface` (such as the notepad) and a matching `WritingTool` (pen or pencil) are carried, dragging one card onto the other triggers `WritingSurface.item_pairs` via `ItemPair` and opens the real 3D item in [ItemInspector](../gameplay/examine/item_inspector.gd) so the player writes directly onto the live 3D page and refreshes the item's thumbnail on close.
- **Saving** — keep puts the marks as a PNG in the state of the keeper when the room is saved. The pad keeps them when carried or stored.
- Check: tests/ui/writing.gd.

Choice, 2026-12-20: the native Image and ImageTexture, drawn on by our own small script. [GDDraw](https://store.godotengine.org/asset/ardonyx-apps/gddraw/) works in the editor and [GPU Texture Painter](https://www.godotengine.org/asset-library/asset/4486) paints whole meshes through the renderer, which would be harder to save and test. Judged from listings only.

## Parts and things that hold an item

The user chose on 2026-12-20 to aim at the part instead of choosing from a list, so in normal look one spot does one thing and no key changes the choice.

- **Parts** — [TouchPart](../gameplay/interaction/touch_part.gd).add(item, name, box) marks a part. Give an action the same name as its point and it is offered there, before those of the whole thing. Its label stands beside the crosshair, and with the pointer up the part has an orange frame. Make parts at least 3 cm wide.
- **Tap or hold** — when the first action is INSTANT and another is TIMED at the same spot, a tap does the first and holding does the other. Letting go early stops it. The power button of the computer does this.
- **Holding an item** — an [ItemSlot](../gameplay/inventory/item_slot.gd) below a thing lets it hold one other item. Set id, noun, part and accepts. The thing then offers Choose, Take out and, with a fitting item in hand, Insert or Swap. Take out always works, also while the thing runs. Connect filled and emptied to react, and read content. Saves keep it in the location slot, with the id in state.spot.
- **Giving back** — call Inventory.give for anything that comes out of something. The item goes into the hand, or into the inventory when the hand is full, there is no room or the thing is itself carried. The CD and floppy drives do this too.
- Examples: the cassette player has Play, Rewind and Window. An open drawer closes by its front and takes things inside. The CD tray closes by its lip. The chair has its height lever at the right edge of the seat. The lampshade of the ceiling light is blue and takes Swing, as the user asked on 2026-12-22: drag it with the free pointer and it leans after the hand on its cord; let go and it swings from there at the speed it had and dies down, the light swinging with the bulb. rooms/office/pendant.gd runs it, and a swing is not saved.
- The computer works by its real buttons. Power: tap to switch on or shut down, hold to force off. Reset, the small button beside it, restarts at once and ends a call. The CD button opens the tray, and the floppy button ejects. The drive openings still take and give back disks.
- Check: tests/ui/media.gd and tests/ui/action.gd.

## Cassettes

A [TapePlayer](../gameplay/tape/tape_player.gd) below a body with an Interactable makes it play tapes. The portable player on the side table and the cassette deck in the big radio each have one. Aim at the keys to play, stop and rewind, and at the window to take the tape out or choose one. A held tape fits both, which turn orange. Set live for a machine that needs power, treble and volume_db for its speaker, and narrow when only the window takes the tape. On the radio, the tape and the programme stop each other.

- **A new tape** — add a PropDefinition with kind Cassette and a [TapeRecording](../gameplay/tape/tape_recording.gd), which lists the sounds it plays in order, then a row in TAPES in rooms/office/clutter.gd. Register music through [Assets](assets.md).
- Each tape keeps its place in state.wound. It stops at the end, and Play then winds back first.
- The player keeps playing in the inventory, from the player's pocket. Like every sound it waits while play is paused.
- The player holds its tape in an ItemSlot. Saves keep it, its place and whether it was playing.
- Check: tests/ui/media.gd.

## Reading

A [BookText](../gameplay/reading/book_text.gd) in resources/definitions/books has a title, a subtitle and sections of plain text. Put it in the text field of a LooseProp, and the thing offers Read, both where it lies and in the inventory window. The [reader](../gameplay/reading/book_reader.gd) divides the text into pages, makes the contents page and remembers the page in state.page. Closing a book opened from the inventory goes back there. For a book on the office shelf, add a line to TEXTS in rooms/office/bookshelf.gd.

Tag an action with Inventory.CARRIED to offer it in the inventory window beside Take out. Read and the cassette buttons do this.

Choice, 2026-12-20: native Labels on two pages, with our own page division, because RichTextLabel does not divide text into pages. The Godot asset library had one candidate, [Markdown Book](https://godotengine.org/asset-library/asset/3009), whose MPL licence is not on our list. Judged from its listing only.

## Settings and keys

gameplay/settings/game_settings.gd stores the key map and view settings in a readable .cfg file, and ui/settings_menu.tscn is the Escape menu that edits it. The office keeps its file in rooms/office/controls.cfg. To reuse the same keys elsewhere, add the menu to a room, set its player and point path at that file.

- The menu pauses the game and saves each change at once. Choosing a key that is in use swaps the two.
- Escape always reaches the menu through its own menu action, which cannot be changed. An action or screen in use takes Escape first.
- To add a setting for a new action, add it to project.godot and to ACTIONS. Show key names with GameSettings.label.
- F10 and the mouse wheel cannot be chosen. Exported games cannot write beside the room, so GameSettings.writable keeps their file under user://.
- Look speed follows mouse counts, not the window size. Full screen is exclusive. Godot's own Alt+Enter shortcut is off, since Alt frees the pointer and Enter goes to the computer.
- A tap shorter than one physics tick still counts.
- Checks: cargo dev unit settings, then tests/ui/menu.gd, which cargo dev test runs.
- Choice, 2026-12-19: [KoBeWi Input Remap](https://github.com/KoBeWi/Godot-Input-Remap) (MIT) does not support physical keys, which all our actions use. The [Maaack](https://github.com/Maaack/Godot-Input-Remapping) and [seloc0des](https://github.com/seloc0des/godot-settings-menus) menus (MIT) are much larger frameworks. We use the native InputMap and ConfigFile.

## Verification

Prefix runtime commands with cargo dev debug. Use aim office_ceiling_switch, input interaction_pointer press, interaction, input interaction_pointer release and item office_ceiling_switch. Aim only turns the room camera. The query shows the target, action decisions, last six stages, owner, ray count and microseconds. Inspect item for state and point coordinates.

Run cargo dev unit interaction, then cargo dev play run with interaction, interaction_pointer and interaction_limits. In the console use input interaction_pointer press and release, then pointer ENTITY with move, press, release, use, use_release, zoom_in or zoom_out. The last scenario exercises occlusion, range, focus loss, mapped pointer and keyboard events and 100 then 1,000 extra bodies. interaction/us is a per-tick observation, not a benchmark threshold.

**Status and open work** — targeting, staged actions, carrying and state motion are tested in the office. The production player in gameplay/player carries the Interactor and uses the computer in the office. The office inventory handles removable media and small things. Skill and access policies remain open.

**Decisions and limits** — The player is a small native CharacterBody3D. The open-source controllers found, such as [Brackeys](https://github.com/Brackeys/brackeys-proto-controller) (CC0) and [Quality First Person Controller](https://github.com/ColormaticStudios/quality-godot-first-person-2) (MIT), were judged from their listings only, and a quiet indoor walk needs little code. [snddude](https://github.com/snddude/godot-interaction_system) uses a ray and signals. [MASSHUU12](https://github.com/MASSHUU12/godot-interaction-system) is archived. Both are MIT. The native Godot 4.8 implementation keeps that simple component pattern and integrates typed content, input ownership and physics tests without maintaining an addon. No third-party code imported. StateMotion sets discrete poses and needs authored sweep clearance. CarryBody supports static sockets and gravity drops, without moving attachment parents. The three interaction scenarios add collision-only targets to the office with fixture setup. They use its player and camera on a separate collision layer. Reload the office to remove them.
