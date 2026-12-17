#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
compile() {
    swiftc -module-cache-path build/cache -target "$(uname -m)-apple-macos13.0" ../ios/Olo/OloLink/*.swift OloHub/{Host,AgentMonitor,AgentSummary,ControlAPI,Voice,Runtime,SentenceStream}.swift "$@"
}
if [[ ${1:-} == unit || ${1:-} == test ]]; then
    compile Checks/SentenceCheck.swift -o build/sentence-check
    build/sentence-check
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
    exec build/smoke "--$1"
fi
app="build/Olo Hub.app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
./icons.sh "$app/Contents/Resources"
say -v Tingting -o "$app/Contents/Resources/Sample.wav" --file-format=WAVE --data-format=LEI16@48000 "你好，请介绍一下自己。" || echo "未生成中文测试音频"
compile OloHub/{AgentPanel,PushPanel,VoicePanel,MenuGlyph,Appearance,MainWindow,Menu}.swift -o "$app/Contents/MacOS/OloHub"
codesign --force --sign - "$app"
codesign --verify "$app"
