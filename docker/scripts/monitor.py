"""从开发面板验证匿名只读访问、预置仪表盘和两路合成指标。"""

import json
import sys
import time
from http.client import HTTPException

from probes import request


def check(port):
    deadline = time.monotonic() + 75
    while True:
        try:
            health = json.loads(request(port, '/api/health'))
            if health.get('database') != 'ok':
                raise ValueError('Grafana 内部存储未就绪')
            request(port, '/api/dashboards/uid/lymma-services')
            for metric in ('up', 'lymma_service_ready'):
                path = '/api/datasources/proxy/uid/lymma/api/v1/query?query=' + metric
                rows = json.loads(request(port, path))['data']['result']
                samples = {r['metric']['instance']: r['value'][1] for r in rows
                           if r['metric'].get('job') == 'lymma'}
                if samples != {'community:8000': '1', 'inference:8000': '1'}:
                    raise ValueError(f'{metric} 两路指标未全部就绪')
            print('Grafana 面板与两个 Prometheus 采集目标验证通过')
            return
        except (OSError, HTTPException, KeyError, ValueError):
            if time.monotonic() >= deadline:
                raise
            time.sleep(3)


if __name__ == '__main__':
    check(int(sys.argv[1]))
