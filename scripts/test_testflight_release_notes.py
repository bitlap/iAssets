#!/usr/bin/env python3
"""Regression checks for localized, build-specific TestFlight metadata."""
import re
import json
import tempfile
import unittest
from pathlib import Path

import testflight_release_notes as renderer


class TestFlightReleaseNotesTests(unittest.TestCase):
    def test_three_changelog_languages_have_notes_for_current_build(self):
        version, build = re.search(
            r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)',
            (renderer.ROOT / 'pubspec.yaml').read_text(), re.M,
        ).groups()
        for code, name in renderer.languages():
            if code not in ('zh', 'zh_Hant', 'en'):
                continue
            with self.subTest(language=code, build=build):
                result = renderer.render(version, build, code)
                self.assertTrue(result.startswith(f'{version} ({build})\n'))
                source = (renderer.ROOT / f'changelog/{version}.md').read_text()
                section = source.split(f'## {name}\n', 1)[1].split('\n## ', 1)[0].strip()
                scope_file = renderer.ROOT / f'changelog/testflight/{version}/builds.json'
                scope = json.loads(scope_file.read_text()).get(build) if scope_file.exists() else None
                items = re.findall(r'^- .+$', section, re.M)
                if scope:
                    expected = items[scope['entryStart'] - 1:scope['entryEnd']]
                    self.assertEqual(re.findall(r'^- .+$', result, re.M), expected)
                    self.assertGreater(len(expected), 0)
                else:
                    self.assertIn(section, result)
                self.assertIn('TestFlight', result)
                self.assertLessEqual(len(result.strip()), 4000)

    def test_release_time_translation_is_required_and_used(self):
        with self.assertRaisesRegex(ValueError, 'Missing localized'):
            renderer.render('2.3.0', '35', 'ja')
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'ja.md'
            path.write_text('# 2.3.0\n\n## 日本語\n' + '- 翻訳済みの更新項目\n' * 34)
            result = renderer.render('2.3.0', '35', 'ja', Path(temp))
            self.assertEqual(result.count('- 翻訳済みの更新項目'), 5)
            path.write_text(path.read_text().replace('# 2.3.0', '# 2.2.0', 1))
            with self.assertRaisesRegex(ValueError, 'Translation version'):
                renderer.render('2.3.0', '35', 'ja', Path(temp))

    def test_invalid_build_range_is_rejected(self):
        original = renderer.ROOT
        with tempfile.TemporaryDirectory() as temp:
            renderer.ROOT = Path(temp)
            try:
                target = renderer.ROOT / 'changelog/2.2.0.md'
                target.parent.mkdir()
                target.write_text((original / 'changelog/2.2.0.md').read_text())
                scope = renderer.ROOT / 'changelog/testflight/2.2.0/builds.json'
                scope.parent.mkdir(parents=True)
                for start, end in [(0, 1), (2, 1), (1, 999), (True, 2)]:
                    scope.write_text(json.dumps({'22': {'entryStart': start, 'entryEnd': end}}))
                    with self.assertRaisesRegex(ValueError, 'range'):
                        renderer.render('2.2.0', '22', 'en')
            finally:
                renderer.ROOT = original

    def test_invalid_language_and_build_are_rejected(self):
        with self.assertRaisesRegex(ValueError, 'registry'):
            renderer.render('2.2.0', '22', '../en')
        with self.assertRaisesRegex(ValueError, 'build number'):
            renderer.render('2.2.0', '0', 'en')

    def test_missing_test_focus_is_rejected(self):
        original = renderer.ROOT
        with tempfile.TemporaryDirectory() as temp:
            renderer.ROOT = Path(temp)
            try:
                target = renderer.ROOT / 'changelog/2.2.0.md'
                target.parent.mkdir()
                target.write_text((original / 'changelog/2.2.0.md').read_text())
                with self.assertRaises(OSError):
                    renderer.render('2.2.0', '22', 'en')
            finally:
                renderer.ROOT = original

    def test_oversized_test_instructions_are_rejected(self):
        original = renderer.ROOT
        with tempfile.TemporaryDirectory() as temp:
            renderer.ROOT = Path(temp)
            try:
                (renderer.ROOT / 'changelog').mkdir()
                (renderer.ROOT / 'changelog/2.2.0.md').write_text((original / 'changelog/2.2.0.md').read_text())
                target = renderer.ROOT / 'changelog/testflight/2.2.0/en.txt'
                target.parent.mkdir(parents=True)
                target.write_text((original / 'changelog/testflight/2.2.0/en.txt').read_text() + 'x' * 4000)
                with self.assertRaisesRegex(ValueError, '4000'):
                    renderer.render('2.2.0', '22', 'en')
            finally:
                renderer.ROOT = original


if __name__ == '__main__':
    unittest.main()
