#!/usr/bin/env bash
# Pin CI to Xcode 26.6 and its bundled iOS 26.5 SDK.
set -euo pipefail

xcode_version="$(xcodebuild -version)"
device_sdk="$(xcrun --sdk iphoneos --show-sdk-version)"
simulator_sdk="$(xcrun --sdk iphonesimulator --show-sdk-version)"
printf '%s\niOS SDK: %s\niOS Simulator SDK: %s\n' "$xcode_version" "$device_sdk" "$simulator_sdk"

if [[ "${xcode_version%%$'\n'*}" != 'Xcode 26.6' ||
      "$device_sdk" != '26.5' || "$simulator_sdk" != '26.5' ]]; then
  echo 'Expected Xcode 26.6 with iOS / Simulator SDK 26.5. Check DEVELOPER_DIR and the runner image.' >&2
  exit 1
fi
