"""Exercise the staged Windows runtime without touching speakers or the mic."""
import runpy
import subprocess
import sys
from pathlib import Path

import sounddevice
import tkinter

app = Path(sys.argv[1])
sys.stdout.reconfigure(encoding="utf-8")
for lang in ("bn", "auto"):
    for sample, expected in (("camera", "বিশ্বের প্রথম ক্যামেরা কবে তৈরি"),
                             ("mountain", "দক্ষিণ ভারতের সর্বোচ্চ পর্বত")):
        text = subprocess.check_output([sys.executable, "-I", "-B", app / "windows.py",
                                        lang, f"tests/samples/bn_bd_{sample}.wav"], encoding="utf-8")
        assert expected in text, text
        print(lang, text.strip())
speech = runpy.run_path(str(app / "speak.py"))
assert len(b"".join(speech["audio"]("আমরা সবাই বাংলায় কথা বলি।"))) > 22050
overlay = runpy.run_path(str(app / "windows.py"))["Overlay"]()
overlay.update(0.3, "আমরা সবাই বাংলায় কথা বলি।")
overlay.window.destroy()
print("Voice preview and Bengali synthesis passed")
