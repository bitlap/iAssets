#!/usr/bin/env bash
# 从仓库根目录运行，只检查本地生成的官网。
set -euo pipefail

python3 site/build.py
python3 -m http.server 8765 --bind 127.0.0.1 --directory output/site >output/site-server.log 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
curl --retry 5 --retry-connrefused --retry-delay 1 -fs http://127.0.0.1:8765/ -o /dev/null
kill -0 "$server"
node site/check.mjs "${1:-output/site-check}"
