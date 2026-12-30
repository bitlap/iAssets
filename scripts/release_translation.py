"""Read a reviewed, version-specific translation without modifying the Chinese source."""
import hashlib
import json
import re
from pathlib import Path


def entries(text):
    items = re.findall(r'^- (.+)$', text, re.M)
    if not items or any(not item.strip() for item in items):
        raise ValueError('Missing update entries')
    if re.search(r'No changes|\bTODO\b|\bTBD\b|ZXQ|\{\w+\}', text, re.I):
        raise ValueError('Unresolved release placeholder')
    return items


def localized(version, source, code, language, directory):
    if not source.startswith(f'# {version}\n'):
        raise ValueError('Changelog version heading does not match')
    parts = re.split(r'^## (.+)\n', source, flags=re.M)
    if parts[1::2] != ['简体中文']:
        raise ValueError('Expected only the Simplified Chinese source')
    original = parts[2].strip()
    items = entries(original)
    if code == 'zh':
        return original
    if directory is None:
        raise ValueError(f'Missing localized changelog section: {code}')
    directory = Path(directory)
    path = directory / f'{code}.md'
    text = path.read_text()
    if not text.startswith(f'# {version}\n'):
        raise ValueError('Translation version heading does not match')
    parts = re.split(r'^## (.+)\n', text, flags=re.M)
    if parts[1::2] != [language]:
        raise ValueError(f'{code}: translation language heading does not match')
    body = parts[2].strip()
    translated = entries(body)
    if len(translated) != len(items) or len(translated) != len(body.splitlines()):
        raise ValueError(f'{code}: translation entry count or format mismatch')
    if body == original or (code not in ('zh_Hant', 'ja') and re.search(r'[一-鿿]', body)):
        raise ValueError(f'{code}: untranslated Chinese copy')
    if code != 'en' and (directory / 'en.md').is_file():
        english = (directory / 'en.md').read_text().split('## English\n', 1)[-1].strip()
        if body == english:
            raise ValueError(f'{code}: copied English fallback')
    review = json.loads((directory / 'review.json').read_text()).get(code, {})
    if (not isinstance(review.get('review'), str) or not review['review'].strip()
            or review.get('source_sha256') != hashlib.sha256(source.encode()).hexdigest()
            or review.get('translation_sha256') != hashlib.sha256(text.encode()).hexdigest()):
        raise ValueError(f'{code}: missing or outdated localization review')
    return body
