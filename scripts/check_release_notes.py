#!/usr/bin/env python3
"""Validate current release notes and product copy against the app registry."""
import argparse
import json
import re
from pathlib import Path

from testflight_description import descriptions
from release_translation import entries, localized

ROOT = Path(__file__).resolve().parent.parent


def languages():
    source = (ROOT / 'lib/l10n/l10n.dart').read_text()
    constants = dict(re.findall(r"static const String (\w+) = '([^']+)';", source))
    registry = source.split('static const languages =', 1)[1].split(
        'static const translations =', 1)[0]
    rows = re.findall(r"(\w+|'[^']+'):\s*\(\s*name: '([^']+)'", registry)
    if not rows:
        raise ValueError('Cannot read the app language registry')
    return [(constants.get(key, key.strip("'")), name) for key, name in rows]


def product_path(code):
    return ROOT / 'release-copy' / 'app_store' / f'{code}.txt'


def validate_store_metadata():
    """核对本地来源的语言映射和字段，不将本地通过视为平台保存成功。"""
    base = ROOT / 'release-copy' / 'app_store'
    metadata = json.loads((base / 'metadata.json').read_text())
    keywords = json.loads((base / 'keywords.json').read_text())
    expected = {code for code, _ in languages()}
    # 每种 App 语言须映射到商店，英美共用同一英文来源。
    overrides = {'zh': 'zh-Hans', 'zh_Hant': 'zh-Hant', 'en': 'en-US',
                 'fr': 'fr-FR', 'de': 'de-DE', 'es': 'es-ES',
                 'pt_BR': 'pt-BR', 'pt_PT': 'pt-PT', 'ar': 'ar-SA',
                 'bn': 'bn-BD', 'nl': 'nl-NL', 'nb': 'no'}
    expected_locales = {overrides.get(code, code): code for code in expected}
    expected_locales['en-GB'] = 'en'
    localized = metadata.get('localizations', {})
    if set(localized) != set(expected_locales) or 'unsupported_localizations' in metadata:
        raise ValueError('App Store metadata: locale coverage differs from registry')
    if {p.stem for p in base.glob('*.txt')} != expected:
        raise ValueError('App Store descriptions: language coverage differs from registry')
    if set(keywords) != expected:
        raise ValueError('App Store keywords: language coverage differs from registry')
    if (metadata.get('keywords_source') != 'keywords.json'
            or metadata.get('description_source') != '<app_language>.txt'):
        raise ValueError('App Store metadata: unexpected copy source')
    for locale, code in expected_locales.items():
        if localized[locale].get('app_language') != code:
            raise ValueError(f'{locale}: incorrect app language mapping')
    for locale in ('en-US', 'en-GB'):
        if any(re.search(r'[\u4e00-\u9fff]', localized[locale].get(field, ''))
               for field in ('name', 'subtitle', 'promotional_text')):
            raise ValueError(f'{locale}: Chinese copy in English metadata')
    for locale, row in localized.items():
        code = row['app_language']
        for field, limit in [('name', 30), ('subtitle', 30), ('promotional_text', 170)]:
            text = row.get(field)
            if not isinstance(text, str) or not text.strip() or len(text) > limit:
                raise ValueError(f'{locale}: invalid/oversized {field}')
        if not row['name'].startswith('iAssets'):
            raise ValueError(f'{locale}: missing brand name')
        if product_path(code).read_text().split('\n', 1)[0] != row['name']:
            raise ValueError(f'{locale}: description heading differs from name')
        terms = keywords[code].split(',')
        if (not all(term.strip() == term and term for term in terms)
                or len(set(term.casefold() for term in terms)) != len(terms)
                or len(keywords[code]) > 100 or len(keywords[code].encode('utf-8')) > 100):
            raise ValueError(f'{locale}: invalid/oversized keywords')
    for field in ('name', 'subtitle', 'promotional_text'):
        if localized['en-US'][field] != localized['en-GB'][field]:
            raise ValueError('English locales differ from shared source')


def validate(version, translations_dir=None):
    if version == 'unreleased':
        path = ROOT / 'changelog' / 'UNRELEASED.md'
        heading = '# 未发布\n'
    else:
        if not re.fullmatch(r'\d+\.\d+\.\d+', version):
            raise ValueError('Expected a numeric release version, such as 2.2.0')
        path = ROOT / 'changelog' / f'{version}.md'
        heading = f'# {version}\n'
    source = path.read_text()
    if not source.startswith(heading):
        raise ValueError(f'{path.name}: version heading does not match')
    sections = re.split(r'^## (.+)\n', source, flags=re.M)
    headings, texts = sections[1::2], sections[2::2]
    expected = languages()
    if headings != ['简体中文'] or sections[0].strip() != heading.strip():
        raise ValueError('Language headings: expected only 简体中文')
    count = len(entries(texts[0]))
    if translations_dir is not None:
        for code, language in expected:
            localized(version, source, code, language, translations_dir)
        print(f'{len(expected)} release languages checked against review records.')
    # 产品描述继续覆盖 App 的全部语言，与版本日志范围分开检查。
    for code, name in expected:
        product = product_path(code)
        copy = product.read_text().strip()
        if not copy.startswith('iAssets') or len(copy) > 4000:
            raise ValueError(f'{product.relative_to(ROOT)}: invalid/oversized product copy')
        if code != 'en' and copy == product_path('en').read_text().strip():
            raise ValueError(f'{product.relative_to(ROOT)}: copied English product description')
        bullets = re.findall(r'^• (.+)$', copy, re.M)
        if len(bullets) != 11:
            raise ValueError(f'{product.relative_to(ROOT)}: expected 11 aligned product features')
        for index, markers in {4: ('Face ID', 'Touch ID'), 5: ('iCloud',),
                               8: ('API',), 10: ('Pro',)}.items():
            if any(marker not in bullets[index] for marker in markers):
                raise ValueError(f'{product.relative_to(ROOT)}: missing product topic at entry {index + 1}')
        if not any(name in bullets[8] for name in ('Binance', '币安', '幣安')):
            raise ValueError(f'{product.relative_to(ROOT)}: missing Binance topic')
        if 'https://bitlap.org/iAssets/privacy/' not in copy:
            raise ValueError(f'{product.relative_to(ROOT)}: missing privacy link')
        if 'https://www.apple.com/legal/internet-services/itunes/dev/stdeula/' not in copy:
            raise ValueError(f'{product.relative_to(ROOT)}: missing EULA link')
        if 'https://github.com/bitlap/iAssets' not in copy:
            raise ValueError(f'{product.relative_to(ROOT)}: missing repository link')
        if re.search(r'\{\w+\}|ZXQ|\bTODO\b|\bTBD\b', copy):
            raise ValueError(f'{product.relative_to(ROOT)}: unresolved placeholder')
        blocks = copy.split('\n\n')
        # Six core sections, three paid features, then the store plan.
        headings = [block.splitlines()[0] for block in blocks[1:10]]
        if len(blocks) < 12 or any(re.search(r'\bPro\b', h) for h in headings[:6]):
            raise ValueError(f'{code}: expected core features before Pro')
        for index, heading in enumerate(headings, 1):
            if ' · ' in heading:
                raise ValueError(f'{code}: remove explanation from heading {index}')
            if index > 6 and not heading.endswith(('(Pro)', '（Pro）】')):
                raise ValueError(f'{code}: missing Pro label on feature {index}')
    validate_store_metadata()
    descriptions(ROOT)
    print(f'{version}: Chinese changelog, {count} entries; {len(expected)} product-copy languages and App Store metadata validated.')
    print('Structural validation only; translation quality and platform publishing need separate verification.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', help='Current release version; defaults to pubspec.yaml')
    parser.add_argument('--unreleased', action='store_true', help='仅核对未发布更新日志')
    parser.add_argument('--translations-dir', type=Path, help='核对全部语言译文与逐语言审校记录')
    args = parser.parse_args()
    version = 'unreleased' if args.unreleased else args.version
    if version is None:
        match = re.search(r'^version:\s*(\d+\.\d+\.\d+)',
                          (ROOT / 'pubspec.yaml').read_text(), re.M)
        if not match:
            parser.error('Cannot read pubspec.yaml version')
        version = match.group(1)
    try:
        validate(version, args.translations_dir)
        if version != 'unreleased' and (ROOT / 'changelog/UNRELEASED.md').exists():
            validate('unreleased')
    except (ValueError, OSError, KeyError, TypeError) as error:
        parser.exit(1, f'Release documentation check failed: {error}\n')


if __name__ == '__main__':
    main()
