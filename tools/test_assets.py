"""Offline catalogue regression checks using disposable files."""
import hashlib
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from assets import add, digest, validate
from discover import search


class CatalogueTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(tmp.name)
        self.original = Path("source.wav")
        self.original.write_bytes(b"fixture")
        self.evidence = Path("license.txt")
        self.evidence.write_text("Synthetic test record")
        self.row = dict(id="tone", source="https://example.org/tone", author="Fixture",
                        license="CC0-1.0", license_url="https://example.org/license",
                        attribution="none", fit="test only", changes="none", verified=True,
                        tags=["beep", "test"], path="assets/audio/tone.wav",
                        original_sha256=digest(self.original))

    def test_reject_before_copy(self):
        for patch in [dict(verified=False), dict(license="CC-BY-NC-4.0"),
                      dict(license="CC-BY-4.0"), dict(path="assets/../bad.wav"),
                      dict(original_sha256=hashlib.sha256(b"other").hexdigest())]:
            with self.subTest(patch=patch), self.assertRaises(ValueError):
                add([], self.row | patch, self.original, self.evidence)
            self.assertFalse(Path("assets").exists())

    def test_reuse_and_drift(self):
        add([], self.row, self.original, self.evidence)
        rows = [self.row]
        self.assertEqual(list(search("BEEP tone", "local", rows))[0][0], self.row["path"])
        with self.assertRaises(ValueError):
            add(rows, self.row, self.original, self.evidence)
        Path(self.row["path"]).write_bytes(b"modified")
        with self.assertRaisesRegex(ValueError, "changed"):
            validate(rows)

    def test_untracked(self):
        Path("assets").mkdir()
        Path("assets/other.png").touch()
        with self.assertRaisesRegex(ValueError, "uncatalogued"):
            validate([])


if __name__ == "__main__":
    unittest.main()
