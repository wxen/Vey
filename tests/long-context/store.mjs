// SPDX-License-Identifier: MIT
// Use only fresh, synthetic SQLite databases. No application's live history
// database or private configuration is read by these probes.
import assert from 'node:assert/strict'
import {mkdtempSync,rmSync,writeFileSync,readFileSync} from 'node:fs'
import {resolve,dirname,join} from 'node:path'
import {execFileSync} from 'node:child_process'
import {fixture,plan,root,hash} from './fixtures.mjs'

const [cli,out]=process.argv.slice(2)
if(!cli||!out) throw Error('Usage: node store.mjs STORE_PROBE TARGET_JSON')
const rows=[]
for(const pairs of [112,512,2048,4096]) {
  const tasks=pairs===4096 ? plan.cases : plan.cases.filter(t=>t.id==='freight')
  for(const task of tasks) {
    const parent=mkdtempSync(join(dirname(resolve(out)),'vey-long-'))
    try {
      const file=join(parent,'synthetic.sqlite')
      const f=fixture(task,pairs,8)
      const invoke=(mode,args)=>execFileSync(cli,[mode,file],{
        input:JSON.stringify(args)+'\n',encoding:'utf8',maxBuffer:16*1024*1024
      })
      invoke('seed',{topic:task.topic,messages:f.history})
      for(const mode of ['all','page','topic']) {
        const {texts,...metrics}=JSON.parse(invoke(mode,{topic:task.topic,question:f.question}))
        const seen=texts.join('\n')
        assert.ok(!seen.includes('FOREIGN_THREAD_SENTINEL'))
        assert.ok(texts.at(-1).endsWith(f.question.content))
        const hits=task.facts.filter(fact=>seen.includes(fact.text))
        rows.push({id:task.id,pairs,mode,...metrics,
                   required:task.facts.filter(x=>x.class==='active').length,
                   active:hits.filter(x=>x.class==='active').length,
                   obsoleteOrOther:hits.filter(x=>x.class!=='active').length,
                   foreignThreadIncluded:false})
      }
    } finally {rmSync(parent,{recursive:true,force:true})}
    console.log('Store integration complete:',task.id,pairs)
  }
}
const hashes=Object.fromEntries(['store-probe.cpp','store.mjs','../../core/src/Store.cpp','../../vendor/agents-sdk/src/agents.cpp']
  .map(name=>[name,hash(readFileSync(join(root,name)))]))
writeFileSync(out,JSON.stringify({hashes,rows},null,2)+'\n')
