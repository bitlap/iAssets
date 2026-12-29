#!/usr/bin/env python3
"""在显式指定的专用 Android 模拟器采集手机／平板演示页面。

不选择、重置或擦除用户真机。Flutter 驱动输出实际渲染的 PNG，不重绘界面。
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import time

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--seed', default='20261221')
    parser.add_argument('--language', choices=['zh', 'zh-hant', 'en', 'all'], default='zh')
    parser.add_argument('--flavor', choices=['store', 'internal'], default='store')
    parser.add_argument('--overview-only', action='store_true', help='仅采集 README 和官网使用的分析总览')
    args = parser.parse_args()
    if not args.device.startswith('emulator-'):
        parser.error('Use a dedicated emulator, never a physical device')
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    if list(output.glob('*.png')):
        parser.error('Choose a new output directory to preserve previous evidence')
    language = '' if args.language == 'all' else args.language
    command = [os.environ.get('FLUTTER_BIN', 'flutter'), 'drive', '--flavor', args.flavor, '--no-pub', '--no-dds',
               '--dart-define=IASSETS_README_CAPTURE=true',
               '--dart-define=IASSETS_README_REVISION=8',
               f'--dart-define=IASSETS_README_LANGUAGE={language}',
               f'--dart-define=IASSETS_DEMO_SEED={args.seed}',
               '--driver=test_driver/ui_capture_driver.dart',
               '--target=integration_test/readme_capture_test.dart', '-d', args.device]
    if args.overview_only:
        command.append('--dart-define=IASSETS_OVERVIEW_ONLY=true')
    env = dict(os.environ, IASSETS_SCREENSHOT_DIR=str(output))
    started = time.time()
    with (output/'capture.log').open('w') as log:
        result = subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
    evidence = {'device':args.device, 'seed':args.seed, 'language':args.language,
                'flavor':args.flavor, 'started':started,
                'sourceSHA':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip(),
                'dirty':bool(subprocess.check_output(['git','status','--porcelain'],cwd=ROOT,text=True).strip()),
                'exitCode':result.returncode,'images':sorted(p.name for p in output.glob('*.png'))}
    (output/'captures.json').write_text(json.dumps(evidence,ensure_ascii=False,indent=2))
    print(json.dumps(evidence,ensure_ascii=False))
    raise SystemExit(result.returncode)


if __name__ == '__main__':
    main()
