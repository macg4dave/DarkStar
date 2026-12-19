# DarkStar

- Follow [asset reuse](docs/assets.md) in order. Search the project, find suitable free open assets, adapt existing work, then create only if necessary. Verify rights and catalogue before use. Reuse modular pieces and preserve visual consistency.
- Prefer free open-source tools. Before building a major system, compare native features and established open implementations for compatibility, maintenance, licensing, performance and code quality. Record significant decisions in the owning note.

- Work autonomously within scope. Check Git status, preserve unrelated changes and ask only for missing decisions or access. Do not publish without approval.
- Use [the index](docs/index.md) to select only relevant subsystem notes. Check local AGENTS.md in affected directories. Search definitions and references with rg, read narrow ranges and trace execution before editing. Skip unchanged context.
- Fix root causes. Reuse existing components. Prefer small composed scenes, native Godot 4.8 APIs and typed GDScript with explicit signatures. Use snake_case paths and functions, PascalCase types and nodes, CONSTANT_CASE constants. Avoid speculative abstractions and dependencies.
- Verify the intended outcome and likely regressions with the cheapest decisive check. Run python tools/dev.py test for project changes. Use focused logs, debugger, MCP trees, properties, input assertions and metrics for runtime questions. Filter failures and avoid repeating equivalent checks.
- Capture and inspect screenshots only for visual defects, significant appearance changes or questions code and runtime data cannot resolve.
- Update affected notes for meaningful changes to behavior, interfaces or decisions. Keep summaries short. Omit session histories and routine narration.
