"""Unframed README and website screenshots. Store posters follow the same order."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCENES = ('overview', 'analysis-calendar', 'analysis-forecast', 'stocks', 'crypto', 'assets')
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
    # Match iOS pixels to the original capture, before the store layout.
    hashes = {row['path']: row['originalCapture']['webpSha256'] for row in ios['files']}
    hashes.update({row['path']: row['sha256'] for row in android['files']})
    for device, (prefix, ext) in DEVICES.items():
        for lang in ('en', 'zh', 'zh-hant'):
            for scene in SCENES:
                name = f'{lang}-light-{scene}.{ext}'
                folder = f'docs/images/{device}'
                path = f'{folder}/showcase/{name}' if ext == 'webp' else f'{folder}/{name}'
                key = f'{folder}/{name}'
                if hashlib.sha256((ROOT / path).read_bytes()).hexdigest() != hashes[key]:
                    raise ValueError(f'Unexpected screenshot content: {path}')
                yield path, prefix + name
