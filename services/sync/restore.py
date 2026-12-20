"""仅用于独立恢复演练的双副本和提交标记模型，不接收线上请求。"""
import hashlib
import json


class Refused(Exception):
    pass


class Recovery:
    def __init__(self, log, owner):
        self.log, self.owner = log, owner

    def _restore(self):
        if not self.log:
            return dict(items={}, deleted=[], allowed=False), False
        if any(row['owner'] != self.owner for row in self.log):
            raise Refused('账号不匹配')
        last = max(row['seq'] for row in self.log)
        rows = [row for row in self.log if row['seq'] == last]
        parts = {row['part']: row['snapshot'] for row in rows}
        if len(parts) != len(rows) or 'fence' not in parts:
            raise Refused('缺少唯一提交标记')
        copies = [parts[name] for name in ('primary', 'replica') if name in parts]
        if not copies or any(hashlib.sha256(v.encode()).hexdigest() != parts['fence'] for v in copies):
            raise Refused('副本不一致')
        return json.loads(copies[0]), len(copies) != 2

    def read(self):
        state, _ = self._restore()
        if not state['allowed']:
            raise Refused('未授权')
        return state['items']

    def write(self, seq, action, key=None, value=None):
        state, degraded = self._restore()
        if degraded:
            raise Refused('降级只读')
        command = [seq, action, key, value]
        if command == state.get('last'):
            return 'replayed'
        if seq <= state.get('last', [0])[0]:
            raise Refused('旧版本')
        if action == 'allow':
            state['allowed'] = True
        elif not state['allowed'] or key in state['deleted']:
            raise Refused('已撤销或删除')
        elif action == 'put':
            state['items'][key] = value
        elif action == 'delete':
            del state['items'][key]
            state['deleted'].append(key)
        elif action == 'erase':
            state = dict(items={}, deleted=[], allowed=False)
        else:
            raise Refused('未知操作')
        state['last'] = command
        body = json.dumps(state, sort_keys=True)
        for part in ('primary', 'replica', 'fence'):
            snapshot = hashlib.sha256(body.encode()).hexdigest() if part == 'fence' else body
            self.log.append(dict(owner=self.owner, seq=seq, part=part, snapshot=snapshot))
