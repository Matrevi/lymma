// 仅允许隔离演练。身份来自平台，绝不从请求体或设备标识推导。
function trainingID(id) {
  return typeof id === 'string' && /^00000000-0000-4000-8000-[0-9a-f]{12}$/.test(id)
}

function trainingRecord(v) {
  return exact(v, ['schema','id','exercise','finishedAt','reps']) &&
    v.schema === 1 && trainingID(v.id) && v.exercise === 'bodyweight-squat' &&
    v.finishedAt === '2026-01-01T00:00:00Z' && Number.isInteger(v.reps) && v.reps > 0 && v.reps < 1000
}

function trainingCommand(b) {
  const fields = ['action','generation','operation_id','run']
  if (!b || !validId(b.operation_id) || typeof b.run !== 'string' || !/^qa-[0-9a-f]{16}$/.test(b.run) ||
      !Number.isSafeInteger(b.generation) || b.generation < 1) return false
  if (b.action === 'phase') return exact(b, fields.concat(['step','reps'])) &&
    Number.isInteger(b.step) && b.step >= 1 && b.step <= 3 && b.reps === (b.step - 1) * 4
  if (b.action === 'allow' || b.action === 'erase') return exact(b, fields)
  if (!['put','delete'].includes(b.action) || typeof b.condition !== 'string' ||
      !/^(\*|"[1-9][0-9]*-[1-9][0-9]*")$/.test(b.condition) || b.condition.length > 32) return false
  if (b.action === 'delete') return exact(b, fields.concat(['id','condition'])) && trainingID(b.id)
  return exact(b, fields.concat(['item','condition'])) && trainingRecord(b.item)
}

function loadTraining(owner) {
  // principal 已将平台 ID 限定为字母、数字、横线和下划线。
  const recent = rows("SELECT seq, part, snapshot FROM training_log WHERE owner_id = '" +
    owner + "' ORDER BY seq DESC LIMIT 3")
  if (!recent.length) return {state: {seq:0,generation:1,allowed:false,run:null,items:[],receipts:[]}, degraded:false}
  const seq = recent[0][0]
  const parts = new Map(recent.filter(r => r[0] === seq).map(r => [r[1],r[2]]))
  const live = parts.get('live'), backup = parts.get('backup')
  if (!parts.has('fence') || (!live && !backup) || (live && backup && live !== backup)) throw Error()
  const state = JSON.parse(live || backup)
  if (state.seq !== seq || !Number.isSafeInteger(seq) || seq < 1 ||
      !Number.isSafeInteger(state.generation) || state.generation < 1 ||
      (state.step !== undefined && (![1,2,3].includes(state.step) || !state.allowed)) ||
      typeof state.allowed !== 'boolean' || !Array.isArray(state.receipts) ||
      !Array.isArray(state.items) || !state.items.every(r => trainingID(r.id) &&
        (r.deleted === true ? !r.item : trainingRecord(r.item) && r.item.id === r.id)) ||
      parts.get('fence') !== JSON.stringify([state.run,seq,state.generation,state.allowed])) throw Error()
  return {state, degraded:!live || !backup}
}

function commitTraining(owner, s) {
  const data = JSON.stringify(s)
  if (data.length > 100000) throw Error()
  const fence = JSON.stringify([s.run,s.seq,s.generation,s.allowed])
  // 同一事务，主键冲突时不能覆盖其他请求。同库恢复副本不代替独立灾备。
  atomhouse.insertMany('training_log', ['fence','live','backup'].map(part => ({
    owner_id:owner, seq:s.seq, part, snapshot:part === 'fence' ? fence : data
  })))
}

function handler(req) {
  const owner = principal()
  if (!owner) return response({code:401,error:'identity_required'})
  const b = req.body
  const session = exact(b,['action']) && b.action === 'session'
  const list = exact(b,['action','generation']) && b.action === 'list'
  if (!session && !list && !trainingCommand(b)) return response({code:400,error:'invalid_request'})
  try {
    const {state:s,degraded} = loadTraining(owner)
    if (session) return response({code:200, authenticated:true, native_login:false,
      generation:s.generation, version:s.seq, allowed:s.allowed, degraded})
    if (b.generation !== s.generation) return response({code:409,error:'generation_changed'})
    if (list) return s.allowed ? response({code:200,items:s.items,version:s.seq,generation:s.generation,degraded,step:s.step || 0})
      : response({code:403,error:'consent_required'})
    if (degraded) return response({code:503,error:'repair_required'})
    if (s.run && b.run !== s.run) return response({code:409,error:'run_mismatch'})
    const id = b.action === 'put' ? b.item.id : b.id
    // 其余字段为固定常量，规范化后不依赖 JSON 对象键顺序。
    const signature = JSON.stringify([b.action,id,b.condition,b.item && b.item.reps])
    const fingerprint = b.action === 'phase' ? JSON.stringify([b.action,b.step,b.reps]) : signature
    const prior = s.receipts.find(r => r.op === b.operation_id)
    if (prior) return prior.signature === fingerprint ? response({...prior.reply,replayed:true})
      : response({code:409,error:'operation_mismatch'})
    if (s.seq >= 127 && b.action !== 'erase') return response({code:507,error:'capacity'})
    if (!s.allowed && b.action !== 'allow') return response({code:403,error:'consent_required'})
    s.run = b.run
    const seq = s.seq + 1
    const reply = {code:200,version:seq,generation:s.generation}
    if (b.action === 'allow') {
      s.allowed = true
    } else if (b.action === 'phase') {
      if (s.items.length || b.step !== (s.step || 0) + 1) return response({code:409,error:'phase_order'})
      reply.step = s.step = b.step
    } else if (b.action === 'erase') {
      delete s.step
      s.items = []
      s.receipts = []
      s.allowed = false
      reply.generation = ++s.generation
      reply.code = 202
    } else {
      if (s.step && s.step !== 3) return response({code:409,error:'in_progress'})
      if (s.step && (id !== '00000000-0000-4000-8000-000000000001' ||
          (b.action === 'put' && b.item.reps !== 8))) return response({code:400,error:'fixture_mismatch'})
      const index = s.items.findIndex(r => r.id === id)
      const old = s.items[index]
      if (old && old.deleted) return response({code:b.action === 'delete' ? 204 : 410,version:s.seq,generation:s.generation})
      if ((old ? old.etag : '*') !== b.condition) return response({code:412,error:'conflict'})
      const entry = {id,seq,etag:'"' + s.generation + '-' + seq + '"'}
      if (b.action === 'put') {
        entry.item = b.item
        reply.code = old ? 200 : 201
      } else {
        entry.deleted = true
        reply.code = 204
      }
      reply.etag = entry.etag
      if (index === -1) s.items.push(entry)
      else s.items[index] = entry
    }
    s.seq = seq
    if (b.action !== 'erase') s.receipts.push({op:b.operation_id,signature:fingerprint,reply})
    commitTraining(owner,s)
    return response(reply)
  } catch (_) {
    return response({code:503,error:'retry_or_reconcile'})
  }
}
