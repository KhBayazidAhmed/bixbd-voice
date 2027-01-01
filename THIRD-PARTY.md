# Third-party software and models

BixBD Voice releases include a companion download named **Third-party-sources.zip**. It contains the Piper and eSpeak NG sources, Eigen sources with the ONNX Runtime patches, and a manifest of upstream URLs and SHA-256 digests. The release downloads are available alongside the BixBD Voice source code. [BixBD Voice releases](https://github.com/bixbd/bixbd-voice/releases)

## Speech synthesis and audio

Piper 1.9.3 and its eSpeak NG phonemizer use GPL-3.0-or-later. The archive contains the full Piper v1.9.3 source tree, including its CMake build and patch scripts and wheel publishing workflow. Its CMake build fetches eSpeak NG revision `724808c5a83f9ef95fdd0db886ba7ba537ff224a`, also supplied in the archive. Piper's CMakeLists.txt applies the upstream patches to this revision. The eSpeak NG sources include UCD Tools and Unicode data. The binary packages carry their license notices. [Piper release source](https://github.com/OHF-voice/piper1-gpl/tree/v1.9.3) · [eSpeak NG revision](https://github.com/espeak-ng/espeak-ng/tree/724808c5a83f9ef95fdd0db886ba7ba537ff224a)

Piper includes third-party pronunciation rules, text processing code, and model data. Its Python package contains attributions for the Hebrew phonemizer, Lithuanian accent data, Epitran, orthography2ipa, Unicode CLDR, and g2pW. The accompanying notices include the MIT license for libtashkeel, copyright 2023 Musharraf. [Piper language components](https://github.com/OHF-voice/piper1-gpl/tree/v1.9.3/src/piper_tts)

The Bengali synthesis voice is the Google medium model distributed by the Piper Voices project. Its bundled MODEL_CARD lists the OpenSLR 37 corpus under CC BY-SA 4.0, the CMU Indic dataset under the included CMU terms, and the base voice used for fine-tuning. [Original model and attribution](https://huggingface.co/rhasspy/piper-voices/tree/8d2c956a41f53fda9e69322732b123196795ab29/bn/bn_BD/google/medium) · [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)

Python sounddevice includes PortAudio 19.7.0 by Ross Bencina, Phil Burk, and contributors. The package includes the PortAudio license. [PortAudio](https://github.com/PortAudio/portaudio/tree/v19.7.0)

## Recognition

Windows bundles [websockets 15.0.1](https://pypi.org/project/websockets/15.0.1/) for optional Soniox transcription. Its license is included with the Python package.

The TinyASR Rust runtime and the TinyASR recognition and language-identification models are distributed under Apache-2.0. The runtime revision is `388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454`. Silero VAD carries its own MIT license. [Runtime](https://github.com/dkaraush/tinyasr/tree/388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454) · [TinyASR model release](https://huggingface.co/TelegramMessenger/TinyASR/tree/d65e22a246e70f607b2f0c8d80a8c15d7b58580a) · [Silero VAD](https://github.com/snakers4/silero-vad)

## Application and inference runtimes

The interface uses Blood v0.0.30. The Python runtime is CPython 3.13.12, packaged by python-build-standalone, release 20260325. The distribution includes the Python license, component notices, and Blood notices. [Blood](https://github.com/anomalyco/blood/tree/v0.0.30) · [python-build-standalone](https://github.com/astral-sh/python-build-standalone/tree/20260325)

The bundled Python environment includes cffi, FlatBuffers, NumPy, ONNX Runtime, packaging, pathvalidate, Piper, protobuf, pycparser, and sounddevice. Their distributions retain individual license files. NumPy's Windows license file includes the OpenBLAS and LAPACK notices, the GCC Runtime Library Exception, and the Microsoft runtime notice. ONNX Runtime includes its LICENSE and ThirdPartyNotices.txt.

For the Eigen code in ONNX Runtime 1.32.0, extract eigen.tar.gz and apply the two supplied patches with `patch -p1` from the extracted directory, in this order: `s390x-build-werror.patch`, then `sse2-pcmp-lt-int64-sign.patch`. Eigen's MPL-2.0 license and other component notices are in that tree. [ONNX Runtime dependency versions](https://github.com/microsoft/onnxruntime/blob/v1.32.0/cmake/deps.txt) · [Upstream patch instructions](https://github.com/microsoft/onnxruntime/blob/v1.32.0/cmake/external/eigen.cmake)
