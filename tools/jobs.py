"""产品检查适配器。缺少输入时返回受阻，不使用占位测试。"""

import os
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from .changes import Blocked


def configure_xcode():
    """仅对本进程选择完整工具链，不改变机器的 xcode-select 配置。"""
    default = Path('/Applications/Xcode.app/Contents/Developer')
    if sys.platform == 'darwin' and 'DEVELOPER_DIR' not in os.environ and default.is_dir():
        selected = subprocess.run(['xcode-select', '-p'], capture_output=True, text=True)
        if selected.returncode or selected.stdout.strip().endswith('/CommandLineTools'):
            os.environ['DEVELOPER_DIR'] = str(default)


def require(path):
    if not Path(path).exists():
        raise Blocked(f'缺少 {path}')


def executable(tool):
    if not shutil.which(tool):
        raise Blocked(f'缺少 {tool}')


def run_tests(cmd):
    """XCTest 与 Swift Testing 的结果分别识别，零测试必须失败。"""
    result = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    print(result.stdout, end='')
    result.check_returncode()
    if not re.search(r'(?:Executed|Test run with)\s+[1-9]\d*\s+tests?\b', result.stdout):
        raise ValueError('未发现已执行的测试，请核对测试目标和工具链输出')


def swift():
    packages = ('packages/training-core', 'apps/watchos/Packages/MotionKit', 'tests/integration/live-link')
    for package in packages:
        require(Path(package) / 'Package.swift')
    configure_xcode()
    executable('swift')
    for package in packages:
        run_tests(['swift', 'test', '--package-path', package])


def xcode_project():
    return os.environ.get('XCODE_PROJECT', 'apps/lymma.xcodeproj')


def apple():
    project = xcode_project()
    require(Path(project) / 'project.pbxproj')
    executable('xcodebuild')
    if sys.platform != 'darwin':
        raise Blocked('需要 macOS 和完整 Xcode')
    configure_xcode()
    with tempfile.TemporaryDirectory() as derived:
        for key, platform, default in [('IOS', 'iOS', 'lymma'), ('WATCH', 'watchOS', 'lymma-watch')]:
            scheme = os.environ.get(key + '_SCHEME', default)
            device = os.environ.get(key + '_SIMULATOR_ID')
            if not device:
                raise Blocked('未指定 ' + key + '_SIMULATOR_ID')
            args = ['xcodebuild', '-project', project, '-scheme', scheme,
                    '-derivedDataPath', derived, '-destination']
            # 模拟器沿用 Xcode 的本地签名，登录测试需要系统钥匙串。
            run_tests([*args, f'platform={platform} Simulator,id={device}', 'test'])
            subprocess.run([*args, 'generic/platform=' + platform, 'CODE_SIGNING_ALLOWED=NO',
                            'CODE_SIGNING_REQUIRED=NO', 'build'], check=True)
        products = Path(derived) / 'Build/Products'
        if not any(products.glob('*-iphoneos/*.app/Watch/*.app/Info.plist')):
            raise ValueError('iPhone 构建产物未包含手表应用')


def suite(folder):
    """服务与跨端测试统一调用 test-ci，并要求独立的 JUnit 结果。"""
    require(Path(folder) / 'Makefile')
    executable('make')
    with tempfile.TemporaryDirectory() as out:
        report = Path(out) / 'tests.xml'
        subprocess.run(['make', '-C', folder, 'test-ci', 'JUNIT_FILE=' + str(report)], check=True)
        if not report.is_file():
            raise ValueError(f'{folder} 未生成测试报告')
        root = ET.parse(report)
        cases = list(root.iter('testcase'))
        if not any(t.find('skipped') is None for t in cases) or any(
            t.tag in ('error', 'failure') for t in root.iter()
        ):
            raise ValueError(f'{folder} 缺少已执行用例或存在失败项')


def run(job, scopes):
    if job == 'B':
        swift()
    elif job == 'C':
        apple()
    elif job == 'D':
        suite('services/sync')
    elif job == 'E':
        raise Blocked('需要配对真机验收。按 docs/verification.md 记录提交、机型和结果')
    elif job == 'F':
        targets = scopes & {'services/community', 'services/inference'}
        if scopes & {'apps', 'packages/training-core'}:
            targets.add('tests/integration')
        for folder in sorted(targets or {'tests/integration'}):
            suite(folder)
    elif job == 'G':
        executable('docker')
        from .containers import verify
        verify()
    else:
        raise ValueError(f'未知检查项 {job}')
