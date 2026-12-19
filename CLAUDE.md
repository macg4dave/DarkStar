@AGENTS.md

# Claude Code

AGENTS.md holds the shared rules for Codex and Claude. Change shared rules there and keep only Claude-specific notes here.

- Shared skills live in .agents/skills. Each .claude/skills entry only points to its shared copy.
- Nested CLAUDE.md files import the AGENTS.md beside them and load when you read files there. Add both when a directory needs local rules. python tools/dev.py docs checks the pairs.
- Inspect the typed variant template with python tools/dev.py content --demo show beta.
- Run long checks in the background alongside independent work. Never run two Godot sessions at once because they share .local files.
