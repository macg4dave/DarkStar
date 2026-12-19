import unittest
from check_docs import problems

GOOD = {
    "AGENTS.md": "See [index](docs/index.md).",
    "CLAUDE.md": "@AGENTS.md",
    "docs/index.md": "# Index\n[Core](core.md#open-work)",
    "docs/core.md": "# Core\ncore/save.gd writes prefabs/GROUP and source_assets/NAME.blend\n## Open work\nNone",
    ".agents/skills/go/SKILL.md": "Steps",
    ".claude/skills/go/SKILL.md": "Read .agents/skills/go/SKILL.md",
}

class DocsTest(unittest.TestCase):
    def expect(self, changes, message):
        notes = {**GOOD, **changes}
        notes = {name: text for name, text in notes.items() if text is not None}
        found = problems(notes, {*notes, "core/save.gd"})
        self.assertEqual(len(found), 1 if message else 0, found)
        if message:
            self.assertIn(message, found[0])

    def test_valid(self):
        self.expect({}, "")

    def test_links_and_paths(self):
        self.expect({"AGENTS.md": "[x](docs/gone.md)"}, "missing link")
        self.expect({"docs/index.md": "[Core](core.md#gone)"}, "missing heading")
        self.expect({"AGENTS.md": "Run core/gone.gd."}, "missing path core/gone.gd")

    def test_agent_pairs(self):
        self.expect({"core/AGENTS.md": "Rules"}, "needs a CLAUDE.md")
        self.expect({"core/CLAUDE.md": "@AGENTS.md"}, "needs an AGENTS.md")
        self.expect({".claude/skills/go/SKILL.md": None}, "needs a .claude/skills entry")

    def test_size(self):
        self.expect({"AGENTS.md": "word " * 551}, "over 550 words")

    def test_notes(self):
        self.expect({"docs/extra.md": "Open work: none"}, "add it to docs/index.md")
        self.expect({"docs/core.md": "# Core\n## Open-work"}, "state its status")

if __name__ == "__main__":
    unittest.main()
