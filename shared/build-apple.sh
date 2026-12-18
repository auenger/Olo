#!/bin/bash
# Called by the Olo target before Swift compilation. No Android SDK is required.
set -euo pipefail
cd "$(dirname "$0")"
export JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home -v 17)}"
export PATH="$JAVA_HOME/bin:$PATH"
case "$PLATFORM_NAME" in
    iphoneos) target=iosArm64 ;;
    iphonesimulator) target=iosSimulatorArm64 ;;
    *) echo "Unsupported Apple platform: $PLATFORM_NAME" >&2; exit 1 ;;
esac
case "$CONFIGURATION" in
    Debug) variant=debug ;;
    Release) variant=release ;;
    *) echo "Unsupported build configuration: $CONFIGURATION" >&2; exit 1 ;;
esac
task="link${CONFIGURATION}Framework$(tr '[:lower:]' '[:upper:]' <<< "${target:0:1}")${target:1}"
../android/gradlew -p ../android -PoloAppleOnly ":shared:$task"
ditto "build/bin/$target/${variant}Framework/OloCore.framework" "$BUILT_PRODUCTS_DIR/OloCore.framework"
