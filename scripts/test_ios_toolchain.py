#!/usr/bin/env python3
"""Verify that the SDK guard stops CI before signing on a wrong image."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).with_name('check_ios_toolchain.sh')


class ToolchainTests(unittest.TestCase):
    def check_toolchain(self, xcode='27.3', device='27.3', simulator='27.3', fail=False):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            commands = {
                'xcodebuild': '#!/bin/bash\nprintf "Xcode %s\\nBuild version TEST\\n" "$MOCK_XCODE"\n',
                'xcrun': '#!/bin/bash\n[[ "$MOCK_FAIL" == true ]] && exit 1\n'
                         'if [[ "$2" == iphoneos ]]; then echo "$MOCK_DEVICE"; '
                         'else echo "$MOCK_SIMULATOR"; fi\n',
            }
            for name, body in commands.items():
                path = root / name
                path.write_text(body)
                path.chmod(0o755)
            env = dict(os.environ, PATH=folder + os.pathsep + os.environ['PATH'],
                       MOCK_XCODE=xcode, MOCK_DEVICE=device, MOCK_SIMULATOR=simulator,
                       MOCK_FAIL=str(fail).lower())
            return subprocess.run(['bash', str(SCRIPT)], env=env, capture_output=True).returncode

    def test_accepts_requested_stable_sdk(self):
        self.assertEqual(self.check_toolchain(), 0)

    def test_rejects_old_beta_and_mismatched_toolchains(self):
        for settings in ({'xcode': '26.6', 'device': '26.5', 'simulator': '26.5'},
                         {'xcode': '27.2'}, {'xcode': '27.3 beta'},
                         {'device': '26.4'}, {'simulator': '26.4'},
                         {'xcode': '27.3', 'device': '27.3', 'simulator': '26.5'},
                         {'fail': True}):
            with self.subTest(settings=settings):
                self.assertNotEqual(self.check_toolchain(**settings), 0)


if __name__ == '__main__':
    unittest.main()
