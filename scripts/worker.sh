#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
rev=388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454
src=.build/runtime
mkdir -p "$src"
if [ ! -d "$src/.git" ]; then
    git init -q "$src"
    git -C "$src" remote add origin https://github.com/dkaraush/tinyasr.git
    git -C "$src" sparse-checkout set src include
fi
if [ "$(git -C "$src" rev-parse HEAD 2>/dev/null || true)" != "$rev" ]; then
    git -C "$src" fetch --depth=1 --filter=blob:none origin "$rev"
    git -C "$src" checkout --detach "$rev"
fi
RUSTFLAGS="${RUSTFLAGS:-} --remap-path-prefix=$HOME=/build" cargo build --manifest-path "$src/Cargo.toml" --release --features c-api --offline

swiftc -O -I .build/runtime/include -import-objc-header worker/Bridge.h worker/*.swift \
    .build/runtime/target/release/libtinyasr.a -o .build/VoiceWorker
