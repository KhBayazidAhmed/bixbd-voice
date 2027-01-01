#!/bin/sh
set -eu
export LC_ALL=C
dir="${HOME}/.tinyasr-app/models"
base=https://huggingface.co/TelegramMessenger/TinyASR/resolve/d65e22a246e70f607b2f0c8d80a8c15d7b58580a/models
mkdir -p "$dir"
cd "$dir"
tmp=$(mktemp -d .download.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
fetch() {
    if [ -f "$1" ] && echo "$3  $1" | shasum -a 256 -c - >/dev/null 2>&1; then return; fi
    echo "Downloading $1" >&2
    curl -fLsS --retry 3 --connect-timeout 15 "$base/$1.gz" -o "$tmp/model.gz" || {
        echo "Model download failed for $1. Check your connection and rerun scripts/models.sh." >&2
        exit 1
    }
    echo "$2  $tmp/model.gz" | shasum -a 256 -c - >&2
    gzip -dc "$tmp/model.gz" > "$tmp/model"
    mv "$tmp/model" "$1"
}
fetch silero_vad.onnx 4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13 f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31
fetch bn.tzf acf676cdf33b97072f83224a5af7af105f1a4d86d7e448b6a4afc5d387cba791 4ffebaba81f6b29ea4a17e36c7027469b582ef53bd813c640176db3418bb8d04
fetch tinylid.bin 40237963d6012b31ac8a62a3efe887f0a1a1a07ed6dd99bf0b3e48b739029876 fd4535843d26625a3267b5ca269e145007c62188da718672930bb409653e64bc
fetch en-ru-uk.tzf 5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53 78ab8bfdf294829dcc804ec9403283bb9ce4e69483ea59812c49ea5934b7ee69
