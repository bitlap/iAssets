#!/usr/bin/env python3
"""采集年度统计与股息记录的折叠、展开状态，仅用于专用模拟器。"""
import argparse
import json
from pathlib import Path
import subprocess

from simulator_capture import capture_command


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', default='output/dividend-group-review')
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
    code, captures = capture_command([
        'flutter', 'drive', '--no-pub', '--dart-define=IASSETS_NATIVE_CAPTURE=true',
        '--driver=test_driver/ui_capture_driver.dart',
        '--target=integration_test/dividend_group_capture_test.dart',
        '-d', args.device,
    ], root, args.device, output)
    names = [item['name'] for item in captures]
    expected = {f'{page}-group-{state}' for page in ('annual', 'records')
                for state in ('collapsed', 'expanded')} | {'annual-filters-collapsed', 'annual-overview', 'annual-statistics', 'records-filters', 'annual-all-collapsed', 'annual-all-expanded'}
    (output / 'captures.json').write_text(json.dumps(
        {'exitCode': code, 'device': args.device, 'names': names}, indent=2) + '\n')
    if code:
        return code
    if set(names) != expected:
        raise RuntimeError('年度统计与股息记录的卡片与筛选统计的十个采集状态不完整')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
