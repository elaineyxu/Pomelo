#!/usr/bin/env python3
"""Check chunk boundaries and timestamp-based stitching without API calls."""

import importlib.util
from io import BytesIO
from pathlib import Path
import unittest
import wave


SCRIPT = Path(__file__).with_name("asr-e4-chunked-benchmark.py")
SPEC = importlib.util.spec_from_file_location("e4_chunked", SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class ChunkTests(unittest.TestCase):
    def test_overlap_requires_future_audio_before_release(self):
        parts = MODULE.segments(26, 12, 0.35)
        self.assertEqual([(p["coreStart"], p["coreEnd"]) for p in parts],
                         [(0, 12), (12, 24), (24, 26)])
        self.assertEqual(parts[0]["audioEnd"], 12.35)
        self.assertEqual(parts[-1]["audioEnd"], 26)

    def test_stitch_assigns_overlap_tokens_once(self):
        parts = MODULE.segments(24, 12, 0.35)
        parts[0]["tokens"] = [{"text": "first ", "start_ms": 1000, "end_ms": 1200},
                              {"text": "boundary", "start_ms": 12000, "end_ms": 12200}]
        parts[1]["tokens"] = [{"text": "boundary ", "start_ms": 300, "end_ms": 500},
                              {"text": "second", "start_ms": 1000, "end_ms": 1200}]
        self.assertEqual(MODULE.stitched_text(parts), "first boundary second")

    def test_low_energy_cut_moves_to_pause(self):
        out = BytesIO()
        with wave.open(out, "wb") as wav:
            wav.setnchannels(1)
            wav.setsampwidth(2)
            wav.setframerate(1000)
            samples = b"\xe8\x03" * 11000 + b"\x00\x00" * 600 + b"\xe8\x03" * 12400
            wav.writeframes(samples)
        cuts = MODULE.low_energy_boundaries(out.getvalue(), 24, 12)
        self.assertEqual(len(cuts), 1)
        self.assertTrue(11 <= cuts[0] <= 11.6)


if __name__ == "__main__":
    unittest.main()
