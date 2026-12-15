#!/usr/bin/env python3
"""校验两台模拟器的原始采集结果，生成排版所需的无损原图与清单。"""
import argparse
import hashlib
import json
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
FIXTURE = 'integration_test/readme_capture_test.dart'
DEVICES = {'iphone-17-pro': (1206, 2622), 'ipad-air-13': (2048, 2732)}
LANGUAGES = {'zh': 'zh', 'en': 'en', 'zh-hant': 'zh_Hant'}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--captures', required=True, type=Path)
    parser.add_argument('--source', required=True, type=Path)
    parser.add_argument('--language', choices=LANGUAGES, help='只校验指定语言的两台设备')
    args = parser.parse_args()
    if not args.source.resolve().is_relative_to((ROOT / 'output').resolve()):
        parser.error('原图只能输出到 output/ 下，不能覆盖已排版的展示图')
    scenes = json.loads((ROOT / 'scripts/app_store/screenshots.json').read_text())['order']
    expected = {f'{lang}-light-{scene}': (language, scene)
                for lang, language in LANGUAGES.items() if not args.language or lang == args.language
                for scene in scenes}
    fixture_sha = sha((ROOT / FIXTURE).read_bytes())
    entries = []
    revision = None
    for device, size in DEVICES.items():
        folder = args.captures / device
        capture = json.loads((folder / 'captures.json').read_text())
        revision = revision or capture['sourceCommit']
        if (capture['dirtyTrackedFiles'] or capture['sourceCommit'] != revision
                or capture['target'] != FIXTURE or capture['fixtureSha256'] != fixture_sha):
            parser.error(f'{device} 需要使用同一干净提交及当前截图脚本重新采集')
        files = {item['name']: item for item in capture['files']}
        if files.keys() != expected.keys() or len(capture['files']) != len(expected):
            parser.error(f'{device} 的采集场景与展示清单不一致')
        for name, (language, scene) in expected.items():
            png = folder / f'{name}.png'
            saved = files[name]
            if sha(png.read_bytes()) != saved['sha256']:
                parser.error(f'原始 PNG 校验失败：{png}')
            with Image.open(png) as image:
                rgb = image.convert('RGB')
            if rgb.size != size or size != (saved['width'], saved['height']):
                parser.error(f'设备尺寸不匹配：{png}')
            relative = f'docs/images/{device}/{name}.webp'
            staged = args.source / relative
            staged.parent.mkdir(parents=True, exist_ok=True)
            rgb.save(staged, 'WEBP', lossless=True, method=0)
            pixels = sha(rgb.tobytes())
            with Image.open(staged) as restored:
                if restored.size != size or sha(restored.convert('RGB').tobytes()) != pixels:
                    parser.error(f'无损像素校验失败：{staged}')
            entries.append({
                'path': relative, 'scene': scene, 'language': language, 'theme': 'light',
                'device': device, 'deviceName': capture['deviceName'], 'deviceId': capture['deviceId'],
                'width': rgb.width, 'height': rgb.height,
                'sourceCommit': revision, 'captureTarget': FIXTURE,
                'captureStartedAt': capture['startedAt'], 'capturedAt': capture['completedAt'],
                'captureDirtyTrackedFiles': [], 'captureFixtureSha256': fixture_sha,
                'sourcePngSha256': saved['sha256'], 'webpSha256': sha(staged.read_bytes()),
                'rgbSha256': pixels, 'losslessPixelCheck': True,
                'sourceNote': '专用模拟器采集的真实 App 界面，使用演示数据和白色主题。',
            })
        print(f'{device} 已核验 {len(files)} 张原始截图', flush=True)
    manifest = {'captureTarget': FIXTURE, 'files': entries}
    (args.source / 'manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n')


if __name__ == '__main__':
    main()
