#!/usr/bin/env python3
import copy
import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import android_prerelease as publisher


class AndroidVersionAssetsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.run = {'head_branch': 'master', 'conclusion': 'success', 'event': 'push',
                    'path': '.github/workflows/android.yml', 'head_repository': {'full_name': publisher.REPO},
                    'id': 123, 'head_sha': 'a' * 40, 'run_number': 10, 'html_url': 'https://github.com/bitlap/iAssets/actions/runs/123'}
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

    def test_waits_for_matching_flutter_and_rejects_failure(self):
        run = {'path': '.github/workflows/flutter-ci.yml', 'event': 'push', 'head_branch': 'master',
               'status': 'completed', 'conclusion': 'failure'}
        with patch.object(publisher, 'api', return_value={'workflow_runs': [run]}):
            with self.assertRaisesRegex(ValueError, 'did not pass'):
                publisher.require_flutter_success(self.run)

    def fake_api(self, initial=None, legacy=None):
        database = {r['id']: copy.deepcopy(r) for r in [initial, legacy] if r}
        mutations = []
        def api(path, method='GET', data=None, raw=False):
            if method != 'GET':
                mutations.append((path, method))
            if path.startswith('/releases?'):
                return copy.deepcopy(list(database.values()))
            if path == '/releases/latest':
                return {'id': 7 if database.get(7, {}).get('draft') is False else 999}
            if path == '/releases' and method == 'POST':
                database[7] = {**data, 'id': 7, 'assets': [],
                    'upload_url': 'https://uploads.github.com/7/assets{?name}',
                    'html_url': 'https://github.com/bitlap/iAssets/releases/tag/' + data['tag_name']}
                return copy.deepcopy(database[7])
            if path.startswith('https://uploads.github.com/'):
                from urllib.parse import parse_qs, urlparse
                name = parse_qs(urlparse(path).query)['name'][0]
                item = {'id': 100 + len(mutations), 'name': name,
                    'digest': 'sha256:' + hashlib.sha256(data).hexdigest(), 'size': len(data), 'state': 'uploaded'}
                database[7]['assets'].append(item)
                return copy.deepcopy(item)
            if path.startswith('/releases/assets/') and method == 'PATCH':
                ident = int(path.rsplit('/', 1)[1])
                assets = database[7]['assets']
                self.assertNotIn(data['name'], {a['name'] for a in assets})
                asset, = [a for a in assets if a['id'] == ident]
                asset.update(data)
                return copy.deepcopy(asset)
            if path.startswith('/releases/assets/') and method == 'DELETE':
                ident = int(path.rsplit('/', 1)[1])
                for r in database.values():
                    r['assets'] = [a for a in r['assets'] if a['id'] != ident]
                return None
            if path.startswith('/releases/'):
                ident = int(path.rsplit('/', 1)[1])
                if method == 'DELETE':
                    database.pop(ident)
                    return None
                if method == 'PATCH':
                    database[ident].update(data)
                return copy.deepcopy(database.get(ident))
            self.fail(f'Unexpected API call {method} {path}')
        return api, database, mutations

    def test_same_version_draft_is_reused_and_never_published(self):
        import release_notes_sync
        import github_release_notes as notes
        evidence, files, hashes = publisher.validate(self.directory, self.run)
        api, database, mutations = self.fake_api()
        with patch.object(publisher, 'api', side_effect=api):
            publisher.publish(self.run, evidence, files, hashes)
            draft = database[7]
            self.assertEqual(draft['tag_name'], 'v3.3.0')
            self.assertTrue(draft['draft'])
            self.assertFalse(draft['prerelease'])
            self.assertEqual([a['name'] for a in draft['assets']], [evidence['apk']])
            self.assertEqual(notes.split_android(draft['body'])[1]['sourceSHA'], self.run['head_sha'])
            self.assertEqual(sum(path == '/releases' and method == 'POST' for path, method in mutations), 1)
            count = len(mutations)
            publisher.publish(self.run, evidence, files, hashes)
            self.assertEqual(len(mutations), count)
            release_notes_sync.sync('3.3.0', call=api)
            self.assertEqual(len(mutations), count)
            self.assertFalse(any('/git/' in path for path, _ in mutations))
            # 上传已成功但章节尚未保存的重试不重复上传 APK。
            draft['body'] = notes.split_android(draft['body'])[0]
            count = sum(method == 'POST' for _, method in mutations)
            publisher.publish(self.run, evidence, files, hashes)
            self.assertEqual(sum(method == 'POST' for _, method in mutations), count)
            older = {**evidence, 'build': '100009'}
            count = len(mutations)
            result = publisher.publish({**self.run, 'run_number': 9, 'id': 122}, older, files, hashes)
            self.assertIn('newer Android build', result['skipped'])
            self.assertEqual(len(mutations), count)
            # 正式发布后的章节切换为公开下载链接，原三语正式正文保留。
            base, _ = notes.split_android(draft['body'])
            draft['draft'] = False
            release_notes_sync.sync('3.3.0', call=api)
            self.assertEqual(notes.split_android(database[7]['body'])[0], base)
            self.assertIn('/releases/download/v3.3.0/', database[7]['body'])
            self.assertFalse(database[7]['draft'])
            self.assertEqual(database[7]['make_latest'], 'true')
            count = len(mutations)
            result = publisher.publish(self.run, evidence, files, hashes)
            self.assertIn('already public', result['skipped'])
            self.assertEqual(len(mutations), count)

    def split_artifact(self, run):
        evidence = {key: value for key, value in self.evidence.items() if key not in ('apk', 'sha256')}
        evidence.update(build=str(100000 + run['run_number']), sourceSHA=run['head_sha'],
                        runURL=run['html_url'], debuggable=False, apks=[])
        (self.directory / self.evidence['apk']).unlink(missing_ok=True)
        for abi in publisher.notes.ANDROID_ABIS:
            name = publisher.notes.android_apk_name('3.3.0', abi)
            data = (abi + evidence['build']).encode()
            (self.directory / name).write_bytes(data)
            evidence['apks'].append({'abi': abi, 'apk': name, 'sha256': hashlib.sha256(data).hexdigest(), 'size': len(data)})
        (self.directory / 'SHA256SUMS').write_text(''.join(
            f'{item["sha256"]}  {item["apk"]}\n' for item in evidence['apks']
        ))
        (self.directory / 'evidence.json').write_text(json.dumps(evidence))
        return evidence

    def test_beta_names_survive_interrupted_rename_and_upload(self):
        api, database, mutations = self.fake_api()
        self.split_artifact(self.run)
        with patch.object(publisher, 'api', side_effect=api):
            publisher.publish(self.run, *publisher.validate(self.directory, self.run))
        draft = database[7]
        names = {f'iAssets-3.3.0-beta-{abi}.apk' for abi in publisher.notes.ANDROID_ABIS}
        self.assertEqual({a['name'] for a in draft['assets']}, names)
        run = {**self.run, 'run_number': 11, 'id': 124, 'head_sha': 'c' * 40}
        evidence = self.split_artifact(run)
        split = publisher.validate(self.directory, run)
        for action in ('PATCH', 'POST'):
            def interrupt(path, method='GET', data=None, raw=False):
                result = api(path, method, data, raw)
                if method == action and (path.startswith('/releases/assets/') or raw):
                    raise TimeoutError('after mutation')
                return result
            with patch.object(publisher, 'api', side_effect=interrupt):
                with self.assertRaises(TimeoutError):
                    publisher.publish(run, *split)
            self.assertGreaterEqual(len(draft['assets']), 3)
            self.assertFalse(any(method == 'DELETE' for _, method in mutations))
        with patch.object(publisher, 'api', side_effect=api):
            publisher.publish(run, *split)
            count = len(mutations)
            publisher.publish(run, *split)
            self.assertEqual(len(mutations), count)
        self.assertEqual({a['name'] for a in draft['assets']}, names)
        state = publisher.notes.split_android(draft['body'])[1]
        self.assertEqual(state['apks'], evidence['apks'])
        self.assertEqual(state['build'], '100011')
        self.assertEqual(state['sourceSHA'], run['head_sha'])
        self.assertNotIn('replaced', state)

    def test_split_release_replaces_legacy_and_recovers_after_interrupted_cleanup(self):
        import release_notes_sync
        notes = publisher.notes
        legacy = publisher.validate(self.directory, self.run)
        api, database, mutations = self.fake_api()
        with patch.object(publisher, 'api', side_effect=api):
            publisher.publish(self.run, *legacy)
        run = {**self.run, 'run_number': 11, 'id': 124, 'head_sha': 'c' * 40}
        evidence = self.split_artifact(run)
        split = publisher.validate(self.directory, run)

        def interrupt(path, method='GET', data=None, raw=False):
            if path.startswith('/releases/assets/') and method == 'PATCH':
                ident = int(path.rsplit('/', 1)[1])
                assets = database[7]['assets']
                self.assertNotIn(data['name'], {a['name'] for a in assets})
                asset, = [a for a in assets if a['id'] == ident]
                asset.update(data)
                return copy.deepcopy(asset)
            if path.startswith('/releases/assets/') and method == 'DELETE':
                raise TimeoutError('interrupted cleanup')
            return api(path, method, data, raw)

        with patch.object(publisher, 'api', side_effect=interrupt):
            with self.assertRaisesRegex(TimeoutError, 'cleanup'):
                publisher.publish(run, *split)
        transitional = notes.split_android(database[7]['body'])[1]
        self.assertIn('replaced', transitional)
        self.assertEqual(len(database[7]['assets']), 4)
        release_notes_sync.sync('3.3.0', call=api)
        self.assertEqual(notes.split_android(database[7]['body'])[1], transitional)
        with patch.object(publisher, 'api', side_effect=api):
            publisher.publish(run, *split)
        state = notes.split_android(database[7]['body'])[1]
        self.assertNotIn('replaced', state)
        self.assertEqual({item['name'] for item in database[7]['assets']},
                         {apk['apk'] for apk in evidence['apks']})
        for item in evidence['apks']:
            self.assertIn('/releases/download/v3.3.0/' + item['apk'], database[7]['body'])
            self.assertIn('大小 / Size', database[7]['body'])
            self.assertIn('/releases/download/v3.3.0/' + item['apk'],
                          notes.compose(notes.render('3.3.0'), '3.3.0', state, draft=False))

    def test_split_artifact_rejects_missing_architecture_and_debuggable_build(self):
        evidence = self.split_artifact(self.run)
        publisher.validate(self.directory, self.run)
        for updated in ({**evidence, 'debuggable': True}, {**evidence, 'apks': evidence['apks'][:-1]}):
            (self.directory / 'evidence.json').write_text(json.dumps(updated))
            with self.assertRaises(ValueError):
                publisher.validate(self.directory, self.run)

    def test_corrupt_target_asset_stops_before_mutations(self):
        evidence, files, hashes = publisher.validate(self.directory, self.run)
        api, database, mutations = self.fake_api()
        with patch.object(publisher, 'api', side_effect=api):
            publisher.publish(self.run, evidence, files, hashes)
            database[7]['assets'][0]['digest'] = 'sha256:' + '0' * 64
            count = len(mutations)
            with self.assertRaisesRegex(ValueError, 'attached APK'):
                publisher.publish(self.run, evidence, files, hashes)
            self.assertEqual(len(mutations), count)

    def test_legacy_withdrawal_happens_after_verified_copy_to_version_draft(self):
        import github_release_notes as notes
        evidence, files, hashes = publisher.validate(self.directory, self.run)
        state = {'version': '3.3.0', 'build': evidence['build'], 'sourceSHA': self.run['head_sha'],
                 'sha256': evidence['sha256'], 'size': files[evidence['apk']].stat().st_size,
                 'apk': evidence['apk'], 'runID': 123}
        tag = 'android-test-3.3.0-100010'
        base = 'https://github.com/bitlap/iAssets/releases/download/' + tag + '/'
        body = f'[Download APK / 下载 APK]({base}{state["apk"]})\n\n'
        body += (publisher.ROOT / 'release-copy/android-test.md').read_text().strip()
        body += f'\n\n[Source / 源码](https://github.com/bitlap/iAssets/commit/{state["sourceSHA"]})\n'
        legacy = {'id': 99, 'name': 'Android Test Pro 3.3.0-internal (100010)', 'tag_name': tag,
            'draft': False, 'prerelease': True, 'body': body, 'assets': [{'id': 200, 'name': state['apk'],
            'digest': 'sha256:' + state['sha256'], 'size': state['size'], 'state': 'uploaded'}]}
        api, database, mutations = self.fake_api(legacy=legacy)
        audit_root = Path(self.temp.name) / 'audit'
        (audit_root / 'release-copy').mkdir(parents=True)
        (audit_root / 'release-copy/android-test.md').write_text((publisher.ROOT / 'release-copy/android-test.md').read_text())
        with patch.object(publisher, 'api', side_effect=api), patch.object(publisher, 'ROOT', audit_root):
            result = publisher.publish(self.run, evidence, files, hashes)
        self.assertEqual(result['retiredLegacyRelease'], 99)
        self.assertNotIn(99, database)
        self.assertTrue(database[7]['draft'])
        self.assertEqual(database[7]['assets'][0]['digest'], 'sha256:' + state['sha256'])
        self.assertEqual(mutations[-1], ('/releases/99', 'DELETE'))
        self.assertTrue((audit_root / 'output/android-release-migration/retired-99.json').exists())


if __name__ == '__main__':
    unittest.main()
