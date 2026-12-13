"""Regression checks for the independent acceptance runner's credential handling."""

import importlib.util
from pathlib import Path
import tempfile
import unittest


path = Path(__file__).with_name("asr-correction-acceptance50-correct.py")
spec = importlib.util.spec_from_file_location("acceptance50_correct", path)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


class ActiveKeyTests(unittest.TestCase):
    def test_uses_last_nonempty_line_without_combining_keys(self):
        with tempfile.TemporaryDirectory() as directory:
            key_file = Path(directory) / "keys"
            key_file.write_text("old-key\n\nnew-key\n")
            self.assertEqual(module.active_key(key_file), ("new-key", 2))
            self.assertEqual(key_file.read_text(), "old-key\n\nnew-key\n")

    def test_rejects_empty_key_file(self):
        with tempfile.TemporaryDirectory() as directory:
            key_file = Path(directory) / "keys"
            key_file.write_text("\n")
            with self.assertRaisesRegex(ValueError, "key missing"):
                module.active_key(key_file)


if __name__ == "__main__":
    unittest.main()
