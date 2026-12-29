#!/usr/bin/env python3
"""Regression checks for language omissions in release documentation."""
import contextlib
import io
import json
import shutil
import tempfile
import unittest
from pathlib import Path

import check_release_notes as checker


class ReleaseNotesTests(unittest.TestCase):
    def setUp(self):
        self.original = checker.ROOT
        self.temp = tempfile.TemporaryDirectory(prefix='iassets-release-docs-')
        self.root = Path(self.temp.name)
        for name in ['lib/l10n/l10n.dart', 'pubspec.yaml']:
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(self.original / name, target)
        shutil.copytree(self.original / 'changelog', self.root / 'changelog')
        checker.ROOT = self.root
        self.notes = self.root / 'changelog/2.2.0.md'
        # 发布后草稿可能已归档，使用真实历史文案构造独立的草稿校验样例。
        draft = self.root / 'changelog/UNRELEASED.md'
        if not draft.exists():
            draft.write_text(self.notes.read_text().split('## 日本語', 1)[0].replace('# 2.2.0\n', '# 未发布\n', 1))

    def tearDown(self):
        checker.ROOT = self.original
        self.temp.cleanup()

    def test_current_release_uses_three_languages(self):
        with contextlib.redirect_stdout(io.StringIO()):
            checker.validate('3.0.0')

    def test_new_release_rejects_full_legacy_language_set(self):
        notes = self.root / 'changelog/3.0.0.md'
        notes.write_text(self.notes.read_text().replace('# 2.2.0\n', '# 3.0.0\n', 1))
        with self.assertRaisesRegex(ValueError, 'Language headings'):
            checker.validate('3.0.0')

    def test_legacy_release_covers_the_complete_registry(self):
        with contextlib.redirect_stdout(io.StringIO()):
            checker.validate('2.2.0')

    def test_unreleased_notes_cover_the_registry(self):
        with contextlib.redirect_stdout(io.StringIO()):
            checker.validate('unreleased')

    def test_unreleased_notes_reject_missing_languages(self):
        notes = self.root / 'changelog/UNRELEASED.md'
        notes.write_text(notes.read_text().split('## English', 1)[0])
        with self.assertRaisesRegex(ValueError, 'Language headings'):
            checker.validate('unreleased')

    def test_three_language_changelog_keeps_all_product_copy_checks(self):
        self.notes.write_text(self.notes.read_text().split('## 日本語', 1)[0])
        with contextlib.redirect_stdout(io.StringIO()):
            checker.validate('2.2.0')
        checker.product_path('ja').unlink()
        with self.assertRaises(OSError):
            checker.validate('2.2.0')

    def test_english_fallback_is_not_a_translation(self):
        source = self.notes.read_text()
        english = source.split('## English\n', 1)[1].split('\n## ', 1)[0]
        german = source.split('## Deutsch\n', 1)[1].split('\n## ', 1)[0]
        self.notes.write_text(source.replace(german, english))
        with self.assertRaisesRegex(ValueError, 'copied English'):
            checker.validate('2.2.0')

    def test_missing_product_copy_is_rejected(self):
        checker.product_path('ja').unlink()
        with self.assertRaises(OSError):
            checker.validate('2.2.0')

    def test_missing_terms_link_is_rejected(self):
        path = checker.product_path('ja')
        path.write_text(path.read_text().replace('https://www.apple.com/legal/internet-services/itunes/dev/stdeula/', ''))
        with self.assertRaisesRegex(ValueError, 'missing EULA'):
            checker.validate('2.2.0')

    def test_copied_english_product_description_is_rejected(self):
        checker.product_path('ja').write_text(checker.product_path('en').read_text())
        with self.assertRaisesRegex(ValueError, 'copied English product description'):
            checker.validate('2.2.0')

    def test_incomplete_product_template_is_rejected(self):
        path = checker.product_path('ja')
        path.write_text(path.read_text().replace('• ', '', 1))
        with self.assertRaisesRegex(ValueError, '11 aligned product features'):
            checker.validate('2.2.0')

    def test_shared_beta_copy_keeps_features_but_omits_billing(self):
        texts = checker.descriptions(self.root)
        self.assertEqual(len(texts), 32)
        self.assertEqual(texts['en-US'], texts['en-GB'])
        for locale, text in texts.items():
            self.assertLess(text.index('Face ID'), text.index('API'), locale)
            self.assertIn('https://bitlap.org/iAssets/privacy/', text)
            self.assertIn('Pro', text.split('\n\n')[1], locale)
        for code, locale in [('zh', 'zh-Hans'), ('zh_Hant', 'zh-Hant'),
                             ('en', 'en-US'), ('ja', 'ja')]:
            overview = checker.product_path(code).read_text().split('\n\n')[1]
            self.assertEqual(texts[locale].count(overview.split('• ')[1]), 1, locale)
        self.assertIn('收益日历', texts['zh-Hans'])
        self.assertIn('资产预测', texts['zh-Hans'])
        self.assertIn('AI 投研（Pro）', texts['zh-Hans'])
        self.assertIn('AI Research (Pro)', texts['en-US'])
        self.assertNotIn('自动续订', texts['zh-Hans'])
        self.assertNotIn('renews automatically', texts['en-US'])

    def test_asset_types_in_store_and_beta_openings(self):
        beta = checker.descriptions(self.root)
        for code, locale, topics in [
            ('zh', 'zh-Hans', ('股票', '基金', '加密货币', '存款')),
            ('zh_Hant', 'zh-Hant', ('股票', '基金', '加密貨幣', '存款')),
            ('en', 'en-US', ('stocks', 'funds', 'crypto', 'deposits')),
        ]:
            for text in (checker.product_path(code).read_text(), beta[locale]):
                opening = text.split('\n\n')[1].lower()
                for topic in topics:
                    self.assertIn(topic, opening)

    def test_store_cannot_lead_with_pro(self):
        path = checker.product_path('en')
        blocks = path.read_text().split('\n\n')
        blocks[1], blocks[7] = blocks[7], blocks[1]
        path.write_text('\n\n'.join(blocks))
        with self.assertRaisesRegex(ValueError, 'expected core features'):
            checker.validate('2.2.0')

    def test_store_headings_omit_explanations(self):
        path = checker.product_path('zh')
        path.write_text(path.read_text().replace('【收益日历】', '【收益日历 · 核对每月到账】'))
        with self.assertRaisesRegex(ValueError, 'remove explanation'):
            checker.validate('2.2.0')

    def test_store_paid_features_are_labelled(self):
        path = checker.product_path('en')
        blocks = path.read_text().split('\n\n')
        for index in (7, 8, 9):
            changed = blocks.copy()
            changed[index] = changed[index].replace('Pro', '', 1)
            path.write_text('\n\n'.join(changed))
            with self.assertRaisesRegex(ValueError, 'missing Pro label'):
                checker.validate('2.2.0')

    def test_missing_sync_topic_is_rejected(self):
        path = checker.product_path('ja')
        path.write_text(path.read_text().replace('iCloud', 'Cloud'))
        with self.assertRaisesRegex(ValueError, 'missing product topic'):
            checker.validate('2.2.0')

    def test_missing_privacy_link_is_rejected(self):
        path = checker.product_path('ja')
        path.write_text(path.read_text().replace('https://bitlap.org/iAssets/privacy/', ''))
        with self.assertRaisesRegex(ValueError, 'missing privacy link'):
            checker.validate('2.2.0')

    def test_mismatched_entry_count_is_rejected(self):
        source = self.notes.read_text().replace('## 日本語\n', '## 日本語\n\n- 追加項目\n', 1)
        self.notes.write_text(source)
        with self.assertRaisesRegex(ValueError, 'Entry counts differ'):
            checker.validate('2.2.0')

    def change_metadata(self, change):
        path = self.root / 'changelog/app_store/metadata.json'
        data = json.loads(path.read_text())
        change(data)
        path.write_text(json.dumps(data, ensure_ascii=False))

    def test_missing_store_locale_is_rejected(self):
        self.change_metadata(lambda data: data['localizations'].pop('en-GB'))
        with self.assertRaisesRegex(ValueError, 'locale coverage'):
            checker.validate_store_metadata()

    def test_wrong_store_language_mapping_is_rejected(self):
        self.change_metadata(lambda data: data['localizations']['en-US'].update(app_language='zh'))
        with self.assertRaisesRegex(ValueError, 'language mapping'):
            checker.validate_store_metadata()

    def test_unsupported_store_locale_cannot_claim_translation(self):
        self.change_metadata(lambda data: data['localizations'].update(fil={'app_language': 'fil'}))
        with self.assertRaisesRegex(ValueError, 'locale coverage'):
            checker.validate_store_metadata()

    def test_extra_store_description_is_rejected(self):
        (self.root / 'changelog/app_store/fa.txt').write_text('stale')
        with self.assertRaisesRegex(ValueError, 'descriptions: language coverage'):
            checker.validate_store_metadata()

    def test_oversized_store_subtitle_is_rejected(self):
        self.change_metadata(lambda data: data['localizations']['ja'].update(subtitle='株' * 31))
        with self.assertRaisesRegex(ValueError, 'oversized subtitle'):
            checker.validate_store_metadata()

    def test_multibyte_keyword_limit_is_checked_as_bytes(self):
        path = self.root / 'changelog/app_store/keywords.json'
        data = json.loads(path.read_text())
        data['zh'] = '股' * 34
        path.write_text(json.dumps(data, ensure_ascii=False))
        with self.assertRaisesRegex(ValueError, 'oversized keywords'):
            checker.validate_store_metadata()

    def test_description_title_must_follow_metadata(self):
        path = checker.product_path('en')
        _, separator, body = path.read_text().partition('\n')
        path.write_text('iAssets: Old title' + separator + body)
        with self.assertRaisesRegex(ValueError, 'description heading'):
            checker.validate_store_metadata()

    def test_english_storefront_rejects_chinese_subtitle(self):
        self.change_metadata(lambda data: data['localizations']['en-US'].update(subtitle='股票基金资产一站管理'))
        with self.assertRaisesRegex(ValueError, 'Chinese copy in English'):
            checker.validate_store_metadata()


if __name__ == '__main__':
    unittest.main()
