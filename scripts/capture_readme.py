#!/usr/bin/env python3
"""在隔离的原生模拟器采集 README 页面，稳定画面落盘后才继续导航。"""
import argparse
import json
import hashlib
from datetime import datetime, timezone
import struct
from pathlib import Path
import re
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', required=True)
    parser.add_argument('--details-only', action='store_true', help='仅更新资产和自定义股票页面')
    parser.add_argument('--summary-only', action='store_true', help='仅采集中文黑白主题的三页汇总、展开图表、现货／合约与资产分类')
    args = parser.parse_args()
    if args.summary_only and args.details_only:
        parser.error('两种定向采集模式不能同时使用')
    root = Path(__file__).resolve().parents[1]
    inventory = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '-j'], text=True))
    device = next((d for group in inventory['devices'].values() for d in group if d['udid'] == args.device), None)
    if not device or not (device['name'] == 'iAssets UI Review' or device['name'].startswith('iAssets README Review — ')):
        parser.error('只能使用专用 UI／README 模拟器，脚本会写入演示数据')
    if device['state'] != 'Booted':
        subprocess.run(['xcrun', 'simctl', 'boot', args.device], check=True)
    subprocess.run(['xcrun', 'simctl', 'bootstatus', args.device, '-b'], check=True)
    subprocess.run(['xcrun', 'simctl', 'status_bar', args.device, 'override', '--time', '9:41', '--dataNetwork', 'wifi', '--wifiMode', 'active', '--wifiBars', '3', '--batteryState', 'charged', '--batteryLevel', '100'], check=True)
    output = Path(args.output).resolve()
    output.mkdir(parents=True, exist_ok=True)
    command = ['flutter', 'drive', '--no-pub', '--dart-define=IASSETS_README_CAPTURE=true', '--dart-define=IASSETS_README_REVISION=4', '--driver=test_driver/ui_capture_driver.dart', '--target=integration_test/readme_capture_test.dart', '-d', args.device]
    if args.details_only:
        command.append('--dart-define=IASSETS_README_DETAILS_ONLY=true')
    if args.summary_only:
        command.append('--dart-define=IASSETS_SUMMARY_CAPTURE=true')
    source_commit = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
    dirty_files = subprocess.check_output(['git', 'status', '--porcelain', '--untracked-files=no'], cwd=root, text=True).splitlines()
    started_at = datetime.now(timezone.utc).isoformat()
    names = []
    with subprocess.Popen(command, cwd=root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1) as process:
        for line in process.stdout:
            print(line, end='', flush=True)
            match = re.search(r'CAPTURE: ([a-z-]+)', line)
            if not match:
                continue
            name = match[1]
            if name in names:
                process.terminate()
                raise RuntimeError('重复的截图名称：' + name)
            subprocess.run(['xcrun', 'simctl', 'io', args.device, 'screenshot', str(output / (name + '.png'))], check=True, capture_output=True)
            container = Path(subprocess.check_output(['xcrun', 'simctl', 'get_app_container', args.device, 'org.bitlap.assets', 'data'], text=True).strip())
            (container / 'Documents' / ('readme-ack-' + name)).touch()
            names.append(name)
        code = process.wait()
    if code:
        raise SystemExit(code)
    expected = 14 if args.summary_only else 12 if args.details_only else 40
    if len(names) != expected:
        raise RuntimeError(f'预期 {expected} 张截图，实际 {len(names)} 张')
    manifest = 'captures-summary.json' if args.summary_only else 'captures-details.json' if args.details_only else 'captures.json'
    files = []
    for name in names:
        path = output / (name + '.png')
        data = path.read_bytes()
        if data[:8] != b'\x89PNG\r\n\x1a\n':
            raise RuntimeError('截图不是有效 PNG：' + name)
        width, height = struct.unpack('>II', data[16:24])
        files.append({'name': name, 'width': width, 'height': height,
                      'sha256': hashlib.sha256(data).hexdigest()})
    (output / manifest).write_text(json.dumps({
        'deviceId': args.device, 'deviceName': device['name'],
        'target': 'integration_test/readme_capture_test.dart',
        'sourceCommit': source_commit, 'dirtyTrackedFiles': dirty_files,
        'startedAt': started_at, 'completedAt': datetime.now(timezone.utc).isoformat(),
        'names': names, 'files': files,
    }, ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__':
    main()
