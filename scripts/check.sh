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
swiftc -O -I .build/runtime/include -import-objc-header worker/Bridge.h \
    worker/Recognition.swift worker/Microphone.swift worker/LiveTranscript.swift tests/LiveTranscriptTest.swift \
    .build/runtime/target/release/libtinyasr.a -o .build/LiveTest
.build/LiveTest
swiftc worker/RecordingHUD.swift tests/RecordingHUDTest.swift -o .build/RecordingHUDTest
.build/RecordingHUDTest
"$HOME/.tinyasr-app/speech/bin/python" -I tests/speech.py
