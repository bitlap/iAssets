"""Build localized product and privacy pages with one shared site layout."""
import argparse
import csv
import hashlib
import json
import re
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
TESTFLIGHT = 'https://testflight.apple.com/join/ZwARcf86'
REPO = 'https://github.com/bitlap/iAssets'
LANGUAGE_SCRIPT = (HERE / 'language.js').read_text(encoding='utf-8').strip()
ICONS = {
    'stocks': 'M2 17L9 10L13 14L22 5 M16 5H22V11',
    'analysis-annual': 'M4 20V13 M12 20V4 M20 20V9',
    'analysis-holdings': 'M10 3A9 9 0 1 0 21 14H10Z M14 2V10H22A9 9 0 0 0 14 2Z',
    'analysis-calendar': 'M3 5H21V21H3Z M7 3V7 M17 3V7 M3 10H21 M8 15H9 M14 15H15',
    'assets': 'M2 9L12 3L22 9H2Z M5 12V18 M12 12V18 M19 12V18 M2 21H22',
    'currency': 'M3 8H21L16 3 M21 16H3L8 21',
    'reminders': 'M4 17H20L18 13V9A6 6 0 0 0 6 9V13Z M10 21H14 M12 1V3',
    'crypto': 'M4 6L18 2V6 M4 6H21V21H4Z M21 11H15V16H21 M17 13.5H18',
}


def render(base, code, text, *, privacy=False):
    folder, _, prefix = LANGS[code]
    section = 'privacy/' if privacy else ''
    section_root = '../' if folder else './'
    root = section_root + ('../' if privacy else '')
    home = root + (folder or '?lang=en')
    canonical = base + section
    alternate = ''.join(f'<link rel="alternate" hreflang="{lang}" href="{canonical}{path}">'
                        for lang, (path, _, _) in LANGS.items())
    switches = ''.join(f'<a lang="{lang}" hreflang="{lang}" href="{section_root}{path or "?lang=en"}" '
                       f'aria-current="{"page" if code == lang else "false"}">{name}</a>'
                       for lang, (path, name, _) in LANGS.items())
    if privacy:
        body = policy(prefix, text)
        title = 'iAssets ' + text['privacy']
        description = text['privacy.info']
        image = 'icon.png'
        footer = f'<a href="#top">{text["backTop"]} ↑</a>'
    else:
        body = product(root, prefix, text)
        title, description = text['title'], text['intro']
        image = f'{prefix}-light-assets.webp'
        footer = f'<a href="{root}privacy/{folder or "?lang=en"}">{text["privacy"]}</a>'
    return f'''<!doctype html>
<html lang="{code}"><head><meta charset="utf-8">
<script>{LANGUAGE_SCRIPT}</script>
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="apple-itunes-app" content="app-id={APP_ID}">
<title>{title}</title><meta name="description" content="{description}">
<link rel="canonical" href="{canonical}{folder}">{alternate}
<link rel="alternate" hreflang="x-default" href="{canonical}">
<meta property="og:title" content="{title}"><meta property="og:description" content="{description}">
<meta property="og:image" content="{base}media/{image}">
<link rel="icon" href="{root}media/icon.png"><link rel="stylesheet" href="{root}style.css">
</head><body>
<header id="top"><a class="brand" href="{home}"><strong><img src="{root}media/icon.png" alt="" width="40" height="40">iAssets</strong></a>
<nav aria-label="{text['languages']}">{switches}</nav></header>
<main>{body}</main>
<footer><a href="{home}"><strong>iAssets</strong></a>{footer}</footer>
{("" if privacy else f'<script type="module" src="{root}platform.mjs"></script>')}
</body></html>'''


def policy(prefix, text):
    article = (HERE / 'privacy' / f'{prefix}.html').read_text(encoding='utf-8')
    # Generate the index directly from the translated headings.
    headings = re.findall(r'<h2 id="([a-z-]+)">([^<]+)</h2>', article)
    if not headings or len({key for key, _ in headings}) != article.count('<h2'):
        raise ValueError(f'Missing or duplicate privacy heading ID in {prefix}')
    links = ''.join(f'<li><a href="#{key}">{label}</a></li>' for key, label in headings)
    return f'''<div class="policy">
      <aside><strong>{text['contents']}</strong><ol>{links}</ol></aside>
      <article>{article}</article>
    </div>'''


def product(root, prefix, text):
    def screen(scene, eager=False):
        loading = 'fetchpriority="high"' if eager else 'loading="lazy"'
        src = f'{root}media/{prefix}-light-{scene}.webp'
        image = f'<img {loading} width="1206" height="2622" alt="{text[scene]}" src="{src}">'
        if eager:
            return f'<div class="device" data-ios="{src}" data-ipad="{root}media/ipad-{prefix}-light-{scene}.webp" data-android="{root}media/android-{prefix}-light-{scene}.png" data-androidtablet="{root}media/android-tablet-{prefix}-light-{scene}.png">{image}</div>'
        label = f"{text['enlarge']} · {text[scene]}"
        return f'<a class="device" data-ios="{src}" data-ipad="{root}media/ipad-{prefix}-light-{scene}.webp" data-android="{root}media/android-{prefix}-light-{scene}.png" data-androidtablet="{root}media/android-tablet-{prefix}-light-{scene}.png" href="{src}" aria-label="{label}" title="{label}">{image}</a>'

    features = ''
    for i, (scene, icon) in enumerate(ICONS.items()):
        features += f'''<details name="features" {'open' if i == 0 else ''}>
          <summary><svg viewBox="0 0 24 24" aria-hidden="true"><path d="{icon}"/></svg>{text[scene]}</summary>
          <p>{text[scene+'.info']}</p><div class="example">{screen(scene)}</div>
        </details>'''
    download = f'''<a class="download" href="{STORE}">{text['ios.button']}
      <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 19L19 5 M6 5H19V18"/></svg></a>'''
    android = f'<a class="download android-download" data-label="{text["android.apk"]}" href="{REPO}/actions/workflows/android.yml?query=branch%3Amaster">{text["android.button"]}</a>'
    ios_test = f'<a class="download ios-test" href="{TESTFLIGHT}">{text["ios.test"]}</a>'
    downloads = f'''<div class="download-options"><article><div><strong>iOS</strong><small>iPhone · iPad</small><small>{text["ios.test.info"]}</small></div><div class="ios-downloads">{download}{ios_test}</div></article>
      <article><div><strong>Android <span class="badge">{text['beta']}</span></strong><small>{text['android.info']}</small><small class="store-pending">{text['android.store.pending']}</small></div>{android}</article></div>
      <div class="android-status" data-pending="{text['android.pending']}" data-fallback="{text['android.fallback']}">{text['android.fallback']}</div>
      <a class="release-notes" href="{REPO}/releases">{text['release.notes']} ↗</a>'''
    workflow = ''
    for number, (key, scene) in enumerate((('accounts', 'stocks'),
                                          ('contribution', 'analysis-annual'),
                                          ('review', 'analysis-calendar')), 1):
        workflow += f'''<article class="workflow-card">
          <div class="step" aria-hidden="true"><svg viewBox="0 0 24 24"><path d="{ICONS[scene]}"/></svg><span>{number:02}</span></div>
          <div><h3>{text[f'workflow.{key}.title']}</h3><p>{text[f'workflow.{key}.info']}</p></div>
        </article>'''
    return f'''<section class="hero">
    <div class="copy"><div class="platform">{text['platform']}</div>
      <h1>{text['headline']}<br><span>{text['accent']}</span></h1>
      <p>{text['intro']}</p>
      <div class="platform-downloads">{downloads}</div>
      <div class="actions">
        <a class="source" href="{REPO}">{text['source']} <span aria-hidden="true">↗</span></a>
      </div>
      <small>iOS · {text['plans']}</small>
    </div>
    <div class="preview"><div class="platform-switch" role="tablist" aria-label="{text['preview.platform']}"><button type="button" role="tab" id="preview-ios" data-platform="ios" aria-controls="device-options" aria-selected="true">iOS</button><button type="button" role="tab" id="preview-android" data-platform="android" aria-controls="device-options" aria-selected="false" tabindex="-1">Android · {text['beta']}</button></div>
    <div id="device-options" role="tabpanel" aria-labelledby="preview-ios">
      <div class="device-switch" data-device-group="ios" role="tablist" aria-label="{text['preview.device']}"><button type="button" role="tab" id="device-ios" data-device="ios" aria-controls="preview-panel" aria-selected="true">iPhone</button><button type="button" role="tab" id="device-ipad" data-device="ipad" aria-controls="preview-panel" aria-selected="false" tabindex="-1">iPad</button></div>
      <div class="device-switch" data-device-group="android" role="tablist" aria-label="{text['preview.device']}" hidden><button type="button" role="tab" id="device-android" data-device="android" aria-controls="preview-panel" aria-selected="true">{text['preview.phone']}</button><button type="button" role="tab" id="device-androidtablet" data-device="androidtablet" aria-controls="preview-panel" aria-selected="false" tabindex="-1">{text['preview.android.tablet']}</button></div>
      <div class="art" id="preview-panel" role="tabpanel" aria-labelledby="device-ios">{screen('stocks', True)}{screen('analysis-annual', True)}</div>
    </div></div>
  </section>
  <section class="workflow" aria-labelledby="workflow-title">
    <div class="section-heading"><div><div class="eyebrow">{text['workflow.eyebrow']}</div>
      <h2 id="workflow-title">{text['workflow.title']}</h2></div><p>{text['workflow.info']}</p></div>
    <div class="workflow-grid">{workflow}</div>
    <div class="workflow-foot"><p class="preview-note">{text['workflow.preview']}</p><p class="device-note">{text['workflow.devices']}</p></div>
  </section>
  <section class="tablet-feature" aria-labelledby="ipad-title">
    <svg class="ipad-icon" viewBox="0 0 80 64" aria-hidden="true"><rect x="2" y="2" width="76" height="60" rx="8"/><path d="M9 10H71V54H9Z M35 10V54 M15 19H28 M15 27H28 M42 19H64 M42 27H64 M42 35H60"/></svg>
    <div><div class="eyebrow">iPad</div><h2 id="ipad-title">{text['ipad.title']}</h2><p>{text['ipad.info']}</p></div>
    <button type="button" class="ipad-feature-link" data-preview-ipad>{text['ipad.preview']} ↑</button>
  </section>
  <section class="tour"><h2>{text['tour']}</h2>
    <div class="showcase">{features}</div>
  </section>
  <section class="closing"><div class="closing-platforms">
    <div class="closing-platform"><h3>iOS <span>iPhone · iPad</span></h3><div class="closing-downloads">{download}{ios_test}</div><small>{text["ios.test.info"]}</small></div>
    <div class="closing-platform"><h3>Android <span class="badge">{text['beta']}</span></h3><div class="closing-downloads">{android}</div><small>{text['android.store.pending']}</small></div>
    </div><small>{text['availability']}</small></section>'''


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
    shutil.copyfile(HERE / 'platform.mjs', OUT / 'platform.mjs')
    android_manifest = json.loads((ROOT / 'docs/images/android-beta/manifest.json').read_text())
    for image in android_manifest['files']:
        data = (ROOT / image['path']).read_bytes()
        if hashlib.sha256(data).hexdigest() != image['sha256']:
            raise ValueError(image['path'])
        label = 'android-' if image['device'] == 'phone' else 'android-tablet-'
        (media / (label + Path(image['path']).name)).write_bytes(data)
    shutil.copyfile(ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_60@2x.png', media / 'icon.png')
    manifest = json.loads((ROOT / 'docs/images/manifest.json').read_text())
    hashes = {r['path']: r['webpSha256'] for r in manifest['files']}
    urls = []
    for lang, (folder, _, prefix) in LANGS.items():
        for scene in ICONS:
            filename = f'{prefix}-light-{scene}.webp'
            path = 'docs/images/iphone-17-pro/' + filename
            data = (ROOT / path).read_bytes()
            if hashlib.sha256(data).hexdigest() != hashes[path]:
                raise ValueError(path)
            (media / filename).write_bytes(data)
            ipad_path = 'docs/images/ipad-air-13/' + filename
            ipad_data = (ROOT / ipad_path).read_bytes()
            if hashlib.sha256(ipad_data).hexdigest() != hashes[ipad_path]:
                raise ValueError(ipad_path)
            (media / ('ipad-' + filename)).write_bytes(ipad_data)
        text = {r['key']: escape(r[lang]) for r in rows}
        for section in ('', 'privacy/'):
            page = OUT / section / folder / 'index.html'
            page.parent.mkdir(parents=True, exist_ok=True)
            page.write_text(render(base, lang, text, privacy=bool(section)), encoding='utf-8')
            urls.append(f'<url><loc>{base}{section}{folder}</loc></url>')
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
