#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
export LC_ALL=en_US.UTF-8
blood check
blood lint
blood test
./build.sh
clang -fobjc-arc -framework AppKit -framework CoreGraphics -framework QuartzCore tests/menu.m -o .build/MenuCheck
.build/MenuCheck
./tests/recognition.sh
swiftc -I .build/runtime/include -import-objc-header worker/Bridge.h \
    worker/Recognition.swift worker/Soniox.swift tests/SonioxTest.swift \
    .build/runtime/target/release/libtinyasr.a -o .build/SonioxTest
.build/SonioxTest
swiftc -O -I .build/runtime/include -import-objc-header worker/Bridge.h \
    worker/Recognition.swift worker/Microphone.swift worker/LiveTranscript.swift tests/LiveTranscriptTest.swift \
    .build/runtime/target/release/libtinyasr.a -o .build/LiveTest
.build/LiveTest
swiftc worker/RecordingHUD.swift tests/RecordingHUDTest.swift -o .build/RecordingHUDTest
.build/RecordingHUDTest
"$HOME/.tinyasr-app/speech/bin/python" -I -B tests/speech.py
python3 -I -B -m py_compile worker/windows.py worker/soniox_windows.py worker/speak.py tests/soniox_windows.py
python3 -I -B tests/soniox_windows.py worker
