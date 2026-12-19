# Application

- Purpose and entry — project.godot selects core/main.tscn for startup. Shared startup infrastructure belongs in core/.
- Contract and dependencies — Main is a Node3D using Godot 4.8 standard and Forward+. No gameplay API or required autoloads.
- Status and open work — intentionally empty pending design. No release targets defined.
- Checks — tests/run.gd checks the configured scene root. The smoke run exercises 30 headless frames.
- Decisions — prefer .tscn and .tres. Track .uid and production .import files. Consult the installed class reference or [4.8 docs](https://docs.godotengine.org/en/4.8/).
- Export selected scenes and dependencies only. Exclude tests, tools, docs, source_assets, .local and override.cfg. Inspect release contents for development files and listeners.
