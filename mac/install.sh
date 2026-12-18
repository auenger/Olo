#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
[[ -w /Applications && $EUID != 0 ]] || { echo "请用有权写入 /Applications 的登录用户运行，勿使用 sudo。" >&2; exit 1; }
mkdir -p build
work=$(mktemp -d "$PWD/build/install.XXXXXXXX")
trap 'rm -r "$work"' EXIT
app="$work/Olo Hub.app"
OLO_APP_PATH="$app" ./build.sh release
codesign --verify --strict "$app"
swiftc -module-cache-path build/cache Install.swift -o "$work/install"
"$work/install" "$app"
