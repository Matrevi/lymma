// 仅管理端人工串行处理。journal 表不授权给参与者。唯一版本用于检测同时提交。
function loadState() {
  const latest = rows('SELECT version, snapshot FROM journal ORDER BY version DESC LIMIT 1')
  if (!latest.length) return initial()
  const state = JSON.parse(latest[0][1])
  if (state.version !== latest[0][0]) throw Error('state_corrupt')
  return state
}
function refresh(state, day) {
  const prior = rows('SELECT owner_id FROM results LIMIT 21').map(row => row[0])
  if (prior.length > 20) throw Error('capacity')
  for (const member of state.members) {
    const snapshot = JSON.stringify(project(state, member, day))
    if (prior.includes(member.owner)) {
      atomhouse.update('results', {owner_id: member.owner}, {snapshot})
    } else {
      atomhouse.insert('results', {owner_id: member.owner, snapshot})
    }
  }
}
function handler(req) {
  if (!principal()) return response({error: 'identity_required'})
  const input = req.body
  const day = new Date().toISOString().slice(0, 10)
  let state
  try {
    state = loadState()
  } catch (_) {
    return response({error: 'administration_unavailable'})
  }
  if (exact(input, ['action']) && input.action === 'health') {
    return response({version: state.version, actors: state.members.length,
      operations: state.receipts.length, open_tickets: state.tickets.filter(t => t.open).length})
  }
  if (exact(input, ['action']) && input.action === 'queue') {
    return response({posts: state.posts.filter(p => p.status !== 'withdrawn').map(p => ({
      id: p.id, status: p.status, text: p.text, comments: p.comments
    })), tickets: state.tickets})
  }
  let status = 'refreshed'
  let change = false
  try {
    if (exact(input, ['action', 'operation_id']) && input.action === 'process' && validId(input.operation_id)) {
      const found = rows("SELECT owner_id, payload FROM requests WHERE operation_id = '" +
        input.operation_id + "' LIMIT 2")
      if (found.length !== 1) return response({error: 'ambiguous_or_missing'})
      const previous = state.receipts.length
      status = consume(state, found[0][0], input.operation_id, found[0][1], day)
      change = state.receipts.length !== previous
    } else if (!(exact(input, ['action']) && input.action === 'rebuild')) {
      if (!moderate(state, input)) return response({error: 'invalid_review'})
      change = true
      status = 'reviewed'
    }
    if (change) {
      state.version++
      const snapshot = JSON.stringify(state)
      if (state.version > 500 || snapshot.length > 100000) return response({error: 'capacity'})
      atomhouse.insert('journal', {version: state.version, snapshot})
    }
    refresh(state, day)
    return response({status, version: state.version})
  } catch (_) {
    return response({error: 'reconcile_required'})
  }
}
