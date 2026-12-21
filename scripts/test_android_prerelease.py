#!/usr/bin/env python3
import copy
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import android_prerelease as publisher


class AndroidPrereleaseTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.run = {'head_branch': 'master', 'conclusion': 'success', 'event': 'push',
                    'path': '.github/workflows/android.yml', 'head_repository': {'full_name': publisher.REPO},
                    'head_sha': 'a' * 40, 'run_number': 10, 'html_url': 'https://github.com/bitlap/iAssets/actions/runs/123'}
        apk = 'iAssets-3.3.0-internal-100010-aaaaaaaaaaaa.apk'
        (self.directory / apk).write_bytes(b'test fixture, not an actual APK')
        self.evidence = {'version': '3.3.0-internal', 'build': '100010', 'sourceSHA': 'a' * 40,
                         'apk': apk, 'package': 'org.bitlap.assets.internal', 'internalPro': True,
                         'debuggable': True, 'storeUpload': False, 'googleSyncConfigured': False,
                         'runURL': self.run['html_url'], 'certificateSHA256': 'b' * 64,
                         'sha256': hashlib.sha256((self.directory / apk).read_bytes()).hexdigest()}
        (self.directory / 'README.txt').write_text('test')
        (self.directory / 'SHA256SUMS').write_text(f'{self.evidence["sha256"]}  {apk}\n')
        self.save_evidence()

    def save_evidence(self):
        (self.directory / 'evidence.json').write_text(json.dumps(self.evidence))

    def test_source_rejects_forks_branches_failed_and_pr_runs(self):
        for change in [{'head_branch': 'develop'}, {'event': 'pull_request'}, {'conclusion': 'failure'},
                       {'head_repository': {'full_name': 'someone/iAssets'}}]:
            with self.subTest(change=change), patch.object(publisher, 'api', return_value={**self.run, **change}):
                with self.assertRaises(ValueError):
                    publisher.source_run(123)

    def test_artifact_source_and_signing_evidence_are_required(self):
        publisher.validate(self.directory, self.run)
        for key, value in [('sourceSHA', 'c' * 40), ('build', '100011'), ('package', 'org.bitlap.assets'),
                           ('internalPro', False), ('debuggable', False), ('storeUpload', True),
                           ('certificateSHA256', ''), ('apk', '../outside.apk')]:
            with self.subTest(key=key):
                original = self.evidence[key]
                self.evidence[key] = value
                self.save_evidence()
                with self.assertRaises(ValueError):
                    publisher.validate(self.directory, self.run)
                self.evidence[key] = original
        self.save_evidence()

    def test_modified_apk_and_unexpected_attachments_are_rejected(self):
        (self.directory / 'other.apk').write_bytes(b'extra')
        with self.assertRaisesRegex(ValueError, 'Unexpected artifact files'):
            publisher.validate(self.directory, self.run)
        (self.directory / 'other.apk').unlink()
        (self.directory / self.evidence['apk']).write_bytes(b'changed after build')
        with self.assertRaisesRegex(ValueError, 'checksum'):
            publisher.validate(self.directory, self.run)

    def test_conflicting_tag_is_never_moved(self):
        with patch.object(publisher, 'api', return_value={'object': {'type': 'commit', 'sha': 'c' * 40}}) as api:
            with self.assertRaisesRegex(ValueError, 'Conflicting tag'):
                publisher.ensure_tag('android-test-3.3.0-100010', 'a' * 40)
            self.assertEqual(api.call_count, 1)

    def test_waits_for_matching_flutter_and_rejects_failure(self):
        run = {'path': '.github/workflows/flutter-ci.yml', 'event': 'push', 'head_branch': 'master',
               'status': 'completed', 'conclusion': 'failure'}
        with patch.object(publisher, 'api', return_value={'workflow_runs': [run]}):
            with self.assertRaisesRegex(ValueError, 'did not pass'):
                publisher.require_flutter_success(self.run)

    def test_partial_draft_resumes_and_public_rerun_is_idempotent(self):
        evidence, files, hashes = publisher.validate(self.directory, self.run)
        release = None
        mutations = []

        def api(path, method='GET', data=None, raw=False):
            nonlocal release
            if method != 'GET':
                mutations.append((path, method))
            if path.startswith('/releases?'):
                return [copy.deepcopy(release)] if release else []
            if path == '/releases/7' and method == 'GET':
                return copy.deepcopy(release)
            if path == '/releases/latest':
                return {'id': 999, 'tag_name': 'v3.2.0'}
            if path == '/releases' and method == 'POST':
                release = {**data, 'id': 7, 'assets': [], 'upload_url': 'https://uploads.github.com/assets{?name}',
                           'html_url': 'https://github.com/bitlap/iAssets/releases/tag/' + data['tag_name']}
            elif path.startswith('https://uploads.github.com/'):
                from urllib.parse import parse_qs, urlparse
                name = parse_qs(urlparse(path).query)['name'][0]
                release['assets'].append({'id': 100 + len(release['assets']), 'name': name, 'digest': 'sha256:' + hashlib.sha256(data).hexdigest(),
                                          'size': len(data), 'state': 'uploaded'})
            elif path == '/releases/7' and method == 'PATCH':
                release.update(data)
            elif path.startswith('/releases/assets/') and method == 'DELETE':
                release['assets'] = [a for a in release['assets'] if str(a['id']) != path.rsplit('/', 1)[1]]
            else:
                self.fail(f'Unexpected API call {method} {path}')
            return copy.deepcopy(release)

        with patch.object(publisher, 'api', side_effect=api), patch.object(publisher, 'ensure_tag'):
            result = publisher.publish(self.run, evidence, files, hashes)
            self.assertIn('/android-test-3.3.0-100010', result['url'])
            self.assertTrue(release['prerelease'])
            self.assertFalse(release['draft'])
            self.assertEqual(release['make_latest'], 'false')
            self.assertEqual([a['name'] for a in release['assets']], [evidence['apk']])
            self.assertNotIn('SHA256SUMS', release['body'])
            self.assertNotIn('[Evidence]', release['body'])
            count = len(mutations)
            publisher.publish(self.run, evidence, files, hashes)
            self.assertEqual(len(mutations), count)
            release['draft'] = True
            release['assets'].pop()
            publisher.publish(self.run, evidence, files, hashes)
            self.assertEqual(len(release['assets']), 1)
            # 模拟旧版公开 Release，附加文件必须先与原 CI 产物一致才允许移除。
            for name in ('SHA256SUMS', 'evidence.json', 'README.txt'):
                release['assets'].append({'id': 100 + len(release['assets']), 'name': name,
                    'digest': 'sha256:' + hashes[name], 'size': files[name].stat().st_size, 'state': 'uploaded'})
            release['assets'][-1]['digest'] = 'sha256:' + '0' * 64
            count = len(mutations)
            with self.assertRaisesRegex(ValueError, 'Conflicting asset'):
                publisher.publish(self.run, evidence, files, hashes)
            self.assertEqual(len(mutations), count)
            release['assets'][-1]['digest'] = 'sha256:' + hashes['README.txt']
            body = release['body']
            release['body'] = body.replace(')\n\n## 简体中文', ') · [SHA256SUMS](https://github.com/bitlap/iAssets/releases/download/android-test-3.3.0-100010/SHA256SUMS)\n\n## 简体中文', 1).rstrip() + f' · [CI]({self.run["html_url"]}) · [Evidence](https://github.com/bitlap/iAssets/releases/download/android-test-3.3.0-100010/evidence.json)\n'
            result = publisher.publish(self.run, evidence, files, hashes)
            self.assertEqual(set(result['removedAssets']), {'SHA256SUMS', 'evidence.json', 'README.txt'})
            self.assertEqual(release['body'], body)
            self.assertEqual([a['name'] for a in release['assets']], [evidence['apk']])
            release['assets'][0]['digest'] = 'sha256:' + '0' * 64
            with self.assertRaisesRegex(ValueError, 'Conflicting asset'):
                publisher.publish(self.run, evidence, files, hashes)

    def test_finds_draft_on_later_page_and_rejects_duplicate_tags(self):
        tag = 'android-test-3.3.0-100010'
        first = [{'tag_name': f'v0.0.{i}'} for i in range(100)]
        draft = {'id': 7, 'tag_name': tag, 'draft': True}
        with patch.object(publisher, 'api', side_effect=[first, [draft]]):
            self.assertEqual(publisher.find_release(tag), draft)
        with patch.object(publisher, 'api', return_value=[draft, {**draft, 'id': 8}]):
            with self.assertRaisesRegex(ValueError, 'Duplicate releases'):
                publisher.find_release(tag)


if __name__ == '__main__':
    unittest.main()
