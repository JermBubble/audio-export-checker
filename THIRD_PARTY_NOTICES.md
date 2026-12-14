# Third-party components

## libebur128 1.2.6

Source: https://github.com/jiixyj/libebur128/tree/v1.2.6

Implements gated integrated loudness and oversampled true peak. The unmodified
source is in `vendor/libebur128/`, including the MIT license and file hashes.
The MIT notice is also bundled in the app's Resources folder.

## minimp3

Source: https://github.com/lieff/minimp3

Pinned revision: `a86cb039a949337a271c7a342a73b3392628a882`.

The unmodified headers are in `vendor/minimp3/`, with the CC0 license. The license
is also bundled in the app. `macos/MP3Decoder.c` is this project's wrapper and
enables floating-point output to retain decoded overs above full scale.

## Apple system frameworks

AppKit provides the interface; AudioToolbox decodes WAV samples. These frameworks
are supplied by macOS and are not redistributed with the project.

## Test-only material

FFmpeg 7.1 from the `imageio-ffmpeg` 0.6.0 wheel was used as an independent meter
and MP3 encoder during validation. It is not bundled with the app or source ZIP.

ITU test vectors were read from the pyloudnorm project's test data, alongside its
published expected values. These reference audio files are not redistributed.
Generated tone fixtures in the tests are original synthetic signals.
