"""Verify deployed product and privacy pages against the Pages build."""
import argparse
import hashlib
import os
import time
from concurrent.futures import ThreadPoolExecutor
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

from build import LANGS, OUT
from showcase import SCENES

BASE = 'https://bitlap.org/iAssets/'
STAMP = 'site.sha256'


def inventory():
    paths = {'style.css', 'platform.mjs', 'sitemap.xml', 'media/icon.png'}
    for folder, _, prefix in LANGS.values():
        paths.update([folder + 'index.html', 'privacy/' + folder + 'index.html'])
        paths.update(f'media/{prefix}-light-{scene}.webp' for scene in SCENES)
        paths.update(f'media/ipad-{prefix}-light-{scene}.webp' for scene in SCENES)
        paths.update(f'media/android-{prefix}-light-{scene}.png' for scene in SCENES)
        paths.update(f'media/android-tablet-{prefix}-light-{scene}.png' for scene in SCENES)
    for path in OUT.rglob('*'):
        if path.is_symlink() or (path.is_file() and
                path.relative_to(OUT).as_posix() not in paths | {'.nojekyll', STAMP}):
            raise ValueError(f'Unexpected output: {path}')
    return {name: (OUT / name).read_bytes() for name in sorted(paths)}


def fingerprint(files):
    digest = hashlib.sha256()
    for name, data in sorted(files.items()):
        digest.update(name.encode() + b'\0' + hashlib.sha256(data).digest())
    return (digest.hexdigest() + '\n').encode()


def fetch(url):
    request = Request(url, headers={'Cache-Control': 'no-cache'})
    with urlopen(request, timeout=15) as response:
        if response.status != 200 or response.url != url:
            raise ValueError(f'Unexpected response: {response.status} {response.url}')
        return response.read()


def changed(stamp):
    try:
        return fetch(BASE + STAMP + '?check=' + str(time.time_ns())) != stamp
    except HTTPError as error:
        if error.code != 404:
            raise
        return True  # First deployment from the old branch-based site.


def verify(files, stamp):
    urls = {BASE + name.removesuffix('index.html'): data for name, data in files.items()}
    urls[BASE + STAMP] = stamp
    for folder in ('', 'privacy/'):
        urls[BASE + folder + '?lang=en'] = urls[BASE + folder]

    def check(url):
        try:
            actual = fetch(url)
            return None if actual == urls[url] else 'content mismatch'
        except (OSError, URLError, ValueError) as error:
            return str(error)

    # Retry only stale CDN entries or failed requests.
    pending = list(urls)
    with ThreadPoolExecutor(max_workers=6) as pool:
        for delay in (0, 5, 10, 20, 30, 45, 60):
            time.sleep(delay)
            errors = {url: reason for url, reason in zip(pending, pool.map(check, pending)) if reason}
            if not errors:
                print(f'Verified {len(urls)} live URLs including localized privacy pages')
                return
            pending = list(errors)
            print(f'Waiting for {len(pending)} URLs: {pending[:3]}', flush=True)
    raise SystemExit('\n'.join(f'{url}: {reason}' for url, reason in errors.items()))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--compare', action='store_true', help='Prepare deployment and skip identical content')
    args = parser.parse_args()
    files = inventory()
    stamp = fingerprint(files)
    print('Site SHA-256:', stamp.decode().strip())
    if args.compare:
        (OUT / STAMP).write_bytes(stamp)
        result = 'true' if changed(stamp) else 'false'
        print(f'changed={result}')
        if 'GITHUB_OUTPUT' in os.environ:
            with open(os.environ['GITHUB_OUTPUT'], 'a') as out:
                print(f'changed={result}', file=out)
    else:
        verify(files, stamp)
