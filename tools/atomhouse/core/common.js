// 预发布只允许预设内容。管理端也执行相同校验，不能信任客户端或请求表。
const texts = ['完成了今天的训练', '一起坚持', '谢谢分享']
const actions = {
  enroll: [], post: ['scope', 'text'], withdraw: ['target'], comment: ['target', 'text'],
  like: ['target', 'enabled'], report: ['target', 'reason'], appeal: ['target'],
  block: ['member', 'enabled'], checkin: [], answer: ['question', 'answer'],
  leave: [], close: ['confirm']
}

function exact(obj, fields) {
  return obj && typeof obj === 'object' && !Array.isArray(obj) &&
    Object.keys(obj).length === fields.length &&
    fields.every(key => Object.prototype.hasOwnProperty.call(obj, key))
}

function validId(value) {
  return typeof value === 'string' && /^[a-z0-9][a-z0-9-]{7,63}$/.test(value)
}

function normalize(input) {
  if (!input || !Object.prototype.hasOwnProperty.call(actions, input.action)) return null
  const keys = ['action'].concat(actions[input.action])
  if (typeof input.action !== 'string' || !exact(input, keys)) return null
  const data = {}
  for (const key of keys) {
    const value = input[key]
    if (key === 'text' && !texts.includes(value)) return null
    if (key === 'scope' && !['public', 'team'].includes(value)) return null
    if (key === 'reason' && !['abuse', 'spam', 'privacy'].includes(value)) return null
    if (key === 'confirm' && value !== 'close-sandbox-account') return null
    if (key === 'enabled' && typeof value !== 'boolean') return null
    if (key === 'member' && !(Number.isInteger(value) && value > 0 && value <= 20)) return null
    if (key === 'target' && !(Number.isInteger(value) && value > 0 && value <= 200)) return null
    if (key === 'question' && !(typeof value === 'string' && /^quiz_d0[1-8]_q[1-3]$/.test(value))) return null
    if (key === 'answer' && !(Number.isInteger(value) && value >= 0 && value <= 2)) return null
    data[key] = value
  }
  return data
}

function principal() {
  const id = (atomhouse.caller() || {}).id
  return typeof id === 'string' && /^[a-zA-Z0-9_-]{1,64}$/.test(id) ? id : null
}

function rows(sql) {
  const data = atomhouse.query(sql)
  if (!Array.isArray(data.rows) || data.truncated) throw Error('incomplete')
  return data.rows
}

function response(value) {
  return Object.assign({revision: '__REVISION__', environment: 'synthetic'}, value)
}
