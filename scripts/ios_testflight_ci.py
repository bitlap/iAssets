#!/usr/bin/env python3
"""本地及 CI 共用的发布校验与证据。只有 GitHub runner 使用临时签名配置。"""
import base64
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import secrets
import shutil
import subprocess
import sys
import tempfile
import zipfile

APP = 'org.bitlap.assets'
WIDGET = f'{APP}.AssetsWidget'
GROUP = 'group.org.bitlap.assets'
CONTAINER = 'iCloud.org.bitlap.assets'
CUTOFF = '2026-11-09T16:00:00Z'
BUILD_PATTERN = r'[1-9][0-9]{0,3}(?:\.(?:0|[1-9][0-9]?)){0,2}'


def run(*args):
    result = subprocess.run(args, capture_output=True, check=False)
    if result.returncode:
        # 工具错误可能包含证书身份或密钥正文，不直接回显。
        raise ValueError(f'{Path(args[0]).name} 执行失败，请检查签名配置。')
    return result.stdout


def metadata(text, ref, run_number):
    match = re.search(r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$', text, re.M)
    if not match:
        raise ValueError('pubspec.yaml 缺少有效版本。')
    version = match[1]
    if ref.startswith('refs/tags/') and ref != f'refs/tags/v{version}':
        raise ValueError('发布 tag 必须为 v<pubspec 版本>。')
    if not re.fullmatch(r'[1-9]\d*', run_number) or int(run_number) >= 90_000_000:
        raise ValueError('无效或超出号段的 GitHub run_number。')
    number = int(run_number)
    build = f'{1000 + number // 10000}.{number // 100 % 100}.{number % 100}'
    return version, build


def validate_profile(profile, bundle, now=None):
    now = now or dt.datetime.now(dt.timezone.utc)
    team = profile.get('TeamIdentifier', [''])[0]
    prefix = profile.get('ApplicationIdentifierPrefix', [''])[0]
    uuid = profile.get('UUID', '')
    ent = profile.get('Entitlements', {})
    expiry = profile.get('ExpirationDate')
    if expiry and expiry.tzinfo is None:
        expiry = expiry.replace(tzinfo=dt.timezone.utc)
    if (not re.fullmatch(r'[A-Z0-9]{10}', team) or
            not re.fullmatch(r'[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}', uuid) or
            not prefix or ent.get('application-identifier') != f'{prefix}.{bundle}' or
            ent.get('com.apple.developer.team-identifier') != team or
            profile.get('ProvisionedDevices') is not None or
            profile.get('ProvisionsAllDevices') or ent.get('get-task-allow') or
            not expiry or expiry <= now or
            GROUP not in ent.get('com.apple.security.application-groups', [])):
        raise ValueError(f'{bundle} 需要有效、匹配且包含 App Groups 的 App Store 描述文件。')
    if bundle == APP:
        # Apple 可向描述文件授予多种环境或通配权限。最终签名另行逐项精确检查。
        services = ent.get('com.apple.developer.icloud-services', [])
        environments = ent.get('com.apple.developer.icloud-container-environment')
        if (CONTAINER not in ent.get('com.apple.developer.ubiquity-container-identifiers', []) or
                CONTAINER not in ent.get('com.apple.developer.icloud-container-identifiers', []) or
                not (services == '*' or {'CloudDocuments', 'CloudKit'} <= set(services)) or
                not (environments == 'Production' or
                     isinstance(environments, list) and 'Production' in environments) or
                ent.get('aps-environment') != 'production' or
                ent.get('com.apple.developer.ubiquity-kvstore-identifier') not in
                (f'{prefix}.{APP}', f'{prefix}.*')):
            raise ValueError('主 App 描述文件缺少生产 iCloud、推送或键值存储权限。')
    certificates = {hashlib.sha1(cert).hexdigest().upper()
                    for cert in profile.get('DeveloperCertificates', [])}
    if not certificates:
        raise ValueError('描述文件缺少分发证书。')
    return team, uuid, certificates


def private_file(path, data):
    path.write_bytes(data)
    path.chmod(0o600)


def ci_root():
    if sys.platform != 'darwin' or os.environ.get('GITHUB_ACTIONS') != 'true':
        raise ValueError('签名 setup/cleanup 仅支持 GitHub 托管 macOS runner。')
    temp = Path(os.environ['RUNNER_TEMP']).resolve()
    return temp / 'iassets-ios-signing'


def write_env(values):
    with open(os.environ['GITHUB_ENV'], 'a') as handle:
        for name, value in values.items():
            if '\n' in str(value) or '\r' in str(value):
                raise ValueError('环境配置不能包含换行。')
            handle.write(f'{name}={value}\n')


def setup():
    root = ci_root()
    root.mkdir(mode=0o700)
    state = {'keychains': [], 'profiles': []}
    state_path = root / 'state.json'
    private_file(state_path, json.dumps(state).encode())
    required = ['IOS_DISTRIBUTION_CERTIFICATE_BASE64', 'IOS_CERTIFICATE_PASSWORD',
                'IOS_APP_PROFILE_BASE64', 'IOS_WIDGET_PROFILE_BASE64',
                'ASC_KEY_ID', 'ASC_ISSUER_ID', 'ASC_PRIVATE_KEY']
    for name in required:
        if not os.environ.get(name):
            raise ValueError(f'缺少 GitHub Secret：{name}')
    key_id, issuer = os.environ['ASC_KEY_ID'], os.environ['ASC_ISSUER_ID']
    if not re.fullmatch(r'[A-Za-z0-9]+', key_id) or not re.fullmatch(
            r'[A-Fa-f0-9]{8}(?:-[A-Fa-f0-9]{4}){3}-[A-Fa-f0-9]{12}', issuer):
        raise ValueError('App Store Connect API Key 标识格式无效。')
    key = root / f'AuthKey_{key_id}.p8'
    private_file(key, os.environ['ASC_PRIVATE_KEY'].encode())
    key_details = run('openssl', 'pkey', '-in', str(key), '-text', '-noout')
    if b'prime256v1' not in key_details and b'P-256' not in key_details:
        raise ValueError('ASC_PRIVATE_KEY 需要有效的 P-256 API 私钥。')
    p12 = root / 'distribution.p12'
    private_file(p12, base64.b64decode(''.join(os.environ[required[0]].split()), validate=True))
    profiles = []
    for bundle, secret in [(APP, 'IOS_APP_PROFILE_BASE64'), (WIDGET, 'IOS_WIDGET_PROFILE_BASE64')]:
        path = root / f'{bundle}.mobileprovision'
        private_file(path, base64.b64decode(''.join(os.environ[secret].split()), validate=True))
        details = plistlib.loads(run('security', 'cms', '-D', '-i', str(path)))
        team, uuid, certs = validate_profile(details, bundle)
        profiles.append((path, team, uuid, certs))
    if profiles[0][1] != profiles[1][1]:
        raise ValueError('App 与 Widget 描述文件不属于同一团队。')
    keychain = root / 'distribution.keychain-db'
    state['keychains'] = re.findall(r'"([^"]+)"', run('security', 'list-keychains', '-d', 'user').decode())
    private_file(state_path, json.dumps(state).encode())
    password = secrets.token_urlsafe(32)
    run('security', 'create-keychain', '-p', password, str(keychain))
    run('security', 'set-keychain-settings', '-lut', '21600', str(keychain))
    run('security', 'unlock-keychain', '-p', password, str(keychain))
    run('security', 'import', str(p12), '-P', os.environ['IOS_CERTIFICATE_PASSWORD'],
        '-T', '/usr/bin/codesign', '-t', 'cert', '-f', 'pkcs12', '-k', str(keychain))
    run('security', 'set-key-partition-list', '-S', 'apple-tool:,apple:,codesign:', '-s', '-k', password, str(keychain))
    run('security', 'list-keychains', '-d', 'user', '-s', str(keychain), *state['keychains'])
    identities = run('security', 'find-identity', '-v', '-p', 'codesigning', str(keychain)).decode()
    allowed = profiles[0][3] & profiles[1][3]
    if not any(cert in identities for cert in allowed):
        raise ValueError('导入的有效签名身份与两份描述文件不匹配。')
    for path, _, uuid, _ in profiles:
        for directory in ['Library/MobileDevice/Provisioning Profiles',
                          'Library/Developer/Xcode/UserData/Provisioning Profiles']:
            dest = Path.home() / directory / f'{uuid}.mobileprovision'
            dest.parent.mkdir(parents=True, exist_ok=True)
            if dest.exists():
                raise ValueError('临时 runner 存在同名描述文件，拒绝覆盖。')
            state['profiles'].append(str(dest))
            private_file(state_path, json.dumps(state).encode())
            shutil.copyfile(path, dest)
            dest.chmod(0o600)
    # 不将私钥、证书密码写入 GITHUB_ENV 或发布产物。
    write_env({'ASC_KEY_PATH': key, 'APPLE_TEAM_ID': profiles[0][1],
               'IOS_APP_PROFILE_NAME': profiles[0][2], 'IOS_WIDGET_PROFILE_NAME': profiles[1][2],
               'IOS_MANUAL_SIGNING': 'true', 'IOS_MANAGE_BUILD_NUMBER': 'false'})
    private_file(Path('ios/Config.xcconfig'), f'DEVELOPMENT_TEAM = {profiles[0][1]}\n'.encode())
    print('临时分发签名与 API 认证配置完成。')


def cleanup():
    root = ci_root()
    if not root.exists():
        return
    state = json.loads((root / 'state.json').read_text())
    errors = []
    try:
        if state['keychains']:
            run('security', 'list-keychains', '-d', 'user', '-s', *state['keychains'])
    except ValueError as error:
        errors.append(error)
    try:
        keychain = root / 'distribution.keychain-db'
        if keychain.exists():
            run('security', 'delete-keychain', str(keychain))
    except ValueError as error:
        errors.append(error)
    finally:
        for path in state['profiles']:
            Path(path).unlink(missing_ok=True)
        shutil.rmtree(root)
        Path('ios/Config.xcconfig').unlink(missing_ok=True)
    if errors:
        raise ValueError('临时文件已清理，但钥匙串恢复或删除失败，请检查 runner。')


def verify_distribution(bundle, identifier, team, ent):
    profile = plistlib.loads(run('security', 'cms', '-D', '-i', str(bundle / 'embedded.mobileprovision')))
    profile_team, _, certificates = validate_profile(profile, identifier)
    prefix = profile['ApplicationIdentifierPrefix'][0]
    if (profile_team != team or ent.get('application-identifier') != f'{prefix}.{identifier}'
            or ent.get('get-task-allow')):
        raise ValueError('IPA 签名与分发描述文件不一致或允许调试。')
    if identifier == APP and (
            ent.get('com.apple.developer.icloud-container-environment') != 'Production' or
            ent.get('aps-environment') != 'production' or
            ent.get('com.apple.developer.ubiquity-kvstore-identifier') != f'{prefix}.{APP}' or
            ent.get('com.apple.developer.icloud-container-identifiers') != [CONTAINER] or
            ent.get('com.apple.developer.ubiquity-container-identifiers') != [CONTAINER] or
            not {'CloudDocuments', 'CloudKit'} <= set(ent.get('com.apple.developer.icloud-services', []))):
        raise ValueError('IPA 缺少精确的生产 iCloud、推送或键值存储权限。')
    with tempfile.TemporaryDirectory() as temp:
        cert = str(Path(temp) / 'cert')
        run('codesign', '-d', '--extract-certificates=' + cert, str(bundle))
        if hashlib.sha1(Path(cert + '0').read_bytes()).hexdigest().upper() not in certificates:
            raise ValueError('IPA 签名证书不在分发描述文件中。')


def binary_uuids(path):
    output = run('dwarfdump', '--uuid', str(path)).decode()
    return sorted(re.findall(r'UUID: ([A-Fa-f0-9-]+)', output))


def verify(output, version, build, team):
    output = Path(output)
    ipas = list((output / 'ipa').glob('*.ipa'))
    if len(ipas) != 1:
        raise ValueError('必须导出且仅导出一份 IPA。')
    archive = output / 'Runner.xcarchive/Products/Applications/Runner.app'
    locales = {path.stem for path in Path('ios/Runner').glob('*.lproj') if path.stem != 'Base'}
    evidence = {'source_sha': run('git', 'rev-parse', 'HEAD').decode().strip(), 'symbols': {},
                'version': version, 'build': build, 'run_id': os.environ.get('GITHUB_RUN_ID'),
                'run_attempt': os.environ.get('GITHUB_RUN_ATTEMPT'),
                'checked_at': dt.datetime.now(dt.timezone.utc).isoformat(),
                'upload_status': 'not_started', 'apple_processing': 'not_verified'}
    with tempfile.TemporaryDirectory() as temp:
        with zipfile.ZipFile(ipas[0]) as ipa:
            ipa.extractall(temp)
        apps = list((Path(temp) / 'Payload').glob('*.app'))
        if len(apps) != 1:
            raise ValueError('IPA 主 App 数量错误。')
        for app in [archive, apps[0]]:
            bundles = [app, app / 'PlugIns/AssetsWidget.appex']
            for bundle, expected_id in zip(bundles, [APP, WIDGET]):
                info = plistlib.loads((bundle / 'Info.plist').read_bytes())
                if (info.get('CFBundleIdentifier'), info.get('CFBundleShortVersionString'), info.get('CFBundleVersion')) != (expected_id, version, build):
                    raise ValueError('App/Widget 实际版本、构建号或 Bundle ID 不一致。')
                languages = set(info.get('CFBundleLocalizations', []))
                languages.update(p.stem for p in bundle.glob('*.lproj') if p.stem != 'Base')
                if not locales or languages != locales or info.get('MinimumOSVersion') != '16.0':
                    raise ValueError('App/Widget 语言或最低系统版本不一致。')
                run('codesign', '--verify', '--deep', '--strict', str(bundle))
                ent = plistlib.loads(run('codesign', '-d', '--entitlements', ':-', str(bundle)))
                if ent.get('com.apple.developer.team-identifier') != team or GROUP not in ent.get('com.apple.security.application-groups', []):
                    raise ValueError('产物签名团队或 App Groups 不匹配。')
                uuids = binary_uuids(bundle / info['CFBundleExecutable'])
                if app == archive:
                    dsym = output / 'Runner.xcarchive/dSYMs' / (bundle.name + '.dSYM')
                    if not uuids or uuids != binary_uuids(dsym):
                        raise ValueError('归档与 dSYM UUID 不匹配。')
                    evidence['symbols'][expected_id] = uuids
                else:
                    if uuids != evidence['symbols'][expected_id]:
                        raise ValueError('IPA 与归档二进制 UUID 不匹配。')
                    verify_distribution(bundle, expected_id, team, ent)
    evidence['ipa_sha256'] = hashlib.sha256(ipas[0].read_bytes()).hexdigest()
    (output / 'evidence.json').write_text(json.dumps(evidence, indent=2) + '\n')
    (output / 'SHA256SUMS').write_text(f"{evidence['ipa_sha256']}  ipa/{ipas[0].name}\n")
    print(f'归档及 IPA 校验通过：{version} ({build})；Apple 处理和测试组可用性尚未验证。')


def main():
    action = sys.argv[1]
    if action == 'metadata':
        version, build = metadata(Path('pubspec.yaml').read_text(), os.environ['GITHUB_REF'], os.environ['GITHUB_RUN_NUMBER'])
        write_env({'BUILD_NAME': version, 'BUILD_NUMBER': build, 'PRO_LEGACY_CUTOFF': CUTOFF,
                   'PRO_PRIVACY_URL': 'https://bitlap.org/iAssets-privacy/'})
        print(f'构建版本：{version} ({build})')
    elif action == 'setup':
        setup()
    elif action == 'cleanup':
        cleanup()
    elif action == 'verify':
        verify(*sys.argv[2:])
    elif action == 'accepted':
        path = Path(sys.argv[2]) / 'evidence.json'
        evidence = json.loads(path.read_text())
        evidence['upload_status'] = 'accepted_by_upload_command'
        evidence['internal_only'] = sys.argv[3] == 'true'
        path.write_text(json.dumps(evidence, indent=2) + '\n')
    else:
        raise ValueError('未知操作。')


if __name__ == '__main__':
    try:
        main()
    except (ValueError, KeyError, OSError, plistlib.InvalidFileException) as error:
        # 不回显 traceback；ValueError 仅由本脚本受控校验生成。
        print(f'Error: {error if type(error) is ValueError else "CI 配置或文件操作失败，请检查配置。"}', file=sys.stderr)
        sys.exit(1)
