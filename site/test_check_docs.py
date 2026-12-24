"""Android screenshot freshness and integrity checks, without network or Git history."""
import hashlib
import struct
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from check_docs import check_android_png, check_review, review_inputs


class ScreenshotReviewTest(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        self.files = ['docs/images/manifest.json', 'lib/widgets/chart.dart',
                      'lib/services/demo/demo_stocks.dart', 'README.md']
        for name in self.files:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b'original')
        self.android = {'sourceSHA': 'a' * 40, 'files': [{'sha256': 'old'}]}
        self.android['review'] = dict(self.inputs(), reason='Checked both devices')

    def inputs(self):
        return review_inputs(self.root, self.files, self.android)

    def test_shared_ui_demo_and_ios_changes_require_new_review(self):
        for name in self.files[:-1]:
            with self.subTest(name=name):
                (self.root / name).write_bytes(b'updated')
                with self.assertRaisesRegex(SystemExit, 'review required'):
                    check_review(self.inputs(), self.android['review'])
                (self.root / name).write_bytes(b'original')

    def test_android_capture_and_review_cannot_be_mixed(self):
        self.android['files'][0]['sha256'] = 'new'
        with self.assertRaisesRegex(SystemExit, 'androidCaptureSha256'):
            check_review(self.inputs(), self.android['review'])

    def test_docs_only_and_reordered_paths_keep_review(self):
        (self.root / 'README.md').write_text('Updated')
        self.files.reverse()
        check_review(self.inputs(), self.android['review'])

    def test_missing_or_blank_review(self):
        for review in [{}, dict(self.inputs(), reason=' ')]:
            with self.assertRaises(SystemExit):
                check_review(self.inputs(), review)

    def test_png_must_match_device_locale_scene_dimensions_and_bytes(self):
        data = b'\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR' + struct.pack('>II', 1080, 2424)
        image = dict(path='docs/images/android-beta/phone/zh-light-stocks.png',
                     device='phone', language='zh', scene='stocks', width=1080, height=2424,
                     sha256=hashlib.sha256(data).hexdigest())
        self.assertIsNone(check_android_png(image, data))
        for key, value in [('device', 'tablet'), ('language', 'en'), ('scene', 'assets'),
                           ('height', 1600), ('sha256', 'changed')]:
            with self.subTest(key=key):
                self.assertIsNotNone(check_android_png({**image, key: value}, data))
        self.assertIsNotNone(check_android_png(image, b''))


if __name__ == '__main__':
    unittest.main()
