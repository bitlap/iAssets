#!/usr/bin/env bash
# 轻量检查，本地和 Ubuntu CI 共用。无需 Flutter、Xcode 或 Apple 凭据。
set -euo pipefail
cd "$(dirname "$0")/.."
bash -n scripts/release_ios.sh
bash -n scripts/check_ios_toolchain.sh
python3 site/test_check_docs.py
case "${1:-}" in
  --official) python3 site/check_docs.py --release ;;
  "") python3 site/check_docs.py ;;
  *) echo "Usage: $0 [--official]" >&2; exit 2 ;;
esac
python3 scripts/check_release_notes.py
python3 scripts/test_release_notes.py
python3 scripts/test_github_release_notes.py
python3 scripts/test_android_prerelease.py
python3 scripts/test_release_notes_sync.py
python3 scripts/test_testflight_release_notes.py
python3 scripts/test_ios_testflight_ci.py
python3 scripts/test_ios_local_signing.py
python3 scripts/test_ios_toolchain.py
python3 scripts/test_native_l10n.py
node --test scripts/test_ci_scope.cjs
