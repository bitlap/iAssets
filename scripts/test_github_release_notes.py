#!/usr/bin/env python3
"""Check that GitHub notes remain bilingual without losing store translations."""
import re
import tempfile
import unittest
from pathlib import Path

import github_release_notes as renderer


class GitHubReleaseNotesTests(unittest.TestCase):
    def setUp(self):
        self.original = renderer.ROOT
        self.temp = tempfile.TemporaryDirectory(prefix='iassets-github-notes-')
        renderer.ROOT = Path(self.temp.name)
        (renderer.ROOT / 'changelog').mkdir()
        self.path = renderer.ROOT / 'changelog/2.2.0.md'
        self.source = (self.original / 'changelog/2.2.0.md').read_text()
        self.path.write_text(self.source)

    def tearDown(self):
        renderer.ROOT = self.original
        self.temp.cleanup()

    def test_only_chinese_and_english_are_published(self):
        result = renderer.render('2.2.0')
        self.assertEqual(re.findall(r'^## (.+)$', result, re.M), list(renderer.GITHUB_LANGUAGES))
        for language in renderer.GITHUB_LANGUAGES:
            expected = self.source.split(f'## {language}\n', 1)[1].split('\n## ', 1)[0].strip()
            actual = result.split(f'## {language}\n', 1)[1].split('\n## ', 1)[0].strip()
            self.assertEqual(actual, expected)
        expected_count = sum(
            len(re.findall(r'^- ', self.source.split(f'## {language}\n', 1)[1].split('\n## ', 1)[0], re.M))
            for language in renderer.GITHUB_LANGUAGES
        )
        self.assertEqual(len(re.findall(r'^- ', result, re.M)), expected_count)
        self.assertEqual(self.path.read_text(), self.source)

    def test_missing_english_is_rejected(self):
        self.path.write_text(self.source.replace('## English\n', '## Other\n'))
        with self.assertRaisesRegex(ValueError, 'Missing GitHub release notes: English'):
            renderer.render('2.2.0')

    def test_duplicate_language_is_rejected(self):
        self.path.write_text(self.source + '\n## English\n\n- Duplicate\n')
        with self.assertRaisesRegex(ValueError, 'Duplicate language'):
            renderer.render('2.2.0')

    def test_wrong_version_heading_is_rejected(self):
        self.path.write_text(self.source.replace('# 2.2.0\n', '# 2.1.0\n', 1))
        with self.assertRaisesRegex(ValueError, 'version heading'):
            renderer.render('2.2.0')

    def test_android_section_roundtrip_and_duplicate_protection(self):
        (renderer.ROOT / 'changelog/android-test.md').write_text(
            '## 简体中文\n\n- **测试**\n\n## 繁體中文\n\n- **測試**\n\n## English\n\n- **Test**\n')
        state = {'version': '3.3.0', 'build': '100010', 'sourceSHA': 'a' * 40,
                 'sha256': 'b' * 64, 'size': 10, 'runID': 123,
                 'apk': 'iAssets-3.3.0-internal-100010-aaaaaaaaaaaa.apk'}
        base = renderer.render('2.2.0')
        draft = renderer.compose(base, '3.3.0', state, True)
        self.assertEqual(renderer.split_android(draft), (base.strip(), state))
        self.assertEqual(draft.count('## Android 测试版 / Android test build'), 1)
        self.assertIn('草稿', draft)
        public = renderer.compose(draft, '3.3.0', state, False)
        self.assertIn('/releases/download/v3.3.0/', public)
        for body in (draft, public):
            self.assertEqual(renderer.split_android(body.replace('\n', '\r\n')), (base.strip(), state))
        for invalid in [draft + draft, renderer.ANDROID_START, renderer.ANDROID_END]:
            with self.assertRaises(ValueError):
                renderer.split_android(invalid)
        with self.assertRaises(ValueError):
            renderer.compose(base, '3.4.0', state)
        self.assertNotIn('Android 测试版', renderer.compose(base, '3.2.0'))

    def test_draft_downloads_use_its_own_tag_and_show_each_size(self):
        (renderer.ROOT / 'changelog/android-test.md').write_text('## English\n\n- Test')
        version, build, sha = '3.3.0', '100046', 'a' * 40
        apks = [
            {'abi': abi, 'apk': renderer.android_apk_name(version, abi),
             'size': (size + 1) * 1_000_000, 'sha256': 'b' * 64}
            for abi, size in zip(renderer.ANDROID_ABIS, (32, 31, 34))
        ]
        state = {'version': version, 'build': build, 'sourceSHA': sha, 'runID': 123, 'apks': apks}
        base = renderer.render('2.2.0')
        draft = renderer.compose(base, version, state, draft_tag='untagged-deadbeef')
        public = renderer.compose(draft, version, state, draft=False)
        for apk, size in zip(apks, ('33.0', '32.0', '35.0')):
            self.assertIn(f'{size} MB', draft)
            self.assertIn('/releases/download/untagged-deadbeef/' + apk['apk'], draft)
            self.assertIn('/releases/download/v3.3.0/' + apk['apk'], public)
        self.assertNotIn('untagged-deadbeef', public)
        self.assertIn('iAssets-3.3.0-beta-arm64-v8a.apk', public)
        with self.assertRaisesRegex(ValueError, 'current Android APK'):
            renderer.validate_android_state({**state, 'replaced': {**state, 'build': '100045'}}, version)
        with self.assertRaisesRegex(ValueError, 'Invalid Android download tag'):
            renderer.compose(base, version, state, draft_tag='unrelated')


if __name__ == '__main__':
    unittest.main()
