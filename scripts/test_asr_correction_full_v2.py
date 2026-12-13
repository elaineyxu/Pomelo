"""Regression checks for frozen correction subsets before any paid requests."""

from hashlib import sha256
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("asr-correction-full-v2.py")


class FrozenSubsetTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.run = self.root / "v2"
        self.run.mkdir()
        manifest = [{"id": "one"}, {"id": "two"}]
        transcripts = {"qwen": []}
        self.files = {}
        for name, value in (("case-manifest.json", manifest),
                            ("scored-transcripts.json", transcripts)):
            path = self.run / name
            path.write_text(json.dumps(value))
            self.files[name] = sha256(path.read_bytes()).hexdigest()

    def execute(self, sample_ids):
        config = self.root / "config.json"
        config.write_text(json.dumps({
            "model": "fake-model", "arms": ["E2"],
            "sampleIds": sample_ids,
            "v2ManifestSHA256": self.files["case-manifest.json"],
            "v2TranscriptsSHA256": self.files["scored-transcripts.json"],
        }))
        return subprocess.run([
            sys.executable, str(SCRIPT), str(config), str(self.root / "missing-key"),
            str(self.run), str(self.root / "missing-audio"),
            str(self.root / "missing-audio"), str(self.root / "output"), "--dry-run",
        ], capture_output=True, text=True, check=False)

    def test_valid_subset_exits_before_key_or_audio_access(self):
        result = self.execute(["two"])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("validated 1 cases, 1 arms", result.stdout)
        self.assertFalse((self.root / "output").exists())

    def test_unknown_or_duplicate_ids_are_rejected(self):
        for ids in (["unknown"], ["one", "one"]):
            with self.subTest(ids=ids):
                result = self.execute(ids)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Invalid sample selection", result.stderr)


if __name__ == "__main__":
    unittest.main()
