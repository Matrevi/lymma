"""仓库检查仅做离线盘点和函数契约回归。"""
import json
import shutil
import subprocess
import unittest

from tools.atomhouse import contract_audit, phone_catalogue, showcase


class ShowcaseTests(unittest.TestCase):
    def test_mobile_inventory(self):
        paths = contract_audit.inventory()
        self.assertEqual(43, len(paths))
        self.assertIn(('GET','/v1/posts'),paths)
        self.assertIn(('DELETE','/v1/agent/memory'),paths)

    def test_catalogue(self):
        posts = showcase.stories()
        self.assertEqual(33,len(posts))
        self.assertEqual(10,sum(row['feed']=='recommended' for row in posts))
        self.assertEqual(7,sum(row['feed']=='following' for row in posts))
        self.assertEqual(len(posts), len({p['cover'] for p in posts}))
        self.assertTrue(all(p['title'] and p['text'] and p['name'] for p in posts))

    def test_offline_account_catalogue_is_separate_from_shared_posts(self):
        rows = phone_catalogue.records()
        self.assertEqual(len({r['story'] for r in rows}), 30)
        self.assertEqual(len({r['edition'] for r in rows}), 1)
        self.assertTrue(rows[0]['edition'].startswith('phone-'))
        for name, count in [('chats-', 8), ('requests-', 5), ('circle-', 16)]:
            self.assertEqual(sum(r['story'].startswith(name) for r in rows), count)
        profile = json.loads(next(r['payload'] for r in rows if r['story'] == 'profile'))
        self.assertEqual(len(set(profile['following'])), 9)
        self.assertEqual(len(set(profile['badges'])), 7)
        self.assertEqual(sum(char != '0' for char in ''.join(profile['weeks'])), 121)

    def test_community_does_not_mount_diagnostics_from_pairing_cache(self):
        view = (phone_catalogue.ROOT / 'apps/ios/Features/Community/CommunityView.swift').read_text()
        for marker in ['ShowcaseEntry', 'ShowcaseScreen', 'lymma-native-qa.json', '云端演示', '模拟数据']:
            self.assertNotIn(marker, view)

    @unittest.skipUnless(shutil.which('node'), '需要 Node')
    def test_cloud_visibility_and_retries(self):
        records,_,source = showcase.build()
        program = source + "\nconst catalog=" + json.dumps([[p['story'],p['payload']] for p in records]) + """
const assert=require('node:assert/strict')
const entries=[]
const atomhouse={
  query(sql) {return {rows:sql.includes('FROM stories')?catalog:entries}},
  insert(table, row) {
    assert.equal(table,'events')
    assert.equal(row.seq,entries.length+1)
    entries.push([row.seq,row.payload])
  }
}
const a='d'+'a'.repeat(24),b='d'+'b'.repeat(24),c='d'+'c'.repeat(24)
function send(who,action,target='',value='',id=(entries.length+1).toString().padStart(32,'0')) {
  return handler({body:{room:'demo',who,action:'write',id,op:{action,target,value}}})
}
const view=who=>handler({body:{room:'demo',who,action:'read',id:'',op:null}}).view
assert.equal(view(a).posts.length,33)
const op=send(a,'publish','','lift').receipt
const id='new'+op
assert.equal(send(a,'publish','','lift',op).receipt,op)
assert.equal(send(a,'publish','','run',op).error,'conflict')
assert.equal(send(b,'withdraw',id).error,'rejected')
assert.equal(send(a,'publish','','arbitrary').error,'rejected')
assert.equal(view(b).posts[0].id,id)
send(b,'like',id,'on')
send(b,'like',id,'on')
send(b,'bookmark',id,'on')
assert.equal(view(a).posts[0].likes,1)
assert.equal(view(a).posts[0].bookmarked,false)
assert.equal(view(b).posts[0].bookmarked,true)
send(b,'invite',a)
send(a,'respond',b,'on')
send(a,'send',b,'1')
assert.equal(view(b).unread,1)
assert.equal(view(c).messages.length,0)
assert.equal(send(a,'block',b,'on').error,undefined)
assert.equal(send(b,'send',a,'1').error,'rejected')
assert.equal(view(b).posts.length,33)
send(a,'block',b,'off')
send(a,'withdraw',id)
send(a,'publish','','lift',op)
assert.equal(view(c).posts.length,33)
assert.equal(send(a,'answer',view(a).questions[0].id,'0').error,undefined)
assert.equal(send(a,'answer',view(a).questions[0].id,'0').error,'rejected')
"""
        subprocess.run(['node','-'],input=program.encode(),check=True,timeout=10)
