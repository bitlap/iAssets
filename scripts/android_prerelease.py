#!/usr/bin/env python3
"""Publish verified master Android CI artifacts as independent public prereleases."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import time
import urllib.error
import urllib.parse
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
REPO = 'bitlap/iAssets'
API = f'https://api.github.com/repos/{REPO}'


def api(path, method='GET', data=None, raw=False):
    url = path if path.startswith('https://') else API + path
    headers = {'Authorization': f'Bearer {os.environ["GH_TOKEN"]}',
               'Accept': 'application/vnd.github+json', 'X-GitHub-Api-Version': '2022-11-28'}
    if raw:
        headers['Content-Type'] = 'application/octet-stream'
    elif data is not None:
        headers['Content-Type'] = 'application/json'
        data = json.dumps(data).encode()
    request = urllib.request.Request(url, data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=180) as response:
            body = response.read()
            return json.loads(body) if body else None
    except urllib.error.HTTPError as error:
        if method == 'GET' and error.code == 404:
            return None
        # 不打印请求头、令牌或可能包含上传内容的错误响应。
        raise RuntimeError(f'GitHub {method} failed: HTTP {error.code}') from None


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


def ensure_tag(tag, sha):
    route = '/git/ref/tags/' + tag
    ref = api(route)
    if ref is None:
        obj = api('/git/tags', 'POST', {'tag': tag, 'message': f'iAssets Android test {tag}',
            'object': sha, 'type': 'commit', 'tagger': {'name': 'github-actions[bot]',
            'email': '41898282+github-actions[bot]@users.noreply.github.com',
            'date': datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')}})
        api('/git/refs', 'POST', {'ref': 'refs/tags/' + tag, 'sha': obj['sha']})
        ref = api(route)
    obj = ref['object']
    for _ in range(5):
        if obj['type'] != 'tag':
            break
        obj = api('/git/tags/' + obj['sha'])['object']
    if obj['type'] != 'commit' or obj['sha'] != sha:
        raise ValueError('Conflicting tag; existing tags are never moved')


def find_release(tag):
    matches = []
    page = 1
    while True:
        releases = api(f'/releases?per_page=100&page={page}')
        matches.extend(release for release in releases if release['tag_name'] == tag)
        if len(releases) < 100:
            break
        page += 1
    if len(matches) > 1:
        raise ValueError('Duplicate releases for tag; preserve them for review')
    return matches[0] if matches else None


def publish(run, evidence, files, hashes):
    version, build = evidence['version'], evidence['build']
    tag = f'android-test-{version.removesuffix("-internal")}-{build}'
    title = f'Android Test Pro {version} ({build})'
    base = f'https://github.com/{REPO}/releases/download/{tag}/'
    notes = (ROOT / 'changelog/android-test.md').read_text().strip()
    source = f'[Source / 源码](https://github.com/{REPO}/commit/{run["head_sha"]})'
    body = f'[Download APK / 下载 APK]({base}{evidence["apk"]})\n\n{notes}\n\n{source}\n'
    # 只迁移本流程旧格式；用户编辑过的正文仍保留现场，不覆盖。
    legacy_body = f'[Download APK / 下载 APK]({base}{evidence["apk"]}) · [SHA256SUMS]({base}SHA256SUMS)\n\n{notes}\n\n{source} · [CI]({run["html_url"]}) · [Evidence]({base}evidence.json)\n'
    ensure_tag(tag, run['head_sha'])
    release = find_release(tag)
    if release is None:
        release = api('/releases', 'POST', {'tag_name': tag, 'target_commitish': run['head_sha'],
            'name': title, 'body': body, 'draft': True, 'prerelease': True, 'make_latest': 'false'})
    if release['name'] != title or release['body'] not in (body, legacy_body) or release['prerelease'] is not True:
        raise ValueError('Conflicting release; preserve existing content for review')
    assets = release['assets']
    if len({a['name'] for a in assets}) != len(assets) or any(a['name'] not in files for a in assets):
        raise ValueError('Unexpected or duplicate release assets')
    existing = {a['name']: a for a in assets}
    # 先核对所有已存在的附件，再按用户要求精简；不按文件名盲删。
    for name, asset in existing.items():
        if asset.get('digest') != 'sha256:' + hashes[name] or asset['size'] != files[name].stat().st_size or asset['state'] != 'uploaded':
            raise ValueError('Conflicting asset; attachments are never overwritten')
    name = evidence['apk']
    if name not in existing:
        if not release['draft']:
            raise ValueError('Published release is incomplete; preserve it for review')
        url = release['upload_url'].split('{', 1)[0] + '?' + urllib.parse.urlencode({'name': name})
        api(url, 'POST', files[name].read_bytes(), raw=True)
    if release['body'] != body:
        api('/releases/' + str(release['id']), 'PATCH', {'body': body, 'make_latest': 'false'})
    # 校验材料继续保留在原 Actions 产物，本处仅移除旧流程公开的内部文件。
    removed = []
    for name in ('SHA256SUMS', 'evidence.json', 'README.txt'):
        if name in existing:
            api('/releases/assets/' + str(existing[name]['id']), 'DELETE')
            removed.append(name)
    release = api('/releases/' + str(release['id']))
    if {a['name']: a.get('digest') for a in release['assets']} != {evidence['apk']: 'sha256:' + hashes[evidence['apk']]}:
        raise ValueError('Uploaded assets failed independent metadata verification')
    if release['draft']:
        api('/releases/' + str(release['id']), 'PATCH', {'draft': False, 'prerelease': True, 'make_latest': 'false'})
    release = api('/releases/' + str(release['id']))
    latest = api('/releases/latest')
    if release['draft'] or not release['prerelease'] or release['body'] != body or (latest and latest['id'] == release['id']):
        raise ValueError('Public prerelease or Latest verification failed')
    return {'url': release['html_url'], 'apkURL': base + evidence['apk'], 'sourceSHA': run['head_sha'], 'build': build, 'removedAssets': removed}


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
            summary.write(f'Published Android test APK: {result["url"]}\n\nAPK: {result["apkURL"]}\n')


if __name__ == '__main__':
    main()
