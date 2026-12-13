#!/usr/bin/env python3
"""运行真实页面并采集专用 iOS 模拟器截图。"""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", required=True, help="专用模拟器的 UUID")
    parser.add_argument("--records-only", action="store_true", help="仅采集只读股票详情与可编辑派息页面")
    parser.add_argument("--bottom-bar", action="store_true", help="采集底栏按住、滑选及松手状态")
    parser.add_argument(
        "--output", default="output/simulator-review", help="截图输出目录"
    )
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]

    # 页面测试会写入示例记录，避免误用日常模拟器的数据目录。
    inventory = json.loads(
        subprocess.check_output(
            ["xcrun", "simctl", "list", "devices", "available", "-j"], text=True
        )
    )
    device = next(
        (
            item
            for group in inventory["devices"].values()
            for item in group
            if item["udid"] == args.device
        ),
        None,
    )
    if not device or device["name"] != "iAssets UI Review":
        parser.error("仅允许使用名为 iAssets UI Review 的专用模拟器")
    if device["state"] != "Booted":
        parser.error("请先启动专用模拟器，再运行截图脚本")

    output = Path(args.output).resolve()
    output.mkdir(parents=True, exist_ok=True)
    command = [
        "flutter",
        "drive",
        "--no-pub",
        "--dart-define=IASSETS_NATIVE_CAPTURE=true",
        "--driver=test_driver/ui_capture_driver.dart",
        "--target=integration_test/ui_capture_test.dart",
        "-d",
        args.device,
    ]
    if args.records_only:
        command.append("--dart-define=IASSETS_RECORDS_ONLY=true")
    if args.bottom_bar:
        command.append("--dart-define=IASSETS_BOTTOM_BAR_CAPTURE=true")
    # 页面稳定后通过标准输出发出信号；使用模拟器原生截图保留完整屏幕。
    with subprocess.Popen(
        command,
        cwd=root,
        env=os.environ.copy(),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
    ) as process:
        for line in process.stdout:
            print(line, end="", flush=True)
            capture = re.search(r"CAPTURE: ([a-z-]+)", line)
            if capture:
                subprocess.run(
                    [
                        "xcrun",
                        "simctl",
                        "io",
                        args.device,
                        "screenshot",
                        str(output / f"{capture.group(1)}.png"),
                    ],
                    check=True,
                )
                if args.bottom_bar:
                    container = Path(subprocess.check_output(
                        ["xcrun", "simctl", "get_app_container", args.device,
                         "org.bitlap.assets", "data"], text=True).strip())
                    (container / "Documents" / f"bottom-bar-ack-{capture.group(1)}").touch()
        return process.wait()


if __name__ == "__main__":
    raise SystemExit(main())
