"""网关进程可接受运维探测，当前构建没有供应商客户端或业务路由。"""

from runtime import operations

app = operations('inference', lambda: True, provider='disabled')
