// 纯业务逻辑。测试环境以虚构成员编号替代公开身份。
const quiz = __QUIZ__
function initial() {
  return {version: 0, members: [], posts: [], tickets: [], receipts: []}
}
function active(state, n) {
  return state.members.find(m => m.n === n && !m.closed)
}
function connected(state, viewer, author) {
  const other = active(state, author)
  return other && !viewer.blocks.includes(author) && !other.blocks.includes(viewer.n)
}
function visible(state, viewer, post) {
  return post && post.status === 'approved' && connected(state, viewer, post.by) &&
    (post.scope === 'public' || (viewer.team && active(state, post.by).team))
}
function canInteract(state, user, post, author) {
  return connected(state, user, author) && (post.scope === 'public' || active(state, author).team)
}
function toggle(list, item, enabled) {
  const clean = list.filter(x => x !== item)
  return enabled ? clean.concat(item) : clean
}
function removePost(post) {
  post.status = 'withdrawn'
  post.text = null
  post.likes = []
  post.comments = []
}
function todays(day) {
  const index = Math.floor(Date.parse(day + 'T00:00:00Z') / 86400000) % 8
  return quiz.slice(index * 3, index * 3 + 3)
}
function command(state, user, data, day) {
  if (user.closed) return 'closed'
  const action = data.action
  const post = state.posts.find(p => p.id === data.target)
  if (action === 'enroll') {
    user.enrolled = true
    return 'active'
  }
  if (!user.enrolled) return 'enrollment_required'
  if (action === 'close') {
    user.closed = true
    user.team = false
    user.blocks = []
    user.answers = []
    user.checkins = []
    for (const p of state.posts) {
      if (p.by === user.n) removePost(p)
      p.likes = toggle(p.likes, user.n, false)
      p.comments = p.comments.filter(c => c.by !== user.n)
    }
    return 'closed'
  }
  if (action === 'leave') {
    user.team = false
    return 'left'
  }
  if (action === 'block') {
    if (user.n === data.member || !active(state, data.member)) return 'not_found'
    user.blocks = toggle(user.blocks, data.member, data.enabled)
    return 'updated'
  }
  if (action === 'checkin') {
    user.checkins = toggle(user.checkins, day, true)
    return 'checked_in'
  }
  if (action === 'answer') {
    const question = todays(day).find(q => q.id === data.question)
    if (!question) return 'invalid_question'
    if (user.answers.some(a => a.day === day && a.id === question.id)) return 'already_answered'
    const correct = question.options[data.answer] === question.answer
    user.answers.push({day, id: question.id, correct})
    return correct ? 'correct' : 'incorrect'
  }
  if (action === 'post') {
    if (data.scope === 'team' && !user.team) return 'not_member'
    state.posts.push({by: user.n, id: state.posts.length + 1, scope: data.scope,
      text: data.text, status: 'pending', comments: [], likes: []})
    return 'pending'
  }
  if (action === 'withdraw') {
    if (!post || post.by !== user.n) return 'not_found'
    removePost(post)
    return 'withdrawn'
  }
  if (action === 'appeal') {
    if (!post || post.by !== user.n || post.status !== 'rejected') return 'not_found'
    state.tickets.push({by: user.n, target: post.id, reason: 'appeal', open: true})
    return 'filed'
  }
  if (!visible(state, user, post)) return 'not_found'
  if (action === 'like') {
    post.likes = toggle(post.likes, user.n, data.enabled)
    return 'updated'
  }
  if (action === 'comment') {
    post.comments.push({by: user.n, text: data.text, status: 'pending'})
    return 'pending'
  }
  if (action === 'report') {
    state.tickets.push({by: user.n, target: post.id, reason: data.reason, open: true})
    return 'filed'
  }
  return 'invalid_command'
}

function consume(state, owner, id, raw, day) {
  if (!validId(id) || typeof owner !== 'string' || !/^[A-Za-z0-9_-]{1,64}$/.test(owner) ||
      typeof raw !== 'string' || raw.length > 512) return 'invalid_request'
  let data
  try { data = normalize(JSON.parse(raw)) } catch (_) { return 'invalid_request' }
  if (!data) return 'invalid_command'
  const payload = JSON.stringify(data)
  let user = state.members.find(m => m.owner === owner)
  const prior = user && state.receipts.find(r => r.by === user.n && r.id === id)
  if (prior) return prior.payload === payload ? prior.status : 'operation_mismatch'
  if (state.receipts.length >= 200 || (!user && state.members.length >= 20)) return 'capacity'
  if (!user) {
    user = {owner, n: state.members.length + 1, enrolled: false, closed: false, team: false,
      blocks: [], answers: [], checkins: []}
    state.members.push(user)
  }
  const status = command(state, user, data, day)
  state.receipts.push({by: user.n, id, payload, status})
  return status
}

function moderate(state, input) {
  if (exact(input, ['action', 'member', 'enabled']) && input.action === 'team' &&
      typeof input.enabled === 'boolean') {
    const member = active(state, input.member)
    if (!member || !member.enrolled) return false
    member.team = input.enabled
    return true
  }
  if (exact(input, ['action', 'ticket']) && input.action === 'resolve' &&
      Number.isInteger(input.ticket) && input.ticket >= 1 && state.tickets[input.ticket - 1]) {
    state.tickets[input.ticket - 1].open = false
    return true
  }
  if (!exact(input, ['action', 'target', 'comment', 'approve']) || input.action !== 'review' ||
      !Number.isInteger(input.comment) || input.comment < 0 || typeof input.approve !== 'boolean') return false
  const post = state.posts.find(p => p.id === input.target)
  if (!post || post.status === 'withdrawn' || (input.comment && post.status !== 'approved')) return false
  const subject = input.comment ? post.comments[input.comment - 1] : post
  if (!subject || !active(state, subject.by)) return false
  subject.status = input.approve ? 'approved' : 'rejected'
  return true
}

function project(state, user, day) {
  const base = {version: state.version, day, status: user.closed ? 'closed' : user.enrolled ? 'active' : 'inactive'}
  if (user.closed) return base
  const receipts = state.receipts.filter(r => r.by === user.n).map(r => ({id: r.id, status: r.status}))
  if (!user.enrolled) return Object.assign(base, {receipts})
  const feed = state.posts.filter(p => visible(state, user, p)).map(p => ({
    id: p.id, by: p.by, text: p.text, scope: p.scope,
    likes: p.likes.filter(n => canInteract(state, user, p, n)).length,
    comments: p.comments.filter(c => c.status === 'approved' && canInteract(state, user, p, c.by))
      .map(c => ({by: c.by, text: c.text}))
  }))
  return Object.assign(base, {
    member: user.n, team: user.team, feed, receipts,
    mine: state.posts.filter(p => p.by === user.n).map(p => ({id: p.id, status: p.status})),
    quiz: todays(day).map(q => ({id: q.id, prompt: q.prompt, options: q.options})),
    xp: 15 * user.answers.filter(a => a.correct).length, checkins: user.checkins.length
  })
}
