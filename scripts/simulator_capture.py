"""原生模拟器截图握手；设备隔离检查由调用方执行。"""
import json
import os
import re
import subprocess
import threading
import time
from pathlib import Path


def capture_command(command, root, device, output):
    # 文件握手独立于 Flutter 的日志转发，截图完成后才允许页面继续导航。
    def app_documents():
        result = subprocess.run(
            ["xcrun", "simctl", "get_app_container", device,
             "org.bitlap.assets", "data"],
            capture_output=True, text=True, timeout=15,
        )
        return Path(result.stdout.strip()) / "Documents" if result.returncode == 0 else None

    documents = app_documents()
    if documents:
        (documents / "ui-capture-request.json").unlink(missing_ok=True)
    captured = []
    payloads = []
    with subprocess.Popen(
        command, cwd=root, env=os.environ.copy(), stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, text=True, bufsize=1,
    ) as process:
        def read_log():
            for line in process.stdout:
                print(line, end="", flush=True)

        reader = threading.Thread(target=read_log, daemon=True)
        reader.start()
        last_lookup = 0.0
        try:
            while process.poll() is None:
                if not captured and time.monotonic() - last_lookup >= 1:
                    documents = app_documents()
                    last_lookup = time.monotonic()
                request = documents / "ui-capture-request.json" if documents else None
                if request and request.exists():
                    try:
                        payload = json.loads(request.read_text())
                    except (json.JSONDecodeError, FileNotFoundError):
                        time.sleep(.05)
                        continue
                    name = payload["name"]
                    if not re.fullmatch(r"[a-z-]+", name):
                        raise RuntimeError("无效截图名称")
                    if name not in captured:
                        subprocess.run(
                            ["xcrun", "simctl", "io", device, "screenshot",
                             str(output / f"{name}.png")], check=True, timeout=20,
                        )
                        prefix = payload.get("ackPrefix", "bottom-bar-ack-" if payload.get("bottomBar") else "ui-capture-ack-")
                        if prefix not in ("bottom-bar-ack-", "ui-capture-ack-", "readme-ack-"):
                            raise RuntimeError("无效截图确认名称")
                        (documents / f"{prefix}{name}").touch()
                        captured.append(name)
                        payloads.append(payload)
                        print(f"Captured: {name}", flush=True)
                time.sleep(.05)
            reader.join(timeout=5)
            code = process.wait()
            if code == 0 and not captured:
                raise RuntimeError("测试结束但没有采集到截图")
            return code, payloads
        finally:
            if process.poll() is None:
                process.terminate()
