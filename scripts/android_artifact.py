#!/usr/bin/env python3
"""核验独立内测 APK，生成下载说明、源码信息与 SHA-256。"""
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


def inspect(apk, field):
    executable = shutil.which('apkanalyzer')
    if not executable:
        raise ValueError('apkanalyzer is required')
    return subprocess.check_output([executable, 'manifest', field, str(apk)], text=True).strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--apk', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    apk = args.apk.resolve()
    if not apk.is_file():
        parser.error('Internal APK not found')
    package = inspect(apk, 'application-id')
    debug = inspect(apk, 'debuggable')
    version, build = inspect(apk, 'version-name'), inspect(apk, 'version-code')
    manifest = ET.fromstring(inspect(apk, 'print'))
    application = manifest.find('application')
    if application is None or application.get('{http://schemas.android.com/apk/res/android}testOnly', 'false') == 'true':
        parser.error('An instrumentation-only APK cannot be distributed for direct installation')
    if package != 'org.bitlap.assets.internal' or debug != 'true' or not version.endswith('-internal'):
        parser.error('Only the separate internal debug APK can be distributed here')
    apksigner = Path(os.environ['ANDROID_HOME']) / 'build-tools/36.0.0/apksigner'
    signature = subprocess.check_output([str(apksigner), 'verify', '--print-certs', str(apk)], text=True)
    certificates = re.findall(r'Signer #\d+ certificate SHA-256 digest: ([0-9a-f]{64})', signature)
    if len(certificates) != 1:
        parser.error('Expected exactly one verified APK signing certificate')
    debug_keystore = os.environ.get('IASSETS_ANDROID_DEBUG_KEYSTORE')
    if os.environ.get('GITHUB_ACTIONS') == 'true' and not debug_keystore:
        parser.error('CI must explicitly select its cached debug certificate')
    if debug_keystore:
        certificate = subprocess.check_output(['keytool', '-exportcert', '-keystore', debug_keystore,
            '-storepass', 'android', '-alias', 'androiddebugkey'])
        if hashlib.sha256(certificate).hexdigest() != certificates[0]:
            parser.error('APK signing certificate differs from the selected cached keystore')
    sha = subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
    if subprocess.check_output(['git','status','--porcelain'],text=True).strip():
        parser.error('Package artifacts only from a clean committed worktree')
    if os.environ.get('GITHUB_SHA',sha) != sha:
        parser.error('Checkout does not match the CI source SHA')
    output = args.output.resolve()
    if output.exists() and any(output.iterdir()):
        parser.error('Choose an empty artifact directory')
    output.mkdir(parents=True,exist_ok=True)
    name = f'iAssets-{version}-{build}-{sha[:12]}.apk'
    shutil.copy2(apk,output/name)
    digest = hashlib.sha256(apk.read_bytes()).hexdigest()
    (output/'SHA256SUMS').write_text(f'{digest}  {name}\n')
    evidence = {'sourceSHA':sha,'builtAt':datetime.now(timezone.utc).isoformat(),
                'package':package,'version':version,'build':build,'debuggable':True,
                'internalPro':True,'sha256':digest,'apk':name,
                'certificateSHA256':certificates[0],
                'runURL':f'https://github.com/bitlap/iAssets/actions/runs/{os.environ.get("GITHUB_RUN_ID", "local")}',
                'storeUpload':False,'googleSyncConfigured':False}
    (output/'evidence.json').write_text(json.dumps(evidence,ensure_ascii=False,indent=2)+'\n')
    (output/'README.txt').write_text(
        'iAssets Android 内测 Pro\n\n安装 APK 即可体验 Pro，无需购买或 Google Play 账号。\n'
        '独立包名，不覆盖正式版。Google 云同步尚未接通；行情、汇率和交易所查询仍需联网。\n'
        '此包使用调试签名，不能提交商店。升级前请导出备份；如签名变化，需先备份再重装。\n'
        f'源码：{sha}\n校验值见 SHA256SUMS。\n',encoding='utf-8')
    print(json.dumps(evidence,ensure_ascii=False))


if __name__ == '__main__':
    main()
