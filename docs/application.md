# Application

- Purpose and entry — project.godot opens rooms/office/office.tscn. Play and cargo dev office use the same scene.
- Contract and dependencies — HomeOffice is a Node3D using Godot 4.8 standard and Forward+. The empty core/main.tscn remains for test cleanup and the export guard.
- Status and open work — no release targets defined.
- Checks — tests/run.gd checks the configured scene root. The smoke run exercises 30 headless frames.
- Decisions — prefer .tscn and .tres. Track .uid and production .import files. Consult the installed class reference or [4.8 docs](https://docs.godotengine.org/en/4.8/).
- Export selected scenes and dependencies only. Exclude tests, tools, docs, source_assets, .local and override.cfg. Inspect release contents for development files and listeners.
