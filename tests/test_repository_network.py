"""只用本地替身验证发布身份和跨网络合成联测。"""
import json
import os
import shutil
import subprocess
import unittest
from unittest.mock import patch

from tools.atomhouse import deploy, device_site


class PersonalDeployment(unittest.TestCase):
    def test_profile_used_even_for_download(self):
        with patch.dict(os.environ, {'LYMMA_ATOMHOUSE_ACCOUNT': 'team-b'}, clear=True):
            for args in [('fn', 'list'), ('site', 'download', 'index.html')]:
                command = deploy.command(*args)
                self.assertEqual(command[-4:], ['--base-url', 'https://atomhouse.cn', '--account', 'team-b'])
            with patch.object(deploy.subprocess, 'run') as run, self.assertRaises(ValueError):
                run.return_value.returncode = 1
                device_site.download('unused')
            self.assertEqual(run.call_args.args[0][-2:], ['--account', 'team-b'])
            self.assertEqual(deploy.command('whoami', '--account', 'test')[-1], 'test')
            for key, value in [('ATOMHOUSE_TOKEN', 'not-used'), ('LYMMA_ATOMHOUSE_ACCOUNT', '../b'),
                               ('ATOMHOUSE_BASE_URL', 'https://example.org')]:
                with patch.dict(os.environ, {key: value}), self.assertRaises(ValueError):
                    deploy.command('whoami')

    def test_missing_app_blocks_all_writes(self):
        from tools.atomhouse import release
        apps = [dict(workspace=deploy.WORKSPACE, app=name)
                for name in ('lymmastage', 'lymmacoretest', 'lymmashowcase', 'lymmanativeqa')]
        apps.append(dict(workspace='another', app='lymmalink'))
        with patch.object(deploy, 'workspace', return_value=dict(apps=apps)), \
                patch.object(release.shutil, 'which', return_value=True), patch.object(deploy, 'run') as run:
            with self.assertRaisesRegex(ValueError, 'lymmalink'):
                release.run('apply')
            run.assert_not_called()

    def test_workspace_and_expected_identity(self):
        user = dict(base_url='https://atomhouse.cn', account=dict(atom_id='qa'))
        with patch.dict(os.environ, {'LYMMA_ATOMHOUSE_EXPECT': 'qa'}, clear=True):
            for role, ro, expected in [('owner', False, True), ('admin', False, True),
                                       ('member', False, False), ('admin', True, False)]:
                info = dict(workspace=dict(role=role, read_only=ro, slug=deploy.WORKSPACE))
                with patch.object(deploy, 'cli', side_effect=[user, info]):
                    if expected:
                        self.assertEqual(deploy.workspace(), info)
                    else:
                        with self.assertRaises(ValueError):
                            deploy.workspace()
            with patch.dict(os.environ, {'LYMMA_ATOMHOUSE_EXPECT':'someone-else'}), \
                    patch.object(deploy, 'cli', return_value=user) as call, self.assertRaises(ValueError):
                deploy.workspace()
            self.assertEqual(call.call_count, 1)


@unittest.skipUnless(shutil.which('node'), '需要 Node')
class NetworkRuntime(unittest.TestCase):
    def test_two_members(self):
        from tools.atomhouse import network
        records, version, code = network.build()
        program = code + '\nconst seed=' + json.dumps(records) + '\n' + r"""
const assert = require('node:assert/strict')
let actor = '', offline = false
const events = [], samples = []
const atomhouse = {
  caller:()=>({id:actor}),
  query(sql) {
    if (offline) throw Error()
    if (sql.includes('sha256(')) {
      assert(sql.includes("lymma-link:"+actor+"'"))
      return {rows:[[actor.repeat(24)]]}
    }
    if (sql.includes('FROM stories')) return {rows:seed.map(p=>[p.story,p.payload])}
    if (sql.includes('FROM events')) {
      assert(sql.includes("room='demo'"))
      return {rows:events.map(e=>[e.seq,e.payload])}
    }
    assert(sql.includes("owner_id='d"+actor.repeat(24)+"'"))
    return {rows:samples.filter(s=>s.owner_id==='d'+actor.repeat(24) &&
      sql.includes("run_id='"+s.run_id+"'")).map(s=>[s.counts])}
  },
  insert(table,row) {
    if (table==='replays') samples.push(row)
    else { assert.equal(table,'events'); assert.equal(row.room,'demo'); events.push(row) }
  }
}
const send=body=>handler({body}), read=()=>send({action:'read'})
assert.equal(read().error,'login')
actor='a'
const a=read().view.me
assert.equal(read().view.posts.length,33)
assert.equal(send({action:'read',room:'demo'}).error,'invalid')
const post={action:'write',ifMember:a,ifRevision:revision,id:'1'.repeat(32),op:{action:'publish',target:'',value:'run'}}
assert.equal(send({...post,ifRevision:'old'}).error,'version')
assert.equal(events.length,0)
assert.equal(send({...post,who:a}).error,'invalid')
assert.equal(send({...post,op:{...post.op,raw:'untrusted'}}).error,'invalid')
assert.equal(send(post).receipt,post.id)
assert.equal(send(post).receipt,post.id)
assert.equal(events.length,1)
assert.equal(send({...post,op:{...post.op,value:'lift'}}).error,'conflict')
const run='qa-0123456789abcdef'
const save={action:'save',ifMember:a,ifRevision:revision,run,consent:true,counts:[0,4,8]}
const check={action:'check',ifMember:a,ifRevision:revision,run}
assert.equal(send({...save,consent:false}).error,'invalid')
assert.equal(send({...save,counts:[1,4,8]}).error,'invalid')
assert.equal(send({...save,owner_id:'b'}).error,'invalid')
assert.equal(send(save).receipt,run)
assert.equal(send(save).receipt,run)
assert.equal(samples.length,1)
assert.deepEqual(send(check).counts,[0,4,8])
actor='b'
const b=read().view.me, target='new'+post.id
assert.notEqual(a,b)
assert.equal(send(post).error,'changed')
assert.equal(send({...check,ifMember:b}).error,'missing')
assert.equal(read().view.posts[0].author,a)
const comment={action:'write',ifMember:b,ifRevision:revision,id:'2'.repeat(32),op:{action:'comment',target,value:'0'}}
assert.equal(send(comment).receipt,comment.id)
assert.equal(send({...comment,action:'confirm'}).view.posts[0].comments.length,1)
assert.equal(send({...comment,id:'3'.repeat(32),op:{action:'bookmark',target,value:'on'}}).seq,3)
assert.equal(read().view.posts[0].bookmarked,true)
actor='a'
assert.equal(read().view.posts[0].comments.length,1)
assert.equal(read().view.posts[0].bookmarked,false)
assert.equal(send({...post,id:'4'.repeat(32),op:{action:'withdraw',target,value:''}}).seq,4)
actor='b'
assert.equal(read().view.posts.length,33)
offline=true
assert.equal(read().error,'unavailable')
"""
        subprocess.run(['node', '-'], input=program.encode(), check=True, timeout=15)

    def test_page_receipts_and_debug_entry(self):
        from tools.atomhouse import network
        import xml.etree.ElementTree as ET
        _, version, _ = network.build()
        html = network.page(version).decode()
        script = html.split('<script>')[1].split('</script>')[0]
        self.assertIn("credentials:'include'", script)
        self.assertIn("'x-csrf-token':csrf", script)
        self.assertNotIn('innerHTML', script)
        self.assertNotIn('http://', script)
        self.assertIn('/apps/lymmalink/fn/relay', script)
        scheme = deploy.ROOT / 'apps/lymma.xcodeproj/xcshareddata/xcschemes/lymma-link.xcscheme'
        launch = ET.parse(scheme).find('LaunchAction')
        self.assertEqual(launch.get('buildConfiguration'), 'Debug')
        self.assertEqual([e.get('argument') for e in launch.iter('CommandLineArgument')
                          if e.get('isEnabled') == 'YES'], ['-test-review', '-test-network'])
        ios = deploy.ROOT / 'apps/ios'
        self.assertIn('PairedReplay.Site.link.host', (ios / 'App/PhoneApp.swift').read_text())
        self.assertIn(network.URL.split('/')[2], (ios / 'Adapters/Connectivity/PairedCloudRehearsal.swift').read_text())
        subprocess.run(['node', '--check', '-'], input=script.encode(), check=True, timeout=10)
        program = script.split('const $=')[0] + r"""
const assert=require('node:assert/strict')
async function test() {
  const sample={run:'qa-0123456789abcdef',counts:[0,4,8],item:{
    schema:1,id:'00000000-0000-4000-8000-000000000001',exercise:'bodyweight-squat',
    finishedAt:'2026-01-01T00:00:00Z',reps:8}}
  const state='aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee'
  const query=body=>'?state='+state+'&replay='+Buffer.from(JSON.stringify(body)).toString('base64url')
  assert.equal(fromWatch(''),null)
  assert.throws(()=>fromWatch('?state='+state))
  assert.throws(()=>fromWatch(query({...sample,counts:[0,1,2]})))
  assert.throws(()=>fromWatch(query({...sample,item:{...sample.item,extra:0}})))
  const replay=fromWatch(query(sample))
  assert.throws(()=>callback(replay,'other'))
  assert.equal(callback(replay,sample.run),'lymma-qa://receipt?run='+sample.run+'&state='+state+'&version=link1')
  const write={action:'write',id:'a'.repeat(32),ifMember:'alice',op:{action:'publish',target:'',value:'run'}}
  const ack={receipt:write.id,seq:2}
  const read={...ack,view:{me:'alice'}}
  const calls=[]
  const issue=async cmd=>{ calls.push(cmd);return cmd.action==='write'?ack:read }
  assert.deepEqual(await transact(write,issue),read)
  assert.deepEqual(calls.map(x=>x.action),['write','confirm'])
  assert(calls.every(x=>x.ifRevision===revision&&x.id===write.id))
  for(const other of [{receipt:'bad'},{seq:1},{seq:null},{view:{me:'bob'}}]) {
    await assert.rejects(transact(write, async cmd=>cmd.action==='write'?ack:{...read,...other}),/mismatch/)
  }
  const save={action:'save',run:'qa-test',ifMember:'bob',counts:[0,4,8],consent:true}
  await assert.rejects(transact(save,async()=>({receipt:save.run,counts:[0,4,7]})),/mismatch/)
  assert.deepEqual(await transact(save,async cmd=>{
    assert.equal(cmd.ifRevision,revision)
    if(cmd.action==='save') return {receipt:save.run}
    assert.deepEqual(cmd,{action:'check',ifMember:'bob',run:save.run,ifRevision:revision})
    return {counts:save.counts,receipt:save.run}
  }),{counts:save.counts,receipt:save.run})
}
test().catch(e=>{ console.error(e); process.exitCode=1 })
"""
        subprocess.run(['node', '-'], input=program.encode(), check=True, timeout=10)
