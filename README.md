# Audio Export Checker for Mac — 1.2.1

**Built by [JermBubble](https://github.com/JermBubble)**

**[Download v1.2.1 for Mac](https://github.com/JermBubble/audio-export-checker/releases/download/v1.2.1/Audio-Export-Checker-Mac-v1.2.1.zip)** · [All builds](https://github.com/JermBubble/audio-export-checker/releases)

Version 1.2.1 adds the JermBubble credit inside the app. Audio measurement behavior
is unchanged from v1.2.

Also try **[Blind Mix A/B](https://github.com/JermBubble/blind-mix-ab)** for
loudness-matched listening comparisons with synchronized playback and blind labels.

A standalone Mac app for inspecting WAV and MP3 exports and measuring full-file
integrated loudness (LUFS) and maximum true peak (dBTP).

**No Terminal, Python installation, browser, or internet connection is needed to use the app.**

## Open and use

1. If the earlier checker is open, quit it and reopen **Audio Export Checker.app**.
2. Drag one WAV or MP3 file from Finder into the dashed area, or click **Choose Audio…**.
3. Wait for the full-file scan to finish. A progress bar shows the scan, and
   **Cancel scan** stops it. Dropping another file cancels the previous scan.
4. Read **Integrated loudness** in LUFS and **True peak** in dBTP. The format cards
   show duration, sample rate, bit depth, and channels. **Copy report** includes the
   measurements, sample peak, and the decoder/measurement engine.

**Try demo** scans the included original 1-second, 48 kHz, 24-bit stereo tone.
The app never plays, normalizes, modifies, or uploads your audio.

Supports Apple silicon and Intel Macs running macOS 12 or later. Move the app to
Applications if you prefer, or use it directly from this folder.

## Interpreting the measurements

- **Integrated loudness (LUFS)** is gated loudness over the complete decoded file.
  It is not a momentary reading or the value from a short section of the song.
- **True peak (dBTP)** is the highest oversampled peak across channels, including
  peaks between stored samples. It is distinct from sample peak (dBFS), which is
  included in the copied report.
- The true-peak display turns orange above 0 dBTP. This is an overs indication,
  not a full assessment of distortion, sound quality, or release suitability.
- Files shorter than 400 ms show **N/A** for integrated loudness. Peaks are still
  measured. Silence or audio below the loudness gate shows **−∞** instead of an
  invented finite LUFS value.
- Values in the interface are rounded to one decimal; copied reports use two.
  The app does not prescribe a universal mastering target or alter gain.

### MP3

MP3 is decoded to floating-point audio with the bundled minimp3 decoder and then
measured through the same loudness/true-peak engine as WAV. Floating-point output
retains decoded overs above 0 dBFS.

The results describe the decoded MP3, not its source WAV. Lossy encoding can change
peak levels, so measure the final MP3 as well as the WAV master. The bit-depth
card says **Lossy / No PCM bit depth**; an MP3 has no directly equivalent PCM bit
depth. Encoder delay/padding is handled by the decoder when gapless metadata is
available, and scan duration is based on actual decoded frames.

### Scope

- Loudness and true-peak measurement currently support **mono and stereo**.
  Multichannel WAV format details remain available, with a clear measurement
  limitation rather than an assumed surround channel map.
- Standard RIFF/RIFX uncompressed PCM/float WAV and extensible WAV are supported.
  RF64/BW64 and compressed WAV remain outside this release.
- The scan reads sample data in small buffers. It does not load an entire decoded
  song into memory or produce a temporary decoded audio file. MP3 input is mapped
  read-only; its header/seek index can grow with file length.
- Invalid sample data and decode errors do not produce partial measurements.
  Corruption that a decoder can conceal is not comprehensively diagnosed.

## Measurement engine

Integrated loudness and oversampled true peak use the unmodified, statically
linked **libebur128 1.2.6** implementation of BS.1770 / EBU R128. At 44.1/48 kHz it
uses 4× true-peak oversampling; at 96 kHz, 2×; at 192 kHz or higher, no additional
oversampling. A short zero tail flushes the true-peak FIR after the last sample.
The integrated result is captured before that flush so synthetic padding cannot
change loudness or duration.

WAV samples are decoded at native rate through macOS AudioToolbox. MP3 uses the
bundled, pinned minimp3 decoder. Both feed interleaved Float32 samples to the
meter. Third-party source, provenance, and licenses are included; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Meter implementations and decoders can differ, especially at file boundaries or
on heavily encoded audio. Validation below covers selected reference cases; it
is not a claim of independent laboratory certification.

## Source and portfolio

```text
Audio Export Checker.app       Standalone universal Mac app
macos/App.swift                Drop area, file picker, progress, results, copy report
macos/AudioInspector.swift     WAV structure validation and MP3 format details
macos/AudioDecoder.swift       Streaming WAV / MP3 decoder adapter
macos/AudioAnalysis.swift      Full-file scan, cancellation, and loudness result
macos/MP3Decoder.c             Small floating-point minimp3 wrapper
macos/MP3Decoder.h             C interface for Swift
macos/Bridging.h               Imported C interfaces
macos/Icon.swift               Generates the waveform app icon
macos/Info.plist               App metadata
macos/build.sh                 Universal build and local code signing
vendor/                       Pinned library sources and licenses
src/checker.py                 Earlier Python WAV metadata reference
tests/                        Header, native, loudness, and cancellation tests
examples/                     Original demo tone and its generator
```

Suggested portfolio description:

> A native macOS audio utility with drag-and-drop WAV/MP3 inspection, full-file
> integrated LUFS and oversampled true-peak analysis, cancellable background scans,
> and copyable reports. Built with Swift/AppKit and bundled open-source DSP and
> decoding libraries; checked against an independent meter and ITU test vectors.

This project was built with AI assistance. Review and understand the implementation
before describing your contribution. Nothing has been uploaded to GitHub.

## Development only

To rebuild, install Apple's Xcode command-line tools and run from this folder:

```sh
bash macos/build.sh
```

This compiles both CPU architectures, statically links the C libraries, bundles
licenses and the demo, and applies a local ad-hoc signature. A staged replacement
preserves a previous app bundle in the temporary build directory. The finished
app is not Apple-notarized and does not use a distribution certificate.

Python 3 is needed only for the optional test runner/reference implementation:

```sh
python3 -m unittest discover -s tests -v
```

For independent comparison tests, supply paths to a local FFmpeg build and the
reference-audio directory using `AUDIO_CHECKER_REFERENCE_FFMPEG` and
`AUDIO_CHECKER_REFERENCE_AUDIO`. Tests requiring these skip when they are absent.
Neither FFmpeg nor third-party reference audio is bundled with this project.

The compiled app exposes diagnostic modes used by the tests:

```sh
"Audio Export Checker.app/Contents/MacOS/AudioExportChecker" --inspect example.wav
"Audio Export Checker.app/Contents/MacOS/AudioExportChecker" --analyze example.mp3
```

## Verification

- **53 tests passed** with all independent-reference tests enabled, plus a separate
  native cancellation test. There were no skipped tests in that validation run.
- Comparison against FFmpeg 7.1's native-rate `ebur128` filter passed on the tested
  cases with a 0.1 LUFS tolerance and 0.4 dB true-peak tolerance. Reference summaries
  are themselves rounded to one decimal. These tolerances are validation criteria
  for those fixtures, not a guaranteed error bound for every possible recording.
- ITU 1 kHz stereo −23 LUFS, absolute-gate −69.5 LUFS, and relative-gate −10 LUFS
  vectors met their expected values within 0.1 LUFS.
- Tests cover mono/stereo gain behavior, 44.1/48/96/192 kHz, intersample peaks,
  peaks at the end of a file, Float32 overs, silence, short/empty files, NaN
  rejection, MP3 CBR/VBR, mono MP3, decoded MP3 overs, and truncated MP3 rejection.
- A file hash check verifies that analysis does not change the input.
- Both CPU slices compile and the finished bundle's local signature is verified.
- The updated window/physical drag gesture has not been visually verified in the
  build environment. Earlier app launch was confirmed through Finder.
- No Chrome installation, profile changes, or browser access are required.
