#!/usr/bin/env python3
"""Sync a verified Android CI APK into the existing version draft."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import time
import urllib.parse

from github_release_api import api, releases, REPO
import github_release_notes as notes
import release_notes_sync as note_sync

ROOT = Path(__file__).resolve().parents[1]


def source_run(run_id):
    run = api(f'/actions/runs/{run_id}')
    if not run or any((run['head_branch'] != 'master', run['conclusion'] != 'success',
                       run['event'] not in ('push', 'workflow_dispatch'),
                       run['path'] != '.github/workflows/android.yml',
                       run['head_repository']['full_name'] != REPO)):
        raise ValueError('Only successful master Android runs from this repository are eligible')
    return run


def require_flutter_success(run):
    for _ in range(21):
        runs = api('/actions/runs?' + urllib.parse.urlencode({'head_sha': run['head_sha'], 'per_page': 100}))
        matches = [item for item in runs['workflow_runs']
                   if item['path'] == '.github/workflows/flutter-ci.yml'
                   and item['event'] == 'push' and item['head_branch'] == 'master']
        if len(matches) != 1:
            raise ValueError('Expected one matching master Flutter CI run')
        if matches[0]['status'] == 'completed':
            if matches[0]['conclusion'] != 'success':
                raise ValueError('Matching Flutter CI did not pass')
            return
        time.sleep(30)
    raise ValueError('Flutter CI is still pending; retry this publication later')


def validate(directory, run):
    evidence = json.loads((directory / 'evidence.json').read_text())
    version, build = evidence['version'], evidence['build']
    if not re.fullmatch(r'\d+\.\d+\.\d+-internal', version) or build != str(100000 + run['run_number']):
        raise ValueError('Unexpected internal version or build number')
    apk_name = f'iAssets-{version}-{build}-{run["head_sha"][:12]}.apk'
    expected = {apk_name, 'evidence.json', 'SHA256SUMS', 'README.txt'}
    if {p.name for p in directory.iterdir()} != expected or any(p.is_symlink() or not p.is_file() for p in directory.iterdir()):
        raise ValueError('Unexpected artifact files')
    if any((evidence['sourceSHA'] != run['head_sha'], evidence['apk'] != apk_name,
            evidence['package'] != 'org.bitlap.assets.internal', evidence['internalPro'] is not True,
            evidence['debuggable'] is not True, evidence['storeUpload'] is not False,
            evidence['googleSyncConfigured'] is not False,
            evidence['runURL'] != run['html_url'])):
        raise ValueError('Artifact evidence does not match the successful source run')
    if not re.fullmatch(r'[0-9a-f]{64}', evidence['certificateSHA256']):
        raise ValueError('Missing verified signing certificate evidence')
    files = {name: directory / name for name in sorted(expected)}
    hashes = {name: hashlib.sha256(path.read_bytes()).hexdigest() for name, path in files.items()}
    if hashes[apk_name] != evidence['sha256'] or (directory / 'SHA256SUMS').read_text().strip() != f'{hashes[apk_name]}  {apk_name}':
        raise ValueError('APK checksum mismatch')
    return evidence, files, hashes


def publish(run, evidence, files, hashes):
    version = evidence['version'].removesuffix('-internal')
    release = note_sync.find_version(version, api)
    if release is None:
        release = note_sync.sync(version, call=api)
    if not release['draft']:
        return {'url': release['html_url'], 'apkURL': None, 'sourceSHA': run['head_sha'],
                'build': evidence['build'], 'skipped': 'Version already public; daily builds only update drafts'}
    if release['name'] != 'v' + version or release['prerelease']:
        raise ValueError('Unexpected target version draft')
    _, previous = notes.split_android(release['body'] or '')
    note_sync.verify_state(release, previous, version)
    if previous and int(previous['build']) > int(evidence['build']):
        return {'url': release['html_url'], 'apkURL': None, 'sourceSHA': run['head_sha'],
                'build': evidence['build'], 'skipped': 'A newer Android build is already attached'}
    state = {'version': version, 'build': evidence['build'], 'sourceSHA': run['head_sha'],
             'sha256': hashes[evidence['apk']], 'apk': evidence['apk'], 'runID': run['id'],
             'size': files[evidence['apk']].stat().st_size}
    allowed = {state['apk']} | ({previous['apk']} if previous else set())
    if len({a['name'] for a in release['assets']}) != len(release['assets']) or any(a['name'] not in allowed for a in release['assets']):
        raise ValueError('Unexpected version release attachments')
    matching = [a for a in release['assets'] if a['name'] == state['apk']]
    if matching:
        note_sync.verify_state(release, state, version)
    else:
        url = release['upload_url'].split('{', 1)[0] + '?' + urllib.parse.urlencode({'name': state['apk']})
        api(url, 'POST', files[state['apk']].read_bytes(), raw=True)
    release = api('/releases/' + str(release['id']))
    note_sync.verify_state(release, state, version)
    body = notes.compose(notes.render(version, include_android=False), version, state, True)
    changes = {'body': body, 'name': 'v' + version}
    if any(release.get(k) != v for k, v in changes.items()):
        api('/releases/' + str(release['id']), 'PATCH', changes)
    if previous and previous['apk'] != state['apk']:
        old = next(a for a in release['assets'] if a['name'] == previous['apk'])
        api('/releases/assets/' + str(old['id']), 'DELETE')
    result = api('/releases/' + str(release['id']))
    note_sync.verify_state(result, state, version)
    if not result['draft'] or result['body'] != body or len(result['assets']) != 1:
        raise ValueError('Unified version draft readback failed')
    retired = retire_legacy(version, run, evidence, state)
    return {'url': result['html_url'], 'apkURL': None, 'sourceSHA': run['head_sha'],
            'build': evidence['build'], 'draft': True, 'retiredLegacyRelease': retired}


def retire_legacy(version, run, evidence, state):
    tag = f'android-test-{version}-{state["build"]}'
    matches = [r for r in releases(api) if r['tag_name'] == tag]
    if len(matches) > 1:
        raise ValueError('Duplicate legacy releases; preserve them for review')
    if not matches:
        return None
    legacy = matches[0]
    base = f'https://github.com/{REPO}/releases/download/{tag}/'
    expected_body = f'[Download APK / 下载 APK]({base}{state["apk"]})\n\n'
    expected_body += (ROOT / 'changelog/android-test.md').read_text().strip()
    expected_body += f'\n\n[Source / 源码](https://github.com/{REPO}/commit/{run["head_sha"]})\n'
    if (not legacy['prerelease'] or legacy['name'] != f'Android Test Pro {evidence["version"]} ({state["build"]})'
            or legacy['body'] != expected_body or len(legacy['assets']) != 1):
        raise ValueError('Unexpected legacy release; preserve it for review')
    note_sync.verify_state(legacy, state, version)
    audit = ROOT / 'output/android-release-migration'
    audit.mkdir(parents=True, exist_ok=True)
    (audit / f'retired-{legacy["id"]}.json').write_text(json.dumps(legacy, ensure_ascii=False, indent=2) + '\n')
    # 目标版本草稿已经独立核对完成，才撤掉旧的独立预发布；保留历史 Git tag。
    api('/releases/' + str(legacy['id']), 'DELETE')
    if any(r['id'] == legacy['id'] for r in releases(api)):
        raise ValueError('Legacy release withdrawal readback failed')
    return legacy['id']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run-id', required=True, type=int)
    parser.add_argument('--prepare', action='store_true')
    parser.add_argument('--directory', type=Path)
    args = parser.parse_args()
    run = source_run(args.run_id)
    require_flutter_success(run)
    if args.prepare:
        name = f'iAssets-Android-internal-Pro-{run["run_number"]}'
        artifacts = api(f'/actions/runs/{args.run_id}/artifacts')['artifacts']
        if len(artifacts) != 1 or artifacts[0]['name'] != name or artifacts[0]['expired']:
            raise ValueError('Expected one available Android internal artifact')
        with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
            output.write(f'run-id={args.run_id}\nartifact-name={name}\n')
        return
    if args.directory is None:
        parser.error('--directory is required for publication')
    result = publish(run, *validate(args.directory, run))
    print(json.dumps(result))
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as summary:
            summary.write(f'Android test APK synced to version draft: {result["url"]}\n')


if __name__ == '__main__':
    main()
