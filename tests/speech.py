"""Run the bundled Bangla reader and macOS voice into files, never the speakers."""
import io
import runpy
import subprocess
import sys
import tempfile
import wave
from pathlib import Path
from unittest.mock import patch

app = Path(sys.argv[1] if len(sys.argv) > 1 else "Voice.app").resolve() / "Contents"


def recognize(path, language):
    wav = path.with_suffix(".16k.wav")
    subprocess.run(["/usr/bin/afconvert", "-f", "WAVE", "-d", "LEI16@16000", path, wav], check=True)
    return subprocess.check_output([app / "MacOS/VoiceWorker", language, wav], text=True).strip()


with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    data = bytearray()
    text = "আজকের আবহাওয়া খুব সুন্দর। আমরা সবাই বাংলায় কথা বলি।"
    with patch("sounddevice.RawOutputStream") as output, patch("sys.stdin", io.TextIOWrapper(io.BytesIO(text.encode()))):
        output.return_value.__enter__.return_value.write.side_effect = data.extend
        runpy.run_path(str(app / "Resources/speak.py"), run_name="__main__")
        output.assert_called_once_with(samplerate=22050, channels=1, dtype="int16")
    bn = root / "bn.wav"
    with wave.open(str(bn), "wb") as wav:
        wav.setparams((1, 2, 22050, 0, "NONE", ""))
        wav.writeframes(data)
    result = recognize(bn, "bn")
    assert "আবহাওয়া" in result and "বাংলায় কথা বলি" in result, result
    print("PASS: Bangla speech →", result)
    en = root / "en.aiff"
    subprocess.run(["/usr/bin/say", "-v", "Samantha", "-o", en, "-f", "-"],
                   input="This is a test of the English voice.", text=True, check=True)
    result = recognize(en, "en")
    assert "english voice" in result.lower(), result
    print("PASS: English speech →", result)
