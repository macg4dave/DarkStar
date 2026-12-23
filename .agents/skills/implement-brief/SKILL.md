---
name: implement-brief
description: Implement or continue a DarkStar feature brief listed in docs/overview.md, such as npcs, world-stuff or vm-setups. Use when asked to build, continue or check progress on a brief.
---

# Implement a brief

1. Find the brief and its status in docs/overview.md, which also says where its text is. If the user named none, ask which one.
2. List its headings with rg -n '^## ' on the file. Read the objective, the demonstration and the working instructions, then each section as you reach it.
3. Compare the requirements with the code and the linked subsystem note. List what is missing. Existing code and notes win over assumptions in the brief about what exists.
4. Check dependencies. If another brief's system is missing, use a clearly named test adapter as the brief allows. Do not fake production behaviour.
5. Before writing each slice, run `cargo dev functions PATHS` and `rg` on the affected folders and follow the modular reuse and delete-before-add workflow in docs/assets.md#work-with-what-exists. Reuse or widen existing owners listed in docs/simulation.md instead of building parallel systems or per-feature wrappers. Build in small working slices: definitions, owner and interfaces, persistence, console commands, then the demonstration. Delete any superseded code or dead paths in the same change and audit `git diff` for duplicate systems. Keep demo content in tests/ or prefabs/demo.
6. Verify each slice with the cheapest decisive check in docs/testing.md. Finish with the brief's demonstration as an automated scenario and cargo dev test.
7. Update the subsystem note, docs/index.md and the status row in docs/overview.md. Add to AGENTS.md only rules needed for most tasks, even when a brief asks for more.
8. Report what works, what was verified and which requirements remain open.

Leave the brief unchanged. Commit or push only when asked.
