"""从宿主回环地址验证网关。重建后允许短暂的 DNS 刷新。"""

import json
import sys
import time
from http.client import HTTPConnection, HTTPException


def request(port, path, expected=200):
    conn = HTTPConnection('127.0.0.1', port, timeout=3)
    try:
        conn.request('GET', path)
        response = conn.getresponse()
        if response.status != expected:
            raise ValueError(f'{path} 期望 {expected}，实际 {response.status}')
        return response.read()
    finally:
        conn.close()


def check(port):
    deadline = time.monotonic() + 25
    while True:
        try:
            request(port, '/livez')
            for service in ('community', 'inference'):
                for path, expected in (('livez', 'alive'), ('readyz', 'ready')):
                    body = json.loads(request(port, f'/{service}/{path}'))
                    if body.get('service') != service or body.get('status') != expected:
                        raise ValueError(f'{service}/{path} 状态异常')
                if service == 'inference' and body.get('provider') != 'disabled':
                    raise ValueError('推理供应商未关闭')
            break
        except (OSError, HTTPException, ValueError):
            if time.monotonic() >= deadline:
                raise
            time.sleep(1)
    for path in ('/metrics', '/community/metrics', '/inference/metrics',
                 '/community/v1/posts', '/inference/v1/inference/plan-coach'):
        request(port, path, 404)
    print('网关探测通过，指标和业务路由未对外开放')


if __name__ == '__main__':
    check(int(sys.argv[1]))
