#!/usr/bin/env python3
"""Maintain one version release, with a managed Android testing section."""
import argparse
import base64
import json
import re

from github_release_api import api, releases
import github_release_notes as notes


def find_version(version, call=api):
    tag = 'v' + version
    matches = [r for r in releases(call) if r['tag_name'] == tag or (
        r['draft'] and r['name'] == tag and re.fullmatch(r'untagged-[0-9a-f]+', r['tag_name']))]
    if len(matches) > 1:
        raise ValueError('Duplicate version releases; preserve them for review')
    return matches[0] if matches else None


def verify_state(release, state, version):
    notes.validate_android_state(state, version)
    if state is None:
        return
    verify_apks(release, notes.android_apks(state))


def verify_apks(release, apks, allow_missing=False):
    for apk in apks:
        matches = [a for a in release['assets'] if a['name'] == apk['apk']]
        if not matches and allow_missing:
            continue
        if len(matches) != 1 or any((matches[0].get('digest') != 'sha256:' + apk['sha256'],
                                   matches[0]['size'] != apk['size'], matches[0]['state'] != 'uploaded')):
            raise ValueError('Android section does not match the attached APK')


def tagged_base(version, tag, call=api):
    if tag != 'v' + version:
        raise ValueError('Tag and version disagree')
    ref = call('/git/ref/tags/' + tag)
    if ref is None:
        raise ValueError('Tag is missing; note sync never creates or moves tags')
    obj = ref['object']
    for _ in range(5):
        if obj['type'] != 'tag':
            break
        obj = call('/git/tags/' + obj['sha'])['object']
    if obj['type'] != 'commit':
        raise ValueError('Tag does not resolve to a commit')
    sha = obj['sha']
    def content(path):
        result = call('/contents/' + path + '?ref=' + sha)
        return base64.b64decode(result['content']).decode()
    if re.search(r'^version:\s*' + re.escape(version) + r'(?:\+\S+)?\s*$', content('pubspec.yaml'), re.M) is None:
        raise ValueError('Tagged source version mismatch')
    return notes.render_source(version, content(f'changelog/{version}.md'))


def sync(version, tag=None, call=api):
    if not re.fullmatch(r'\d+\.\d+\.\d+', version):
        raise ValueError('Expected numeric version')
    release = find_version(version, call)
    if release and not release['draft'] and not notes.supports_android(version):
        return release
    base = tagged_base(version, tag, call) if tag else notes.render(version, include_android=False)
    if release is None:
        return call('/releases', 'POST', {'name': 'v' + version, 'tag_name': 'v' + version,
            'target_commitish': 'master', 'draft': True, 'prerelease': False,
            'make_latest': 'false', 'body': notes.compose(base, version)})
    original, state = notes.split_android(release['body'] or '')
    if state is None and release.get('assets'):
        raise ValueError('Release attachments without Android metadata; preserve for review')
    verify_state(release, state, version)
    # 正式正文来自实际归档，普通 master 更新只维护 Android 章节。
    if not release['draft']:
        base = original
    else:
        base = notes.preserve_draft(base, original)
    body = notes.compose(base, version, state, release['draft'], draft_tag=tag or release['tag_name'])
    changes = {'body': body}
    if release['draft']:
        changes['name'] = 'v' + version
        if tag:
            changes['tag_name'] = tag
    if any(release.get(k) != value for k, value in changes.items()):
        payload = dict(changes)
        if not release['draft']:
            latest = call('/releases/latest')
            payload['make_latest'] = 'true' if latest and latest['id'] == release['id'] else 'false'
        call('/releases/' + str(release['id']), 'PATCH', payload)
    result = call('/releases/' + str(release['id']))
    if result['body'] != body or result['draft'] != release['draft']:
        raise ValueError('Release notes readback failed')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--version', required=True)
    parser.add_argument('--tag')
    args = parser.parse_args()
    result = sync(args.version, args.tag)
    print(json.dumps({'id': result['id'], 'tag': result['tag_name'], 'draft': result['draft']}))


if __name__ == '__main__':
    main()
