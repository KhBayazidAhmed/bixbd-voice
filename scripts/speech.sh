#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
root="$HOME/.tinyasr-app"
env="$root/speech"
lock=worker/speech-requirements.txt
if ! cmp -s "$lock" "$env/.installed" || [ ! -x "$env/bin/python" ]; then
    command -v uv >/dev/null || { echo 'Install uv to set up the offline Bangla voice.' >&2; exit 1; }
    if [ ! -x "$env/bin/python" ]; then uv venv --python 3.13 "$env"; fi
    uv pip sync --python "$env/bin/python" --only-binary :all: "$lock"
    "$env/bin/python" -I -c 'import piper_tts, sounddevice'
    cp "$lock" "$env/.installed"
fi

base=https://huggingface.co/rhasspy/piper-voices/resolve/8d2c956a41f53fda9e69322732b123196795ab29/bn/bn_BD/google/medium
mkdir -p "$root/models"
cd "$root/models"
tmp=$(mktemp -d .voice.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
fetch() {
    if echo "$2  $1" | shasum -a 256 -c - >/dev/null 2>&1; then return; fi
    curl -fLsS --retry 3 --connect-timeout 15 "$base/$1" -o "$tmp/$1" || {
        echo "Cannot download Bangla voice. Check your connection and rerun scripts/speech.sh." >&2
        exit 1
    }
    echo "$2  $tmp/$1" | shasum -a 256 -c - >&2
    mv "$tmp/$1" "$1"
}
fetch bn_BD-google-medium.onnx 825dd8c2315957e0287a14b9744eca1852a688bc369ae33cf8d005b28d9e4ab1
fetch bn_BD-google-medium.onnx.json d33f871f293f8351498884ee61b23eba39daf92e760e997d7532d819258788fb
fetch MODEL_CARD 9f50140a18a684ea06ffe273388b211736d0aa7569d341bf8245acb8b5846ec4
