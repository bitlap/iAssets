#!/usr/bin/env python3
"""无 Apple 凭据的 CI 配置测试，不构建或上传真实包。"""
import datetime as dt
import os
import base64
import hashlib
import json
import zipfile
from unittest.mock import patch
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest

import ios_testflight_ci as ci

ROOT = Path(__file__).resolve().parents[1]


def profile(bundle=ci.APP):
    ent = {'application-identifier': f'PREFIX1234.{bundle}',
           'com.apple.developer.team-identifier': 'TEAM123456',
           'com.apple.security.application-groups': [ci.GROUP],
           'get-task-allow': False}
    if bundle == ci.APP:
        ent.update({'com.apple.developer.ubiquity-container-identifiers': [ci.CONTAINER],
                    'com.apple.developer.icloud-container-identifiers': [ci.CONTAINER],
                    'com.apple.developer.icloud-services': ['CloudKit', 'CloudDocuments'],
                    'com.apple.developer.icloud-container-environment': 'Production',
                    'aps-environment': 'production',
                    'com.apple.developer.ubiquity-kvstore-identifier': f'PREFIX1234.{ci.APP}'})
    return {'TeamIdentifier': ['TEAM123456'], 'ApplicationIdentifierPrefix': ['PREFIX1234'],
            'UUID': '12345678-1234-1234-1234-123456789abc', 'Entitlements': ent,
            'DeveloperCertificates': [b'dummy-public-cert'],
            'ExpirationDate': dt.datetime(2099, 1, 1)}


class TestMetadata(unittest.TestCase):
    def test_tag_version_and_build_sequence(self):
        text = 'name: assets\nversion: 3.0.0+55\n'
        self.assertEqual(ci.metadata(text, 'refs/tags/v3.0.0', '1'), ('3.0.0', '1000.0.1'))
        self.assertEqual(ci.metadata(text, 'refs/heads/master', '10000'), ('3.0.0', '1001.0.0'))
        values = [ci.metadata(text, 'refs/heads/master', str(n))[1] for n in [99, 100, 9999, 10000]]
        self.assertEqual(sorted(values, key=lambda s: tuple(map(int, s.split('.')))), values)
        self.assertEqual(ci.metadata(text, 'refs/heads/master', '100'), ci.metadata(text, 'refs/heads/master', '100'))

    def test_invalid_metadata(self):
        for ref, number in [('refs/tags/v3.1.0', '1'), ('refs/tags/v3.0.0-beta', '1'),
                            ('refs/heads/master', '0'), ('refs/heads/master', '90000000'),
                            ('refs/heads/master', '1\nBAD=1')]:
            with self.subTest(ref=ref, number=number), self.assertRaises(ValueError):
                ci.metadata('version: 3.0.0+55', ref, number)


class TestProfiles(unittest.TestCase):
    def test_app_and_widget_with_legacy_app_id_prefix(self):
        for bundle in [ci.APP, ci.WIDGET]:
            self.assertEqual(ci.validate_profile(profile(bundle), bundle)[0], 'TEAM123456')

    def test_reject_invalid_distribution_and_permissions(self):
        invalid = []
        for key, value in [('ProvisionedDevices', []), ('ProvisionsAllDevices', True),
                           ('ExpirationDate', dt.datetime(2000, 1, 1)), ('DeveloperCertificates', [])]:
            data = profile(); data[key] = value; invalid.append(data)
        for key, value in [('get-task-allow', True), ('application-identifier', 'PREFIX1234.*'),
                           ('com.apple.security.application-groups', []),
                           ('com.apple.developer.icloud-container-environment', 'Development'),
                           ('com.apple.developer.icloud-services', ['CloudKit']),
                           ('aps-environment', 'development')]:
            data = profile(); data['Entitlements'][key] = value; invalid.append(data)
        for data in invalid:
            with self.subTest(data=data), self.assertRaises(ValueError):
                ci.validate_profile(data, ci.APP)

    def test_verify_stops_without_ipa(self):
        with tempfile.TemporaryDirectory() as folder, self.assertRaises(ValueError):
            ci.verify(folder, '3.0.0', '1000.0.1', 'TEAM123456')


class TestSigningAndEvidence(unittest.TestCase):
    def test_setup_and_cleanup_use_only_temporary_credentials(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / 'ios').mkdir()
            fake_home = root / 'home'; fake_home.mkdir()
            (root / 'env').touch()
            env = dict(os.environ, GITHUB_ACTIONS='true', RUNNER_TEMP=folder,
                       GITHUB_ENV=str(root / 'env'), ASC_KEY_ID='DUMMY',
                       ASC_ISSUER_ID='00000000-0000-0000-0000-000000000000',
                       ASC_PRIVATE_KEY='fake-PEM', IOS_CERTIFICATE_PASSWORD='fake-password',
                       IOS_DISTRIBUTION_CERTIFICATE_BASE64=base64.b64encode(b'fake-p12').decode(),
                       IOS_APP_PROFILE_BASE64='\n' + base64.b64encode(b'app').decode() + '\n',
                       IOS_WIDGET_PROFILE_BASE64=base64.b64encode(b'widget').decode())
            calls = []
            def fake_run(*args):
                calls.append(args)
                if args[0] == 'openssl': return b'ASN1 OID: prime256v1'
                if args[1:3] == ('cms', '-D'):
                    bundle = ci.WIDGET if 'AssetsWidget' in args[-1] else ci.APP
                    data = profile(bundle)
                    if bundle == ci.WIDGET:
                        data['UUID'] = '87654321-1234-1234-1234-123456789abc'
                    return plistlib.dumps(data)
                if args[1] == 'list-keychains' and '-s' not in args: return b'"/original/login.keychain-db"'
                if args[1] == 'find-identity': return hashlib.sha1(b'dummy-public-cert').hexdigest().upper().encode()
                return b''
            previous = Path.cwd()
            try:
                os.chdir(root)
                with patch.dict(os.environ, env, clear=True), patch.object(ci.sys, 'platform', 'darwin'), patch.object(ci, 'run', side_effect=fake_run), patch.object(Path, 'home', return_value=fake_home):
                    ci.setup()
                    values = (root / 'env').read_text()
                    self.assertIn('IOS_MANAGE_BUILD_NUMBER=false', values)
                    self.assertNotIn('fake-PEM', values)
                    self.assertNotIn('fake-password', values)
                    self.assertEqual(len(list(fake_home.rglob('*.mobileprovision'))), 4)
                    ci.cleanup()
                    self.assertFalse((root / 'iassets-ios-signing').exists())
                    self.assertFalse((root / 'ios/Config.xcconfig').exists())
                    self.assertFalse(list(fake_home.rglob('*.mobileprovision')))
                    self.assertIn(('security', 'list-keychains', '-d', 'user', '-s', '/original/login.keychain-db'), calls)
            finally:
                os.chdir(previous)

    def test_verify_reports_actual_bundle_versions_and_rejects_mismatch(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            app = root / 'Runner.xcarchive/Products/Applications/Runner.app'
            widget = app / 'PlugIns/AssetsWidget.appex'
            widget.mkdir(parents=True)
            for bundle, identifier in [(app, ci.APP), (widget, ci.WIDGET)]:
                (bundle / 'Info.plist').write_bytes(plistlib.dumps({
                    'CFBundleIdentifier': identifier, 'CFBundleShortVersionString': '3.0.0',
                    'CFBundleVersion': '1000.0.1', 'MinimumOSVersion': '16.0',
                    'CFBundleExecutable': bundle.stem,
                    'CFBundleLocalizations': [p.stem for p in (ROOT / 'ios/Runner').glob('*.lproj')
                                              if p.stem != 'Base']}))
            (root / 'ipa').mkdir()
            with zipfile.ZipFile(root / 'ipa/Runner.ipa', 'w') as archive:
                for path in app.rglob('Info.plist'):
                    archive.write(path, Path('Payload/Runner.app') / path.relative_to(app))
            def fake_run(*args):
                if args[0] == 'git': return b'0123456789abcdef'
                identifier = ci.WIDGET if 'AssetsWidget' in args[-1] else ci.APP
                if '--entitlements' in args:
                    return plistlib.dumps(profile(identifier)['Entitlements'])
                if args[0] == 'security':
                    return plistlib.dumps(profile(identifier))
                if args[0] == 'dwarfdump':
                    return b'UUID: 1234-5678'
                if args[2].startswith('--extract-certificates='):
                    Path(args[2].split('=', 1)[1] + '0').write_bytes(b'dummy-public-cert')
                return b''
            with patch.object(ci, 'run', side_effect=fake_run):
                ci.verify(root, '3.0.0', '1000.0.1', 'TEAM123456')
                report = json.loads((root / 'evidence.json').read_text())
                self.assertEqual(report['upload_status'], 'not_started')
                self.assertEqual(report['apple_processing'], 'not_verified')
                self.assertEqual(report['ipa_sha256'], hashlib.sha256((root / 'ipa/Runner.ipa').read_bytes()).hexdigest())
                self.assertEqual(report['symbols'][ci.WIDGET], ['1234-5678'])
                with self.assertRaises(ValueError):
                    ci.verify(root, '3.0.0', '1000.0.2', 'TEAM123456')
                with patch.object(ci, 'binary_uuids', side_effect=[['A'], ['B']]):
                    with self.assertRaisesRegex(ValueError, 'dSYM'):
                        ci.verify(root, '3.0.0', '1000.0.1', 'TEAM123456')
                with patch.object(ci.sys, 'argv', ['ci', 'accepted', str(root), 'true']):
                    ci.main()
                accepted = json.loads((root / 'evidence.json').read_text())
                self.assertEqual(accepted['upload_status'], 'accepted_by_upload_command')
                self.assertTrue(accepted['internal_only'])
                self.assertEqual(accepted['apple_processing'], 'not_verified')

    def test_profile_grants_do_not_allow_wildcards_in_the_signature(self):
        data = profile()
        grants = data['Entitlements']
        grants['com.apple.developer.icloud-services'] = '*'
        grants['com.apple.developer.icloud-container-environment'] = ['Development', 'Production']
        grants['com.apple.developer.ubiquity-kvstore-identifier'] = 'PREFIX1234.*'
        ci.validate_profile(data, ci.APP)
        for key, value in list(grants.items()) + [('get-task-allow', True), ('aps-environment', 'development')]:
            signed = profile()['Entitlements']
            if signed.get(key) == value:
                continue
            signed[key] = value
            with self.subTest(key=key), patch.object(ci, 'run', return_value=plistlib.dumps(data)):
                with self.assertRaises(ValueError):
                    ci.verify_distribution(Path('Runner.app'), ci.APP, 'TEAM123456', signed)


class TestReleaseDryRun(unittest.TestCase):
    def test_manual_archive_profiles_and_fixed_upload_build(self):
        with tempfile.TemporaryDirectory() as folder:
            temp = Path(folder)
            binary = temp / 'bin'; binary.mkdir()
            for name, content in [('uname', 'echo Darwin'), ('flutter', 'exit 99'), ('xcodebuild', 'exit 99')]:
                path = binary / name
                path.write_text(f'#!/bin/sh\n{content}\n'); path.chmod(0o700)
            key = temp / 'dummy.p8'; key.write_text('not-a-real-key')
            env = dict(os.environ, HOME=str(temp / 'home'), PATH=f'{binary}:{os.environ["PATH"]}', ASC_KEY_PATH=str(key),
                       ASC_KEY_ID='DUMMY123', ASC_ISSUER_ID='00000000-0000-0000-0000-000000000000',
                       PRO_LEGACY_CUTOFF=ci.CUTOFF, PRO_PRIVACY_URL='https://example.org/privacy',
                       APPLE_TEAM_ID='TEAM123456', BUILD_NAME='3.0.0', BUILD_NUMBER='1000.0.1',
                       IOS_APP_PROFILE_NAME='app-profile', IOS_WIDGET_PROFILE_NAME='widget-profile',
                       IOS_MANUAL_SIGNING='true', IOS_MANAGE_BUILD_NUMBER='false',
                       RELEASE_OUTPUT_DIR=str(temp / 'release'))
            result = subprocess.run(['bash', 'scripts/release_ios.sh', '--dry-run', '--internal-testflight'],
                                    cwd=ROOT, env=env, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn('IASSETS_APP_PROFILE=app-profile', result.stdout)
            self.assertIn('IASSETS_WIDGET_PROFILE=widget-profile', result.stdout)
            self.assertLess(result.stdout.index('== verify =='), result.stdout.index('== upload =='))
            self.assertIn('No build or upload was performed', result.stdout)
            for dest in ['export', 'upload']:
                options = plistlib.loads((temp / 'release' / f'{dest}.plist').read_bytes())
                self.assertFalse(options['manageAppVersionAndBuildNumber'])
                self.assertEqual(options['provisioningProfiles'][ci.WIDGET], 'widget-profile')
                self.assertEqual(options.get('testFlightInternalTestingOnly', False), dest == 'upload')
            env.update(RELEASE_OUTPUT_DIR=str(temp / 'automatic'), IOS_MANUAL_SIGNING='false',
                       IOS_MANAGE_BUILD_NUMBER='true', IOS_APP_PROFILE_NAME='', IOS_WIDGET_PROFILE_NAME='')
            automatic = subprocess.run(['bash', 'scripts/release_ios.sh', '--dry-run'], cwd=ROOT,
                                       env=env, text=True, capture_output=True)
            self.assertEqual(automatic.returncode, 0, automatic.stderr)
            self.assertNotIn('CODE_SIGN_STYLE=Manual', automatic.stdout)
            self.assertLess(automatic.stdout.index('== verify =='), automatic.stdout.index('== upload =='))
            self.assertTrue(plistlib.loads((temp / 'automatic/upload.plist').read_bytes())['manageAppVersionAndBuildNumber'])
            for name, value in [('PRO_LEGACY_CUTOFF', '2025-01-01T00:00:00Z'), ('BUILD_NUMBER', '0')]:
                bad = subprocess.run(['bash', 'scripts/release_ios.sh', '--dry-run'], cwd=ROOT,
                                     env=dict(env, RELEASE_OUTPUT_DIR=str(temp / name), **{name: value}),
                                     text=True, capture_output=True)
                self.assertNotEqual(bad.returncode, 0)
                self.assertIn(name, bad.stderr)
            env['RELEASE_OUTPUT_DIR'] = str(temp / 'invalid')
            env['IOS_MANAGE_BUILD_NUMBER'] = 'typo'
            bad = subprocess.run(['bash', 'scripts/release_ios.sh', '--dry-run'], cwd=ROOT,
                                 env=env, text=True, capture_output=True)
            self.assertNotEqual(bad.returncode, 0)

    def test_local_signing_dry_run_does_not_read_credentials(self):
        with tempfile.TemporaryDirectory() as folder:
            temp = Path(folder)
            binary = temp / 'bin'; binary.mkdir()
            for name, content in [('uname', 'echo Darwin'), ('flutter', 'exit 99'),
                                  ('xcodebuild', 'exit 99'), ('security', 'exit 99')]:
                path = binary / name
                path.write_text(f'#!/bin/sh\n{content}\n'); path.chmod(0o700)
            key = temp / 'dummy.p8'; key.write_text('not-a-real-key')
            config = temp / 'signing.json'; config.write_text('INVALID JSON: must not read keys in dry-run')
            env = dict(os.environ, HOME=str(temp / 'home'), GITHUB_ACTIONS='false',
                       PATH=f'{binary}:{os.environ["PATH"]}', ASC_KEY_PATH=str(key),
                       ASC_KEY_ID='DUMMY123', ASC_ISSUER_ID='00000000-0000-0000-0000-000000000000',
                       PRO_LEGACY_CUTOFF=ci.CUTOFF, APPLE_TEAM_ID='TEAM123456',
                       BUILD_NAME='3.0.0', BUILD_NUMBER='1', IOS_APP_PROFILE_NAME='app-profile',
                       IOS_WIDGET_PROFILE_NAME='widget-profile', IOS_SIGNING_CONFIG=str(config),
                       RELEASE_OUTPUT_DIR=str(temp / 'release'))
            result = subprocess.run(['bash', 'scripts/release_ios.sh', '--dry-run'],
                                    cwd=ROOT, env=env, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn('dry-run will not read private keys', result.stdout)
            self.assertIn('CODE_SIGN_STYLE=Manual', result.stdout)
            self.assertNotIn('INVALID JSON', result.stdout)


if __name__ == '__main__':
    unittest.main()
