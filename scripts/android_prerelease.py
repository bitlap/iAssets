#!/usr/bin/env python3
"""Sync verified Android CI APKs into the existing version draft."""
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
    split_build = 'apks' in evidence
    if any((evidence['sourceSHA'] != run['head_sha'],
            evidence['package'] != 'org.bitlap.assets.internal', evidence['internalPro'] is not True,
            evidence['debuggable'] is not (not split_build), evidence['storeUpload'] is not False,
            evidence['googleSyncConfigured'] is not False,
            evidence['runURL'] != run['html_url'])):
        raise ValueError('Artifact evidence does not match the successful source run')
    if not re.fullmatch(r'[0-9a-f]{64}', evidence['certificateSHA256']):
        raise ValueError('Missing verified signing certificate evidence')

    state = build_state(run, evidence)
    if not split_build:
        apk_name = notes.legacy_apk_name(state['version'], build, run['head_sha'])
        if state['apk'] != apk_name:
            raise ValueError('Unexpected artifact APK name')
        state['size'] = (directory / apk_name).stat().st_size
    notes.validate_android_state(state, state['version'])
    apks = notes.android_apks(state)
    expected = {item['apk'] for item in apks} | {'evidence.json', 'SHA256SUMS', 'README.txt'}
    if {p.name for p in directory.iterdir()} != expected or any(p.is_symlink() or not p.is_file() for p in directory.iterdir()):
        raise ValueError('Unexpected artifact files')
    files = {name: directory / name for name in sorted(expected)}
    hashes = {name: hashlib.sha256(path.read_bytes()).hexdigest() for name, path in files.items()}
    if any(hashes[apk['apk']] != apk['sha256'] or
           files[apk['apk']].stat().st_size != apk['size'] for apk in apks):
        raise ValueError('APK checksum or size mismatch')
    sums = '\n'.join(f'{apk["sha256"]}  {apk["apk"]}' for apk in apks)
    if (directory / 'SHA256SUMS').read_text().strip() != sums:
        raise ValueError('APK checksum manifest mismatch')
    return evidence, files, hashes


def build_state(run, evidence, files=None, hashes=None):
    state = {'version': evidence['version'].removesuffix('-internal'), 'build': evidence['build'],
             'sourceSHA': run['head_sha'], 'runID': run['id']}
    if 'apks' in evidence:
        state['apks'] = evidence['apks']
    else:
        apk = evidence['apk']
        state.update(apk=apk, sha256=hashes[apk] if hashes else evidence['sha256'],
                     size=files[apk].stat().st_size if files else 0)
    return state


def finish_replacement(release, current, version):
    if not current or 'replaced' not in current:
        return release, current
    previous = notes.android_apks(current['replaced'])
    note_sync.verify_apks(release, previous, allow_missing=True)
    for apk in previous:
        asset = next((asset for asset in release['assets'] if asset['name'] == apk['apk']), None)
        if asset:
            api('/releases/assets/' + str(asset['id']), 'DELETE')
    completed = {key: value for key, value in current.items() if key != 'replaced'}
    base, _ = notes.split_android(release['body'])
    body = notes.compose(base, version, completed, draft_tag=release['tag_name'])
    api('/releases/' + str(release['id']), 'PATCH', {'body': body})
    return api('/releases/' + str(release['id'])), completed


def reserve_beta_names(release, previous, version):
    """Keep the old draft APKs under their build-specific names until replacement succeeds."""
    archived = []
    renames = []
    assets = {asset['name']: asset for asset in release['assets']}
    for apk in previous['apks']:
        name = notes.legacy_apk_name(version, previous['build'], previous['sourceSHA'], apk['abi'])
        saved = {**apk, 'apk': name}
        archived.append(saved)
        # A previous attempt may have stopped after any individual rename.
        if name in assets:
            note_sync.verify_apks(release, [saved])
            if name != apk['apk'] and apk['apk'] in assets:
                raise ValueError('Conflicting draft APK names')
        else:
            note_sync.verify_apks(release, [apk])
            renames.append((assets[apk['apk']]['id'], name))
    for asset_id, name in renames:
        api(f'/releases/assets/{asset_id}', 'PATCH', {'name': name})
    path = '/releases/' + str(release['id'])
    release = api(path)
    previous = {**previous, 'apks': archived}
    note_sync.verify_state(release, previous, version)
    base, _ = notes.split_android(release['body'])
    body = notes.compose(base, version, previous, draft_tag=release['tag_name'])
    api(path, 'PATCH', {'body': body})
    return api(path), previous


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
    notes.validate_android_state(previous, version)
    if previous and int(previous['build']) > int(evidence['build']):
        return {'url': release['html_url'], 'apkURL': None, 'sourceSHA': run['head_sha'],
                'build': evidence['build'], 'skipped': 'A newer Android build is already attached'}
    state = build_state(run, evidence, files, hashes)
    notes.validate_android_state(state, version)
    apks = notes.android_apks(state)
    prior_apks = notes.android_apks(previous) if previous else []
    replaced = notes.android_apks(previous['replaced']) if previous and 'replaced' in previous else []
    reserve = (previous and int(previous['build']) < int(state['build']) and
               any(a['apk'] == b['apk'] for a in prior_apks for b in apks))
    allowed = {item['apk'] for item in apks + prior_apks + replaced}
    if reserve:
        allowed.update(notes.legacy_apk_name(version, previous['build'], previous['sourceSHA'], a['abi'])
                       for a in prior_apks)
    if len({a['name'] for a in release['assets']}) != len(release['assets']) or any(a['name'] not in allowed for a in release['assets']):
        raise ValueError('Unexpected version release attachments')
    if not reserve or replaced:
        note_sync.verify_state(release, previous, version)
    release, previous = finish_replacement(release, previous, version)
    if reserve:
        release, previous = reserve_beta_names(release, previous, version)
    note_sync.verify_apks(release, apks, allow_missing=True)
    if previous and previous['build'] == state['build'] and previous != state:
        raise ValueError('This build number is already attached to different APKs')

    attached = {asset['name'] for asset in release['assets']}
    for apk in apks:
        name = apk['apk']
        if name not in attached:
            url = release['upload_url'].split('{', 1)[0] + '?' + urllib.parse.urlencode({'name': name})
            api(url, 'POST', files[name].read_bytes(), raw=True)
    release = api('/releases/' + str(release['id']))
    note_sync.verify_state(release, state, version)
    transitional = {**state, 'replaced': previous} if previous and previous != state else state
    base = notes.render(version, include_android=False)
    base = notes.preserve_draft(base, notes.split_android(release['body'] or '')[0])
    body = notes.compose(base, version, transitional, draft_tag=release['tag_name'])
    changes = {'body': body, 'name': 'v' + version}
    if any(release.get(k) != v for k, v in changes.items()):
        api('/releases/' + str(release['id']), 'PATCH', changes)
    result = api('/releases/' + str(release['id']))
    result, _ = finish_replacement(result, transitional, version)
    note_sync.verify_state(result, state, version)
    if (not result['draft'] or result['body'] != notes.compose(base, version, state, draft_tag=result['tag_name'])
            or len(result['assets']) != len(apks)):
        raise ValueError('Unified version draft readback failed')
    retired = None if 'apks' in state else retire_legacy(version, run, evidence, state)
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
    expected_body += (ROOT / 'release-copy/android-test.md').read_text().strip()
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
