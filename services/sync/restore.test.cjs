// 用实际函数和合成存储执行恢复契约。只在内存中改动本轮样本。
const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const vm = require('node:vm')
const source = ['common', 'training'].map(name =>
  fs.readFileSync(path.join(__dirname, '../../tools/atomhouse/core', name + '.js'), 'utf8')
).join('\n')
const run = 'qa-0123456789abcdef'
const item = { id:'00000000-0000-4000-8000-000000000001', schema:1, exercise:'bodyweight-squat',
  finishedAt:'2026-01-01T00:00:00Z', reps:8 }

function restart(log, id='user-a') {
  const atomhouse = {
    caller: () => ({id}),
    query(sql) {
      assert.ok(sql.includes("owner_id = '" + id + "'"))
      return {rows: log.filter(r=>r.owner_id===id).sort((a,b)=>b.seq-a.seq).slice(0,3)
                       .map(r=>[r.seq, r.part, r.snapshot])}
    },
    insertMany(table,batch) {
      assert.equal(table,'training_log')
      assert.ok(batch.length===3 && batch.every(r=>r.owner_id===id))
      log.push(...batch)
    }
  }
  const handler = vm.runInNewContext(source + '\nhandler', {atomhouse}, {timeout:1000})
  return (action, n, values={}) => handler({body:n ?
    {action, generation:1, run, operation_id:'operation-'+n, ...values} : {action:'list', generation:1}})
}

function saved() {
  const log = []
  const send = restart(log)
  assert.equal(send('allow',1).code,200)
  assert.equal(send('put',2,{item,condition:'*'}).code,201)
  return log
}

test('重建实例后恢复，其他账号不能读到这条摘要',()=>{
  const log = saved()
  assert.equal(restart(log)().items[0].item.reps,8)
  assert.equal(restart(log,'user-b')().code,403)
  assert.equal(restart(log)('put',2,{item,condition:'*'}).replayed,true)
  assert.equal(log.length,6)
})

test('最新主副本丢失只允许降级读，禁止继续写',()=>{
  const log = saved().filter(r=>r.seq!==2 || r.part!=='live')
  const send = restart(log)
  assert.equal(send().degraded,true)
  assert.equal(send().items[0].item.reps,8)
  assert.equal(send('allow',3).code,503)
})

test('副本冲突或提交标记丢失时拒绝恢复，不能回退到旧状态',()=>{
  const log = saved()
  log.find(r=>r.seq===2 && r.part==='backup').snapshot='{}'
  assert.equal(restart(log)().code,503)
  assert.equal(restart(saved().filter(r=>r.seq!==2 || r.part!=='fence'))().code,503)
})

test('删除及清除后拒绝积压的写入',()=>{
  const log = saved()
  const send = restart(log)
  const condition = send().items[0].etag
  assert.equal(send('delete',3,{id:item.id,condition}).code,204)
  assert.equal(restart(log)('put',4,{item,condition:'*'}).code,410)
  assert.equal(send('erase',5).code,202)
  assert.equal(restart(log)('put',6,{item,condition:'*'}).code,409)
  assert.equal(restart(log)().code,409)
})
