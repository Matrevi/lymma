// 独立私有应用。只有受信网关持有应用凭据。房间和主体由网关生成。
const version = '__VERSION__'
const ids = __STORIES__
const cards = __KNOWLEDGE__
const quiz = __QUIZ__
const phrases = ['一起坚持', '谢谢分享', '明天一起训练吧']
const circles = ['sprint', 'climb', 'running', 'cycling', 'racket', 'strength']
function check(ok) {
  if (!ok) throw Error('inconsistent')
}
function reply(data) { return Object.assign({environment:'showcase',version},data) }
function exact(o, keys) {
  return o && typeof o === 'object' && !Array.isArray(o) && Object.keys(o).sort().join(',') === keys
}
function rows(sql) {
  const r = atomhouse.query(sql)
  check(!r.truncated && Array.isArray(r.rows))
  return r.rows
}
function catalogue() {
  const entries = rows("SELECT story,payload FROM stories WHERE edition='__EDITION__' LIMIT 34")
  check(entries.length === ids.length)
  return ids.map(id => {
    const p = JSON.parse(entries.find(r => r[0] === id)[1])
    check(p.id === id)
    return p
  })
}
function dayQuestions(day) {
  const offset = (Date.parse(day+'T00:00:00Z') / 86400000 % 8) * 3
  return quiz.slice(offset,offset+3)
}
function person() {
  return {following:['ye','ji','chen'],joined:[],blocked:[],bookmarks:[],hidden:[],reports:[],
    checks:[],answers:[],invitations:[],friends:[],messages:[],seen:0}
}
function set(list,key,on) {
  const i=list.indexOf(key)
  if (on && i<0) list.push(key)
  if (!on && i>=0) list.splice(i,1)
}
function load(stories,log) {
  const people = new Map()
  function user(id) {
    if (!people.has(id)) people.set(id,person())
    return people.get(id)
  }
  const posts = stories.map(p=>Object.assign(p,{voters:[]}))
  function connected(a,b) { return !user(a).blocked.includes(b) && !user(b).blocked.includes(a) }
  function visible(p,who) {
    return p && !p.removed && connected(p.author,who) && !user(who).hidden.includes(p.id)
  }
  function apply(e) {
    const {who,day,op}=e
    const {action,target,value}=op
    const u=user(who)
    const p=posts.find(x=>x.id===target)
    const toggle=value==='on'||value==='off'
    const on=value==='on'
    const peer=/^d[0-9a-f]{24}$/.test(target) && target!==who && people.has(target)
    if (action==='publish' && target==='' && ['run','lift'].includes(value)) {
      const run=value==='run'
      posts.unshift({id:'new'+e.id,author:who,name:'体验成员 '+who.slice(1,6),
        title:run?'跑完最后一圈':'今天的力量训练',text:run?'和队友一起完成了公园慢跑。':'完成三组徒手深蹲，一起坚持！',
        cover:'',circle:run?'running':'strength',feed:'recommended',likes:0,comments:[],voters:[]})
    } else if (action==='withdraw' && p && p.author===who && !p.removed && !value) p.removed=true
    else if (action==='join' && circles.includes(target) && toggle) set(u.joined,target,on)
    else if (action==='follow' && toggle && posts.some(x=>x.author===target && visible(x,who)) && target!==who)
      set(u.following,target,on)
    else if (action==='block' && toggle && target!==who && (peer || posts.some(x=>x.author===target))) {
      set(u.blocked,target,on)
      if(on) {
        set(u.following,target,false)
        const other=user(target)
        set(other.following,who,false)
        set(other.friends,who,false)
        set(u.friends,target,false)
        set(other.invitations,who,false)
        set(u.invitations,target,false)
      }
    } else if (action==='checkin' && !target && !value) set(u.checks,day,true)
    else if (action==='answer') {
      const q=dayQuestions(day).find(x=>x.id===target)
      if(!q || !/^[0-2]$/.test(value) || !q.options[+value] || u.answers.some(a=>a.day===day&&a.id===target)) return false
      u.answers.push({id:target,day,correct:q.options[+value]===q.answer})
    } else if (action==='invite' && peer && connected(who,target) && !value && !u.friends.includes(target))
      set(user(target).invitations,who,true)
    else if (action==='respond' && peer && toggle && connected(who,target) && u.invitations.includes(target)) {
      set(u.invitations,target,false)
      set(user(target).invitations,who,false)
      set(u.friends,target,on)
      set(user(target).friends,who,on)
    } else if (action==='send' && peer && connected(who,target) && u.friends.includes(target) && /^[012]$/.test(value)) {
      const msg={from:who,to:target,text:phrases[+value],seq:e.seq}
      u.messages.push(msg)
      user(target).messages.push(msg)
    } else if (action==='seen' && !target && !value) u.seen=e.seq
    else if (!visible(p,who)) return false
    else if (action==='like' && toggle) set(p.voters,who,on)
    else if (action==='bookmark' && toggle) set(u.bookmarks,target,on)
    else if (action==='hide' && !value) set(u.hidden,target,true)
    else if (action==='report' && !value) set(u.reports,target,true)
    else if (action==='comment' && /^[012]$/.test(value))
      p.comments.push({by:who,name:'体验成员 '+who.slice(1,6),text:phrases[+value]})
    else return false
    return true
  }
  log.forEach(e=>check(apply(e)))
  function project(who,day) {
    const u=user(who)
    const questions=dayQuestions(day).map(q=>{
      const a=u.answers.find(a=>a.day===day && a.id===q.id)
      return {id:q.id,prompt:q.prompt,options:q.options,correct:a?a.correct:null}
    })
    const messages=u.messages.filter(m=>connected(m.from,m.to))
    return {me:who,following:u.following,joined:u.joined,blocked:u.blocked,
      checked:u.checks.includes(day),questions,cards,invitations:u.invitations,friends:u.friends,
      messages,unread:messages.filter(m=>m.to===who && m.seq>u.seen).length,
      posts:posts.filter(p=>visible(p,who)).map(p=>({
        id:p.id,author:p.author,name:p.name,title:p.title,text:p.text,cover:p.cover,feed:p.feed,circle:p.circle,
        likes:p.likes+p.voters.length,liked:p.voters.includes(who),bookmarked:u.bookmarks.includes(p.id),
        reported:u.reports.includes(p.id),
        comments:p.comments.filter(c=>!c.by||connected(who,c.by)).map(c=>({name:c.name,text:c.text}))
      }))}
  }
  return {apply,project}
}
function handler(req) {
  try {
    const b=req.body
    const stories=catalogue()
    if(exact(b,'action') && b.action==='health')
      return reply({count:stories.length,cards:cards.length,questions:quiz.length})
    if(!exact(b,'action,id,op,room,who') || !/^d[0-9a-f]{24}$/.test(b.who) ||
       !/^(demo|test[0-9a-f]{24})$/.test(b.room) || typeof b.room!=='string' ||
       typeof b.who!=='string' || typeof b.id!=='string' || !/^(|[0-9a-f]{32})$/.test(b.id))
      return reply({error:'invalid'})
    const raw=rows("SELECT seq,payload FROM events WHERE room='"+b.room+"' ORDER BY seq LIMIT 501")
    check(raw.length<=500)
    const log=raw.map(([seq,payload],i)=>{
      const event=JSON.parse(payload)
      check(seq===i+1 && seq===event.seq)
      return event
    })
    const state=load(stories,log)
    const day=new Date().toISOString().slice(0,10)
    const prior=log.find(e=>e.id===b.id)
    if (prior && (prior.who!==b.who || JSON.stringify(prior.op)!==JSON.stringify(b.op)))
      return reply({error:'conflict'})
    if (b.action==='read') {
      if(b.id && !prior) return reply({error:'missing'})
      if(!b.id && b.op!==null) return reply({error:'invalid'})
      return reply({receipt:b.id,seq:log.length,view:state.project(b.who,day)})
    }
    if (b.action!=='write'||!b.id||!exact(b.op,'action,target,value')||
        !Object.values(b.op).every(v=>typeof v==='string'&&v.length<=40)) return reply({error:'invalid'})
    if(prior) return reply({receipt:b.id,seq:prior.seq})
    if(log.length>=500) return reply({error:'capacity'})
    const item={id:b.id,who:b.who,day,op:b.op,seq:log.length+1}
    if(!state.apply(item)) return reply({error:'rejected'})
    atomhouse.insert('events',{room:b.room,seq:item.seq,payload:JSON.stringify(item)})
    return reply({receipt:item.id,seq:item.seq})
  } catch (_) { return reply({error:'unavailable'}) }
}
