#!/usr/bin/env python3
"""采集股息和定期利息的年度与月度复盘，仅用于专用模拟器。"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

from simulator_capture import capture_command


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', default='output/income-review-matrix')
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    inventory = json.loads(subprocess.check_output(
        ['xcrun', 'simctl', 'list', 'devices', 'available', '-j'], text=True))
    device = next((d for group in inventory['devices'].values() for d in group
                   if d['udid'] == args.device), None)
    if not device or not device['name'].startswith('iAssets Group Card Preview'):
        parser.error('只能使用以 iAssets Group Card Preview 命名的专用模拟器')
    if device['state'] != 'Booted':
        subprocess.run(['xcrun', 'simctl', 'boot', args.device], check=True)
    subprocess.run(['xcrun', 'simctl', 'bootstatus', args.device, '-b'], check=True)
    output = Path(args.output).resolve()
    output.mkdir(parents=True, exist_ok=True)
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip()
    dirty = subprocess.check_output(['git', 'status', '--short', '--untracked-files=no'], cwd=root, text=True).splitlines()
    if dirty:
        parser.error('请先提交已跟踪文件，保留可核对的截图源码')
    code, captures = capture_command([
        'flutter', 'drive', '--no-pub', '--dart-define=IASSETS_NATIVE_CAPTURE=true',
        '--driver=test_driver/ui_capture_driver.dart',
        '--target=integration_test/income_review_matrix_capture_test.dart',
        '-d', args.device,
    ], root, args.device, output)
    names = [item['name'] for item in captures]
    expected = {f'{period}-{source}-{view}' for source in ('dividend', 'interest') for period, view in [('annual', 'overview'), ('annual', 'review'), ('monthly', 'review')]}
    (output / 'captures.json').write_text(json.dumps(
        {'exitCode': code, 'device': args.device, 'sourceCommit': revision, 'dirtyTrackedFiles': dirty, 'names': names, 'scenes': captures, 'files': [{'path': p.name, 'sha256': hashlib.sha256(p.read_bytes()).hexdigest()} for p in sorted(output.glob('*.png'))]}, indent=2) + '\n')
    if code:
        return code
    if set(names) != expected:
        raise RuntimeError('股息和定期利息的六个复盘采集状态不完整')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
