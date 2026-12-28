#!/usr/bin/env python3
"""将已渲染 PNG 无损编码为展示 WebP，保留原始采集与排版的两层来源。"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

from PIL import Image
from prepare_readme_images import DEVICES, LANGUAGES

ROOT = Path(__file__).resolve().parents[1]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True, type=Path, help='带 manifest.json 的原始截图根目录')
    parser.add_argument('--rendered', required=True, type=Path, help='HTML 渲染 PNG 根目录')
    parser.add_argument('--language', choices=LANGUAGES, help='只替换指定语言，保留其他图片及来源')
    args = parser.parse_args()
    original = json.loads((args.source / 'manifest.json').read_text())
    timestamp = datetime.now(timezone.utc).isoformat()
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
    dirty = subprocess.check_output(['git', 'status', '--porcelain', '--untracked-files=all'], cwd=ROOT, text=True).splitlines()
    layout = ROOT / 'scripts/app_store/screenshot.html'
    copy = ROOT / 'scripts/app_store/screenshots.json'
    order = json.loads(copy.read_text())['order']
    manifest_path = ROOT / 'docs/images/manifest.json'
    expected = {f'docs/images/{device}/{lang}-light-{scene}.webp': LANGUAGES[lang]
                for device in DEVICES for lang in LANGUAGES for scene in order}
    selected = LANGUAGES.get(args.language)
    targets = {p for p, lang in expected.items() if not selected or lang == selected}
    if (len(original['files']) != len(targets)
            or {row['path'] for row in original['files']} != targets
            or any(row['language'] != expected[row['path']] for row in original['files'])):
        parser.error('原图清单与指定的语言、设备或场景不一致')
    if selected:
        previous = json.loads(manifest_path.read_text())
        if (previous['order'] != order or previous['captureTarget'] != original['captureTarget']
                or len(previous['files']) != len(expected)
                or {row['path'] for row in previous['files']} != expected.keys()):
            parser.error('展示清单已变化，请重新生成全部语言')
        for row in previous['files']:
            if row['path'] not in targets and sha(ROOT / row['path']) != row['webpSha256']:
                parser.error(f"保留图片与清单不符：{row['path']}")
    rows = []
    for source in original['files']:
        relative = Path(source['path'])
        if relative.parts[:2] != ('docs', 'images') or '..' in relative.parts:
            parser.error('不允许写入 docs/images 以外的路径')
        raw = args.source / relative
        if sha(raw) != source['webpSha256']:
            raise ValueError(f'原始截图哈希不匹配：{relative}')
        png = args.rendered / relative.with_suffix('.png')
        target = ROOT / relative
        with Image.open(png) as image:
            rgb = image.convert('RGB')
            if rgb.size != (source['width'], source['height']):
                raise ValueError(f'渲染尺寸不匹配：{relative}')
            rgb.save(target, 'WEBP', lossless=True, method=6, exact=True)
            pixels = hashlib.sha256(rgb.tobytes()).hexdigest()
        with Image.open(target) as installed:
            if hashlib.sha256(installed.convert('RGB').tobytes()).hexdigest() != pixels:
                raise ValueError(f'无损编码像素不匹配：{relative}')
        showcase = target.parent / 'showcase'
        showcase.mkdir(exist_ok=True)
        shutil.copyfile(raw, showcase / target.name)
        rows.append({
            'path': str(relative), 'scene': source['scene'],
            'language': source['language'], 'theme': 'light',
            'device': source['device'], 'width': source['width'], 'height': source['height'],
            'order': order.index(source['scene']) + 1,
            'webpSha256': sha(target), 'rgbSha256': pixels,
            'renderedPngSha256': sha(png), 'losslessPixelCheck': True,
            'sourceNote': '真实 App 演示截图经 HTML 排版：添加标题与说明，完整界面等比例缩放。无损检查指渲染 PNG 与交付 WebP 一致，不指排版图与原始截图像素相同。',
            'originalCapture': source,
        })
    rows.sort(key=lambda r: (r['device'], r['language'], r['order']))
    manifest = {
        'description': f'{len(expected)}张真实界面展示图，三语、手机与iPad、{len(order)}个场景。',
        'captureTarget': original['captureTarget'],
        'order': order,
        'rendering': {
            'renderedAt': timestamp, 'sourceCommit': revision, 'dirtyFiles': dirty,
            'template': str(layout.relative_to(ROOT)), 'templateSha256': sha(layout),
            'copy': str(copy.relative_to(ROOT)), 'copySha256': sha(copy),
            'renderer': 'scripts/render_app_store_screenshots.mjs',
            'rendererSha256': sha(ROOT / 'scripts/render_app_store_screenshots.mjs'),
        },
        'files': rows,
    }
    if selected:
        replacements = {row['path']: row for row in rows}
        previous['files'] = [replacements.get(row['path'], row) for row in previous['files']]
        previous.setdefault('renderingByLanguage', {})[selected] = manifest['rendering']
        manifest = previous
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + '\n')
    print(f'已更新 {len(rows)} 张 WebP；无损编码、尺寸和来源哈希检查通过。')


if __name__ == '__main__':
    main()
