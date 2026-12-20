"""只向已选中的应用容器交付服务配置或测试邀请。"""
import base64
import json
import secrets
import subprocess
import tempfile
import uuid
from pathlib import Path

from services.runtime.lan_identity import create_member, issue_invite, provision


def pair(home, device, bundle, member):
    if not (device and bundle and member):
        raise ValueError('需要 DEVICE、BUNDLE 和 MEMBER')
    _deliver(home, device, bundle, member, 'lymma-lan.json')
    print('旧版联测邀请已下发，仅用于兼容测试')


def probe(home, device, bundle):
    if not (device and bundle):
        raise ValueError('需要 DEVICE 和 BUNDLE')
    member = 'qa-probe-' + secrets.token_hex(4)
    create_member(home / 'data', member)
    _deliver(home, device, bundle, member, 'lymma-lan-probe.json')
    print('独立联测邀请已下发，请在 30 分钟内执行真机用例')


def configure(home, device, bundle, *, probe_only=False):
    if not (device and bundle):
        raise ValueError('需要 DEVICE 和 BUNDLE')
    filename = 'lymma-api-probe.json' if probe_only else 'lymma-api-install.json'
    _deliver(home, device, bundle, None, filename)
    print('已下发 Lymma 服务配置，登录后自动启用')


def _deliver(home, device, bundle, member, filename):
    with tempfile.TemporaryDirectory(dir=home) as folder:
        file = Path(folder) / filename
        public = json.loads((home / 'server.json').read_text())
        if member:
            auth = dict(invite=issue_invite(home / 'data', member))
        else:
            auth = dict(installation=str(uuid.uuid4()), grant=provision(home / 'data'))
        file.write_text(json.dumps(dict(public, port=18443, **auth,
                                        certificate=base64.b64encode((home / 'root.der').read_bytes()).decode())))
        subprocess.run(['xcrun', 'devicectl', 'device', 'copy', 'to', '--device', device, '--source', str(file),
                        '--domain-type', 'appDataContainer', '--domain-identifier', bundle,
                        '--destination', 'Library/Caches/' + file.name, '--timeout', '30'], check=True, capture_output=True)
