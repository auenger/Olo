#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
if [[ ! -f pi/node_modules/@earendil-works/pi-agent-core/package.json || pi/package-lock.json -nt pi/node_modules/.package-lock.json ]]; then
    (cd pi && npm ci --ignore-scripts --no-fund --no-audit)
fi
assets="$PWD/build/mandarin"
mkdir -p "$assets"
model="$assets/mandarin.zip"
if [[ ! -f "$model" ]]; then
    tmp="$(mktemp "$PWD/build/model.XXXXXX")"
    curl --fail --location --retry 2 -o "$tmp" https://alphacephei.com/vosk/models/vosk-model-small-cn-0.22.zip
    echo "3af8b0e7e0f835ae9d414ce5df580237a3cfb08d586c9fbbb0f7ff29ad5b14ba  $tmp" | shasum -a 256 -c -
    mv "$tmp" "$model"
fi
./gradlew -PoloArm64 -PoloMandarin="$assets" :shared:jvmTest :app:assembleDebug "$@"
