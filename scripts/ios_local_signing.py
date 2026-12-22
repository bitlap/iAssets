#!/usr/bin/env python3
"""本机发布使用隔离钥匙串；私钥留在仓库外，先验证签名再启动构建。"""
import argparse
from contextlib import contextmanager
import fcntl
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile


def run(*args):
    try:
        result = subprocess.run(args, capture_output=True, timeout=30)
    except subprocess.TimeoutExpired:
        raise ValueError('签名预检超时，尚未开始归档；请检查发布凭据。') from None
    if result.returncode:
        # security 的参数和错误可能包含私钥信息或密码，不能直接回显。
        raise ValueError(f'{Path(args[0]).name} 签名操作失败；尚未开始后续发布步骤。')
    return result.stdout.decode()


def read_config(path):
    path = Path(path).expanduser().resolve()
    data = json.loads(path.read_text())
    if (not isinstance(data, dict) or set(data) - {'certificate', 'private_key', 'intermediates'}
            or not all(isinstance(data.get(k), str) for k in ('certificate', 'private_key'))
            or not isinstance(data.get('intermediates', []), list)
            or not all(isinstance(x, str) for x in data.get('intermediates', []))):
        raise ValueError('签名配置需要 certificate、private_key 和可选的 intermediates 路径列表。')
    values = [data['certificate'], data['private_key'], *data.get('intermediates', [])]
    paths = [Path(x).expanduser() for x in values]
    if any(not p.is_absolute() or not p.is_file() for p in paths):
        raise ValueError('签名文件必须使用仓库外的有效绝对路径。')
    repository = Path(__file__).resolve().parents[1]
    if any(repository in p.resolve().parents for p in paths):
        raise ValueError('签名文件不能放在当前仓库内。')
    key = paths[1]
    if key.stat().st_uid != os.getuid() or key.stat().st_mode & 0o077:
        raise ValueError('私钥必须属于当前用户且权限为 0600 或更严格。')
    if key.read_text().splitlines()[:1] != ['-----BEGIN PRIVATE KEY-----']:
        raise ValueError('本机隔离签名需要现有的未加密 PKCS#8 PEM 私钥；不会交互询问密码。')
    return paths


def keychains():
    return [json.loads(line.strip()) for line in run('security', 'list-keychains', '-d', 'user').splitlines()
            if line.strip()]


@contextmanager
def signing_session(config, team):
    certificate, private_key, *intermediates = read_config(config)
    cache = Path.home() / 'Library/Caches/iAssets'
    cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    # 所有工作区共用锁，避免两个本机发布同时改钥匙串搜索列表。
    with (cache / 'ios-signing.lock').open('a') as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise ValueError('已有本机签名任务运行，请等待其结束后重试。') from None
        root = Path(tempfile.mkdtemp(prefix='iassets-signing-'))
        keychain = root / 'distribution.keychain-db'
        password = secrets.token_urlsafe(32)
        added = False
        try:
            previous = keychains()
            run('security', 'create-keychain', '-p', password, str(keychain))
            run('security', 'set-keychain-settings', '-lut', '21600', str(keychain))
            run('security', 'unlock-keychain', '-p', password, str(keychain))
            run('security', 'import', str(private_key), '-k', str(keychain), '-P', '',
                '-T', '/usr/bin/codesign')
            for cert in (certificate, *intermediates):
                run('security', 'import', str(cert), '-k', str(keychain))
            run('security', 'set-key-partition-list', '-S', 'apple-tool:,apple:,codesign:',
                '-s', '-k', password, str(keychain))
            identities = run('security', 'find-identity', '-v', '-p', 'codesigning', str(keychain))
            fingerprints = re.findall(r'^\s*\d+\) ([A-F0-9]{40}) "Apple Distribution:', identities, re.M)
            if len(fingerprints) != 1:
                raise ValueError('需要一份有效且含私钥的 Apple Distribution 签名身份。')
            identity = fingerprints[0]
            probe = root / 'signing-probe'
            shutil.copyfile('/usr/bin/true', probe)
            probe.chmod(0o700)
            run('/usr/bin/codesign', '--force', '--sign', identity, '--keychain', str(keychain), str(probe))
            run('/usr/bin/codesign', '--verify', '--strict', str(probe))
            details = subprocess.run(['/usr/bin/codesign', '-d', '--verbose=4', str(probe)],
                                     capture_output=True, timeout=30)
            if details.returncode or f'TeamIdentifier={team}' not in details.stderr.decode().splitlines():
                raise ValueError('签名预检的团队与本次发布不一致。')
            added = True
            run('security', 'list-keychains', '-d', 'user', '-s', str(keychain), *previous)
            print('隔离钥匙串签名预检通过；无需登录钥匙串授权。', flush=True)
            yield {**os.environ, 'IASSETS_LOCAL_SIGNING_KEYCHAIN': str(keychain),
                   'IASSETS_SIGNING_IDENTITY': identity, 'IOS_MANUAL_SIGNING': 'true'}
        finally:
            errors = []
            if added:
                try:
                    # 只移除自己新增的项，保留运行期间其他应用对列表的改动。
                    remaining = [x for x in keychains() if Path(x).resolve() != keychain.resolve()]
                    run('security', 'list-keychains', '-d', 'user', '-s', *remaining)
                except ValueError:
                    errors.append('搜索列表恢复失败')
            if keychain.exists():
                try:
                    run('security', 'delete-keychain', str(keychain))
                except ValueError:
                    errors.append('临时钥匙串删除失败')
            if errors:
                raise ValueError('；'.join(errors) + f'；请检查临时目录 {root}。')
            shutil.rmtree(root)


def run_child(command, env):
    child = subprocess.Popen(command, env=env, start_new_session=True)
    try:
        return child.wait()
    except BaseException:
        # 先停止自己的构建进程组，再移除其签名凭据；不影响其他工作区任务。
        if child.poll() is None:
            try:
                os.killpg(child.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                child.wait(timeout=10)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid, signal.SIGKILL)
                child.wait()
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--config', required=True, type=Path)
    parser.add_argument('--team', required=True)
    parser.add_argument('--check', action='store_true', help='只验证现有证书签名并清理，不构建或上传')
    parser.add_argument('command', nargs=argparse.REMAINDER)
    args = parser.parse_args()
    if sys.platform != 'darwin' or not re.fullmatch(r'[A-Z0-9]{10}', args.team):
        parser.error('需要 macOS 和有效的发布团队标识。')
    command = args.command[1:] if args.command[:1] == ['--'] else args.command
    if not args.check and not command:
        parser.error('需要 --check 或要运行的发布命令。')
    signal.signal(signal.SIGTERM, lambda signum, frame: sys.exit(128 + signum))
    try:
        with signing_session(args.config, args.team) as env:
            return 0 if args.check else run_child(command, env)
    except (ValueError, OSError, json.JSONDecodeError, subprocess.TimeoutExpired) as error:
        # 不输出可能含凭据的外部工具异常与调用参数。
        print(str(error) if isinstance(error, ValueError) and not isinstance(error, (json.JSONDecodeError, UnicodeError))
              else '签名配置、文件或预检无效；未继续发布。', file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130


if __name__ == '__main__':
    sys.exit(main())
