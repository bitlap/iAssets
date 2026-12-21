"""Check tracked Markdown references and the shared screenshot set offline."""
import hashlib
import json
import re
import subprocess
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
LINK = re.compile(r'\]\(<?([^\s)>]+)|<(?:img|a)\s+[^>]*?\b(?:src|href)="([^"]+)"')


def check():
    tracked = set(subprocess.check_output(
        ['git', 'ls-files', '-z'], cwd=ROOT, text=True).strip('\0').split('\0'))
    docs = sorted(name for name in tracked if name.endswith('.md'))
    errors = []
    for name in docs:
        doc = ROOT / name
        for md, html in LINK.findall(doc.read_text(encoding='utf-8')):
            url = urlsplit(md or html)
            if url.scheme or url.netloc or not url.path:
                continue
            target = (doc.parent / unquote(url.path)).resolve()
            if not target.is_relative_to(ROOT) or not target.exists() or (
                    target.is_file() and target.relative_to(ROOT).as_posix() not in tracked):
                errors.append(f'{name}: missing local target {url.path}')

    manifest = json.loads((ROOT / 'docs/images/manifest.json').read_text())
    expected = {f'docs/images/{device}/{lang}-light-{scene}.webp'
                for device in ('iphone-17-pro', 'ipad-air-13')
                for lang in ('zh', 'zh-hant', 'en') for scene in manifest['order']}
    images = manifest['files']
    if len(images) != len(expected) or {img['path'] for img in images} != expected:
        errors.append('Screenshot manifest does not cover each device, language and scene once')
    for img in images:
        name = img['path']
        if name not in expected or name not in tracked or not (ROOT / name).is_file():
            errors.append(f'Missing or unexpected screenshot: {name}')
        elif hashlib.sha256((ROOT / name).read_bytes()).hexdigest() != img['webpSha256']:
            errors.append(f'Screenshot checksum mismatch: {name}')
    android = json.loads((ROOT / 'docs/images/android-beta/manifest.json').read_text())
    expected_android = {f'docs/images/android-beta/{device}/{lang}-light-{scene}.png'
                        for device in ('phone', 'tablet') for lang in ('en', 'zh', 'zh-hant')
                        for scene in manifest['order']}
    if len(android['files']) != len(expected_android) or {img['path'] for img in android['files']} != expected_android:
        errors.append('Android screenshots must cover both devices, three languages and eight scenes')
    for image in android['files']:
        name = image['path']
        if name not in tracked or not (ROOT / name).is_file():
            errors.append(f'Missing Android screenshot: {name}')
        elif hashlib.sha256((ROOT / name).read_bytes()).hexdigest() != image['sha256']:
            errors.append(f'Android screenshot checksum mismatch: {name}')
    if errors:
        raise SystemExit('\n'.join(errors))
    print(f'Checked local links in {len(docs)} Markdown files and {len(images) + len(android["files"])} screenshots')


if __name__ == '__main__':
    check()
