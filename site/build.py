"""Generate one localized product page per language using the release artwork."""
import argparse
import csv
import hashlib
import json
import shutil
from html import escape
from pathlib import Path
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
OUT = ROOT / 'output/site'
LANGS = {'en': ('', 'EN', 'en'), 'zh-Hans': ('zh-hans/', '简', 'zh'),
         'zh-Hant': ('zh-hant/', '繁', 'zh-hant')}
APP_ID = '6790114856'
STORE = f'https://apps.apple.com/app/id{APP_ID}'
REPO = 'https://github.com/bitlap/iAssets'
LANGUAGE_SCRIPT = (HERE / 'language.js').read_text(encoding='utf-8').strip()
ICONS = {
    'analysis-calendar': 'M3 5H21V21H3Z M7 3V7 M17 3V7 M3 10H21 M8 15H9 M14 15H15',
    'stocks': 'M2 17L9 10L13 14L22 5 M16 5H22V11',
    'analysis-holdings': 'M10 3A9 9 0 1 0 21 14H10Z M14 2V10H22A9 9 0 0 0 14 2Z',
    'analysis-annual': 'M4 20V13 M12 20V4 M20 20V9',
    'currency': 'M3 8H21L16 3 M21 16H3L8 21',
    'reminders': 'M4 17H20L18 13V9A6 6 0 0 0 6 9V13Z M10 21H14 M12 1V3',
    'crypto': 'M4 6L18 2V6 M4 6H21V21H4Z M21 11H15V16H21 M17 13.5H18',
}


def render(base, code, text):
    folder, _, prefix = LANGS[code]
    root = '../' if folder else './'
    alternate = ''.join(f'<link rel="alternate" hreflang="{lang}" href="{base}{path}">'
                        for lang, (path, _, _) in LANGS.items())
    # Explicit English must also work in a Chinese browser without local storage.
    switches = ''.join(f'<a lang="{lang}" hreflang="{lang}" href="{root}{path or "?lang=en"}" '
                       f'aria-current="{"page" if code == lang else "false"}">{name}</a>'
                       for lang, (path, name, _) in LANGS.items())

    def screen(scene, eager=False):
        loading = 'fetchpriority="high"' if eager else 'loading="lazy"'
        return f'''<div class="device"><img {loading} width="1206" height="2622"
          alt="{text[scene]}" src="{root}media/{prefix}-light-{scene}.webp"></div>'''

    features = ''
    for i, (scene, icon) in enumerate(ICONS.items()):
        features += f'''<details name="features" {'open' if i == 0 else ''}>
          <summary><svg viewBox="0 0 24 24" aria-hidden="true"><path d="{icon}"/></svg>{text[scene]}</summary>
          <p>{text[scene+'.info']}</p><div class="example">{screen(scene)}</div>
        </details>'''
    download = f'''<a class="download" href="{STORE}">{text['download']}
      <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 19L19 5 M6 5H19V18"/></svg></a>'''
    return f'''<!doctype html>
<html lang="{code}"><head><meta charset="utf-8">
<script>{LANGUAGE_SCRIPT}</script>
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="apple-itunes-app" content="app-id={APP_ID}">
<title>{text['title']}</title><meta name="description" content="{text['intro']}">
<link rel="canonical" href="{base}{folder}">{alternate}
<link rel="alternate" hreflang="x-default" href="{base}">
<meta property="og:title" content="{text['title']}"><meta property="og:description" content="{text['intro']}">
<meta property="og:image" content="{base}media/{prefix}-light-assets.webp">
<link rel="icon" href="{root}media/icon.png"><link rel="stylesheet" href="{root}style.css">
</head><body>
<header><strong><img src="{root}media/icon.png" alt="" width="40" height="40">iAssets</strong>
<nav aria-label="{text['languages']}">{switches}</nav></header>
<main>
  <section class="hero">
    <div class="copy"><div class="platform">{text['platform']}</div>
      <h1>{text['headline']}<br><span>{text['accent']}</span></h1>
      <p>{text['intro']}</p>
      <div class="actions">{download}
        <a class="source" href="{REPO}">{text['source']} <span aria-hidden="true">↗</span></a>
      </div>
      <small>{text['plans']}</small>
    </div>
    <div class="art">{screen('analysis-calendar', True)}{screen('assets', True)}</div>
  </section>
  <section class="tour"><h2>{text['tour']}</h2>
    <div class="showcase">{features}</div>
  </section>
  <section class="closing">{download}<small>{text['availability']}</small></section>
</main>
<footer><strong>iAssets</strong><a href="https://bitlap.org/iAssets-privacy/">{text['privacy']}</a></footer>
</body></html>'''


def build(base):
    with (HERE / 'copy.tsv').open(encoding='utf-8') as f:
        rows = list(csv.DictReader(f, delimiter='\t'))
    if len({r['key'] for r in rows}) != len(rows) or any(not r[k] for r in rows for k in LANGS):
        raise ValueError('Duplicate or incomplete translations')
    # Retire only the old generated calculator routes and assets.
    for _, (folder, _, _) in LANGS.items():
        for old in ('dividend','yield','deposit','cost','currency','passive-income','income-calendar','assets','portfolio'):
            (OUT / folder / old / 'index.html').unlink(missing_ok=True)
    (OUT / 'calculator.js').unlink(missing_ok=True)
    media = OUT / 'media'
    media.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(HERE / 'style.css', OUT / 'style.css')
    shutil.copyfile(ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_60@2x.png', media / 'icon.png')
    manifest = json.loads((ROOT / 'docs/images/manifest.json').read_text())
    hashes = {r['path']: r['webpSha256'] for r in manifest['files']}
    urls = []
    for lang, (folder, _, prefix) in LANGS.items():
        for scene in ('assets', *ICONS):
            filename = f'{prefix}-light-{scene}.webp'
            path = 'docs/images/iphone-17-pro/' + filename
            data = (ROOT / path).read_bytes()
            if hashlib.sha256(data).hexdigest() != hashes[path]:
                raise ValueError(path)
            (media / filename).write_bytes(data)
        page = OUT / folder / 'index.html'
        page.parent.mkdir(parents=True, exist_ok=True)
        page.write_text(render(base, lang, {r['key']: escape(r[lang]) for r in rows}))
        urls.append(f'<url><loc>{base}{folder}</loc></url>')
    (OUT / 'sitemap.xml').write_text('<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
                                     + '\n'.join(urls) + '\n</urlset>')
    (OUT / '.nojekyll').touch()
    print(f'Built {len(urls)} pages in {OUT}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--base', default='https://bitlap.org/iAssets/')
    args = parser.parse_args()
    parsed = urlsplit(args.base)
    if parsed.scheme != 'https' or not parsed.hostname or parsed.query or parsed.fragment:
        parser.error('Use an HTTPS site root')
    build(escape(args.base.rstrip('/') + '/'))
