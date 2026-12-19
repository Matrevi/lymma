"""合成训练同步的离线回归，禁止在此连接线上工作区。"""
import json
import shutil
import subprocess
import unittest
from unittest.mock import patch

from tools.atomhouse import core_release as release


class TrainingTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which('node'), '需要 Node')
    def test_sync(self):
        source = release.build()[1]['training']
        program = source + """
const assert = require('node:assert/strict')
let actor = null, data = [], fail = false
const atomhouse = {
  caller: () => actor ? {id:actor} : {},
  query(sql) {
    assert.ok(sql.includes("owner_id = '" + actor + "'"))
    return {rows:data.filter(x=>x.owner_id===actor).sort((a,b)=>b.seq-a.seq)
        .slice(0,3).map(x=>[x.seq,x.part,x.snapshot])}
  },
  insertMany(name, batch) {
    assert.equal(name,'training_log')
    assert.equal(batch.length,3)
    assert.ok(batch.every(x=>x.owner_id===actor))
    if (fail || data.some(x=>x.owner_id===actor && x.seq===batch[0].seq)) throw Error()
    data.push(...batch)
  }
}
const run='qa-0011223344556677'
const id='00000000-0000-4000-8000-000000000001'
const item={id,schema:1,reps:8,exercise:'bodyweight-squat',finishedAt:'2026-01-01T00:00:00Z'}
const send=body=>handler({body})
const write=(action,n,extra={})=>({action,run,generation:1,operation_id:'sample-0'+n,...extra})
const put=write('put',1,{item,condition:'*'})
const list={action:'list',generation:1}
assert.equal(send(list).code,401)
actor='a'
assert.equal(send({...put,owner_id:'b'}).code,400)
assert.equal(send(put).code,403)
assert.equal(send(write('allow',0)).code,200)
assert.equal(send({...put,item:{...item,extra:1}}).code,400)
assert.equal(send({...put,item:{...item,finishedAt:'2026-01-01T00:00:01Z'}}).code,400)
assert.equal(send({...put,item:{...item,reps:0}}).code,400)
fail=true
assert.equal(send(put).code,503)
fail=false
assert.equal(send(put).code,201)
assert.equal(send(put).replayed,true)
assert.equal(send({...put,item:{...item,reps:9}}).code,409)
assert.equal(send({...put,operation_id:'sample-02'}).code,412)
assert.equal(send(list).items.length,1)
assert.equal(data.length,6)
actor='b'
assert.equal(send(list).code,403)
assert.equal(send(write('allow',0)).code,200)
assert.equal(send(list).items.length,0)
assert.equal(send({...put,item:{...item,reps:21}}).code,201)
actor='a'
assert.equal(send(list).items[0].item.reps,8)
const change=write('put',3,{item:{...item,reps:9},condition:send(list).items[0].etag})
assert.equal(send(change).code,200)
const remove=write('delete',4,{id,condition:send(list).items[0].etag})
assert.equal(send(remove).code,204)
assert.equal(send(remove).replayed,true)
assert.equal(send({...put,operation_id:'sample-05'}).code,410)
assert.equal(send(list).items[0].deleted,true)
assert.ok(!send(list).items[0].item)
const copy=data.find(x=>x.owner_id==='a' && x.seq===4 && x.part==='backup')
const original=copy.snapshot
copy.snapshot='{}'
assert.equal(send(list).code,503)
copy.snapshot=original
const old=data
data=data.filter(x=>x.owner_id!=='a'||x.seq!==4||x.part!=='live')
assert.equal(send(list).degraded,true)
assert.equal(send(write('erase',6)).code,503)
data=old
assert.equal(send(write('erase',6)).generation,2)
assert.equal(send(put).code,409)
assert.equal(send(list).code,409)
assert.equal(send({...list,generation:2}).code,403)
actor='b'
assert.equal(send(list).items[0].item.reps,21)
"""
        result = subprocess.run(['node', '-'], input=program, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_missing_schema_is_explicit(self):
        with patch.object(release, 'cli', return_value={'tables': []}) as cli:
            self.assertFalse(release.training_schema('check'))
            with self.assertRaises(ValueError):
                release.training_schema('verify')
            self.assertTrue(all(c.args[:2] == ('table', 'list') for c in cli.call_args_list))

    def test_wrong_table_never_recreated(self):
        with patch.object(release, 'cli', side_effect=[
                {'tables': [{'name': 'training_log'}]}, {'name': 'training_log', 'columns': [], 'primary_key': []}
        ]) as cli:
            with self.assertRaises(ValueError):
                release.training_schema('apply')
            self.assertEqual(cli.call_count, 2)


    def test_only_known_synthetic_phone_data(self):
        from tools.atomhouse import training_smoke as check
        import base64
        data = check.fixture('qa-0011223344556677')
        def log():
            return check.MARKER + base64.b64encode(json.dumps(data).encode()).decode()
        self.assertEqual(check.from_log(log()), data)
        with self.assertRaises(ValueError):
            check.from_log(log() + '\n' + log())
        data['item']['extra'] = 'unknown'
        with self.assertRaises(ValueError):
            check.from_log(log())

    def test_cleanup_rejects_unrelated_rows(self):
        from tools.atomhouse import training_smoke as check
        run = 'qa-0011223344556677'
        with patch.object(check, 'read', return_value=[['other', 1, 'live', '{}']]), \
                patch.object(check, 'cli') as cli:
            with self.assertRaises(ValueError):
                check.cleanup(run)
            cli.assert_not_called()
