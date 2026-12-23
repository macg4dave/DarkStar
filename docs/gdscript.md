# GDScript

- Purpose and entry — standards for DarkStar's GDScript, for Godot 4.8. Based on the official [style guide](https://docs.godotengine.org/en/4.8/tutorials/scripting/gdscript/gdscript_styleguide.html) and [static typing guide](https://docs.godotengine.org/en/4.8/tutorials/scripting/gdscript/static_typing.html). Rules here win where they differ. [Rust](rust.md) sets when to use each language.
- Checks — cargo dev unit NAME loads the changed code. The editor and MCP lsp-diagnostics show warnings, which the command-line checks do not.

## Before writing

1. Run `cargo dev functions PATHS` on the target files and folder, `rg` for existing owners and follow [work with what exists](assets.md#work-with-what-exists). Reuse or widen an existing script, component or shared owner before writing anything new, and delete superseded code in the same change.
2. Search the Godot 4.8 class reference. Confirm that a method or property exists in 4.8 instead of recalling it. Many online examples are for Godot 3.
3. Search online as set out in [find before making](assets.md#find-before-making).
4. Write only what is left, in the folder that owns the feature. Use snake_case paths and functions, PascalCase types and nodes, CONSTANT_CASE constants.

## Types

- Type every variable, parameter, return value and signal argument. Use := when the right side makes the type obvious.
- Type collections, as in Array[Node3D] and Dictionary[String, int], and loop variables when the collection is untyped.
- Avoid Variant outside parsing, saved data and console commands. Convert to a typed value at that boundary.
- as returns null when an object has the wrong type. Check the result before use, or assign to a typed variable so that a mistake fails at once.
- Call methods and connect signals directly, as in door.opened.connect(on_opened). Do not use call("name"), get("name") or has_method where a class, typed reference or Callable can express it.

## Structure and modular architecture

- Order a file as annotations, class_name, extends, description, signals, enums, constants, static variables, exports, variables, onready variables, engine callbacks, public methods, then private methods.
- Give each script one responsibility. Split one that gains a second reason to change. Compose small reusable scenes and child components instead of deep inheritance hierarchies or monolithic god-scripts.
- Never build a second script or helper for a responsibility an existing owner already handles (for example `TouchPart`, `ItemSlot`, `HeldUse`, `ItemShape`, `OfficeProp`, `PauseScreen`). Widen the owner and delete any replaced code in the same change.
- Parents call down to children. Children signal up. Name signals in the past tense. Do not reach across the tree with long or absolute paths. Use exports, groups or an injected reference.
- Use a Resource for definitions and settings, RefCounted for logic without a place in the world, and Node only for tree, physics or frame behaviour.
- Avoid autoloads. Keep state with its [owner](simulation.md).
- Keep lines under 100 characters in new code. Name numbers that carry meaning. Write comments for reasons, not for what the line says.

## Behaviour

- Fetch a value once per function and reuse it. Do not repeat a lookup in a condition and its result.
- Prefer signals, timers and physics callbacks to polling. Put movement and physics in _physics_process. Turn off processing that is idle.
- In code that runs each frame, avoid loading, allocation and tree searches. Use preload for fixed resources and cache node references. Measure before optimising further.
- Handle failure where it happens. Check loads, parses and file results, report with push_error and leave a valid state. Do not continue silently with an empty value.
- After await, check that the node and its targets still exist with is_instance_valid or is_inside_tree. Never await a signal that may not fire without another way out.
- Free what you create. Nodes outside the tree need free. Inside it use queue_free. Disconnect or end tweens, threads and processes in _exit_tree.
- A @tool script also runs in the editor. Guard game behaviour with Engine.is_editor_hint and never change files or saved scenes as a side effect.
- Shared resources are shared between instances. Duplicate one, or make it local to the scene, before changing it at runtime.
- Standalone scripts follow [hangs and crashes](verification.md#hangs-and-crashes).

## Finish

- Fix new warnings. Use @warning_ignore on one line only, with the reason.
- Add a focused test that fails without the change. Follow [testing](testing.md).
- Do not reformat or retype unrelated code in the same change.

## Status and open work

On 2026-12-19 all scripts were brought to the official style guide: spacing, line length, blank lines and enums. They have no warnings with every GDScript warning on except unsafe access and inferred types. Open: no automatic style check.

[GDScript Formatter](https://github.com/GDQuest/GDScript-formatter) 0.28.0 (MIT, Rust) was tried on a copy on 2026-12-19. It changed 73 of 77 files, about 2,400 more lines, mostly blank lines and wrapping. The unit suites still passed. Its structure check refused one file, where only added brackets differ, and 15 files changed again on a second pass. It is not adopted. If the user wants it, use it on new or edited files and repeat until nothing changes. [GDScript Toolkit](https://github.com/Scony/godot-gdscript-toolkit) (MIT, Python) has not been tried.
