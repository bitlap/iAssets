#!/usr/bin/env python3
import base64
import unittest

import release_notes_sync as syncer


class ReleaseSyncTests(unittest.TestCase):
    def test_tag_uses_actual_archived_changelog_and_never_writes_tags(self):
        sha = 'a' * 40
        source = '# 3.3.0\n\n## 简体中文\n\n- 归档。\n\n## 繁體中文\n\n- 歸檔。\n\n## English\n\n- Archived.\n'
        calls = []
        def api(path, method='GET', data=None):
            calls.append((path, method))
            if path == '/git/ref/tags/v3.3.0':
                return {'object': {'type': 'tag', 'sha': 'b' * 40}}
            if path == '/git/tags/' + 'b' * 40:
                return {'object': {'type': 'commit', 'sha': sha}}
            if path == '/contents/pubspec.yaml?ref=' + sha:
                return {'content': base64.b64encode(b'version: 3.3.0+95\n').decode()}
            if path == '/contents/changelog/3.3.0.md?ref=' + sha:
                return {'content': base64.b64encode(source.encode()).decode()}
            self.fail(path)
        result = syncer.tagged_base('3.3.0', 'v3.3.0', api)
        self.assertIn('Archived.', result)
        self.assertTrue(all(method == 'GET' for _, method in calls))
        with self.assertRaisesRegex(ValueError, 'disagree'):
            syncer.tagged_base('3.3.0', 'v3.4.0', api)
        with self.assertRaisesRegex(ValueError, 'missing'):
            syncer.tagged_base('3.3.0', 'v3.3.0', lambda path: None)

    def test_pagination_and_duplicate_version_drafts(self):
        first = [{'id': i, 'name': f'v0.0.{i}', 'tag_name': f'v0.0.{i}', 'draft': False} for i in range(100)]
        draft = {'id': 200, 'name': 'v3.3.0', 'tag_name': 'untagged-abcd', 'draft': True}
        def api(path):
            return [draft] if path.endswith('page=2') else first
        self.assertEqual(syncer.find_version('3.3.0', api), draft)
        with self.assertRaisesRegex(ValueError, 'Duplicate version'):
            syncer.find_version('3.3.0', lambda path: [draft, {**draft, 'id': 201}])


if __name__ == '__main__':
    unittest.main()
