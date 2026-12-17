#!/bin/bash
set -eu
cd "$(dirname "$0")"
output="${1:?Output directory for Mac app icon required}"
source="../ios/Olo/Assets.xcassets/AppIcon.appiconset/OloIcon.png"
mkdir -p "$output" build/artwork/Olo.iconset
if [[ -f "$output/AppIcon.icns" && "$output/AppIcon.icns" -nt "$source" && "$output/AppIcon.icns" -nt GenerateIcons.swift && "$output/AppIcon.icns" -nt icons.sh ]]; then exit 0; fi
xcrun swift -module-cache-path build/cache GenerateIcons.swift "$source" build/artwork/Mac1024.png
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        size_px=$((size * scale))
        postfix=""
        [[ "$scale" -eq 1 ]] || postfix="@2x"
        sips -z "$size_px" "$size_px" build/artwork/Mac1024.png --out "build/artwork/Olo.iconset/icon_${size}x${size}${postfix}.png" >/dev/null
    done
done
iconutil -c icns build/artwork/Olo.iconset -o "$output/AppIcon.icns"
