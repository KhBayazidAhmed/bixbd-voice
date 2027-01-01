#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
export LC_ALL=en_US.UTF-8
export COPYFILE_DISABLE=1
test "$(uname -m)" = arm64
./build.sh
root="$PWD/.build/release"
stage="$root/mac"
app="$stage/Voice.app"
version=$(plutil -extract CFBundleShortVersionString raw app/Info.plist)
dmg="$root/BixBD-Voice-v$version-macOS-arm64.dmg"
rm -rf "$stage"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp app/Info.plist "$app/Contents/"
for name in Voice VoiceWorker; do
    cp "Voice.app/Contents/MacOS/$name" "$app/Contents/MacOS/"
done
for name in Voice.icns VoiceStatus.png VoiceStatus@2x.png; do
    cp "Voice.app/Contents/Resources/$name" "$app/Contents/Resources/"
done
python3 scripts/bundle.py "$app/Contents/Resources" .build/runtime
sign_id="${VOICE_SIGN_IDENTITY:--}"
worker="$app/Contents/MacOS/VoiceWorker"
codesign --remove-signature "$worker"
strip -S "$worker"
codesign --force --sign "$sign_id" --identifier local.tinyasr.voice.worker "$worker"
ln -s /Applications "$stage/Applications"
codesign --force --sign "$sign_id" "$app"
codesign --verify --deep --strict "$app"
hdiutil create -ov -volname 'BixBD Voice' -srcfolder "$stage" -format UDZO "$dmg"
hdiutil verify "$dmg"
mount=$(mktemp -d "$root/mounted.XXXXXX")
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$dmg"
trap 'hdiutil detach "$mount"; rmdir "$mount" 2>/dev/null || true' EXIT
app="$mount/Voice.app"
codesign --verify --deep --strict "$app"
tests/recognition.sh "$app"
"$app/Contents/Resources/python/bin/python3" -I -B tests/speech.py "$app"
shasum -a 256 "$dmg"
