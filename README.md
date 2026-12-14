# Audio Export Checker for Mac

A standalone desktop app for inspecting WAV exports. Drop a file into the window
to see its duration, sample rate, bit depth, channel count, encoding, and file size.

**No Terminal, Python installation, browser, or internet connection is needed to use the app.**

## Open and use

1. Download and unzip the Mac app from [Releases](https://github.com/JermBubble/audio-export-checker/releases/tag/v1.1), then double-click **Audio Export Checker.app**.
2. Drag one WAV file from Finder into the dashed drop area. You can also click
   **Choose WAV…** or press **Command–O**.
3. Read the result cards. **Copy report** copies a text summary for your notes.

Click **Try demo** to inspect the included original 1-second, 48 kHz, 24-bit stereo
reference tone. The app never plays, changes, or uploads your audio.

The app supports Apple silicon and Intel Macs running macOS 12 or later. You can
keep it in this folder or move it to your Applications folder.

## Results

- **Duration:** sample frames divided by sample rate, shown to the millisecond.
- **Sample rate:** kHz, with the exact Hz value underneath.
- **Bit depth:** the valid bits per sample. If valid bits differ from the storage
  width, the card also identifies the container width.
- **Channels:** mono, stereo, or the number of channels for multichannel exports.
- **Encoding and size:** integer PCM or IEEE floating point, plus size in MiB.

These values describe the file's structure. They do not prove the recording's
original resolution or assess sound quality. Loudness, true peak, sample peak,
clipping, and silence detection are outside this version.

## File support

- Uncompressed PCM and IEEE float WAV in standard RIFF containers.
- Extensible WAV PCM/float, including valid bit depth information.
- Big-endian RIFX PCM/float.
- Metadata chunks are skipped, including odd-sized, padded chunks.
- Large standard WAV files are inspected without loading sample data into memory.
- Malformed, compressed, or unsupported files show an error in the window.
- RF64/BW64 exports are not supported yet.
- Inspect one file at a time; dropping several files clears the previous result
  and asks you to choose one.

## Source and portfolio

The desktop app is implemented in Swift with Apple's native AppKit controls. It
does not wrap a webpage or start a Python process. The earlier Python WAV reader
is retained as a reference implementation and for learning.

```text
Audio Export Checker.app       Ready-to-open Mac app, with the demo bundled inside
macos/App.swift                Window, drop handling, file picker, and result cards
macos/AudioInspector.swift     Native WAV reader and report formatting
macos/Icon.swift               Generates the app's waveform icon
macos/Info.plist               App metadata
macos/build.sh                 Builds the universal Mac app
src/checker.py                 Earlier standalone Python implementation
tests/test_checker.py         Python reader tests
tests/test_native.py          Tests that execute the compiled Swift reader
examples/make_demo.py          Generates the original demo tone
examples/demo_48k_24bit_stereo.wav
```

Suggested portfolio description:

> A native macOS audio utility with drag-and-drop WAV inspection, format validation,
> metadata result cards, and copyable reports. Built with Swift and AppKit, with
> tests for integer, floating-point, extensible, and malformed WAV files.

This project was built with AI assistance. Review and understand the source before
describing your own contribution. Nothing has been uploaded to GitHub.

## Development only

Using the finished app requires no setup. To rebuild from source, install Apple's
Xcode command-line tools, then run this command from the project folder:

```sh
bash macos/build.sh
```

The build creates arm64 and x86_64 executables, joins them into a universal binary,
generates the icon, bundles the demo, and applies a local ad-hoc code signature.
It does not use a distribution certificate or Apple notarization.

Python 3 is used only for the optional reference implementation and test runner:

```sh
python3 -m unittest discover -s tests -v
```

The compiled app also has a diagnostic reader mode used by the tests:

```sh
"Audio Export Checker.app/Contents/MacOS/AudioExportChecker" --inspect examples/demo_48k_24bit_stereo.wav
```

## Verification

- 36 tests passed: 25 for the Python reference and 11 integration tests executing
  the compiled Swift reader, with multiple audio variants per test.
- Both Apple silicon and Intel slices were compiled into the app.
- The finished app's code signature and bundle structure were checked locally.
- Desktop automation was unavailable. An in-process UI check stopped during macOS
  application registration, before creating the app window. The visible window,
  file-picker interaction, and physical drag gesture still need a manual check.
- Chrome was not installed or modified, and browser access is not used by this app.

## Possible next features

Compare exports against your preferred settings, inspect folders, export CSV
reports, and add independently validated waveform and loudness analysis.
