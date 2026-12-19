"""云端发布与隔离验收的离线回归。绝不访问真实工作区。"""

import json
import shutil
import subprocess
import unittest
from unittest.mock import patch

from tools.atomhouse import core_release as release
from tools.atomhouse import core_smoke as smoke
from tools.atomhouse import deploy


class CloudTests(unittest.TestCase):
    def test_consistent_build(self):
        version, functions = release.build()
        self.assertEqual(set(functions), set(release.ENTRY))
        for name, source in functions.items():
            self.assertIn(version, source)
            self.assertNotIn('__QUIZ__', source)
            self.assertNotIn('atomhouse.http', source)
            self.assertNotIn('atomhouse.ai', source)
            if name == 'member':
                self.assertNotIn('FROM journal', source)
        for q in release.questions():
            self.assertEqual(q['options'].count(q['answer']), 1)

    def test_live_code_overrules_stale_metadata(self):
        old, current = '1' * 20, '2' * 20
        fn = dict(name='member', method='post', ai_tool=False,
                  ai_tool_description='Lymma sandbox ' + old)
        with patch.object(release, 'cli', return_value=dict(functions=[fn])), \
                patch.object(release, 'call', return_value=dict(environment='synthetic', revision=current)):
            self.assertEqual(release.inventory(), {'member': current})
        fn.update(name='knowledge', method='get', ai_tool_description='Lymma knowledge ' + old)
        with patch.object(deploy, 'cli', side_effect=[dict(functions=[fn]),
                          dict(status=200, body=dict(items=[], revision=current))]):
            self.assertEqual(deploy.live_version(), current)

    def test_schema_drift(self):
        with patch.object(release, 'cli', return_value=dict(name='results', primary_key=[], columns=[])):
            with self.assertRaises(ValueError):
                release.schema('results')

    def test_role_boundaries(self):
        rule = 'owner_id = {user_id}'
        req = dict(table_name='requests', can_read=True, can_write=True, read_filter=rule, write_filter=rule)
        result = dict(table_name='results', can_read=True, can_write=False, read_filter=rule)
        role = dict(name='participant', covers_every_table=False, tables=[req, result])
        with patch.object(release, 'cli', return_value=dict(roles=[role])):
            release.policy()
            for table, key, value in [(result, 'can_write', True), (req, 'read_filter', ''),
                                      (req, 'write_filter', ''), (role, 'covers_every_table', True)]:
                with patch.dict(table, {key: value}), self.assertRaises(ValueError):
                    release.policy()

    def test_protect_unrelated_rows(self):
        for fixtures in [
            [[['a', 'another-run', '{}']], [], []],
            [[], [], [['unrelated', '{}']]],
            [[['a', 'sample-123', '{}']], [[1, json.dumps(dict(version=1,
              receipts=[dict(id='another-run')], members=[]))]], []]
        ]:
            with patch.object(smoke, 'read', side_effect=fixtures), patch.object(smoke, 'cli') as cli:
                with self.assertRaises(ValueError):
                    smoke.clear('sample-')
                cli.assert_not_called()

    @unittest.skipUnless(shutil.which('node'), '发布机需要 Node')
    def test_cloud_contracts(self):
        _, sources = release.build()
        program = sources['selfcheck'] + """
const assert = require('node:assert/strict')
const atomhouse = {caller: () => ({id: 'test'})}
assert.deepEqual(handler({body: {action: 'run'}}).checks, ['community','backup','inference','alerts'])
assert.equal(handler({body: {action: 'run', data: 'no'}}).error, 'invalid_request')
const state = initial()
const doIt = (id, obj) => consume(state, 'actor', id, JSON.stringify(obj), '2026-01-01')
assert.equal(doIt('sample-001', {action: 'enroll'}), 'active')
assert.equal(doIt('sample-001', {action: 'checkin'}), 'operation_mismatch')
assert.equal(doIt('sample-002', {action: 'post', scope: 'public', text: texts[0]}), 'pending')
assert.equal(doIt('sample-002', {action: 'post', text: texts[0], scope: 'public'}), 'pending')
assert.equal(state.posts.length, 1)
assert.equal(doIt('sample-003', {action: 'post', scope: 'team', text: 'not approved'}), 'invalid_command')
assert.equal(moderate(state, {action: 'review', target: 1, comment: 0, approve: false}), true)
assert.equal(doIt('sample-004', {action:'appeal', target:1}), 'filed')
assert.equal(doIt('sample-005', {action:'withdraw', target:1}), 'withdrawn')
assert.equal(doIt('sample-002', {action:'post', scope:'public', text:texts[0]}), 'pending')
assert.equal(state.posts[0].status, 'withdrawn')
assert.equal(state.posts[0].text, null)
assert.equal(consume(state,'actor','sample-006','not-json','2026-01-01'), 'invalid_request')
assert.equal(consume(state,'actor','sample-007','x'.repeat(513),'2026-01-01'), 'invalid_request')
assert.equal(normalize({action:'answer', question:'quiz_d01_q1',answer:'private'}),null)
const task = {kind:'text', consent:true, confirmed:true, fixture:'synthetic'}
const late = simulateTask(task, {remaining:1}, () => {
  task.consent = false
  return {code:200,ms:10,draft:{exercise:'bodyweight-squat'}}
})
assert.equal(late.status, 'manual')
"""
        subprocess.run(['node', '-'], input=program.encode(), check=True, timeout=10)

    @unittest.skipUnless(shutil.which('node'), '发布机需要 Node')
    def test_member_fallback_and_session(self):
        _, sources = release.build()
        program = sources['member'] + """
const assert = require('node:assert/strict')
let owner = null
const atomhouse = {caller: () => ({id:owner})}
const send = body => handler({body})
assert.equal(send({action:'session'}).error, 'identity_required')
owner = 'synthetic-a'
assert.equal(send({action:'session'}).native_login, false)
assert.equal(send({action:'read'}).error, 'unavailable')
assert.equal(send({action:'infer'}).fallback, 'manual')
assert.equal(send({action:'backup'}).fallback, 'local')
assert.equal(send({action:'backup', row:123}).error, 'invalid_request')
assert.equal(send({operation_id:'sample-001',command:{action:'enroll',owner_id:'other'}}).error,
  'invalid_command')
"""
        subprocess.run(['node', '-'], input=program.encode(), check=True, timeout=10)

    def test_all_preflight_before_apply(self):
        from tools.atomhouse import release as bundle
        actions = []
        with patch.object(bundle, 'check_access'), patch.object(bundle.subprocess, 'run'), patch.object(bundle.shutil, 'which', return_value=True), \
                patch.object(bundle.deploy, 'run', side_effect=lambda a: actions.append(('content', a))), \
                patch.object(bundle.showcase, 'release', side_effect=lambda a: actions.append(('showcase', a))), \
                patch.object(bundle.network, 'release', side_effect=lambda a: actions.append(('network', a))), \
                patch.object(bundle.phone_catalogue, 'run', side_effect=lambda a: actions.append(('phone', a))), \
                patch.object(bundle.native_stage, 'verify', side_effect=lambda: actions.append(('native', 'verify'))), \
                patch.object(bundle.device_site, 'publish', side_effect=lambda a: actions.append(('site', a))), \
                patch.object(bundle.core_release, 'release', side_effect=lambda a: actions.append(('core', a))):
            bundle.run('apply')
            self.assertEqual(actions, [('content', 'check'), ('core', 'check'), ('site', 'check'),
                                       ('showcase','check'), ('native','verify'), ('phone','check'),
                                       ('network','check'), ('core', 'apply'),
                                       ('content', 'apply'), ('site', 'apply'), ('showcase','apply'),
                                       ('phone','apply'), ('network','apply')])
            actions.clear()
            with patch.object(bundle.core_release, 'release', side_effect=ValueError), \
                    self.assertRaises(ValueError):
                bundle.run('apply')
            self.assertEqual(actions, [('content', 'check')])

    @unittest.skipUnless(shutil.which('node'), '发布机需要 Node')
    def test_full_sandbox_and_repair(self):
        _, sources = release.build()
        program = sources['processor'] + """
const assert = require('node:assert/strict')
const ledger = []
const projections = new Map()
let fail = true
const atomhouse = {
  caller: () => ({id:'operator'}),
  query(sql) {
    if (sql.includes('FROM journal')) return {rows:ledger.slice(-1)}
    if (sql.includes('FROM requests')) return {rows:[['actor-0','{"action":"enroll"}']]}
    if (sql.includes('FROM results')) return {rows:Array.from(projections.keys()).map(k => [k])}
    throw Error('unexpected query')
  },
  insert(table, record) {
    if (table === 'journal') return ledger.push([record.version, record.snapshot])
    if (fail) throw Error('synthetic outage')
    projections.set(record.owner_id,record.snapshot)
  },
  update(table, pk, record) { projections.set(pk.owner_id, record.snapshot) }
}
const cmd = {body:{action:'process',operation_id:'fixture-000'}}
assert.equal(handler(cmd).error,'reconcile_required')
assert.equal(ledger.length, 1)
fail = false
assert.equal(handler({body:{action:'rebuild'}}).status, 'refreshed')
assert.equal(handler(cmd).status, 'active')
assert.equal(ledger.length, 1)
assert.equal(JSON.parse(projections.get('actor-0')).receipts.length,1)
const state = loadState()
for (let i=1; i<200; ++i) {
  const owner = 'actor-' + (i % 20)
  const action = i < 20 ? 'enroll' : 'checkin'
  const status = consume(state, owner, 'fixture-' + i, JSON.stringify({action}), '2026-01-01')
  assert.equal(status, i<20 ? 'active' : 'checked_in')
}
assert.equal(state.members.length,20)
assert.equal(state.receipts.length,200)
assert.equal(consume(state,'actor-0','fixture-201','{"action":"checkin"}','2026-01-01'),'capacity')
refresh(state,'2026-01-01')
assert.equal(projections.size,20)
for (const item of projections.values()) {
  const value = JSON.parse(item)
  assert.equal(value.checkins,1)
  assert.equal(value.receipts.length,10)
  assert.equal(item.includes('actor-'),false)
}
"""
        subprocess.run(['node', '-'], input=program.encode(), check=True, timeout=10)
