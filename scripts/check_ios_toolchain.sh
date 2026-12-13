#!/usr/bin/env bash
# CI uses the latest stable toolchain verified on 2026-12-13.
set -euo pipefail

xcode_version="$(xcodebuild -version)"
device_sdk="$(xcrun --sdk iphoneos --show-sdk-version)"
simulator_sdk="$(xcrun --sdk iphonesimulator --show-sdk-version)"
printf '%s\niOS SDK: %s\niOS Simulator SDK: %s\n' "$xcode_version" "$device_sdk" "$simulator_sdk"

if [[ "${xcode_version%%$'\n'*}" != 'Xcode 27.2' ||
      "$device_sdk" != '27.2' || "$simulator_sdk" != '27.2' ]]; then
  echo 'Expected Xcode 27.2 with iOS / Simulator SDK 27.2. Check DEVELOPER_DIR and the runner image.' >&2
  exit 1
fi
