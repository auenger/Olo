#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
compile() {
    swiftc -module-cache-path build/cache -target "$(uname -m)-apple-macos13.0" ../ios/Olo/OloLink/*.swift OloHub/{HubBuild,TrustedPhone,Host,PiMemory,AgentMonitor,AgentSummary,ControlAPI,Voice,Runtime,SentenceStream}.swift "$@"
}
if [[ ${1:-} == unit || ${1:-} == test ]]; then
    compile Checks/SentenceCheck.swift -o build/sentence-check
    build/sentence-check
    compile -D OLO_MEMORY_CHECK Checks/MemoryCheck.swift -o build/memory-check
    build/memory-check
fi
if [[ ${1:-} == push || ${1:-} == test || ${1:-} == unit || ${1:-} == voice || ${1:-} == agent || ${1:-} == pi || ${1:-} == tts ]]; then
    compile -D SMOKE Smoke.swift -o build/smoke
    if [[ $1 == voice || ${1:-} == agent || ${1:-} == pi || ${1:-} == tts ]]; then
        tmp=$(mktemp -d)
        trap 'rm -f "$tmp/test.wav"; rmdir "$tmp"' EXIT
        say -v Tingting -o "$tmp/test.wav" --file-format=WAVE --data-format=LEI16@48000 "你好，请介绍一下自己。"
        build/smoke --voice "--$1" "$tmp/test.wav"
        exit
    fi
    if [[ $1 == test ]]; then build/smoke --reconnect; fi
    exec build/smoke "--$1"
fi
identity=-
case ${1:-dev} in
    release)
        flags=(-O -whole-module-optimization)
        app="${OLO_APP_PATH:-build/Release/Olo Hub.app}"
        if [[ -f Signing.local.xcconfig ]]; then
            identity=$(awk '$1 == "CODE_SIGN_IDENTITY" {print $3; exit}' Signing.local.xcconfig)
            [[ "$identity" =~ ^[A-Fa-f0-9]{40}$ ]] || { echo "Invalid CODE_SIGN_IDENTITY" >&2; exit 1; }
        fi
        ;;
    dev)
        flags=(-D OLO_DEVELOPMENT)
        app="${OLO_APP_PATH:-build/Olo Hub Dev.app}"
        ;;
    *) echo "Usage: $0 [dev|release|test|unit|push|voice|agent|pi|tts]" >&2; exit 2 ;;
esac
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
if [[ ${1:-dev} == dev ]]; then
    plutil -replace CFBundleIdentifier -string local.olo.hub.dev "$app/Contents/Info.plist"
    for key in CFBundleName CFBundleDisplayName; do
        plutil -replace "$key" -string "Olo Hub Dev" "$app/Contents/Info.plist"
    done
fi
./icons.sh "$app/Contents/Resources"
cp ../ios/Olo/Resources/Interface.json "$app/Contents/Resources/"
mkdir -p "$app/Contents/Resources/Speech"
cp Resources/Speech/*.wav "$app/Contents/Resources/Speech/"
cp Resources/olo-memory.mjs "$app/Contents/Resources/"

cp -R Resources/*.lproj "$app/Contents/Resources/"
say -v Tingting -o "$app/Contents/Resources/Sample.wav" --file-format=WAVE --data-format=LEI16@48000 "你好，请介绍一下自己。" || echo "未生成中文测试音频"
compile "${flags[@]}" OloHub/{LoginItem,AgentPanel,MemoryPanel,PushPanel,VoicePanel,MenuGlyph,Appearance,MainWindow,Menu}.swift -o "$app/Contents/MacOS/OloHub"
codesign --force --timestamp=none --sign "$identity" "$app"
codesign --verify "$app"
