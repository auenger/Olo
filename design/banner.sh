#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
frames=$(mktemp -d)
trap 'rm -f "$frames"/*.png "$frames/render"; rmdir "$frames"' EXIT
swiftc ios/Olo/OloLink/Reaction.swift ios/Olo/OloEyes/*.swift design/Banner.swift -o "$frames/render"
"$frames/render" "$frames"
mkdir -p docs/images
ffmpeg -loglevel error -y -framerate 20 -i "$frames/%03d.png" -filter_complex \
  "[0:v]split[x][y];[x]palettegen=max_colors=160[p];[y][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" \
  -loop 0 docs/images/olo.gif
