"""Unframed README and website screenshots. Store poster order is independent."""
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCENES = ('overview', 'analysis-forecast', 'analysis-calendar', 'stocks', 'crypto', 'assets')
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
    covers = json.loads((ROOT / 'site/overview.json').read_text())
    # Match iOS pixels to the original capture, before the store layout.
    hashes = {row['path']: row['originalCapture']['webpSha256'] for row in ios['files']}
    hashes.update({row['path']: row['sha256'] for row in android['files']})
    hashes.update({row['path']: row['sha256'] for row in covers['files']})
    for device, (prefix, ext) in DEVICES.items():
        for lang in ('en', 'zh', 'zh-hant'):
            for scene in SCENES:
                name = f'{lang}-light-{scene}.{ext}'
                folder = f'docs/images/{device}'
                path = f'{folder}/showcase/{name}' if ext == 'webp' else f'{folder}/{name}'
                key = path if scene == 'overview' else f'{folder}/{name}'
                if hashlib.sha256((ROOT / path).read_bytes()).hexdigest() != hashes[key]:
                    raise ValueError(f'Unexpected screenshot content: {path}')
                yield path, prefix + name

def install(captures, source):
    """Install three-language overviews alongside the original iOS captures."""
    import shutil
    from PIL import Image

    rows = []
    revisions, seeds = set(), set()
    for device, (_, ext) in DEVICES.items():
        folder = captures / Path(device).name
        log = json.loads((folder / 'captures.json').read_text())
        if ext == 'png':
            if log['dirty'] or log['exitCode'] or log['flavor'] != 'internal':
                raise ValueError(f'Invalid Android capture for {device}')
            revisions.add(log['sourceSHA'])
            seeds.add(str(log['seed']))
        else:
            if log['dirtyTrackedFiles'] or log['fixtureSha256'] != hashlib.sha256(
                    (ROOT / 'integration_test/readme_capture_test.dart').read_bytes()).hexdigest():
                raise ValueError(f'Invalid iOS capture for {device}')
            revisions.add(log['sourceCommit'])
            seeds.add(str(log['demoSeed']))
        target = ROOT / 'docs/images' / device
        if ext == 'webp':
            target = target / 'showcase'
        target.mkdir(parents=True, exist_ok=True)
        for lang in ('en', 'zh', 'zh-hant'):
            name = f'{lang}-light-overview'
            png = folder / (name + '.png')
            dest = target / (name + '.' + ext)
            original = hashlib.sha256(png.read_bytes()).hexdigest()
            with Image.open(png) as img:
                if ext == 'webp':
                    record = next(f for f in log['files'] if f['name'] == name)
                    if original != record['sha256']:
                        raise ValueError(png)
                    rgb = img.convert('RGB')
                    rgb.save(dest, 'WEBP', lossless=True, method=0)
                    with Image.open(dest) as saved:
                        if saved.convert('RGB').tobytes() != rgb.tobytes():
                            raise ValueError(dest)
                else:
                    if png.name not in log['images']:
                        raise ValueError(png)
                    shutil.copyfile(png, dest)
                rows.append(dict(path=dest.relative_to(ROOT).as_posix(), width=img.width, height=img.height,
                                 sourcePngSha256=original, sha256=hashlib.sha256(dest.read_bytes()).hexdigest()))
    if len(revisions) != 1 or len(seeds) != 1:
        raise ValueError('Use the same commit and demo seed for all four devices')
    manifest = dict(sourceCommit=revisions.pop(), demoSeed=seeds.pop(), androidFlavor='internal', files=rows)
    (ROOT / 'site/overview.json').write_text(json.dumps(manifest, indent=2) + '\n')
    if source:
        ios = json.loads((ROOT / 'docs/images/manifest.json').read_text())
        for row in ios['files']:
            if row['scene'] in SCENES:
                raw = source / row['path']
                if hashlib.sha256(raw.read_bytes()).hexdigest() != row['originalCapture']['webpSha256']:
                    raise ValueError(raw)
                shutil.copyfile(raw, ROOT / raw.relative_to(source).parent / 'showcase' / raw.name)
    print(f'Verified {len(list(images()))} showcase screenshots')


if __name__ == '__main__':
    import argparse

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--captures', type=Path, required=True)
    parser.add_argument('--source', type=Path, help='Original iOS WebP directory from prepare_readme_images.py')
    args = parser.parse_args()
    install(args.captures, args.source)
