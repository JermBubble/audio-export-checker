#!/usr/bin/env python3
"""Inspect uncompressed WAV metadata without loading or modifying audio samples."""

import argparse
import json
import struct
import sys
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Optional


class WaveError(ValueError):
    """The file is unsupported or its WAV structure is invalid."""


@dataclass(frozen=True)
class AudioInfo:
    filename: str
    duration_seconds: float
    sample_rate_hz: int
    channels: int
    container_bits: int
    valid_bits: int
    sample_format: str
    frames: int
    file_size_bytes: int

    def report(self) -> str:
        minutes, milliseconds = divmod(round(self.duration_seconds * 1000), 60000)
        seconds = milliseconds / 1000
        channel_name = {1: "Mono", 2: "Stereo"}.get(self.channels, "Multichannel")
        depth = "{}-bit".format(self.container_bits)
        if self.valid_bits != self.container_bits:
            depth = "{} valid bits in a {}-bit container".format(
                self.valid_bits, self.container_bits
            )
        return "\n".join([
            self.filename,
            "",
            "Duration: {}:{:06.3f} ({:.3f} seconds)".format(
                int(minutes), seconds, self.duration_seconds
            ),
            "Sample rate: {:,} Hz".format(self.sample_rate_hz),
            "Bit depth: {}".format(depth),
            "Channels: {} ({})".format(self.channels, channel_name),
            "Encoding: {}".format(self.sample_format),
            "File size: {:.2f} MiB".format(self.file_size_bytes / (1024 * 1024)),
            "",
            "File details only. Audio quality and loudness have not been measured.",
        ])


def inspect_wav(path: Path) -> AudioInfo:
    """Read RIFF/RIFX PCM, IEEE float, or WAVE_FORMAT_EXTENSIBLE headers.

    Duration is calculated from audio data bytes and frame size. Chunk contents
    other than the format header are skipped, so large audio is not loaded.
    """
    path = Path(path)
    with path.open("rb") as stream:
        file_size = stream.seek(0, 2)
        stream.seek(0)
        header = stream.read(12)
        if len(header) < 12:
            raise WaveError("This file is too short to contain a WAV header.")
        if header[:4] in (b"RF64", b"BW64"):
            raise WaveError("RF64/BW64 WAV files are not supported in version 1. Use a standard RIFF WAV export.")
        if header[:4] not in (b"RIFF", b"RIFX") or header[8:] != b"WAVE":
            raise WaveError("This is not a standard WAV file. Choose a PCM or IEEE float WAV export.")
        endian = "<" if header[:4] == b"RIFF" else ">"
        riff_end = 8 + struct.unpack(endian + "I", header[4:8])[0]
        if riff_end > file_size or riff_end < 12:
            raise WaveError("The WAV header specifies an invalid or truncated file size.")

        fmt: Optional[bytes] = None
        fmt_size = 0
        data_bytes = 0
        data_chunks = 0
        data_sizes = []
        cursor = 12
        while cursor < riff_end:
            if riff_end - cursor < 8:
                raise WaveError("The WAV file contains an incomplete chunk header.")
            stream.seek(cursor)
            chunk_id, chunk_size = struct.unpack(endian + "4sI", stream.read(8))
            payload = cursor + 8
            next_chunk = payload + chunk_size + (chunk_size % 2)
            if next_chunk > riff_end:
                raise WaveError("A WAV chunk extends beyond the declared file size.")
            if chunk_id == b"fmt ":
                if fmt is not None:
                    raise WaveError("This WAV has multiple format headers and cannot be interpreted reliably.")
                fmt = stream.read(min(chunk_size, 40))
                fmt_size = chunk_size
            elif chunk_id == b"data":
                data_bytes += chunk_size
                data_chunks += 1
                data_sizes.append(chunk_size)
            cursor = next_chunk

        if fmt is None or len(fmt) < 16:
            raise WaveError("The WAV format header is missing or incomplete.")
        if data_chunks == 0:
            raise WaveError("The WAV file has no audio data chunk.")
        format_tag, channels, sample_rate, byte_rate, block_align, bits = struct.unpack(
            endian + "HHIIHH", fmt[:16]
        )
        valid_bits = bits
        if format_tag == 0xFFFE:
            if endian != "<":
                raise WaveError("Big-endian extensible WAV is not supported in version 1.")
            if len(fmt) < 40:
                raise WaveError("The extensible WAV format header is incomplete.")
            extra_size, valid_bits = struct.unpack("<HH", fmt[16:20])
            if extra_size < 22 or 18 + extra_size > fmt_size:
                raise WaveError("The extensible WAV extension length is invalid.")
            guid = fmt[24:40]
            if guid[4:] != bytes.fromhex("00001000800000aa00389b71"):
                raise WaveError("This extensible WAV uses an unsupported encoding.")
            format_tag = struct.unpack("<I", guid[:4])[0]
        if format_tag not in (1, 3):
            raise WaveError("Compressed WAV encoding {} is not supported. Export PCM or IEEE float WAV.".format(format_tag))
        if channels < 1 or sample_rate < 1:
            raise WaveError("The WAV has an invalid channel count or sample rate.")
        allowed_bits = (8, 16, 24, 32, 64) if format_tag == 1 else (32, 64)
        if bits not in allowed_bits or not (1 <= valid_bits <= bits):
            raise WaveError("The WAV has an unsupported or invalid bit depth.")
        if format_tag == 3 and valid_bits != bits:
            raise WaveError("Floating-point WAV must use its full container bit depth.")
        if block_align != channels * (bits // 8) or byte_rate != sample_rate * block_align:
            raise WaveError("The WAV format header has inconsistent frame or byte-rate values.")
        if any(size % block_align for size in data_sizes):
            raise WaveError("The WAV audio data ends with an incomplete sample frame.")
        frames = data_bytes // block_align
        return AudioInfo(
            filename=path.name,
            duration_seconds=frames / sample_rate,
            sample_rate_hz=sample_rate,
            channels=channels,
            container_bits=bits,
            valid_bits=valid_bits,
            sample_format="PCM integer" if format_tag == 1 else "IEEE floating point",
            frames=frames,
            file_size_bytes=file_size,
        )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", type=Path, help="Path to an uncompressed WAV file")
    parser.add_argument("--json", action="store_true", help="Print machine-readable metadata")
    args = parser.parse_args()
    try:
        result = inspect_wav(args.file)
    except (OSError, WaveError) as error:
        print("Could not inspect this file: {}".format(error), file=sys.stderr)
        return 1
    print(json.dumps(asdict(result), indent=2) if args.json else result.report())
    return 0


if __name__ == "__main__":
    sys.exit(main())
