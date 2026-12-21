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
    args = parser.parse_args()
    if not args.device.startswith('emulator-'):
        parser.error('Use a dedicated emulator, never a physical device')
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    if list(output.glob('*.png')):
        parser.error('Choose a new output directory to preserve previous evidence')
    command = [os.environ.get('FLUTTER_BIN', 'flutter'), 'drive', '--flavor', 'store', '--no-pub', '--no-dds',
               '--dart-define=IASSETS_README_CAPTURE=true',
               '--dart-define=IASSETS_README_REVISION=8',
               '--dart-define=IASSETS_README_LANGUAGE=zh',
               f'--dart-define=IASSETS_DEMO_SEED={args.seed}',
               '--driver=test_driver/ui_capture_driver.dart',
               '--target=integration_test/readme_capture_test.dart', '-d', args.device]
    env = dict(os.environ, IASSETS_SCREENSHOT_DIR=str(output))
    started = time.time()
    with (output/'capture.log').open('w') as log:
        result = subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
    evidence = {'device':args.device, 'seed':args.seed, 'started':started,
                'sourceSHA':subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip(),
                'dirty':bool(subprocess.check_output(['git','status','--porcelain'],cwd=ROOT,text=True).strip()),
                'exitCode':result.returncode,'images':sorted(p.name for p in output.glob('*.png'))}
    (output/'captures.json').write_text(json.dumps(evidence,ensure_ascii=False,indent=2))
    print(json.dumps(evidence,ensure_ascii=False))
    raise SystemExit(result.returncode)


if __name__ == '__main__':
    main()
