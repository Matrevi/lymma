function handler(req) {
  const id = principal()
  if (!id) return response({error: 'identity_required'})
  const body = req.body
  if (exact(body, ['action'])) {
    if (body.action === 'session') return response({authenticated: true, native_login: false})
    if (body.action === 'backup' || body.action === 'infer') {
      return response({error: 'disabled', fallback: body.action === 'backup' ? 'local' : 'manual'})
    }
  }
  try {
    if (exact(body, ['action']) && body.action === 'read') {
      const found = rows("SELECT snapshot FROM results WHERE owner_id = '" + id + "' LIMIT 2")
      if (found.length > 1) throw Error('ambiguous')
      return response({view: found.length ? JSON.parse(found[0][0]) : null})
    }
    if (!exact(body, ['operation_id', 'command']) || !validId(body.operation_id)) {
      return response({error: 'invalid_request'})
    }
    const command = normalize(body.command)
    if (!command) return response({error: 'invalid_command'})
    const payload = JSON.stringify(command)
    const prior = rows("SELECT payload FROM requests WHERE owner_id = '" + id +
      "' AND operation_id = '" + body.operation_id + "' LIMIT 1")
    if (prior.length) {
      return response(prior[0][0] === payload ? {status: 'received'} : {error: 'operation_mismatch'})
    }
    atomhouse.insert('requests', {owner_id: id, operation_id: body.operation_id, payload})
    return response({status: 'received'})
  } catch (_) {
    return response({error: 'unavailable'})
  }
}
