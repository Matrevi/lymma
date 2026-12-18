"""Docker 本机联调、发布配置校验与独立冒烟。所有入口从仓库根目录调用。"""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path

from .changes import Blocked

SERVICES = ('community', 'inference')
DEV = 'lymma-dev'


def pinned(image):
    return bool(re.fullmatch(r'[^\s@]+@sha256:[a-f0-9]{64}', image))


def compose(project=DEV, mode='dev', **variables):
    local = Path('docker/.env')
    env_file = local if local.is_file() and project in (DEV, 'lymma-candidate') else 'docker/.env.example'
    args = ['docker', 'compose', '--env-file', str(env_file), '-p', project,
            '-f', 'docker/compose.yaml',
            '-f', 'docker/compose.prod.yaml' if mode == 'prod' else 'docker/compose.dev.yaml']
    if mode == 'monitor':
        args += ['-f', 'docker/compose.monitoring.yaml']

    def run(*command, **options):
        return subprocess.run([*args, *command], env={**os.environ, **variables},
                              check=True, **options)
    return run


def check_storage(config):
    volumes = config.get('volumes', {})
    for name, volume in volumes.items():
        if (volume.get('external') or volume.get('driver_opts')
                or volume.get('name') != config['name'] + '_' + name):
            raise ValueError(f'{name} 必须是当前项目的本地卷')
    mounts = config['services']['community'].get('volumes', [])
    if ('community-data' not in volumes or len(mounts) != 1
            or mounts[0].get('type') != 'volume' or mounts[0].get('source') != 'community-data'
            or mounts[0].get('target') != '/data' or mounts[0].get('read_only')):
        raise ValueError('社区数据卷挂载异常')


def validate(config, mode):
    services = config['services']
    expected = {*SERVICES, 'gateway'}
    if mode == 'monitor':
        expected.update(('prometheus', 'grafana'))
    if set(services) != expected:
        raise ValueError('Compose 服务清单异常')
    check_storage(config)
    for name, spec in services.items():
        if (not spec.get('read_only') or 'ALL' not in spec.get('cap_drop', [])
                or 'no-new-privileges:true' not in spec.get('security_opt', [])
                or spec.get('user', '').split(':')[0] in ('', '0', 'root')
                or spec.get('privileged') or spec.get('cap_add') or spec.get('network_mode')):
            raise ValueError(f'{name} 权限配置异常')
        limits = spec.get('logging', {}).get('options', {})
        if (not all(spec.get(field) for field in ('cpus', 'mem_limit', 'pids_limit'))
                or not {'max-size', 'max-file'} <= limits.keys()):
            raise ValueError(f'{name} 缺资源或日志限制')
        ports = spec.get('ports', [])
        target = {'gateway': 8080, 'grafana': 3000}.get(name)
        if (len(ports) != int(target is not None)
                or any(p.get('host_ip') != '127.0.0.1' or p['target'] != target for p in ports)):
            raise ValueError(f'{name} 端口暴露异常')
        if name in SERVICES:
            if set(spec['networks']) != {name} or not config['networks'][name].get('internal'):
                raise ValueError(f'{name} 服务网络未隔离')
            if name == 'inference' and spec.get('volumes'):
                raise ValueError('推理服务不允许挂载数据卷')
        if name in (*SERVICES, 'gateway') and not spec.get('healthcheck', {}).get('test'):
            raise ValueError(f'{name} 缺少探测')
        if mode == 'prod' or name not in SERVICES:
            if 'build' in spec or not pinned(spec.get('image', '')):
                raise ValueError(f'{name} 必须使用带 SHA-256 摘要的预构建镜像')
        elif 'build' not in spec:
            raise ValueError(f'{name} 缺开发构建配置')


def inspect_config(run, mode):
    config = json.loads(run('config', '--format', 'json', stdout=subprocess.PIPE).stdout)
    validate(config, mode)
    print(f'{mode} 配置检查通过')


def configuration():
    for mode in ('dev', 'monitor', 'prod'):
        # 仅验证模板，绝不拉取示例镜像或读取用户候选配置。
        example = {}
        for name in SERVICES:
            prefix = 'LYMMA_' + name.upper()
            example[prefix + '_REPOSITORY'] = 'registry.example.invalid/lymma/' + name
            example[prefix + '_SHA256'] = 'a' * 64
        inspect_config(compose('lymma-check', mode, **example), mode)


def engine():
    if not shutil.which('docker'):
        raise Blocked('需要 Docker CLI 与 Compose 插件')
    for command in (['docker', 'compose', 'version'], ['docker', 'info']):
        if subprocess.run(command, stdout=subprocess.DEVNULL).returncode:
            raise Blocked('请确认 Docker Compose 可用且本地引擎已启动')


def local_port(run, service, target):
    address = run('port', service, target, stdout=subprocess.PIPE, text=True).stdout.strip()
    if not re.fullmatch(r'127\.0\.0\.1:\d+', address):
        raise ValueError(f'未找到 {service} 回环端口')
    return address.split(':')[1]


def verify():
    engine()
    configuration()
    run = compose('lymma-ci-' + uuid.uuid4().hex, LYMMA_PORT='0')
    execute = ('exec', '-T', 'community', 'python')
    backup = (*execute, '-m', 'community.backup')
    try:
        run('up', '--detach', '--build', '--wait', '--wait-timeout', '90')
        probe = [sys.executable, 'docker/scripts/probes.py', local_port(run, 'gateway', '8080')]
        subprocess.run(probe, check=True)
        connect = "import sqlite3; db = sqlite3.connect('/data/community.sqlite'); "
        run(*execute, '-c', connect + "db.execute('CREATE TABLE probe AS SELECT 17 AS marker'); db.commit()")
        run('up', '--detach', '--no-deps', '--force-recreate', '--wait', '--wait-timeout', '60', 'community')
        subprocess.run(probe, check=True)
        marker = run(*execute, '-c', connect + "print(db.execute('SELECT marker FROM probe').fetchone()[0])",
                     stdout=subprocess.PIPE)
        if marker.stdout.strip() != b'17':
            raise ValueError('重建后丢失合成记录')
        snapshot = run(*backup, 'snapshot', stdout=subprocess.PIPE).stdout
        run(*backup, 'restore-check', input=snapshot)
        print('容器重建与卷持久化通过')
    finally:
        run('down', '--volumes', '--rmi', 'local')


def snapshot(run):
    folder = Path('build/backups')
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=folder) as stream:
        run('exec', '-T', 'community', 'python', '-m', 'community.backup', 'snapshot', stdout=stream)
        stream.seek(0)
        run('exec', '-T', 'community', 'python', '-m', 'community.backup', 'restore-check', stdin=stream)
        dest = folder / ('community-' + uuid.uuid4().hex + '.sqlite')
        os.link(stream.name, dest)
    print(dest)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['up', 'monitor', 'ps', 'down', 'backup', 'restore-check',
                                            'config', 'prod-check', 'smoke'])
    action = parser.parse_args().command
    if not shutil.which('docker'):
        raise Blocked('缺少 Docker CLI')
    if action == 'smoke':
        return verify()
    if action == 'config':
        return configuration()
    if action == 'prod-check':
        return inspect_config(compose('lymma-candidate', 'prod'), 'prod')

    engine()
    mode = 'monitor' if action in ('monitor', 'ps', 'down') else 'dev'
    run = compose(DEV, mode)
    if action in ('up', 'monitor'):
        inspect_config(run, mode)
        run('up', '--detach', '--build', '--wait', '--wait-timeout', '90')
        run('ps')
        subprocess.run([sys.executable, 'docker/scripts/probes.py',
                        local_port(run, 'gateway', '8080')], check=True)
        if mode == 'monitor':
            subprocess.run([sys.executable, 'docker/scripts/monitor.py',
                            local_port(run, 'grafana', '3000')], check=True)
    elif action == 'backup':
        snapshot(run)
    elif action == 'restore-check':
        if not os.environ.get('BACKUP'):
            raise ValueError('请通过 BACKUP 指定快照文件')
        with open(os.environ['BACKUP'], 'rb') as stream:
            run('exec', '-T', 'community', 'python', '-m', 'community.backup', 'restore-check', stdin=stream)
    else:
        run(action)


if __name__ == '__main__':
    try:
        main()
    except Blocked as exc:
        print(f'受阻：{exc}', file=sys.stderr)
        sys.exit(2)
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f'失败：{exc}')
