"""Generate an original 1-second, 48 kHz, 24-bit stereo reference tone."""
import math
from pathlib import Path
import wave

destination = Path(__file__).with_name("demo_48k_24bit_stereo.wav")
samples = bytearray()
for frame in range(48000):
    # A short fade at both ends avoids abrupt starts and stops.
    fade = min(1.0, frame / 480, (47999 - frame) / 480)
    sample = round(math.sin(2 * math.pi * 440 * frame / 48000) * 0.1 * fade * (2**23 - 1))
    packed = sample.to_bytes(3, "little", signed=True)
    samples.extend(packed + packed)
with wave.open(str(destination), "wb") as audio:
    audio.setnchannels(2)
    audio.setsampwidth(3)
    audio.setframerate(48000)
    audio.writeframes(samples)
print(destination)
