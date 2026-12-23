#!/usr/bin/env python3
"""Verify and archive the architecture-specific Android internal release APKs."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
import re
from pathlib import Path
import shutil
import subprocess
import xml.etree.ElementTree as ET
from zipfile import ZipFile

from github_release_notes import ANDROID_ABIS, android_apk_name


def inspect(apk, field):
    return subprocess.check_output(['apkanalyzer', 'manifest', field, str(apk)], text=True).strip()


def apk_details(apk, abi, build, expected_certificate):
    manifest = ET.fromstring(inspect(apk, 'print'))
    application = manifest.find('application')
    namespace = '{http://schemas.android.com/apk/res/android}'
    version = inspect(apk, 'version-name')
    if (application is None or application.get(namespace + 'testOnly', 'false') != 'false'
            or inspect(apk, 'application-id') != 'org.bitlap.assets.internal'
            or inspect(apk, 'debuggable') != 'false'
            or not re.fullmatch(r'\d+\.\d+\.\d+-internal', version)
            or inspect(apk, 'version-code') != build):
        raise ValueError(f'{abi}: unexpected package, build or release manifest')
    with ZipFile(apk) as archive:
        engines = {n for n in archive.namelist() if n.endswith('/libflutter.so')}
        if (engines != {f'lib/{abi}/libflutter.so'}
                or f'lib/{abi}/libapp.so' not in archive.namelist()
                or 'assets/flutter_assets/kernel_blob.bin' in archive.namelist()):
            raise ValueError(f'{abi}: expected a single matching architecture with AOT code')
    apksigner = Path(os.environ['ANDROID_HOME']) / 'build-tools/36.0.0/apksigner'
    signature = subprocess.check_output([str(apksigner), 'verify', '--print-certs', str(apk)], text=True)
    certificates = re.findall(r'Signer #\d+ certificate SHA-256 digest: ([0-9a-f]{64})', signature)
    if certificates != [expected_certificate]:
        raise ValueError(f'{abi}: APK signature differs from the existing internal certificate')
    return version


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apk-dir', type=Path, required=True)
    parser.add_argument('--build', required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    keystore = os.environ.get('IASSETS_ANDROID_DEBUG_KEYSTORE')
    if not keystore:
        parser.error('Select the internal signing certificate explicitly')
    certificate = subprocess.check_output(['keytool', '-exportcert', '-keystore', keystore,
        '-storepass', 'android', '-alias', 'androiddebugkey'])
    fingerprint = hashlib.sha256(certificate).hexdigest()
    sha = subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip()
    if subprocess.check_output(['git', 'status', '--porcelain'], text=True).strip():
        parser.error('Package artifacts only from a clean committed worktree')
    if os.environ.get('GITHUB_SHA', sha) != sha:
        parser.error('Checkout does not match the CI source SHA')
    output = args.output
    if output.exists() and any(output.iterdir()):
        parser.error('Choose an empty artifact directory')
    inputs = {}
    versions = set()
    for abi in ANDROID_ABIS:
        apk = args.apk_dir / f'app-{abi}-internal-release.apk'
        versions.add(apk_details(apk, abi, args.build, fingerprint))
        inputs[abi] = apk
    if len(versions) != 1:
        parser.error('Architecture APKs must have the same version')
    version = versions.pop()
    output.mkdir(parents=True, exist_ok=True)
    apks = []
    for abi, apk in inputs.items():
        name = android_apk_name(version.removesuffix('-internal'), args.build, sha, abi)
        shutil.copy2(apk, output / name)
        apks.append({'abi': abi, 'apk': name, 'size': apk.stat().st_size,
                     'sha256': hashlib.sha256(apk.read_bytes()).hexdigest()})
    (output / 'SHA256SUMS').write_text(''.join(f'{apk["sha256"]}  {apk["apk"]}\n' for apk in apks))
    evidence = {'sourceSHA': sha, 'builtAt': datetime.now(timezone.utc).isoformat(),
                'package': 'org.bitlap.assets.internal', 'version': version, 'build': args.build,
                'debuggable': False, 'internalPro': True, 'apks': apks,
                'certificateSHA256': fingerprint,
                'runURL': f'https://github.com/bitlap/iAssets/actions/runs/{os.environ.get("GITHUB_RUN_ID", "local")}',
                'storeUpload': False, 'googleSyncConfigured': False}
    (output / 'evidence.json').write_text(json.dumps(evidence, ensure_ascii=False, indent=2) + '\n')
    (output / 'README.txt').write_text(
        'iAssets Android 内测 Pro\n\n多数手机和平板安装 arm64-v8a；32 位 ARM 设备选 armeabi-v7a；x86 64 位设备选 x86_64。\n'
        '安装 APK 即可体验 Pro，无需购买或 Google Play 账号。独立包名，保留原内测签名。\n'
        'Google 云同步尚未接通；行情、汇率和交易所查询仍需联网。\n'
        f'源码 {sha}\n校验值见 SHA256SUMS。\n', encoding='utf-8')
    print(json.dumps(evidence, ensure_ascii=False))


if __name__ == '__main__':
    main()
