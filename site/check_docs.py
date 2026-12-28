"""Check tracked Markdown references and the shared screenshot set offline."""
import argparse
import hashlib
import json
import re
import struct
import subprocess
from pathlib import Path
from urllib.parse import unquote, urlsplit

from showcase import SCENES, images as showcase_images

ROOT = Path(__file__).resolve().parents[1]
LINK = re.compile(r'\]\(<?([^\s)>]+)|<(?:img|a)\s+[^>]*?\b(?:src|href)="([^"]+)"')


ANDROID = ROOT / 'docs/images/android-beta/manifest.json'
# 使用工作树内容，不依赖完整 Git 历史或 squash 前的提交仍在本地。
UI_DIRS = ('lib/widgets/', 'lib/config/', 'lib/services/demo/', 'assets/',
           'android/app/src/main/res/')
UI_FILES = {'lib/main.dart', 'lib/l10n/l10n.dart', 'lib/l10n/strings_en.dart',
            'lib/l10n/strings_zh.dart', 'lib/l10n/strings_zh_hant.dart',
            'integration_test/readme_capture_test.dart', 'scripts/capture_android.py'}


def review_inputs(root, tracked, android):
    digest = hashlib.sha256()
    for name in sorted(tracked):
        if name in UI_FILES or name.startswith(UI_DIRS):
            digest.update(name.encode() + b'\0' + hashlib.sha256((root / name).read_bytes()).digest())
    capture = {k: v for k, v in android.items() if k != 'review'}
    return {
        'uiSha256': digest.hexdigest(),
        'iosManifestSha256': hashlib.sha256((root / 'docs/images/manifest.json').read_bytes()).hexdigest(),
        'androidCaptureSha256': hashlib.sha256(json.dumps(capture, sort_keys=True).encode()).hexdigest(),
    }


def check_review(inputs, review):
    changed = [key for key, value in inputs.items() if review.get(key) != value]
    if changed or not str(review.get('reason') or '').strip():
        raise SystemExit('Android screenshot review required: ' + ', '.join(changed) +
                         '\n复核 Android 手机和平板三语截图，更新受影响的图片后按 site/README.md 记录结果。')


def check_android_png(image, data):
    path = image['path']
    expected = f"docs/images/android-beta/{image['device']}/{image['language']}-light-{image['scene']}.png"
    if path != expected or data[:8] != b'\x89PNG\r\n\x1a\n' or data[12:16] != b'IHDR' or len(data) < 24:
        return f'Invalid Android image or device/language/scene: {path}'
    width, height = struct.unpack('>II', data[16:24])
    if (width, height) != (image['width'], image['height']) or min(width, height) <= 0:
        return f'Android screenshot size mismatch: {path}'
    if hashlib.sha256(data).hexdigest() != image['sha256']:
        return f'Android screenshot checksum mismatch: {path}'
    return None


def check(*, release=False, review_android=None):
    tracked = set(subprocess.check_output(
        ['git', 'ls-files', '-z'], cwd=ROOT, text=True).strip('\0').split('\0'))
    docs = sorted(name for name in tracked if name.endswith('.md'))
    errors = []
    readme_images = set()
    for name in docs:
        doc = ROOT / name
        content = doc.read_text(encoding='utf-8')
        if name in ('README.md', 'README.zh-CN.md'):
            readme_images.update(re.findall(r'<img src="(docs/[^"]+)"', content))
            lang = 'zh' if name == 'README.zh-CN.md' else 'en'
            actual = re.findall(r'<img src="(docs/images/[^"]+-light-[^"]+)"', content)
            expected = [f'docs/images/{device}/{lang}-light-{scene}.{ext}'
                        for device, ext in [('iphone-17-pro/showcase', 'webp'),
                                            ('android-beta/phone', 'png')]
                        for scene in SCENES]
            if actual != expected:
                errors.append(f'{name}: screenshot order must match the website and store')
        elif re.search(
                r'!\[[^\]]*\]\s*[([]|<img\b|\]\([^)]*\.(?:webp|png|jpe?g)\b', content, re.I):
            errors.append(f'{name}: keep screenshots in the root READMEs only')
        for md, html in LINK.findall(content):
            url = urlsplit(md or html)
            if url.scheme or url.netloc or not url.path:
                continue
            target = (doc.parent / unquote(url.path)).resolve()
            if not target.is_relative_to(ROOT) or not target.exists() or (
                    target.is_file() and target.relative_to(ROOT).as_posix() not in tracked):
                errors.append(f'{name}: missing local target {url.path}')

    manifest = json.loads((ROOT / 'docs/images/manifest.json').read_text())
    expected = {f'docs/images/{device}/showcase/{lang}-light-{scene}.webp'
                for device in ('iphone-17-pro', 'ipad-air-13')
                for lang in ('zh', 'zh-hant', 'en') for scene in SCENES}
    images = manifest['files']
    if len(images) != len(expected) or {img['path'] for img in images} != expected:
        errors.append('Screenshot manifest does not cover each device, language and scene once')
    android = json.loads(ANDROID.read_text())
    scenes = json.loads((ROOT / 'scripts/app_store/screenshots.json').read_text())['order']
    if tuple(scenes) != SCENES or manifest['order'] != scenes:
        errors.append('Expected the six shared screenshot scenes in display order')
    if (android.get('status') != 'beta' or android.get('captureFlavor') != 'internal'
            or not re.fullmatch('[0-9a-f]{40}', android.get('sourceSHA', ''))):
        errors.append('Android screenshots require beta status, internal flavor and capture SHA')
    expected_android = {f'docs/images/android-beta/{device}/{lang}-light-{scene}.png'
                        for device in ('phone', 'tablet') for lang in ('en', 'zh', 'zh-hant')
                        for scene in manifest['order']}
    if len(android['files']) != len(expected_android) or {img['path'] for img in android['files']} != expected_android:
        errors.append('Android screenshots must cover both devices, three languages and six scenes')
    for image in android['files']:
        name = image['path']
        if name not in expected_android or name not in tracked or not (ROOT / name).is_file():
            errors.append(f'Missing Android screenshot: {name}')
        elif error := check_android_png(image, (ROOT / name).read_bytes()):
            errors.append(error)
    allowed = expected | expected_android | readme_images
    for name in sorted(tracked - allowed):
        if name.startswith('docs/') and Path(name).suffix.lower() in {
                '.png', '.webp', '.jpg', '.jpeg', '.gif', '.avif', '.heic', '.bmp', '.tiff'}:
            errors.append(f'Unused documentation image, keep in output/ instead: {name}')
    if errors:
        raise SystemExit('\n'.join(errors))
    for path, _ in showcase_images():
        if path not in tracked:
            raise SystemExit(f'Untracked showcase image: {path}')
    if release or review_android is not None:
        inputs = review_inputs(ROOT, tracked, android)
        if review_android is not None:
            if not review_android.strip():
                raise SystemExit('请填写实际重拍范围或复用理由。')
            android['review'] = dict(inputs, reason=review_android.strip())
            ANDROID.write_text(json.dumps(android, ensure_ascii=False, indent=2) + '\n')
        check_review(inputs, android.get('review', {}))
        print('Android beta screenshot review verified: phone + tablet, 3 languages, 6 scenes')
    print(f'Checked local links in {len(docs)} Markdown files and {len(images) + len(android["files"])} screenshots')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--release', action='store_true', help='Require a current Android screenshot review')
    mode.add_argument('--review-android', metavar='REASON', help='Record a completed visual review')
    check(**vars(parser.parse_args()))
