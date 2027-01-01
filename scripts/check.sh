#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
export LC_ALL=en_US.UTF-8
blood check
blood lint
blood test
./build.sh
clang -fobjc-arc -framework AppKit -framework CoreGraphics tests/menu.m -o .build/MenuCheck
.build/MenuCheck
./tests/recognition.sh
