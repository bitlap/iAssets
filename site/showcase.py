"""Unframed README and website screenshots. Store posters follow the same order."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCENES = ('stocks', 'overview', 'analysis-calendar', 'analysis-forecast', 'crypto', 'explore')
DEVICES = {
    'iphone-17-pro': ('', 'webp'),
    'ipad-air-13': ('ipad-', 'webp'),
    'android-beta/phone': ('android-', 'png'),
    'android-beta/tablet': ('android-tablet-', 'png'),
}


def images():
    base = ROOT / 'docs/images'
    ios = json.loads((base / 'manifest.json').read_text())
    android = json.loads((base / 'android-beta/manifest.json').read_text())
    hashes = {row['path']: row['webpSha256'] for row in ios['files']}
    hashes.update({row['path']: row['sha256'] for row in android['files']})
    for device, (prefix, ext) in DEVICES.items():
        for lang in ('en', 'zh', 'zh-hant'):
            for scene in SCENES:
                name = f'{lang}-light-{scene}.{ext}'
                folder = f'docs/images/{device}'
                path = f'{folder}/showcase/{name}' if ext == 'webp' else f'{folder}/{name}'
                if hashlib.sha256((ROOT / path).read_bytes()).hexdigest() != hashes[path]:
                    raise ValueError(f'Unexpected screenshot content: {path}')
                yield path, prefix + name
