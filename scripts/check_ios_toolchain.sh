#!/usr/bin/env bash
# Pin local and CI releases to Xcode 27.3 and its bundled iOS 27.3 SDK.
set -euo pipefail

xcode_version="$(xcodebuild -version)"
device_sdk="$(xcrun --sdk iphoneos --show-sdk-version)"
simulator_sdk="$(xcrun --sdk iphonesimulator --show-sdk-version)"
printf '%s\niOS SDK: %s\niOS Simulator SDK: %s\n' "$xcode_version" "$device_sdk" "$simulator_sdk"

case "${xcode_version%%$'\n'*}|$device_sdk|$simulator_sdk" in
  'Xcode 27.3|27.3|27.3') ;;
  *)
    echo 'Expected Xcode 27.3 with iOS / Simulator SDK 27.3. Check DEVELOPER_DIR and the runner image.' >&2
    exit 1
    ;;
esac
