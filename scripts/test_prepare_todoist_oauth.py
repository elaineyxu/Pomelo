import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest


class TodoistReleaseConfigurationTests(unittest.TestCase):
    def test_hardened_runtime_preserves_audio_and_notes_access(self):
        script = Path(__file__).with_name("prepare-todoist-oauth.py")
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "generated"
            subprocess.run(
                [sys.executable, str(script), "--host", "auth.example.com",
                 "--app-id", "ABCDEFGHIJ.com.elaineyxu.Pomelo", "--output", str(output)],
                check=True, capture_output=True, text=True,
            )
            settings = json.loads((output / "build-settings.json").read_text())
            entitlements = plistlib.loads(Path(settings["CODE_SIGN_ENTITLEMENTS"]).read_bytes())

        self.assertEqual(settings["ENABLE_HARDENED_RUNTIME"], "YES")
        self.assertIs(entitlements["com.apple.security.device.audio-input"], True)
        self.assertIs(entitlements["com.apple.security.automation.apple-events"], True)
        self.assertEqual(entitlements["com.apple.developer.associated-domains"],
                         ["webcredentials:auth.example.com"])


if __name__ == "__main__":
    unittest.main()
