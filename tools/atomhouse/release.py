"""协调知识库和合成应用的发布。请在受信任的项目根目录运行。"""

import argparse
import os
import shutil
import subprocess
import sys
from . import deploy, core_release, device_site, showcase, native_stage, phone_catalogue, network


def check_access():
    info = deploy.workspace()
    expected = {deploy.APP, core_release.APP, showcase.APP, native_stage.APP, network.APP}
    visible = {a['app'] for a in info['apps'] if a['workspace'] == deploy.WORKSPACE}
    missing = sorted(expected - visible)
    deploy.require(not missing, '缺少应用 ' + '、'.join(missing) + '，请核对「成员 → 管理应用权限」')
    print('目标工作区可见全部五个应用，继续核对各应用权限和版本', flush=True)


def run(action):
    deploy.require(action in ('check', 'apply', 'verify'), '未知操作')
    deploy.require(shutil.which('node') and shutil.which('curl'), '需要 Node 与 curl')
    check_access()
    if action == 'verify':
        deploy.run('verify')
        core_release.release('verify')
        device_site.publish('verify')
        showcase.release('verify')
        native_stage.verify()
        phone_catalogue.run('verify')
        network.release('verify')
        return
    for suite in ('test_repository_atomhouse.py', 'test_repository_cloud.py', 'test_repository_training.py',
                  'test_repository_showcase.py', 'test_repository_network.py'):
        subprocess.run([sys.executable, '-m', 'unittest', 'discover', '-s', 'tests', '-p', suite],
                       cwd=deploy.ROOT, check=True)
    deploy.run('check')
    core_release.release('check')
    device_site.publish('check')
    showcase.release('check')
    native_stage.verify()
    phone_catalogue.run('check')
    network.release('check')
    if action == 'apply':
        # 单独入口也有预检，二次校验可发现操作过程中发生的目标变化。
        core_release.release('apply')
        deploy.run('apply')
        device_site.publish('apply')
        showcase.release('apply')
        phone_catalogue.run('apply')
        network.release('apply')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--apply', action='store_true')
    mode.add_argument('--verify', action='store_true')
    parser.add_argument('--account', help='本机官方 CLI 配置名，默认使用 default 或 LYMMA_ATOMHOUSE_ACCOUNT')
    parser.add_argument('--expect-atom-id', help='预期登录的原子 ID，不匹配则停止')
    args = parser.parse_args()
    if args.account is not None:
        os.environ['LYMMA_ATOMHOUSE_ACCOUNT'] = args.account
    if args.expect_atom_id is not None:
        os.environ['LYMMA_ATOMHOUSE_EXPECT'] = args.expect_atom_id
    try:
        run('apply' if args.apply else 'verify' if args.verify else 'check')
    except (ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError) as exc:
        print(str(exc) if type(exc) is ValueError else '停止发布，核对两端版本和平台状态', file=sys.stderr)
        sys.exit(1)
