"""Build a static site with crawlable URLs, no framework or remote runtime."""
import argparse
import csv
import html
import json
import shutil
from pathlib import Path
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
OUT = ROOT / 'output/site'
LANGS = {'en': ('', 'EN'), 'zh-Hans': ('zh-hans/', '简'), 'zh-Hant': ('zh-hant/', '繁')}
SCENES = {'income-calendar': 'analysis-calendar', 'portfolio': 'stocks', 'assets': 'assets'}
PREFIX = {'en': 'en', 'zh-Hans': 'zh', 'zh-Hant': 'zh-hant'}
# Fields match calculator.js in order. min, max and step are optional.
TOOLS = {
    'dividend': ('net', [('shares', 100), ('dps', 0.5), ('tax', 10, 0, 100)]),
    'yield': ('ratio', [('annual', 2), ('price', 80, 0.000001)]),
    'deposit': ('interest', [('principal', 10000), ('rate', 3, 0, 100), ('months', 6, 1, 1200, 1)]),
    'cost': ('average', [('first', 100, 0.000001), ('p1', 20), ('second', 50, 0.000001),
                         ('p2', 26), ('fees', 3)]),
    'currency': ('total', [('base', 1000), ('balanceA', 50), ('fxA', 7, 0.00000001),
                           ('balanceB', 100), ('fxB', 0.9, 0.00000001)]),
    'passive-income': ('monthly', [('dividends', 1200), ('interests', 600)]),
}
ICONS = {
    'dividend': 'M4 6h16v12H4z M9 12a3 3 0 1 0 6 0 3 3 0 0 0-6 0',
    'yield': 'M5 19 19 5 M4 7a3 3 0 1 0 6 0 3 3 0 1 0-6 0 M14 17a3 3 0 1 0 6 0 3 3 0 1 0-6 0',
    'deposit': 'M3 9h18L12 3z M6 12v6m6-6v6m6-6v6M3 21h18',
    'cost': 'M3 19h18M5 15l5-5 4 3 6-8M15 5h5v5',
    'currency': 'M3 8h17l-4-4m5 12H4l4 4',
    'passive-income': 'M3 5h18v16H3z M7 3v4m10-4v4M3 10h18M7 15h2m4 0h4',
}
APP_ID = '6790114856'
STORE = f'https://apps.apple.com/app/id{APP_ID}'
escape = html.escape


def route(lang, key):
    return LANGS[lang][0] + ('' if key == 'home' else key + '/')


def calc(key, t):
    result, fields = TOOLS[key]

    def field(name, value, minimum=0, maximum=1e12, step='any'):
        lower = f'{minimum:.8f}'.rstrip('0').rstrip('.')
        return f'''<label>{t[name]}
          <input type="number" inputmode="{'numeric' if step == 1 else 'decimal'}" required
            aria-describedby="{name}-range" min="{minimum:.8f}" max="{maximum:g}" step="{step}" value="{value}">
          <small id="{name}-range" hidden>{t['range']} {lower} – {maximum:,.0f}</small></label>'''

    return f'''<section class="panel" data-calculator="{key}">
      <noscript>{t['javascript']}</noscript>
      <div class="fields">{''.join(field(*f) for f in fields)}</div>
      <p role="status" hidden>{t['invalid']}</p>
      <div class="answer"><div>{t[result]}<output aria-live="polite" aria-label="{t[result]}">—</output></div>
      <button type="button">{t['reset']}</button></div>
      <small>{t['local']}</small></section>'''


def render(base, lang, key, t):
    folder = route(lang, key)
    url = base + folder
    root = '../' * folder.count('/') or './'
    home = root + LANGS[lang][0]
    title = t[key] if key == 'home' else t[key] + ' · iAssets'
    lead = t['intro' if key == 'home' else key + '.info']
    alt, switches = '', ''
    for code, (_, name) in LANGS.items():
        path = route(code, key)
        alt += f'<link rel="alternate" hreflang="{code}" href="{base}{path}">'
        current = 'aria-current="page"' if lang == code else ''
        switches += f'<a lang="{code}" hreflang="{code}" href="{root}{path}" {current}>{name}</a>'
    alt += f'<link rel="alternate" hreflang="x-default" href="{base}{route("en", key)}">'
    store = f'<a class="cta" href="{STORE}">{t["download"]} <span aria-hidden="true">↗</span></a>'
    screen = SCENES.get(key, 'assets')
    picture = f'media/{PREFIX[lang]}-light-{screen}.webp'
    if key in TOOLS:
        main = f'''<div class="workspace"><div class="description">
            <a class="tag" href="{home}#tools">← {t['tools']}</a>
            <h1>{t[key]}</h1><p class="lead">{lead}</p></div>
            {calc(key, t)}<div class="method"><h2>{t['how']}</h2><p>{t[key + '.detail']}</p>
            <p>{t['example']} · {t[key + '.example']}</p><small>{t['unit']}</small>
            </div></div>
            <aside><b>{t['intro']}</b>{store}</aside>
            <script src="{root}calculator.js" defer></script>'''
    else:
        heading = t['headline'].replace('\\n', '<br>') if key == 'home' else t[key]
        detail = '' if key == 'home' else '<p>' + t[key + '.detail'] + '</p>'
        main = f'''<section class="hero">
          <div class="story"><span class="tag">{t['platform']}</span>
          <h1>{heading}</h1><p class="lead">{lead}</p>{detail}
          <div class="actions">{store}<a href="#tools">{t['direct']} ↓</a></div>
          <small>{t['notice']}</small></div>
          <div class="art"><div class="phone"><img fetchpriority="high" alt="{t[key]}" src="{root}{picture}"></div></div>
          </section>'''
    schema = {
        '@context': 'https://schema.org',
        '@type': 'WebApplication' if key in TOOLS else 'WebSite' if key == 'home' else 'WebPage',
        'name': html.unescape(title), 'description': html.unescape(lead),
        'inLanguage': lang, 'url': html.unescape(url),
    }
    if key in TOOLS:
        schema.update(applicationCategory='FinanceApplication', operatingSystem='Any')
    structured = json.dumps(schema, ensure_ascii=False).replace('<', r'\u003c')
    cards = ''
    for slug in TOOLS:
        if slug == key:
            continue
        cards += f'''<a class="card" href="{home}{slug}/">
          <svg viewBox="0 0 24 24" aria-hidden="true"><path d="{ICONS[slug]}"/></svg>
          <h3>{t[slug]}</h3><p>{t[slug+'.info']}</p></a>'''
    features = ''.join(f'''<a href="{home}{slug}/"><h3>{t[slug]} ↗</h3>
        <p>{t[slug+'.info']}</p></a>''' for slug in SCENES if slug != key)
    return f'''<!doctype html>
<html lang="{lang}"><head><meta charset="utf-8">
<meta name="apple-itunes-app" content="app-id={APP_ID}">
<meta name="viewport" content="width=device-width, initial-scale=1">
<script type="application/ld+json">{structured}</script>
<title>{title}</title><meta name="description" content="{lead}">
<link rel="canonical" href="{url}">{alt}
<meta property="og:title" content="{title}"><meta property="og:description" content="{lead}">
<meta property="og:url" content="{url}"><meta property="og:image" content="{base}{picture}">
<link rel="icon" href="{root}media/icon.png"><link rel="stylesheet" href="{root}style.css">
</head><body><header>
<a class="logo" href="{home}"><img src="{root}media/icon.png" alt="" width="36" height="36">iAssets</a>
<a class="jump" href="#tools">{t['tools']}</a><a class="jump" href="#explore">{t['explore']}</a>
<nav aria-label="{t['languages']}">{switches}</nav></header>
<main>{main}<section id="tools"><h2>{t['tools']}</h2><div class="grid">{cards}</div></section>
<section id="explore"><h2>{t['explore']}</h2><div class="grid">{features}</div></section></main>
<footer><strong>iAssets</strong><a href="https://bitlap.org/iAssets-privacy/">{t['privacy']}</a>
<a href="https://github.com/bitlap/iAssets">{t['source']}</a></footer></body></html>'''


def build(base):
    with (HERE / 'copy.tsv').open() as f:
        rows = list(csv.DictReader(f, delimiter='\t'))
    if len({r['key'] for r in rows}) != len(rows) or any(not r[k] for r in rows for k in LANGS):
        raise ValueError('Duplicate or incomplete translations')
    media = OUT / 'media'
    media.mkdir(parents=True, exist_ok=True)
    for asset in ['style.css', 'calculator.js']:
        shutil.copyfile(HERE / asset, OUT / asset)
    shutil.copyfile(ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset/icon_60@2x.png', media / 'icon.png')
    urls = []
    for lang in LANGS:
        for scene in SCENES.values():
            filename = f'{PREFIX[lang]}-light-{scene}.webp'
            shutil.copyfile(ROOT / 'docs/images/iphone-17-pro' / filename, media / filename)
        for key in ['home', *SCENES, *TOOLS]:
            path = route(lang, key)
            page = OUT / path / 'index.html'
            page.parent.mkdir(parents=True, exist_ok=True)
            page.write_text(render(base, lang, key, {r['key']: escape(r[lang]) for r in rows}))
            urls.append(f'<url><loc>{base}{path}</loc></url>')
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
