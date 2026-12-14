"""Regression tests for real WAV variants and malformed file boundaries."""

import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
import wave

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))
from checker import WaveError, inspect_wav


def chunk(tag, payload, endian="<"):
    return tag + struct.pack(endian + "I", len(payload)) + payload + b"\0" * (len(payload) % 2)


def fmt(tag=1, channels=2, rate=48000, bits=24, endian="<"):
    frame_bytes = channels * (bits // 8)
    return struct.pack(endian + "HHIIHH", tag, channels, rate, rate * frame_bytes, frame_bytes, bits)


def riff(chunks, endian="<"):
    body = b"WAVE" + b"".join(chunks)
    return (b"RIFF" if endian == "<" else b"RIFX") + struct.pack(endian + "I", len(body)) + body


class CheckerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.path = Path(self.temp.name) / "Example mix.wav"

    def inspect(self, content):
        self.path.write_bytes(content)
        return inspect_wav(self.path)

    def assert_bad(self, content):
        with self.assertRaises(WaveError):
            self.inspect(content)

    def test_standard_library_pcm_reference(self):
        with wave.open(str(self.path), "wb") as audio:
            audio.setnchannels(2)
            audio.setsampwidth(2)
            audio.setframerate(44100)
            audio.writeframes(b"\0" * 44100 * 4)
        result = inspect_wav(self.path)
        self.assertEqual((result.duration_seconds, result.sample_rate_hz, result.channels, result.container_bits), (1.0, 44100, 2, 16))
        self.assertIn("Stereo", result.report())

    def test_pcm_bit_depths_and_channels(self):
        for bits in (8, 16, 24, 32):
            for channels in (1, 2, 6):
                with self.subTest(bits=bits, channels=channels):
                    result = self.inspect(riff([chunk(b"fmt ", fmt(channels=channels, bits=bits)), chunk(b"data", b"\0" * 48 * channels * (bits // 8))]))
                    self.assertEqual((result.frames, result.container_bits, result.channels), (48, bits, channels))
                    self.assertAlmostEqual(result.duration_seconds, 0.001)

    def test_float32_and_float64(self):
        for bits in (32, 64):
            result = self.inspect(riff([chunk(b"fmt ", fmt(tag=3, bits=bits)), chunk(b"data", b"\0" * 10 * 2 * (bits // 8))]))
            self.assertEqual(result.sample_format, "IEEE floating point")
            self.assertEqual(result.frames, 10)

    def test_extensible_valid_bits(self):
        extension = struct.pack("<HHI", 22, 20, 3) + bytes.fromhex("0100000000001000800000aa00389b71")
        result = self.inspect(riff([chunk(b"fmt ", fmt(tag=0xFFFE) + extension), chunk(b"data", b"\0" * 60)]))
        self.assertEqual((result.valid_bits, result.container_bits), (20, 24))
        self.assertIn("20 valid bits", result.report())

    def test_extensible_float(self):
        extension = struct.pack("<HHI", 22, 32, 3) + bytes.fromhex("0300000000001000800000aa00389b71")
        result = self.inspect(riff([chunk(b"fmt ", fmt(tag=0xFFFE, bits=32) + extension), chunk(b"data", b"\0" * 80)]))
        self.assertEqual(result.sample_format, "IEEE floating point")

    def test_big_endian_pcm(self):
        result = self.inspect(riff([chunk(b"fmt ", fmt(bits=16, endian=">"), ">"), chunk(b"data", b"\0" * 40, ">")], ">"))
        self.assertEqual(result.frames, 10)

    def test_metadata_chunks_and_odd_padding(self):
        result = self.inspect(riff([chunk(b"JUNK", b"abc"), chunk(b"fmt ", fmt()), chunk(b"LIST", b"test"), chunk(b"data", b"\0" * 60)]))
        self.assertEqual(result.frames, 10)

    def test_data_before_format(self):
        result = self.inspect(riff([chunk(b"data", b"\0" * 60), chunk(b"fmt ", fmt())]))
        self.assertEqual(result.frames, 10)

    def test_empty_audio(self):
        self.assertEqual(self.inspect(riff([chunk(b"fmt ", fmt()), chunk(b"data", b"")])).frames, 0)

    def test_missing_file(self):
        with self.assertRaises(FileNotFoundError):
            inspect_wav(self.path)

    def test_non_wav_and_short_files(self):
        for content in (b"", b"not a wave file", b"ID3" + b"\0" * 40):
            self.assert_bad(content)

    def test_reject_rf64(self):
        self.assert_bad(b"RF64" + b"\xff" * 4 + b"WAVE")

    def test_missing_required_chunks(self):
        self.assert_bad(riff([chunk(b"data", b"")]))
        self.assert_bad(riff([chunk(b"fmt ", fmt())]))

    def test_truncated_file(self):
        self.assert_bad(riff([chunk(b"fmt ", fmt()), chunk(b"data", b"\0" * 60)])[:-1])

    def test_chunk_extends_outside_riff(self):
        self.assert_bad(riff([b"data" + struct.pack("<I", 999)]))

    def test_incomplete_chunk_header(self):
        self.assert_bad(riff([b"fmt"]))

    def test_incomplete_frame(self):
        self.assert_bad(riff([chunk(b"fmt ", fmt()), chunk(b"data", b"\0" * 7)]))

    def test_partial_frames_do_not_cancel_between_chunks(self):
        self.assert_bad(riff([chunk(b"fmt ", fmt()), chunk(b"data", b"\0" * 3), chunk(b"data", b"\0" * 3)]))

    def test_compressed_encoding(self):
        self.assert_bad(riff([chunk(b"fmt ", fmt(tag=6)), chunk(b"data", b"\0" * 60)]))

    def test_invalid_format_values(self):
        for payload in (fmt(channels=0), fmt(rate=0), fmt(bits=12), fmt(tag=3, bits=16), b"\0" * 5):
            self.assert_bad(riff([chunk(b"fmt ", payload), chunk(b"data", b"")]))

    def test_inconsistent_byte_rate(self):
        payload = bytearray(fmt())
        payload[8:12] = struct.pack("<I", 123)
        self.assert_bad(riff([chunk(b"fmt ", payload), chunk(b"data", b"\0" * 60)]))

    def test_invalid_extensible_guid(self):
        extension = struct.pack("<HHI", 22, 24, 3) + b"\0" * 16
        self.assert_bad(riff([chunk(b"fmt ", fmt(tag=0xFFFE) + extension), chunk(b"data", b"\0" * 60)]))

    def test_duplicate_format_headers(self):
        self.assert_bad(riff([chunk(b"fmt ", fmt()), chunk(b"fmt ", fmt()), chunk(b"data", b"\0" * 60)]))

    def test_cli_json_and_spaces_in_filename(self):
        self.path.write_bytes(riff([chunk(b"fmt ", fmt()), chunk(b"data", b"\0" * 60)]))
        process = subprocess.run([sys.executable, str(Path(__file__).resolve().parents[1] / "src/checker.py"), str(self.path), "--json"], capture_output=True, text=True)
        self.assertEqual(process.returncode, 0, process.stderr)
        self.assertEqual(json.loads(process.stdout)["frames"], 10)

    def test_cli_error_has_no_traceback(self):
        self.path.write_bytes(b"bad data")
        process = subprocess.run([sys.executable, str(Path(__file__).resolve().parents[1] / "src/checker.py"), str(self.path)], capture_output=True, text=True)
        self.assertEqual(process.returncode, 1)
        self.assertIn("Could not inspect", process.stderr)
        self.assertNotIn("Traceback", process.stderr)


if __name__ == "__main__":
    unittest.main()
