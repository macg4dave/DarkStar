# Dialogue

**Owner** — gameplay/dialogue/dialogue_popup.gd shows scripted conversations in a text pop-up. People in the game exist only this way. They have no bodies, routines or simulation.

## Write a conversation

Copy tests/content/dialogue_demo.tres to resources/definitions and change its id. A [definition](content.md) has a speaker and a list of lines.

| Field | Meaning |
| --- | --- |
| text | Required, for a line and for a reply |
| id | Optional. Names a line so that others can lead to it, or a reply so that the game hears of it |
| speaker | Optional. Another speaker for this line |
| next | Optional. The line to go to, or end. Without it the next line in the list follows |
| replies | Optional. Choices for the player, each with text and optional id and next. Not together with next |

cargo dev content check reports blank text, unknown fields and jumps to missing lines. Keep test conversations in tests/content.

## Show it

Give a room one DialoguePopup and set its interactor to the player's.

Press 1–9 on the number row to pick a numbered reply immediately. Use arrows and
Enter or click for any reply. Number keys leave Continue and Close alone.
The existing Godot buttons use StyleBoxFlat for separate hover and keyboard focus cues.

- **From an object** — add a DialogueTrigger beside its Interactable. Set popup, dialogue and the id of the action that starts it. To allow it only once, use the when and changes fields of the action.
- **From the game** — call popup.play(dialogue) from the owner of the event, such as a function connected to its signal.

The pop-up pauses the game. Enter, Space or a click continues, arrow keys choose and Escape leaves. A conversation waits while the game is paused or the player is in the middle of an action, so it never takes keys meant for a computer. Waiting ones open in order, and the same one waits only once. Connect replied(dialogue, reply) and finished(dialogue, completed) to react. completed is false after Escape.

**Status and open work** — the checks ring the office phone with resources/definitions/office_phone_call.tres. Its text is temporary, so since 2026-12-22 the phone does not ring by itself in play. Lines have no conditions and waiting conversations are not saved.

**Checks** — cargo dev unit dialogue for definitions, then tests/ui/dialogue.gd for the window, which cargo dev test runs. Add --keep-pictures in a small window to see it.

**Decisions** — on 2026-12-19 the user replaced the NPC simulation with scripted pop-ups. [Dialogue Manager](https://github.com/nathanhoad/godot_dialogue_manager) (MIT) is the main ready-made choice. It was judged from its listings only, and support for Godot 4.8 was not confirmed. It adds its own file format and editor, which short conversations do not need. Reconsider it for long branching ones.
