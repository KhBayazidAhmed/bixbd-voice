#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
worker=${1:-Voice.app}/Contents/MacOS/VoiceWorker
if [ "$#" -eq 0 ] && [ ! -x "$worker" ]; then ./build.sh; fi
if [ ! -x "$worker" ]; then
    echo "Missing or non-executable helper at $worker" >&2
    exit 1
fi
for language in bn auto; do
    first=$("$worker" "$language" tests/samples/bn_bd_camera.wav)
    second=$("$worker" "$language" tests/samples/bn_bd_mountain.wav)
    echo "$language — $first / $second"
    case "$first" in *"বিশ্বের প্রথম ক্যামেরা কবে তৈরি"*) ;; *) exit 1 ;; esac
    case "$second" in *"দক্ষিণ ভারতের সর্বোচ্চ পর্বত"*"শৃঙ্গ কোনটি"*) ;; *) exit 1 ;; esac
done
