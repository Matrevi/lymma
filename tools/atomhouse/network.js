// 只向共享社交引擎传递经过核验的调用者和固定房间。
const revision = '__REVISION__'
function social(request) {
__ENGINE__
  return handler(request)
}
function fields(obj, names) {
  return obj && typeof obj === 'object' && !Array.isArray(obj) &&
    Object.keys(obj).length === names.length && names.every(k=>Object.prototype.hasOwnProperty.call(obj,k))
}
function query(sql) {
  const data = atomhouse.query(sql)
  if (data.truncated || !Array.isArray(data.rows)) throw Error()
  return data.rows
}
function replay(b, me) {
  const save = b.action === 'save'
  const keys = ['action','ifMember','ifRevision','run']
  if (save) keys.push('consent','counts')
  if (!fields(b,keys) || typeof b.run !== 'string' || !/^qa-[0-9a-f]{16}$/.test(b.run) ||
      (save && (b.consent !== true || JSON.stringify(b.counts) !== '[0,4,8]'))) return {error:'invalid'}
  const rows = query("SELECT counts FROM replays WHERE owner_id='"+me+"' AND run_id='"+b.run+"' LIMIT 2")
  if (!rows.length) {
    if (!save) return {error:'missing'}
    atomhouse.insert('replays',{owner_id:me,run_id:b.run,counts:'[0,4,8]'})
  } else if (rows.length !== 1 || rows[0][0] !== '[0,4,8]') throw Error()
  return save ? {receipt:b.run} : {receipt:b.run,counts:JSON.parse(rows[0][0])}
}
function route(b) {
  const id = (atomhouse.caller() || {}).id
  if (typeof id !== 'string' || !/^[a-zA-Z0-9_-]{1,64}$/.test(id)) return {error:'login'}
  const me = 'd'+query("SELECT substr(sha256('lymma-link:"+id+"'),1,24)")[0][0]
  if (!/^d[0-9a-f]{24}$/.test(me)) throw Error()
  if (fields(b,['action']) && b.action === 'health') return social({body:b})
  const request = {room:'demo',who:me,action:'read',id:'',op:null}
  if (fields(b,['action']) && b.action === 'read') return social({body:request})
  if (!b || typeof b.ifMember !== 'string') return {error:'invalid'}
  if (b.ifRevision !== revision) return {error:'version'}
  if (b.ifMember !== me) return {error:'changed'}
  if (b.action === 'save' || b.action === 'check') return replay(b,me)
  if (!['write','confirm'].includes(b.action) || !fields(b,['action','ifMember','ifRevision','id','op']) ||
      typeof b.id !== 'string' || !/^[0-9a-f]{32}$/.test(b.id) ||
      !fields(b.op,['action','target','value']) || !Object.values(b.op).every(v=>typeof v==='string' && v.length<=40))
    return {error:'invalid'}
  const {action,target,value}=b.op
  return social({body:{...request,action:b.action==='write'?'write':'read',id:b.id,op:{action,target,value}}})
}
function handler(req) {
  try {
    const data = route(req.body)
    delete data.version
    return {...data,environment:'link',revision}
  } catch (_) { return {environment:'link',revision,error:'unavailable'} }
}
