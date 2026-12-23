---
name: add-interaction
description: Add or change anything the DarkStar player can touch, hold, carry, use on something else or read, and any prompt, label or inventory screen. Use for new objects, controls, slots, tools and interaction complaints such as "confusing" or "cannot use X on Y".
---

# Add an interaction

The player must know, without trying, what a thing is, what a click will do and where an item goes. These rules come from the user's own play. Follow them even when the request does not mention them.

## Before building

1. Say in one sentence what the player expects from the look of the thing. A deck with a tape bay plays tapes. A drawer opens. If it looks as if it works, make it work or make it look otherwise.
2. List every object in the room that an item seems to fit, and make all of them take it. One that refuses is a bug, even if nobody asked for it.
3. Run `cargo dev functions PATHS` and `rg` on every file and folder you will touch, then follow the reuse and delete-before-add order in docs/assets.md#work-with-what-exists. Then look for something better than building it.
4. Read the sections of docs/interaction.md for parts, slots, held items and the inventory. Reuse and widen TouchPart, ItemSlot, HeldUse, OfficeControl, InteractionAction.make, Interactable.make, Inventory.add_carried and Inventory.give. Never build a parallel interaction, raycast, prompt, slot or drag system for one object; if an object already has custom handling you are replacing, delete the old code in the same change.

## Rules

- **One gesture, one meaning.** A click picks up anything loose. A click on orange reads or operates it at once. Holding and pulling moves it. Never give one kind of item its own gesture.
- **Aim at the part.** Each button, key, lid or slot does its own job. No menus of choices and no key that cycles them.
- **Colours.** Orange can be read, operated or takes the item in hand. Blue can only be moved. Nothing else is marked.
- **Big or useful things stay put.** The player uses a computer, radio or wipe board where it stands, and cannot pick it up, drag it or put it in the inventory. Only small things can be carried.
- **Names.** Give everything a plain title, as printed on a shop label: Floppy disk 1, not Floppy or a node name. Name every HeldUse with named(). Labels say the deed: Take out Bach, not Use.
- **The item in hand never hides its place,** and is never coloured like it.
- **What goes in comes out,** at any time, by aiming at the same part, and into the hand.
- **Carried things work from the inventory.** They show a picture, what they work with and a button for each thing they can do.
- **Say why not.** When nothing happens, tell the player the reason in a few words, such as It has no power.
- **Keys.** Put new ones in GameSettings.ACTIONS so that the player can change them, and show them with GameSettings.label.

## Check

Play it through, as the player would. Do not put an item in the hand or inventory by code and call it tested: that hid markers that could not be clicked. Test before use, after use, after letting go, and with things prepared in another order, such as a disc put in before the computer starts. tests/ui/reach.gd takes every loose object in the room with the real pointer, and tests/vm/home_room.gd clicks on the real screen.

1. Add the case to tests/ui/inventory.gd through real input: hold the item, use it, take it out again. Its check_rules tests names and parts of every object.
2. Aim from standing height and from the side, and with another object nearby. Aiming only from straight ahead has hidden bugs.
3. Take a picture in a small window with --keep-pictures. Ask whether someone who has never played could say what is held, what is aimed at and where it goes. If not, fix that before reporting.
4. Save and load with the item inside, and update docs/interaction.md.
