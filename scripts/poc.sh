#!/bin/sh
set -eu
if [ "$#" -lt 1 ]; then echo "Usage: $0 recording.wav [bn|en|auto]" >&2; exit 2; fi
root=$(cd "$(dirname "$0")/.." && pwd)
"$root/scripts/models.sh"
"$root/scripts/worker.sh"
time "$root/.build/VoiceWorker" "${2:-bn}" "$1"
