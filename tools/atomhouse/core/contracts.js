// 仅供合成测试。真实备份和推理入口保持关闭，内存数据在本次调用结束时丢弃。
function backupModel() {
  const accounts = new Map()
  function scope(owner) {
    if (!accounts.has(owner)) accounts.set(owner, {generation: 1, allowed: false, seq: 0, sets: new Map()})
    return accounts.get(owner)
  }
  function valid(id, item) {
    if (!exact(item, ['schema', 'id', 'exercise', 'finishedAt', 'reps'])) return false
    if (item.schema !== 1 || item.id !== id || item.exercise !== 'bodyweight-squat' ||
        !Number.isInteger(item.reps) || item.reps < 1 || item.reps > 999) return false
    if (typeof item.finishedAt !== 'string' ||
        !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$/.test(item.finishedAt)) return false
    const time = Date.parse(item.finishedAt)
    return Number.isFinite(time) && new Date(time).toISOString() === item.finishedAt.replace('Z', '.000Z')
  }
  return function apply(owner, op, generation, id, item, condition) {
    if (!owner) return {code: 401}
    const a = scope(owner)
    if (generation !== a.generation) return {code: 409}
    if (op === 'allow') {
      a.allowed = true
      return {code: 204}
    }
    if (op === 'erase') {
      a.allowed = false
      a.generation++
      a.sets.clear()
      return {code: 202, generation: a.generation}
    }
    if (!a.allowed) return {code: 403}
    if (op === 'list') return {code: 200, items: Array.from(a.sets.values()).sort((x,y) => x.seq - y.seq)}
    if (typeof id !== 'string' || !/^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(id)) return {code: 400}
    const key = id.toLowerCase()
    const previous = a.sets.get(key)
    if (op === 'delete') {
      if (!previous || !previous.deleted) a.sets.set(key, {id, deleted: true, seq: ++a.seq})
      return {code: 204}
    }
    if (previous && previous.deleted) return {code: 410}
    if (op === 'get') return previous ? {code: 200, record: previous} : {code: 404}
    if (op !== 'put' || !valid(id, item)) return {code: 400}
    if (!condition) return {code: 428}
    if ((previous ? previous.etag : '*') !== condition) return {code: 412}
    const seq = ++a.seq
    const etag = '"' + generation + '-' + seq + '"'
    a.sets.set(key, {id, seq, etag, item: Object.assign({}, item)})
    return {code: previous ? 200 : 201, etag}
  }
}

// 假供应商只接受合成标记，计时与额度由测试夹具控制。
function simulateTask(task, quota, provider) {
  const fallback = {status: 'manual'}
  if (!exact(task, ['kind', 'consent', 'confirmed', 'fixture']) ||
      !['vision', 'text'].includes(task.kind) || task.consent !== true ||
      task.confirmed !== true || task.fixture !== 'synthetic') return fallback
  const limit = task.kind === 'vision' ? 10000 : 4500
  let elapsed = 0
  for (let attempt = 0; attempt < 2; attempt++) {
    if (quota.remaining <= 0 || task.consent !== true) return fallback
    quota.remaining--
    let result
    try { result = provider(attempt) } catch (_) { return fallback }
    if (!result || !Number.isFinite(result.ms) || result.ms < 0) return fallback
    elapsed += result.ms
    if (elapsed >= limit || !task.consent || result.cancelled) return fallback
    if (result.code === 400 && result.reason === 'unsupported_format' && attempt === 0) continue
    if (result.code !== 200 || !exact(result.draft, ['exercise']) ||
        result.draft.exercise !== 'bodyweight-squat') return fallback
    return {status: 'draft', exercise: result.draft.exercise}
  }
  return fallback
}

function alerts(samples) {
  const windows = ['5m', '30m', '1h', '6h', '3d', '30d']
  if (!samples || !windows.every(k => {
    const s = samples[k]
    return s && Number.isSafeInteger(s.total) && s.total > 0 &&
      Number.isSafeInteger(s.failed) && s.failed >= 0 && s.failed <= s.total
  })) return {status: 'unknown'}
  function burn(k) { return 1000 * samples[k].failed / samples[k].total }
  const remaining = Math.floor(samples['30d'].total / 1000) - samples['30d'].failed
  const page = (burn('1h') >= 14.4 && burn('5m') >= 14.4) ||
    (burn('6h') >= 6 && burn('30m') >= 6)
  const ticket = burn('3d') >= 1 && burn('6h') >= 1
  return {remaining, freeze: remaining <= 0, lowSample: samples['5m'].total < 100,
    status: page ? 'page' : ticket ? 'ticket' : 'observe'}
}
