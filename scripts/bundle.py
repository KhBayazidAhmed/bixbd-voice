"""Stage only verified models, a standalone interpreter and runtime notices."""
import gzip
import hashlib
import re
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

dest, runtime = map(Path, sys.argv[1:])
cache = Path(".build/release").resolve()
windows = sys.platform == "win32"
models = dest / "models"
licenses = dest / "licenses"
models.mkdir()
licenses.mkdir()
subprocess.run([sys.executable, "scripts/sources.py"], check=True)
shutil.copytree(cache / "source-notices", licenses / "notices")
sysroot = Path(subprocess.check_output(["rustc", "--print", "sysroot"], text=True).strip())
shutil.copyfile(sysroot / "share/doc/rust/COPYRIGHT-library.html", licenses / "Rust.html")


def download(url, file, digest):
    if not file.exists() or hashlib.sha256(file.read_bytes()).hexdigest() != digest:
        subprocess.run(["curl.exe" if windows else "curl", "-fsSL", "--retry", "3",
                        "--connect-timeout", "20", url, "-o", file], check=True)
    if hashlib.sha256(file.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Checksum mismatch for {file.name}")


# Reuse the exact names, revisions and hashes from the development setup.
for script in ("models", "speech"):
    manifest = Path(f"scripts/{script}.sh").read_text()
    base = re.search(r"^base=(https://\S+)$", manifest, re.M)[1]
    for line in re.findall(r"^fetch (.+)$", manifest, re.M):
        name, *hashes = line.split()
        out = models / name
        local = Path.home() / ".tinyasr-app" / "models" / name
        if local.is_file():
            shutil.copyfile(local, out)
        elif len(hashes) == 2:
            gz = cache / (name + ".gz")
            download(f"{base}/{name}.gz", gz, hashes[0])
            with gzip.open(gz) as src, out.open("wb") as target:
                shutil.copyfileobj(src, target)
        else:
            download(f"{base}/{name}", out, hashes[0])
        if hashlib.sha256(out.read_bytes()).hexdigest() != hashes[-1]:
            raise ValueError(f"Invalid model {name}")

shutil.copyfile("worker/speak.py", dest / "speak.py")
shutil.copyfile("LICENSE", licenses / "Voice.txt")
shutil.copyfile("THIRD-PARTY.md", dest / "THIRD-PARTY.md")
shutil.copyfile(runtime / "LICENSE", licenses / "TinyASR.txt")
blood = Path(shutil.which("blood")).resolve().parent
for name in ("LICENSE", "UNICODE-LICENSE.txt", "THIRD-PARTY-NOTICES.md"):
    shutil.copyfile(blood / name, licenses / ("Blood-" + name))
download("https://raw.githubusercontent.com/snakers4/silero-vad/446da2ad95fc90d67a3b12e12ea3f5410b9b3ec4/LICENSE",
         licenses / "Silero.txt", "2e63e9a38b6e8fc0c7bc37ce174caca1862870856c6daf5697cfb785e925520b")
pbs = cache / "pbs.tar.gz"
download("https://codeload.github.com/astral-sh/python-build-standalone/tar.gz/refs/tags/20260325",
         pbs, "c6b5d75ad4147c6aca77b70891573d0037c3795d561060e935299800263cc9ca")
with tarfile.open(pbs) as archive:
    for item in archive:
        if item.isfile() and re.fullmatch(r"[^/]+/LICENSE[^/]*", item.name):
            (licenses / ("Python-" + Path(item.name).name)).write_bytes(archive.extractfile(item).read())

# Extract the original relocatable distribution. An installed interpreter may
# have local absolute paths written into libpython and sysconfig by its installer.
target, digest = (
    ("x86_64-pc-windows-msvc", "34bb9427d022c2810387e1376c6e184d3f3fdd0984b28519ac58295b0ba1adde")
    if windows else
    ("aarch64-apple-darwin", "053b5062a711c7a07f402d2e9a43c65566e9b750478a10dad9093dad1b814fe5")
)
dist = cache / (target + ".tar.gz")
download("https://github.com/astral-sh/python-build-standalone/releases/download/20260325/"
         f"cpython-3.13.12%2B20260325-{target}-install_only_stripped.tar.gz", dist, digest)
interpreter = dest / "python"
with tarfile.open(dist) as archive:
    members = (m for m in archive if m.name.startswith("python/") and
               not re.search(r"/(pip([3.-]|/|$)|idle3|pydoc3|pkgconfig/|share/|__pycache__/)", m.name))
    archive.extractall(dest, members=members, filter="data")
site = interpreter / ("Lib" if windows else "lib/python3.13") / "site-packages"
subprocess.run(["uv", "pip", "install", "--target", site, "--python-version", "3.13.12",
                "--only-binary", ":all:", "--link-mode", "copy", "--no-deps",
                "-r", "worker/speech-requirements.txt"], check=True)
for folder in ("bin", "Scripts"):
    if (site / folder).exists():
        shutil.rmtree(site / folder)
if windows:
    (site / "_sounddevice_data/portaudio-binaries/libportaudio64bit-asio.dll").unlink()
