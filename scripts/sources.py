"""Build the companion source archive and additional notices for both release bundles."""

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import zipfile


ROOT = Path(__file__).resolve().parents[1]
RELEASE = ROOT / ".build" / "release"
CACHE = RELEASE / "source-cache"
NOTICES = RELEASE / "source-notices"
PIPER = "1b1c60ceee4f1c861f1159aaae03d05050c2999c"
ESPEAK = "724808c5a83f9ef95fdd0db886ba7ba537ff224a"
EIGEN = "bc3b39870ecb690a623a3f49149a358b95c5781d"
PATCHES = "https://raw.githubusercontent.com/microsoft/onnxruntime/v1.32.0/cmake/patches/eigen"
SOURCES = {
    "piper-tts-1.9.3.tar.gz": (
        f"https://codeload.github.com/OHF-voice/piper1-gpl/tar.gz/{PIPER}",
        "b682a42cfe39648c572d0d0d2532e2f969b1aff508f2919734b4f2f7880d130c",
    ),
    "espeak-ng.tar.gz": (
        f"https://codeload.github.com/espeak-ng/espeak-ng/tar.gz/{ESPEAK}",
        "7d8ebd78201923a443245362a928999977d1721c3eeba596eafc6ea8db7e243c",
    ),
    "eigen.tar.gz": (
        f"https://codeload.github.com/eigen-mirror/eigen/tar.gz/{EIGEN}",
        "5f6557d1aca6e959a4b955c55f2935261fd30de59c0c79e35bc6d5cbe1de22d1",
    ),
    "s390x-build-werror.patch": (
        f"{PATCHES}/s390x-build-werror.patch",
        "a1a7b0ca8382cb00542587b6bc725f59abd59ad5bb491825f7876ad6e344ef0b",
    ),
    "sse2-pcmp-lt-int64-sign.patch": (
        f"{PATCHES}/sse2-pcmp-lt-int64-sign.patch",
        "94f013964d001680bd8253fbee01173fa69f831288c7435a3b44b7c6b1a5a382",
    ),
    "PortAudio-LICENSE.txt": (
        "https://raw.githubusercontent.com/PortAudio/portaudio/v19.7.0/LICENSE.txt",
        "ec52a1952d701f94e5135719a47376da4ee0b4a0201f1cafb49f61db6480ac3d",
    ),
}


def download(name, url, digest):
    path = CACHE / name
    if path.exists() and hashlib.sha256(path.read_bytes()).hexdigest() == digest:
        return
    with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
        new = Path(tmp) / name
        subprocess.run(["curl", "-fLsS", "--retry", "3", url, "-o", str(new)], check=True)
        if hashlib.sha256(new.read_bytes()).hexdigest() != digest:
            raise ValueError(f"Unexpected SHA-256 for {name}")
        os.replace(new, path)


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    NOTICES.mkdir(parents=True, exist_ok=True)
    for name, (url, digest) in SOURCES.items():
        download(name, url, digest)
    for name, archive, member in [
        ("Piper-libtashkeel-LICENSE.txt", "piper-tts-1.9.3.tar.gz",
         f"piper1-gpl-{PIPER}/src/piper_tts/tashkeel/LICENSE"),
        *((f"eSpeak-{name}.txt", "espeak-ng.tar.gz", f"espeak-ng-{ESPEAK}/{name}")
          for name in ["COPYING", "COPYING.APACHE", "COPYING.BSD2", "COPYING.UCD"]),
        ("UCD-Tools-README.md", "espeak-ng.tar.gz", f"espeak-ng-{ESPEAK}/src/ucd-tools/README.md"),
    ]:
        with tarfile.open(CACHE / archive) as src:
            (NOTICES / name).write_bytes(src.extractfile(member).read())
    shutil.copyfile(CACHE / "PortAudio-LICENSE.txt", NOTICES / "PortAudio-LICENSE.txt")
    output = RELEASE / "Third-party-sources.zip"
    with tempfile.TemporaryDirectory(dir=RELEASE) as tmp:
        new = Path(tmp) / output.name
        with zipfile.ZipFile(new, "w") as bundle:
            for path in [ROOT / "THIRD-PARTY.md", *(CACHE / name for name in SOURCES)]:
                bundle.writestr(zipfile.ZipInfo(path.name), path.read_bytes())
            for path in sorted(NOTICES.iterdir()):
                bundle.writestr(zipfile.ZipInfo("notices/" + path.name), path.read_bytes())
            manifest = "".join(f"{digest}  {name}\n{url}\n" for name, (url, digest) in SOURCES.items())
            bundle.writestr(zipfile.ZipInfo("SOURCES.txt"), manifest)
        os.replace(new, output)
    print(output)


if __name__ == "__main__":
    main()
