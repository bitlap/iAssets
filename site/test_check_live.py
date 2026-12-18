"""Offline checks for deployment decisions and live verification."""
import unittest
from contextlib import redirect_stdout
from io import StringIO
from unittest.mock import patch
from urllib.error import HTTPError

import check_live as live


class PagesTest(unittest.TestCase):
    def test_fingerprint_covers_paths_and_bytes(self):
        stamp = live.fingerprint({'index.html': b'en', 'a': b'img'})
        self.assertEqual(stamp, live.fingerprint({'a': b'img', 'index.html': b'en'}))
        self.assertNotEqual(stamp, live.fingerprint({'index.html': b'zh', 'a': b'img'}))
        self.assertNotEqual(stamp, live.fingerprint({'index.html': b'en', 'b': b'img'}))

    @patch('check_live.fetch')
    def test_compare(self, get):
        get.return_value = b'current'
        self.assertFalse(live.changed(b'current'))
        self.assertTrue(live.changed(b'updated'))
        get.side_effect = HTTPError(live.BASE, 404, 'not found', {}, None)
        self.assertTrue(live.changed(b'current'))
        get.side_effect = HTTPError(live.BASE, 503, 'unavailable', {}, None)
        with self.assertRaises(HTTPError):
            live.changed(b'current')

    @patch('check_live.time.sleep')
    @patch('check_live.fetch')
    def test_verify_checks_only_current_site_and_localized_privacy_pages(self, get, sleep):
        files = {'index.html': b'en', 'privacy/index.html': b'privacy', 'media/example.webp': b'pic',
                 'privacy/zh-hans/index.html': b'hans', 'privacy/zh-hant/index.html': b'hant'}
        urls = {live.BASE + path.removesuffix('index.html'): data for path, data in files.items()}
        urls.update({live.BASE + live.STAMP: b'stamp', live.BASE + '?lang=en': b'en',
                     live.BASE + 'privacy/?lang=en': b'privacy'})
        get.side_effect = urls.__getitem__
        with redirect_stdout(StringIO()):
            live.verify(files, b'stamp')
        self.assertEqual({call.args[0] for call in get.call_args_list}, set(urls))
        urls[live.BASE + 'media/example.webp'] = b'old'
        urls[live.BASE + 'privacy/zh-hans/'] = b'old'
        with redirect_stdout(StringIO()), self.assertRaises(SystemExit) as error:
            live.verify(files, b'stamp')
        self.assertIn('media/example.webp', str(error.exception))
        self.assertIn('privacy/zh-hans/', str(error.exception))


if __name__ == '__main__':
    unittest.main()
