import importlib.util
import json
from pathlib import Path
import unittest


path = Path(__file__).with_name("asr-e3-end-to-end.py")
spec = importlib.util.spec_from_file_location("asr_e3_end_to_end", path)
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class E3PayloadTest(unittest.TestCase):
    def test_sends_only_primary_and_alternative_transcripts(self):
        payload = runner.correction_payload("claude-sonnet-5-5", "frozen prompt",
                                            "千问原稿", "ElevenLabs alternative", 2048)
        self.assertEqual(payload["system"], "frozen prompt")
        self.assertEqual(payload["max_tokens"], 2048)
        parts = payload["messages"][0]["content"]
        self.assertEqual([json.loads(part["text"]) for part in parts],
                         [{"primary_transcript": "千问原稿"},
                          {"alternative_transcript": "ElevenLabs alternative"}])
        self.assertNotIn("reference", json.dumps(payload))


if __name__ == "__main__":
    unittest.main()
