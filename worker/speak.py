"""Offline Bengali playback. Receive plain UTF-8 on stdin, never in argv."""

import re
import sys
import textwrap
from pathlib import Path

MODELS = Path(__file__).resolve().parent / "models"
if not MODELS.is_dir():
    MODELS = Path.home() / ".tinyasr-app" / "models"
MODEL = MODELS / "bn_BD-google-medium.onnx"


def audio(text):
    from piper_tts import PiperVoice, SynthesisConfig

    voice = PiperVoice.load(MODEL)
    config = SynthesisConfig(speaker_id=0, volume=0.8)
    # Keep memory and time to first audio bounded for long pasted paragraphs.
    for sentence in re.split(r"(?<=[।!?])|\n+", text.replace("[[", " ").replace("]]", " ")):
        for phrase in textwrap.wrap(sentence, 180, break_on_hyphens=False):
            for chunk in voice.synthesize(phrase, config):
                yield chunk.audio_int16_bytes


def main():
    text = sys.stdin.buffer.read().decode("utf-8").strip()
    if not text:
        return
    import sounddevice as sd

    chunks = audio(text)
    first = next(chunks, None)
    if not first:
        raise ValueError("No speech")
    with sd.RawOutputStream(samplerate=22050, channels=1, dtype="int16") as stream:
        stream.write(first)
        for data in chunks:
            stream.write(data)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.exit("Cannot play Bangla. Check the audio output and offline voice.")
