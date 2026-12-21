#!/usr/bin/env python3
"""Regression checks for localized, build-specific TestFlight metadata."""
import re
import json
import tempfile
import unittest
from pathlib import Path

import ios_testflight_ci as ci
import github_release_notes as github_renderer
import testflight_release_notes as renderer


class TestFlightReleaseNotesTests(unittest.TestCase):
    def test_all_languages_have_concise_notes_for_current_build(self):
        version, build = re.search(
            r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)',
            (renderer.ROOT / 'pubspec.yaml').read_text(), re.M,
        ).groups()
        for code, name in renderer.languages():
            with self.subTest(language=code, build=build):
                result = renderer.render(version, build, code)
                self.assertTrue(result.startswith(f'{version} ({build})\n'))
                self.assertEqual(len(re.findall(r'^• .+', result, re.M)), 2)
                self.assertNotRegex(result, r'(?m)^- ')
                self.assertIn('TestFlight', result)
                self.assertLessEqual(len(result.strip()), 4000)

    def test_ci_builds_use_their_actual_number_and_localized_focus(self):
        source = (renderer.ROOT / 'pubspec.yaml').read_text()
        for number in ['1', '89999999']:
            version, build = ci.metadata(source, 'refs/heads/master', number)
            for code, _ in renderer.languages():
                with self.subTest(language=code, build=build):
                    result = renderer.render(version, build, code)
                    self.assertTrue(result.startswith(f'{version} ({build})\n'))
                    self.assertEqual(len(re.findall(r'^• .+', result, re.M)), 2)
                    self.assertNotRegex(result, r'(?m)^- ')

    def test_release_time_translation_is_required_and_used(self):
        with self.assertRaisesRegex(ValueError, 'Missing localized'):
            renderer.render('3.0.0', '99', 'ja')
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'ja.md'
            path.write_text('# 3.0.0\n\n## 日本語\n' + '- 翻訳済みの更新項目\n' * 12)
            result = renderer.render('3.0.0', '99', 'ja', Path(temp))
            self.assertEqual(result.count('- 翻訳済みの更新項目'), 12)
            path.write_text(path.read_text().replace('# 3.0.0', '# 2.2.0', 1))
            with self.assertRaisesRegex(ValueError, 'Translation version'):
                renderer.render('3.0.0', '99', 'ja', Path(temp))

    def test_github_emphasis_becomes_plain_text_for_apple(self):
        original = renderer.ROOT
        github_original = github_renderer.ROOT
        with tempfile.TemporaryDirectory() as temp:
            renderer.ROOT = github_renderer.ROOT = Path(temp)
            try:
                notes = renderer.ROOT / 'changelog/2.2.0.md'
                notes.parent.mkdir()
                notes.write_text('# 2.2.0\n\n' + '\n\n'.join(
                    f'## {language}\n\n- **Monthly review** compares income. '
                    '**Update all devices first.**'
                    for language in github_renderer.GITHUB_LANGUAGES
                ) + '\n')
                focus = renderer.ROOT / 'changelog/testflight/2.2.0/en.txt'
                focus.parent.mkdir(parents=True)
                focus.write_text((original / 'changelog/testflight/2.2.0/en.txt').read_text())
                github = github_renderer.render('2.2.0')
                apple = renderer.render('2.2.0', '99', 'en')
                self.assertEqual(github.count('**Monthly review**'), 3)
                self.assertIn('**Update all devices first.**', github)
                self.assertIn('- Monthly review compares income. Update all devices first.', apple)
                self.assertNotIn('**', apple)
            finally:
                renderer.ROOT = original
                github_renderer.ROOT = github_original

    def test_historical_build_requires_original_source(self):
        for build in ('32', '45', '47'):
            with self.subTest(build=build):
                with self.assertRaisesRegex(ValueError, 'Historical build'):
                    renderer.render('2.3.0', build, 'en')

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
                scope.write_text(json.dumps({'22': {'includeChangelog': 'false'}}))
                with self.assertRaisesRegex(ValueError, 'boolean'):
                    renderer.render('2.2.0', '22', 'en')
                for start, end in [(0, 1), (2, 1), (1, 999), (True, 2)]:
                    scope.write_text(json.dumps({'22': {'entryStart': start, 'entryEnd': end}}))
                    with self.assertRaisesRegex(ValueError, 'range'):
                        renderer.render('2.2.0', '22', 'en')
            finally:
                renderer.ROOT = original

    def test_invalid_language_and_build_are_rejected(self):
        with self.assertRaisesRegex(ValueError, 'registry'):
            renderer.render('2.2.0', '22', '../en')
        for build in ('0', '1.', '1.2.3.4', '10000.0.1', '1.100.0', '1.0.00', '1..3', '1.2.-1'):
            with self.subTest(build=build), self.assertRaisesRegex(ValueError, 'build number'):
                renderer.render('2.2.0', build, 'en')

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
