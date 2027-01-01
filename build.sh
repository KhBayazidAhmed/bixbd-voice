#!/bin/sh
set -eu
cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"
export LC_ALL=en_US.UTF-8
scripts/models.sh
scripts/speech.sh

# Keep a verified build and its signature when only tests or docs changed.
inputs=$(shasum -a 256 build.sh package.blood package.lock app/*.blood app/Info.plist \
    assets/Voice.png scripts/icons.swift scripts/worker.sh worker/speak.py native/*.m worker/*.swift worker/Bridge.h)
stamp=.build/voice.inputs
if [ -f "$stamp" ] && [ -x Voice.app/Contents/MacOS/VoiceWorker ] &&
   [ "$(cat "$stamp")" = "$inputs" ] && codesign --verify --deep --strict Voice.app; then
    echo "Up to date: $PWD/Voice.app"
    exit 0
fi

scripts/worker.sh
blood build -o .build/Voice
app=.build/Voice.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swift scripts/icons.swift "$app/Contents/Resources"
iconutil -c icns .build/Voice.iconset -o "$app/Contents/Resources/Voice.icns"
cp worker/speak.py "$app/Contents/Resources/"
cp app/Info.plist "$app/Contents/"
cp .build/Voice .build/VoiceWorker "$app/Contents/MacOS/"
codesign --force --sign - --identifier local.tinyasr.voice.worker "$app/Contents/MacOS/VoiceWorker"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
# Publish by renaming files so rebuilding never truncates a running executable.
mkdir -p Voice.app/Contents/MacOS Voice.app/Contents/Resources Voice.app/Contents/_CodeSignature
for part in Info.plist Resources/speak.py Resources/Voice.icns Resources/VoiceStatus.png Resources/VoiceStatus@2x.png MacOS/VoiceWorker MacOS/Voice _CodeSignature/CodeResources; do
    mv -f "$app/Contents/$part" "Voice.app/Contents/$part"
done
codesign --verify --deep --strict Voice.app
printf '%s\n' "$inputs" > "$stamp"
echo "Built $PWD/Voice.app"
