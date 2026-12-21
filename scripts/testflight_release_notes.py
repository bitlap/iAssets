#!/usr/bin/env python3
"""Render per-build TestFlight notes with localized test focus and limitations."""
import argparse
import json
import re
from pathlib import Path

from check_release_notes import languages
from ios_testflight_ci import BUILD_PATTERN

ROOT = Path(__file__).resolve().parent.parent


def render(version, build, language, translations_dir=None):
    if not re.fullmatch(r'\d+\.\d+\.\d+', version):
        raise ValueError('Expected a numeric release version')
    if not re.fullmatch(BUILD_PATTERN, str(build)):
        raise ValueError('Invalid build number')
    registry = dict(languages())
    if language not in registry:
        raise ValueError('Language is not in the app registry')
    profiles = ROOT / 'changelog' / 'testflight' / version / 'builds.json'
    scope = json.loads(profiles.read_text()).get(str(build)) if profiles.exists() else None
    if scope is not None and scope.get('historical'):
        raise ValueError('Historical build: use its original release source commit')
    # CI 的三段构建号随 run_number 生成，无需逐个写入 builds.json。
    # 保留已配置的构建范围及历史整数构建的默认行为。
    include_changelog = scope.get('includeChangelog', True) if scope is not None else '.' not in str(build)
    if type(include_changelog) is not bool:
        raise ValueError('includeChangelog must be a boolean')
    # 简洁模式复用全语言测试重点，不重复完整更新日志；旧范围须从原提交重建。
    notes = ''
    if include_changelog:
        source = (ROOT / 'changelog' / f'{version}.md').read_text()
        if not source.startswith(f'# {version}\n'):
            raise ValueError('Changelog version heading does not match')
        parts = re.split(r'^## (.+)\n', source, flags=re.M)
        headings, texts = parts[1::2], parts[2::2]
        if len(headings) != len(set(headings)):
            raise ValueError('Duplicate language headings')
        notes = dict(zip(headings, texts)).get(registry[language], '').strip()
        # 发布时的其他语言译文单独归档，不写回三语版本日志，也不静默回退英文。
        if not notes and translations_dir is not None:
            translated = (Path(translations_dir) / f'{language}.md').read_text()
            if not translated.startswith(f'# {version}\n'):
                raise ValueError('Translation version heading does not match')
            translated_parts = re.split(r'^## (.+)\n', translated, flags=re.M)
            if translated_parts[1::2] != [registry[language]]:
                raise ValueError('Translation language heading does not match')
            notes = translated_parts[2].strip()
        if not re.search(r'^- .+', notes, flags=re.M):
            raise ValueError('Missing localized changelog section')
        if scope is not None and 'entryStart' in scope:
            items = re.findall(r'^- .+$', notes, flags=re.M)
            start, end = scope['entryStart'], scope['entryEnd']
            if (type(start) is not int or type(end) is not int or
                    not 1 <= start <= end <= len(items)):
                raise ValueError('Invalid build-specific changelog range')
            notes = '\n'.join(items[start - 1:end])
    focus = (ROOT / 'changelog' / 'testflight' / version / f'{language}.txt').read_text().strip()
    if (len(re.findall(r'^• .+', focus, re.M)) != 2 or
            'TestFlight' not in focus or
            'https://github.com/bitlap/iAssets/issues' not in focus):
        raise ValueError('Missing test focus, limitations or feedback link')
    # Apple 平台使用纯文本；GitHub 的 Markdown 强调由原日志保留。
    notes = re.sub(r'\*\*(.*?)\*\*', r'\1', notes, flags=re.S)
    result = '\n\n'.join(part for part in (f'{version} ({build})', notes, focus) if part) + '\n'
    if len(result.strip()) > 4000:
        raise ValueError('TestFlight notes exceed 4000 characters')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', required=True)
    parser.add_argument('--build', required=True)
    parser.add_argument('--language', required=True)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--translations-dir', type=Path, help='发布时生成的其他语言版本日志目录')
    args = parser.parse_args()
    try:
        result = render(args.version, args.build, args.language, args.translations_dir)
        if args.output:
            args.output.write_text(result)
        else:
            print(result, end='')
    except (ValueError, OSError) as error:
        parser.exit(1, f'TestFlight release notes failed: {error}\n')


if __name__ == '__main__':
    main()
