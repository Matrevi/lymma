// 该入口只运行内建合成夹具。禁止返回业务原文、身份和健康字段。
function expect(value, label) {
  if (!value) throw Error(label)
}

function checkCommunity() {
  const s = initial()
  const day = '2026-01-01'
  let seq = 0
  function send(actor, action, data) {
    return consume(s, actor, 'fixture-' + (++seq), JSON.stringify(Object.assign({action}, data)), day)
  }
  for (const id of ['first', 'second', 'third']) expect(send(id, 'enroll') === 'active', 'enroll')
  function read(n) { return project(s, s.members[n - 1], day) }
  const post = {scope: 'team', text: texts[0]}
  expect(send('first', 'post', post) === 'not_member', 'team')
  for (const member of [1, 2]) expect(moderate(s, {action: 'team', member, enabled: true}), 'join')
  expect(send('first', 'post', post) === 'pending' && !read(2).feed.length, 'review')
  const approve = {action: 'review', target: 1, approve: true, comment: 0}
  expect(moderate(s, approve) && read(2).feed.length === 1 && !read(3).feed.length, 'audience')
  expect(send('second', 'comment', {target: 1, text: texts[1]}) === 'pending', 'comment')
  expect(!read(1).feed[0].comments.length, 'pending')
  expect(moderate(s, Object.assign({}, approve, {comment: 1})) &&
    read(1).feed[0].comments.length === 1, 'approved')
  expect(send('second', 'report', {target: 1, reason: 'spam'}) === 'filed', 'report')
  expect(moderate(s, {action: 'resolve', ticket: 1}) && !s.tickets[0].open, 'resolve')
  send('second', 'leave')
  expect(!read(2).feed.length && !read(1).feed[0].comments.length, 'left')
  expect(send('second', 'withdraw', {target: 1}) === 'not_found', 'ownership')
  send('first', 'withdraw', {target: 1})
  expect(!moderate(s, approve) && !read(1).feed.length, 'withdrawn')
  send('first', 'checkin')
  send('first', 'checkin')
  for (const q of todays(day)) {
    const data = {question: q.id, answer: q.options.indexOf(q.answer)}
    expect(send('first', 'answer', data) === 'correct', 'answer')
    expect(send('first', 'answer', data) === 'already_answered', 'once')
  }
  expect(read(1).checkins === 1 && read(1).xp === 45 && read(2).xp === 0, 'rewards')
  expect(send('first', 'post', {scope: 'public', text: texts[1], owner: 'second'}) ===
    'invalid_command', 'unexpected_field')
  send('first', 'close', {confirm: 'close-sandbox-account'})
  expect(send('first', 'enroll') === 'closed' && !read(1).feed, 'closed')
}

function checkBackup() {
  const sync = backupModel()
  const id = '00000000-0000-4000-8000-000000000001'
  const row = {schema: 1, id, exercise: 'bodyweight-squat', finishedAt: '2026-01-01T00:00:00Z', reps: 7}
  function put(item, tag) { return sync('a', 'put', 1, id, item, tag) }
  expect(put(row, '*').code === 403, 'consent')
  sync('a', 'allow', 1)
  sync('b', 'allow', 1)
  expect(put(Object.assign({}, row, {other: 1}), '*').code === 400, 'fields')
  expect(put(row).code === 428, 'condition')
  const first = put(row, '*')
  expect(first.code === 201 && sync('b', 'get', 1, id).code === 404, 'owner')
  expect(put(row, '*').code === 412, 'conflict')
  expect(put(Object.assign({}, row, {reps: 8}), first.etag).code === 200, 'edit')
  expect(put(row, first.etag).code === 412, 'stale')
  sync('a', 'delete', 1, id)
  sync('a', 'delete', 1, id)
  expect(put(row, '*').code === 410 && !sync('a', 'list', 1).items[0].item, 'deleted')
  sync('a', 'erase', 1)
  sync('a', 'allow', 2)
  expect(put(row, '*').code === 409 && !sync('a', 'list', 2).items.length, 'generation')
}

function checkInference() {
  const task = {kind: 'text', consent: false, confirmed: true, fixture: 'synthetic'}
  let calls = 0
  function run(results, remaining) {
    calls = 0
    return simulateTask(task, {remaining}, n => { calls++; return results[n] }).status
  }
  const ok = {code: 200, ms: 800, draft: {exercise: 'bodyweight-squat'}}
  const retry = {code: 400, reason: 'unsupported_format', ms: 200}
  expect(run([ok], 1) === 'manual' && calls === 0, 'authorization')
  task.consent = true
  expect(run([ok], 0) === 'manual' && calls === 0, 'budget')
  expect(run([retry, ok], 2) === 'draft' && calls === 2, 'retry')
  expect(run([{code: 400, ms: 10}, ok], 2) === 'manual' && calls === 1, 'reject')
  expect(run([retry, Object.assign({}, ok, {ms: 4400})], 2) === 'manual', 'timeout')
  expect(run([Object.assign({}, ok, {cancelled: true})], 1) === 'manual', 'cancel')
  expect(run([{code: 200, ms: 10, draft: {exercise: 'unknown'}}], 1) === 'manual', 'schema')
}

function checkAlerts() {
  const data = {}
  for (const k of ['5m','30m','1h','6h','3d']) data[k] = {total: 1000, failed: 0}
  expect(alerts(data).status === 'unknown', 'missing')
  data['30d'] = {total: 100000, failed: 70}
  expect(alerts(data).remaining === 30, 'budget')
  data['5m'].failed = 15
  expect(alerts(data).status === 'observe', 'short')
  data['1h'].failed = 15
  expect(alerts(data).status === 'page', 'both')
  data['30d'].failed = 100
  expect(alerts(data).freeze, 'freeze')
}

function handler(req) {
  if (!principal() || !exact(req.body, ['action']) || req.body.action !== 'run') {
    return response({error: 'invalid_request'})
  }
  checkCommunity()
  checkBackup()
  checkInference()
  checkAlerts()
  return response({checks: ['community', 'backup', 'inference', 'alerts']})
}
