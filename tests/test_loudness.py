"""Full-file integration tests; optional FFmpeg provides an independent meter.

Set AUDIO_CHECKER_BINARY to a compiled app executable and
AUDIO_CHECKER_REFERENCE_FFMPEG to a test-only FFmpeg executable.
"""
from array import array
import hashlib
import json
import math
import os
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import unittest

from test_checker import chunk, riff

ROOT = Path(__file__).resolve().parents[1]
BINARY = Path(os.environ.get("AUDIO_CHECKER_BINARY", str(ROOT / "Audio Export Checker.app/Contents/MacOS/AudioExportChecker")))
FFMPEG = os.environ.get("AUDIO_CHECKER_REFERENCE_FFMPEG")
REFERENCE_AUDIO = os.environ.get("AUDIO_CHECKER_REFERENCE_AUDIO")


def write_tone(path, seconds=3, rate=48000, channels=2, amplitude=0.1,
               frequency=997, phase=0, schedule=None, tail_only=False):
    samples = array("f")
    frames = round(seconds * rate)
    for frame in range(frames):
        gain = schedule(frame / rate) if schedule else amplitude
        if not tail_only:
            gain *= min(1.0, frame / max(1, rate * 0.01), (frames - 1 - frame) / max(1, rate * 0.01))
        if tail_only and frame < frames - 64:
            gain = 0
        value = gain * math.sin(2 * math.pi * frequency * frame / rate + phase)
        samples.extend([value] * channels)
    if struct.pack("=I", 1) != struct.pack("<I", 1):
        samples.byteswap()
    fmt = struct.pack("<HHIIHH", 3, channels, rate, rate * channels * 4, channels * 4, 32)
    path.write_bytes(riff([chunk(b"fmt ", fmt), chunk(b"data", samples.tobytes())]))


@unittest.skipUnless(BINARY.is_file(), "Build the native app first")
class LoudnessTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.path = self.folder / "Original test ' mix.wav"

    def analyze(self, path=None):
        result = subprocess.run([str(BINARY), "--analyze", str(path or self.path)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def reference(self, path):
        if not FFMPEG:
            self.skipTest("Set AUDIO_CHECKER_REFERENCE_FFMPEG for independent-meter checks")
        # ebur128 meters the native-rate input. loudnorm can resample to 192 kHz,
        # which changes a borderline relative-gate test and is not our signal path.
        result = subprocess.run([FFMPEG, "-hide_banner", "-nostdin", "-nostats", "-i", str(path), "-af", "ebur128=peak=true:framelog=verbose", "-f", "null", "-"], capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stderr)
        integrated = re.findall(r'Integrated loudness:\s*I:\s*([-+\d.]+) LUFS', result.stderr)
        peak = re.findall(r'True peak:\s*Peak:\s*([-+\d.]+) dBFS', result.stderr)
        self.assertTrue(integrated and peak, result.stderr)
        return {"input_i": integrated[-1], "input_tp": peak[-1]}

    def assert_reference(self, path, loudness, lufs_tolerance=0.1, peak_tolerance=0.4):
        expected = self.reference(path)
        self.assertAlmostEqual(loudness["integrated_lufs"], float(expected["input_i"]), delta=lufs_tolerance)
        self.assertAlmostEqual(loudness["true_peak_dbtp"], float(expected["input_tp"]), delta=peak_tolerance)

    def test_full_file_reference_and_no_modification(self):
        write_tone(self.path, seconds=8, schedule=lambda time: 0.03 if time < 4 else 0.3)
        before = hashlib.sha256(self.path.read_bytes()).hexdigest()
        result = self.analyze()
        self.assert_reference(self.path, result["loudness"])
        self.assertEqual(result["audio"]["frames"], 8 * 48000)
        self.assertEqual(hashlib.sha256(self.path.read_bytes()).hexdigest(), before)

    def test_stereo_is_three_lu_above_mono(self):
        write_tone(self.path, channels=1)
        mono = self.analyze()["loudness"]
        write_tone(self.path, channels=2)
        stereo = self.analyze()["loudness"]
        self.assertAlmostEqual(stereo["integrated_lufs"] - mono["integrated_lufs"], 10 * math.log10(2), delta=0.01)

    def test_gain_changes_lufs_and_peak_equally(self):
        write_tone(self.path, amplitude=0.1)
        first = self.analyze()["loudness"]
        write_tone(self.path, amplitude=0.1 * 10 ** (-6 / 20))
        second = self.analyze()["loudness"]
        for field in ["integrated_lufs", "true_peak_dbtp", "sample_peak_dbfs"]:
            self.assertAlmostEqual(second[field] - first[field], -6, delta=0.01)

    def test_intersample_peak_is_not_sample_peak(self):
        write_tone(self.path, frequency=12000, phase=math.pi / 4, amplitude=0.99)
        result = self.analyze()["loudness"]
        self.assertGreater(result["true_peak_dbtp"] - result["sample_peak_dbfs"], 2.5)
        self.assert_reference(self.path, result)

    def test_final_samples_are_included(self):
        write_tone(self.path, frequency=12000, phase=math.pi / 4, amplitude=0.99, tail_only=True)
        result = self.analyze()["loudness"]
        self.assertGreater(result["true_peak_dbtp"] - result["sample_peak_dbfs"], 2.5)
        expected = self.reference(self.path)
        self.assertAlmostEqual(result["true_peak_dbtp"], float(expected["input_tp"]), delta=0.4)

    def test_float_overs_are_not_clipped_before_measurement(self):
        write_tone(self.path, amplitude=1.25)
        result = self.analyze()["loudness"]
        self.assertGreater(result["true_peak_dbtp"], 1.8)
        self.assertGreater(result["sample_peak_dbfs"], 1.8)
        self.assert_reference(self.path, result)

    def test_silence_has_no_fabricated_finite_values(self):
        write_tone(self.path, amplitude=0)
        result = self.analyze()["loudness"]
        self.assertEqual(result["integrated_status"], "below_gate")
        for key in ["integrated_lufs", "true_peak_dbtp", "sample_peak_dbfs"]:
            self.assertIsNone(result.get(key))

    def test_short_clip_has_peak_but_no_integrated_lufs(self):
        write_tone(self.path, seconds=0.1)
        result = self.analyze()["loudness"]
        self.assertEqual(result["integrated_status"], "too_short")
        self.assertIsNone(result.get("integrated_lufs"))
        self.assertAlmostEqual(result["sample_peak_dbfs"], -20, delta=0.01)

    def test_empty_audio(self):
        write_tone(self.path, seconds=0)
        result = self.analyze()["loudness"]
        self.assertEqual(result["frames"], 0)
        self.assertEqual(result["integrated_status"], "too_short")

    def test_multiple_sample_rates(self):
        for rate in [44100, 48000, 96000, 192000]:
            with self.subTest(rate=rate):
                write_tone(self.path, seconds=2, rate=rate)
                result = self.analyze()
                self.assertEqual(result["audio"]["sample_rate_hz"], rate)
                self.assert_reference(self.path, result["loudness"])

    def test_multichannel_is_explicitly_not_measured(self):
        write_tone(self.path, channels=6)
        result = self.analyze()
        self.assertIsNone(result.get("loudness"))
        self.assertIn("mono and stereo", result["measurement_error"])

    def test_nan_samples_are_rejected(self):
        write_tone(self.path)
        data = self.path.read_bytes()
        self.path.write_bytes(data[:44] + struct.pack("<f", float("nan")) + data[48:])
        result = subprocess.run([str(BINARY), "--analyze", str(self.path)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 1)
        self.assertIn("NaN", result.stderr)

    def test_mp3_decodes_and_measures_against_reference(self):
        if not FFMPEG: self.skipTest("FFmpeg is needed to encode the test-only MP3")
        write_tone(self.path, seconds=5)
        mp3 = self.folder / "Encoded original.mp3"
        encoded = subprocess.run([FFMPEG, "-hide_banner", "-nostdin", "-loglevel", "error", "-y", "-i", str(self.path), "-codec:a", "libmp3lame", "-b:a", "320k", str(mp3)], capture_output=True, text=True)
        self.assertEqual(encoded.returncode, 0, encoded.stderr)
        result = self.analyze(mp3)
        self.assertEqual(result["audio"]["sample_format"], "MP3 (lossy)")
        self.assertIsNone(result["audio"].get("container_bits"))
        self.assertEqual(result["loudness"]["decoder"], "MP3 decoded by minimp3")
        self.assert_reference(mp3, result["loudness"])

    def test_bad_mp3_is_rejected(self):
        mp3 = self.folder / "invalid.mp3"
        mp3.write_bytes(b"ID3" + b"\0" * 500)
        result = subprocess.run([str(BINARY), "--analyze", str(mp3)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 1)
        self.assertIn("MP3", result.stderr)

    def test_vbr_mono_mp3_and_truncated_mp3(self):
        if not FFMPEG: self.skipTest("FFmpeg is needed to encode the test-only MP3")
        write_tone(self.path, seconds=5, rate=44100, channels=1)
        mp3 = self.folder / "Variable bitrate mono.mp3"
        result = subprocess.run([FFMPEG, "-hide_banner", "-nostdin", "-loglevel", "error", "-y", "-i", str(self.path), "-codec:a", "libmp3lame", "-q:a", "2", str(mp3)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        measured = self.analyze(mp3)
        self.assertEqual(measured["audio"]["channels"], 1)
        self.assert_reference(mp3, measured["loudness"])
        data = mp3.read_bytes()
        mp3.write_bytes(data[:len(data) // 2])
        truncated = subprocess.run([str(BINARY), "--analyze", str(mp3)], capture_output=True, text=True)
        self.assertEqual(truncated.returncode, 1)

    def test_mp3_float_overs_are_preserved(self):
        if not FFMPEG: self.skipTest("FFmpeg is needed to encode the test-only MP3")
        write_tone(self.path, seconds=3, frequency=12000, phase=math.pi / 4, amplitude=1.3)
        mp3 = self.folder / "Encoded overs.mp3"
        encoded = subprocess.run([FFMPEG, "-hide_banner", "-nostdin", "-loglevel", "error", "-y", "-i", str(self.path), "-codec:a", "libmp3lame", "-b:a", "320k", str(mp3)], capture_output=True, text=True)
        self.assertEqual(encoded.returncode, 0, encoded.stderr)
        measured = self.analyze(mp3)["loudness"]
        self.assertGreater(measured["true_peak_dbtp"], 0)
        self.assert_reference(mp3, measured)

    def test_itu_reference_and_gating_vectors(self):
        if not REFERENCE_AUDIO: self.skipTest("Set AUDIO_CHECKER_REFERENCE_AUDIO for ITU vectors")
        folder = Path(REFERENCE_AUDIO)
        for name in ["1770-2_Comp_23LKFS_1000Hz_2ch.wav", "1770-2_Comp_AbsGateTest.wav", "1770-2_Comp_RelGateTest.wav"]:
            with self.subTest(name=name):
                path = folder / name
                self.assertTrue(path.is_file())
                result = self.analyze(path)["loudness"]
                self.assert_reference(path, result)
                if "23LKFS" in name:
                    self.assertAlmostEqual(result["integrated_lufs"], -23, delta=0.1)
                elif "RelGate" in name:
                    self.assertAlmostEqual(result["integrated_lufs"], -10, delta=0.1)
                elif "AbsGate" in name:
                    self.assertAlmostEqual(result["integrated_lufs"], -69.5, delta=0.1)


if __name__ == "__main__":
    unittest.main()
