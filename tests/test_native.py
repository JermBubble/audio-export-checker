"""Integration checks against the actual compiled Mac app's WAV reader."""
import json
import os
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest

from test_checker import chunk, fmt, riff

ROOT = Path(__file__).resolve().parents[1]
BINARY = Path(os.environ.get("AUDIO_CHECKER_BINARY", str(ROOT / "Audio Export Checker.app/Contents/MacOS/AudioExportChecker")))


@unittest.skipUnless(BINARY.is_file(), "Build the native Mac app first")
class NativeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / "Musician’s mix ' final.wav"

    def run_file(self, data):
        self.path.write_bytes(data)
        return subprocess.run([str(BINARY), "--inspect", str(self.path)], capture_output=True, text=True)

    def inspect(self, data):
        result = self.run_file(data)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def reject(self, data):
        result = self.run_file(data)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("Could not inspect", result.stderr)

    def test_pcm_formats(self):
        for bits in (8, 16, 24, 32):
            for channels in (1, 2, 6):
                with self.subTest(bits=bits, channels=channels):
                    info = self.inspect(riff([chunk(b"fmt ", fmt(bits=bits, channels=channels)), chunk(b"data", b"\0" * 48 * channels * (bits // 8))]))
                    self.assertEqual((info["container_bits"], info["channels"], info["sample_rate_hz"], info["frames"]), (bits, channels, 48000, 48))
                    self.assertAlmostEqual(info["duration_seconds"], 0.001)
                    self.assertEqual(info["filename"], self.path.name)

    def test_float_formats(self):
        for bits in (32, 64):
            info = self.inspect(riff([chunk(b"fmt ", fmt(tag=3, bits=bits)), chunk(b"data", b"\0" * 10 * 2 * (bits // 8))]))
            self.assertEqual(info["sample_format"], "IEEE floating point")
            self.assertEqual(info["frames"], 10)

    def test_extensible_pcm_and_float(self):
        for tag, bits, valid in [(1, 24, 20), (3, 32, 32)]:
            extension = struct.pack("<HHII", 22, valid, 3, tag) + bytes.fromhex("00001000800000aa00389b71")
            info = self.inspect(riff([chunk(b"fmt ", fmt(tag=0xFFFE, bits=bits) + extension), chunk(b"data", b"\0" * 10 * 2 * (bits // 8))]))
            self.assertEqual((info["valid_bits"], info["container_bits"]), (valid, bits))

    def test_big_endian_and_odd_metadata(self):
        info = self.inspect(riff([chunk(b"JUNK", b"abc", ">"), chunk(b"fmt ", fmt(bits=16, endian=">"), ">"), chunk(b"data", b"\0" * 40, ">")], ">"))
        self.assertEqual(info["frames"], 10)

    def test_empty_audio_and_data_before_fmt(self):
        info = self.inspect(riff([chunk(b"data", b""), chunk(b"fmt ", fmt())]))
        self.assertEqual(info["duration_seconds"], 0)

    def test_invalid_and_truncated_files(self):
        for data in [b"", b"not a wave file", b"RF64" + b"\xff" * 4 + b"WAVE", riff([chunk(b"fmt ", fmt()), chunk(b"data", b"\0" * 60)])[:-1], riff([b"data" + struct.pack("<I", 999)])]:
            with self.subTest(data=data[:12]):
                self.reject(data)

    def test_invalid_headers(self):
        for payload in [fmt(channels=0), fmt(rate=0), fmt(tag=6), fmt(tag=3, bits=16), b"\0" * 5]:
            self.reject(riff([chunk(b"fmt ", payload), chunk(b"data", b"")]))

    def test_missing_chunks(self):
        self.reject(riff([chunk(b"data", b"")]))
        self.reject(riff([chunk(b"fmt ", fmt())]))

    def test_partial_frames_and_duplicate_fmt(self):
        self.reject(riff([chunk(b"fmt ", fmt()), chunk(b"data", b"\0" * 7)]))
        self.reject(riff([chunk(b"fmt ", fmt()), chunk(b"data", b"\0" * 3), chunk(b"data", b"\0" * 3)]))
        self.reject(riff([chunk(b"fmt ", fmt()), chunk(b"fmt ", fmt()), chunk(b"data", b"\0" * 60)]))

    def test_missing_file_and_directory(self):
        for path in [self.path, Path(self.temp.name)]:
            result = subprocess.run([str(BINARY), "--inspect", str(path)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)

    def test_original_demo(self):
        result = subprocess.run([str(BINARY), "--inspect", str(ROOT / "examples/demo_48k_24bit_stereo.wav")], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        info = json.loads(result.stdout)
        self.assertEqual((info["duration_seconds"], info["sample_rate_hz"], info["container_bits"], info["channels"]), (1, 48000, 24, 2))


if __name__ == "__main__":
    unittest.main()
