#!/usr/bin/env python3
"""在隔离的原生模拟器采集 README 页面，稳定画面落盘后才继续导航。"""
import argparse
import json
import hashlib
from datetime import datetime, timezone
import struct
from pathlib import Path
import re
import secrets
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', required=True)
    languages = ('zh', 'en', 'zh-hant')
    parser.add_argument('--language', choices=languages, help='只采集指定语言，默认采集三语')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--review', action='store_true', help='额外采集余额、仓位、股息记录及窄屏的平仓和资产操作记录')
    mode.add_argument('--stock-pages', action='store_true', help='仅截取股票列表和平仓记录，不选择股票')
    parser.add_argument('--seed', type=int, help='复用一组演示数据，默认每次随机生成')
    args = parser.parse_args()
    seed = secrets.randbelow(1 << 31) if args.seed is None else args.seed
    if not 0 <= seed < 1 << 31:
        parser.error('--seed 取值为 0 到 2147483647')
    print(f'Demo seed = {seed}', flush=True)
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
    command = ['flutter', 'drive', '--no-pub', '--dart-define=IASSETS_README_CAPTURE=true', '--dart-define=IASSETS_README_REVISION=8', '--driver=test_driver/ui_capture_driver.dart', '--target=integration_test/readme_capture_test.dart', '-d', args.device]
    command.append(f'--dart-define=IASSETS_DEMO_SEED={seed}')
    if args.stock_pages:
        command.append('--dart-define=IASSETS_STOCK_PAGES=true')
    if args.review:
        command.append('--dart-define=IASSETS_DEMO_REVIEW=true')
    if args.language:
        command.append('--dart-define=IASSETS_README_LANGUAGE=' + args.language)
        languages = (args.language,)
    source_commit = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
    dirty_files = subprocess.check_output(['git', 'status', '--porcelain', '--untracked-files=no'], cwd=root, text=True).splitlines()
    started_at = datetime.now(timezone.utc).isoformat()
    names = []
    inline_history = False
    with subprocess.Popen(command, cwd=root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1) as process:
        for line in process.stdout:
            print(line, end='', flush=True)
            if 'STOCK_HISTORY_INLINE' in line:
                inline_history = True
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
    scenes = json.loads((root / 'scripts/app_store/screenshots.json').read_text())['order']
    if args.stock_pages:
        scenes = ['stocks'] if inline_history else ['stocks', 'closed-positions']
    if args.review:
        scenes.extend(['crypto-balances', 'crypto-positions', 'analysis-dividends'])
        if not inline_history:
            scenes.extend(['closed-positions', 'asset-activity'])
    expected = len(languages) * len(scenes)
    expected_names = {f'{language}-light-{scene}'
                      for language in languages
                      for scene in scenes}
    if set(names) != expected_names:
        raise RuntimeError('采集场景、语言或主题不符合展示清单')
    if len(names) != expected:
        raise RuntimeError(f'预期 {expected} 张截图，实际 {len(names)} 张')
    manifest = 'captures.json'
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
        'demoSeed': seed,
        'deviceId': args.device, 'deviceName': device['name'],
        'target': 'integration_test/readme_capture_test.dart',
        'sourceCommit': source_commit, 'dirtyTrackedFiles': dirty_files,
        'fixtureSha256': hashlib.sha256((root / 'integration_test/readme_capture_test.dart').read_bytes()).hexdigest(),
        'startedAt': started_at, 'completedAt': datetime.now(timezone.utc).isoformat(),
        'names': names, 'files': files,
    }, ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__':
    main()
