#!/usr/bin/env python3
"""以中文生成草稿，正式说明合入审校后的繁中和英文。"""
import argparse
import json
import re
from pathlib import Path

from release_translation import localized

ROOT = Path(__file__).resolve().parent.parent
GITHUB_LANGUAGES = ('简体中文', '繁體中文', 'English')
ANDROID_START = '<!-- android-test:start -->'
ANDROID_END = '<!-- android-test:end -->'
ANDROID_ABIS = ('arm64-v8a', 'armeabi-v7a', 'x86_64')


def android_apk_name(version, abi):
    if abi not in ANDROID_ABIS:
        raise ValueError('Unexpected Android ABI')
    return f'iAssets-{version}-beta-{abi}.apk'


def legacy_apk_name(version, build, sha, abi=None):
    suffix = f'-{abi}' if abi else ''
    return f'iAssets-{version}-internal-{build}-{sha[:12]}{suffix}.apk'


def android_apks(state):
    if 'apks' in state:
        return state['apks']
    return [{key: state[key] for key in ('apk', 'sha256', 'size')}]


def render_source(version, source, translations_dir=None, *, draft=True):
    if not re.fullmatch(r'\d+\.\d+\.\d+', version):
        raise ValueError('Expected a numeric release version')
    if not source.startswith(f'# {version}\n'):
        raise ValueError('Changelog version heading does not match')
    parts = re.split(r'^## (.+)\n', source, flags=re.M)
    headings, bodies = parts[1::2], parts[2::2]
    if len(headings) != len(set(headings)):
        raise ValueError('Duplicate language headings')
    sections = dict(zip(headings, bodies))
    if headings == ['简体中文']:
        chinese = localized(version, source, 'zh', '简体中文', None)
        if translations_dir is None and draft:
            return f'# {version}\n\n## 简体中文\n\n{chinese}\n'
        for code, language in zip(('zh_Hant', 'en'), GITHUB_LANGUAGES[1:]):
            sections[language] = localized(version, source, code, language, translations_dir)
    result = [f'# {version}']
    for language in GITHUB_LANGUAGES:
        body = sections.get(language, '').strip()
        if not re.search(r'^- .+', body, flags=re.M):
            raise ValueError(f'Missing GitHub release notes: {language}')
        result.append(f'## {language}\n\n{body}')
    return '\n\n'.join(result) + '\n'


def preserve_draft(base, original):
    # Keep reviewed translations only while the Chinese section is unchanged.
    if (re.findall(r'^## (.+)$', base, re.M) == ['简体中文']
            and re.findall(r'^## (.+)$', original, re.M) == list(GITHUB_LANGUAGES)
            and original.split('## 繁體中文', 1)[0].strip() == base.strip()):
        return original
    return base


def supports_android(version):
    return tuple(map(int, version.split('.'))) >= (3, 3, 0)


def validate_android_state(state, version):
    if state is None:
        return
    if (state['version'] != version or not re.fullmatch(r'[0-9a-f]{40}', state['sourceSHA'])
            or not re.fullmatch(r'\d+', state['build'])
            or not isinstance(state['runID'], int) or state['runID'] <= 0):
        raise ValueError('Invalid Android build metadata')
    apks = android_apks(state)
    if 'apks' in state and tuple(item.get('abi') for item in apks) != ANDROID_ABIS:
        raise ValueError('Expected one Android APK per supported architecture')
    for item in apks:
        abi = item.get('abi')
        names = {legacy_apk_name(version, state['build'], state['sourceSHA'], abi)}
        if 'apks' in state:
            names.add(android_apk_name(version, abi))
        if (item['apk'] not in names
                or not re.fullmatch(r'[0-9a-f]{64}', item['sha256'])
                or not isinstance(item['size'], int) or item['size'] <= 0):
            raise ValueError('Invalid Android build metadata')
    if previous := state.get('replaced'):
        if 'replaced' in previous or int(previous['build']) >= int(state['build']):
            raise ValueError('Invalid pending Android attachment replacement')
        validate_android_state(previous, version)
        if {a['apk'] for a in apks} & {a['apk'] for a in android_apks(previous)}:
            raise ValueError('Replacement cannot remove a current Android APK')


def split_android(body):
    # GitHub 网页编辑器保存 CRLF，API 写入的正文通常使用 LF。
    body = body.replace('\r\n', '\n')
    if ANDROID_START not in body and ANDROID_END not in body:
        return body.strip(), None
    if body.count(ANDROID_START) != 1 or body.count(ANDROID_END) != 1:
        raise ValueError('Duplicate or incomplete Android section')
    before, rest = body.split(ANDROID_START, 1)
    section, after = rest.split(ANDROID_END, 1)
    matches = re.findall(r'^<!-- android-build: (.+) -->$', section, re.M)
    if len(matches) > 1:
        raise ValueError('Duplicate Android build metadata')
    return (before + after).strip(), json.loads(matches[0]) if matches else None


def android_downloads(version, apks, tag):
    if tag is not None and tag != f'v{version}' and not re.fullmatch(r'untagged-[0-9a-f]+', tag):
        raise ValueError('Invalid Android download tag')
    labels = {'arm64-v8a': '多数手机和平板 / Most phones and tablets',
              'armeabi-v7a': '32-bit ARM', 'x86_64': '64-bit x86'}
    rows = ['| 架构 / ABI | 适用设备 / Devices | 大小 / Size | APK |',
            '| --- | --- | ---: | --- |']
    for item in apks:
        abi = item['abi']
        name = item['apk']
        download = (f'[下载 / Download](https://github.com/bitlap/iAssets/releases/download/{tag}/{name})'
                    if tag else f'`{name}`')
        rows.append(f'| `{abi}` | {labels[abi]} | {item["size"] / 1_000_000:.1f} MB | {download} |')
    return '\n'.join(rows)


def android_section(version, state=None, draft=True, *, draft_tag=None):
    validate_android_state(state, version)
    lines = [ANDROID_START, '## Android 测试版 / Android test build']
    lines.append('Android **目前仍为测试版**，主版本 Release 公开后也不会变成 Android 正式版。\n\nAndroid **目前仍為測試版**，主版本 Release 公開後也不會變成 Android 正式版。\n\nAndroid **remains a test build**, including APKs attached to published releases.')
    if state is None:
        lines.append('Android 测试构建通过检查后，将在本版本附上 APK。草稿期间可从 [Android CI](https://github.com/bitlap/iAssets/actions/workflows/android.yml?query=branch%3Amaster) 获取测试产物。\n\nAndroid 測試構建通過檢查後，會在本版本附上 APK；草稿期間可由上述 CI 取得。\n\nThe verified Android test APK will be attached to this version. Use the CI artifacts while this release is a draft.')
    else:
        lines.append('<!-- android-build: ' + json.dumps(state, sort_keys=True, ensure_ascii=True) + ' -->')
        if 'apks' in state:
            if draft:
                run = state['runID']
                lines.append(
                    '草稿附件需要 GitHub 发布权限。其他测试者可登录 GitHub，从 [CI 产物 / CI artifacts]'
                    f'(https://github.com/bitlap/iAssets/actions/runs/{run}) 下载 ZIP，解压后选择对应架构。'
                    '\n\n草稿附件需要 GitHub 發布權限。其他測試者可登入 GitHub，從上述 CI 下載。'
                    '\n\nDraft attachments require release access. Other testers can sign in to GitHub '
                    'and download the ZIP from CI, then select the APK for their device.'
                )
            lines.append(android_downloads(
                version, android_apks(state), draft_tag if draft else f'v{version}',
            ))
        elif draft:
            lines.append('**Android 测试 APK 已附于本版本草稿**，随主版本公开分发。日常测试可从 [CI 产物](https://github.com/bitlap/iAssets/actions/runs/' + str(state['runID']) + ') 下载。\n\nAndroid 測試 APK 已附於本版本草稿，隨主版本公開分發；日常測試請使用上述 CI 產物。\n\nThe Android test APK is attached to this draft and becomes publicly downloadable when the main release is published. Use the CI artifacts for daily testing.')
        else:
            lines.append(f'[下载 Android 测试版 APK / Download Android test APK](https://github.com/bitlap/iAssets/releases/download/v{version}/{state["apk"]})')
        notes = (ROOT / 'release-copy/android-test.md').read_text().strip()
        lines.append(re.sub(r'^## ', '### ', notes, flags=re.M))
        lines.append(f'Android 测试构建 {state["build"]} · [测试包源码 / Test build source](https://github.com/bitlap/iAssets/commit/{state["sourceSHA"]})')
    lines.append(ANDROID_END)
    return '\n\n'.join(lines)


def compose(base, version, state=None, draft=True, *, draft_tag=None):
    base, _ = split_android(base)
    if not supports_android(version):
        return base + '\n'
    return base + '\n\n' + android_section(version, state, draft, draft_tag=draft_tag) + '\n'


def render(version, android_state=None, draft=True, include_android=True, translations_dir=None):
    if not re.fullmatch(r'\d+\.\d+\.\d+', version):
        raise ValueError('Expected a numeric release version')
    base = render_source(version, (ROOT / 'changelog' / f'{version}.md').read_text(),
                         translations_dir, draft=draft)
    return compose(base, version, android_state, draft) if include_android else base


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', required=True)
    parser.add_argument('--translations-dir', type=Path)
    parser.add_argument('--output', type=Path)
    parser.add_argument('--base-only', action='store_true')
    parser.add_argument('--android-state', type=Path)
    parser.add_argument('--published', action='store_true')
    args = parser.parse_args()
    try:
        state = json.loads(args.android_state.read_text()) if args.android_state else None
        notes = render(args.version, state, not args.published, not args.base_only, args.translations_dir)
        if args.output:
            args.output.write_text(notes)
        else:
            print(notes, end='')
    except (ValueError, OSError) as error:
        parser.exit(1, f'GitHub release notes failed: {error}\n')


if __name__ == '__main__':
    main()
