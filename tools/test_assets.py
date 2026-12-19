"""Offline catalogue regression checks using disposable files."""
import hashlib
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
import json
import zipfile

from assets import add, digest, extract, validate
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

    def test_license_preservation(self):
        row = self.row | dict(license="CC-BY-3.0", attribution="Fixture by Test Author")
        add([], row, self.original, self.evidence)
        saved = json.loads(Path("source_assets/catalogue.json").read_bytes())
        for key in ("author", "source", "license", "license_url", "attribution"):
            self.assertEqual(saved[0][key], row[key])
        Path("source_assets/originals/tone/license.txt").write_text("different")
        with self.assertRaisesRegex(ValueError, "license.txt"):
            validate(saved)

    def test_archive_and_dependencies(self):
        with zipfile.ZipFile("pack.zip", "w") as pack:
            pack.write(self.original, "audio/tone.wav")
            pack.writestr("../unrelated", b"extra")
        extract(Path("pack.zip"), "audio/tone.wav", Path("selected.wav"))
        self.assertEqual(Path("selected.wav").read_bytes(), self.original.read_bytes())
        with self.assertRaisesRegex(ValueError, "dependencies"):
            add([], self.row | dict(dependencies=["missing"]), self.original, self.evidence)
        self.assertFalse(Path(self.row["path"]).exists())


if __name__ == "__main__":
    unittest.main()
