#!/usr/bin/env bash
# 从仓库根目录运行，检查文档、截图和本地官网。
set -euo pipefail

python3 site/test_check_docs.py
python3 site/check_docs.py --release
python3 site/test_check_live.py
python3 site/build.py
# 切换设备时浏览器会并发请求整组展示图。复用本地连接并留出队列，避免连接被重置。
python3 - >output/site-server.log 2>&1 <<'PY' &
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from functools import partial

class PreviewServer(ThreadingHTTPServer):
    request_queue_size = 64

SimpleHTTPRequestHandler.protocol_version = 'HTTP/1.1'
handler = partial(SimpleHTTPRequestHandler, directory='output/site')
with PreviewServer(('127.0.0.1', 8765), handler) as server:
    server.serve_forever()
PY
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
curl --retry 5 --retry-connrefused --retry-delay 1 -fs http://127.0.0.1:8765/ -o /dev/null
kill -0 "$server"
node site/check.mjs "${1:-output/site-check}"
