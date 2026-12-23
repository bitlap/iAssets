#!/usr/bin/env python3
"""在命名的专用模拟器验收玻璃 UI，分别保存 Flutter 图层和原生截图。"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--platform', choices=['android', 'ios'], required=True)
    parser.add_argument('--device', required=True)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--cold-boot', action='store_true', help='冷启动专用 iOS 模拟器，清理原生测试遗留弹窗')
    parser.add_argument('--flutter', default=os.environ.get('FLUTTER_BIN', 'flutter'))
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    output = args.output.resolve()
    if output.exists() and list(output.glob('native-*.png')):
        parser.error('请使用新的输出目录，保留已有验收证据')
    output.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, GLASS_REVIEW_OUTPUT=str(output))
    package = 'org.bitlap.assets.internal'
    if args.platform == 'android':
        sdk = os.environ.get('ANDROID_HOME') or os.environ.get('ANDROID_SDK_ROOT')
        if not sdk:
            parser.error('请显式配置 ANDROID_HOME')
        adb = str(Path(sdk) / 'platform-tools/adb')
        if not args.device.startswith('emulator-'):
            parser.error('不允许在 Android 真机写入验收演示设置')
        device_name = subprocess.check_output([adb, '-s', args.device, 'emu', 'avd', 'name'], text=True).splitlines()[0].strip()
        if device_name not in ['iAssets_Android_Phone', 'iAssets_Android_Tablet']:
            parser.error('仅允许命名的 iAssets Android 专用模拟器')
    else:
        devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', 'available', '-j'], text=True))
        found = next((d for group in devices['devices'].values() for d in group if d['udid'] == args.device), None)
        if not found or found['name'] not in ['iAssets UI Review', 'iAssets iPad Startup Review']:
            parser.error('仅允许命名的 iAssets iPhone / iPad 专用模拟器')
        if found['state'] != 'Booted':
            parser.error('请先启动指定模拟器')
        device_name = found['name']
        if args.cold_boot:
            subprocess.run(['xcrun', 'simctl', 'shutdown', args.device], check=True)
            subprocess.run(['xcrun', 'simctl', 'boot', args.device], check=True)
            subprocess.run(['xcrun', 'simctl', 'bootstatus', args.device, '-b'], check=True)
    command = [args.flutter, 'drive', '--no-pub', '--no-dds',
               '--dart-define=GLASS_DEVICE_REVIEW=true', '--dart-define=GLASS_NATIVE_REVIEW=true',
               '--driver=test_driver/glass_device_review_driver.dart',
               '--target=integration_test/glass_device_review_test.dart', '-d', args.device]
    if args.platform == 'android':
        command += ['--flavor', 'internal']
    captured = []
    source_digest = hashlib.sha256()
    for path in sorted((root / 'lib').rglob('*.dart')):
        source_digest.update(str(path.relative_to(root)).encode() + b'\0')
        source_digest.update(path.read_bytes())
    documents = None
    last_lookup = 0.0
    with (output / 'drive.log').open('w') as log:
        process = subprocess.Popen(command, cwd=root, env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            while process.poll() is None:
                now = time.monotonic()
                if args.platform == 'android':
                    result = subprocess.run([adb, '-s', args.device, 'shell', 'run-as', package, 'cat', 'app_flutter/ui-capture-request.json'], capture_output=True, text=True, timeout=8)
                    raw = result.stdout if result.returncode == 0 else ''
                else:
                    if not captured and now - last_lookup > 1:
                        result = subprocess.run(['xcrun', 'simctl', 'get_app_container', args.device, 'org.bitlap.assets', 'data'], capture_output=True, text=True, timeout=8)
                        if result.returncode == 0:
                            documents = Path(result.stdout.strip()) / 'Documents'
                        last_lookup = now
                    request = documents / 'ui-capture-request.json' if documents else None
                    try:
                        raw = request.read_text() if request else ''
                    except FileNotFoundError:
                        raw = ''
                try:
                    payload = json.loads(raw) if raw else None
                except json.JSONDecodeError:
                    payload = None
                if payload:
                    name = payload['name']
                    if not re.fullmatch('[a-z-]+', name):
                        raise ValueError('非法截图名称')
                    if name not in captured:
                        path = output / f'native-{name}.png'
                        if args.platform == 'android':
                            with path.open('wb') as image:
                                subprocess.run([adb, '-s', args.device, 'exec-out', 'screencap', '-p'], stdout=image, check=True, timeout=15)
                            subprocess.run([adb, '-s', args.device, 'shell', 'run-as', package, 'touch', f'app_flutter/ui-capture-ack-{name}'], check=True, timeout=8)
                        else:
                            subprocess.run(['xcrun', 'simctl', 'io', args.device, 'screenshot', str(path)], check=True, timeout=15)
                            (documents / f'ui-capture-ack-{name}').touch()
                        captured.append(name)
                time.sleep(.2)
            result = process.wait()
        finally:
            if process.poll() is None:
                process.terminate()
    report = {'device': args.device, 'deviceName': device_name, 'platform': args.platform,
              'baseSHA': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip(),
              'libSHA256': source_digest.hexdigest(),
              'dirtyTrackedFiles': subprocess.check_output(['git', 'status', '--porcelain', '--untracked-files=no'], cwd=root, text=True).splitlines(),
              'exitCode': result, 'nativeCaptures': captured}
    (output / 'device.json').write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps(report, ensure_ascii=False))
    raise SystemExit(result)


if __name__ == '__main__':
    main()
