#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
android/gradlew -p android -PoloAppleOnly :shared:linkDebugFrameworkMacosArm64
swiftc -F shared/build/bin/macosArm64/debugFramework -framework OloCore \
    ios/Olo/OloLink/{OloLink,Reaction,Push}.swift ios/Olo/MobileLink.swift \
    ios/Checks/SharedLinkCheck.swift -o shared/build/SharedLinkCheck
shared/build/SharedLinkCheck
