#!/usr/bin/env python3
"""Render shared TestFlight descriptions without changing per-build test notes."""
import json
from pathlib import Path


def descriptions(root):
    store = Path(root) / 'release-copy' / 'app_store'
    locales = json.loads((store / 'metadata.json').read_text())['localizations']
    result = {}
    for locale, fields in locales.items():
        source = store / (fields['app_language'] + '.txt')
        blocks = source.read_text().strip().split('\n\n')
        # The final feature is the paid plan. Preserve the disclaimer and links.
        # Split at the last bullet instead of matching translated billing terms.
        plans = [i for i, block in enumerate(blocks) if '\n• ' in block]
        if not plans:
            raise ValueError(f'{locale}: missing product features')
        plan = plans[-1]
        heading, _, terms = blocks[plan].partition('\n• ')
        if 'Pro' not in heading or 'Pro' not in terms or 'Apple' not in terms:
            raise ValueError(f'{locale}: cannot isolate store purchase terms')
        # Some locales reuse the promotional text for the first feature.
        overview = blocks[1].partition('\n• ')[2].strip()
        start = 2 if overview == fields['promotional_text'].strip() else 1
        features = blocks[start:plan]
        legal = blocks[plan + 1:]
        text = '\n\n'.join(['iAssets · TestFlight', fields['promotional_text'],
                             *features, *legal])
        if len(text) > 4000:
            raise ValueError(f'{locale}: oversized TestFlight description')
        result[locale] = text
    return result


if __name__ == '__main__':
    print(json.dumps(descriptions(Path(__file__).resolve().parents[1]),
                     ensure_ascii=False, indent=2))
