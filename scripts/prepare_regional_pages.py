"""Prepare App Store product page variants offline from real iPhone captures."""
import argparse
import json
import shutil
import subprocess
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
STORE = ROOT / 'scripts/app_store'
REGIONS = {'en-US': 'en', 'en-GB': 'gb', 'de-DE': 'de', 'fr-FR': 'fr'}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--us', type=Path, required=True)
    parser.add_argument('--regional', type=Path, required=True)
    parser.add_argument('--playwright', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    folder = args.output.resolve()
    if not folder.is_relative_to(ROOT / 'output') or folder.exists():
        parser.error('Choose a new folder under output/')
    source = folder / 'sources'
    order = json.loads((STORE / 'screenshots.json').read_text())['order']
    metadata = json.loads((ROOT / 'release-copy/app_store/metadata.json').read_text())['localizations']
    files = []
    for locale, prefix in REGIONS.items():
        for scene in order:
            path = f'{locale}/{scene}.webp'
            raw = (args.us if prefix == 'en' else args.regional) / f'{prefix}-light-{scene}.png'
            with Image.open(raw) as image:
                if image.size != (1206, 2622):
                    raise ValueError(f'Unexpected device size: {raw}')
                (source / locale).mkdir(parents=True, exist_ok=True)
                image.convert('RGB').save(source / path, lossless=True)
                files.append(dict(path=path, language='en' if prefix == 'en' else locale,
                                  width=image.width, height=image.height, scene=scene, device='iphone-17-pro'))
    (source / 'manifest.json').write_text(json.dumps(dict(files=files)))
    subprocess.run(['node', str(ROOT / 'scripts/render_app_store_screenshots.mjs'),
                    source, folder / 'art', args.playwright], check=True)
    for locale in REGIONS:
        dest = folder / locale
        dest.mkdir()
        (dest / 'promotion.txt').write_text(metadata[locale]['promotional_text'] + '\n')
        for scene in order:
            shutil.copyfile(folder / 'art' / locale / f'{scene}.png',
                            dest / f'{order.index(scene)+1:02}-{scene}.png')


if __name__ == '__main__':
    main()
