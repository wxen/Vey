// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import {writeFileSync,readFileSync} from 'node:fs'
import {join} from 'node:path'
import {execFileSync} from 'node:child_process'
import {plan,fixture,request,run,measure,hash,root} from './fixtures.mjs'

const [cli,out,profileOut]=process.argv.slice(2)
if(!cli||!out||!profileOut) throw Error('Usage: node offline.mjs PROBE MATRIX_FILE PROFILE_FILE')
const sizes=[[112,96],[512,350],[2048,1200],[4096,2048]]
const budgets=[4096,8192,16384,24576,32768,65536,131072,262144]
const matrix=[],profiles=[]
const sum=rs=>rs.reduce((n,r)=>n+r,0)
const fileHash=file=>hash(readFileSync(join(root,file)))

// A host-only simulation. The literal project token is supplied by the user.
// Query older user messages of this conversation only. Never use task labels,
// answer keys, expected outcomes, dates or relevance classifications to rank.
function historyCandidates(history,question,topic) {
  const suffix=history.slice(-80)
  const recent=new Set(suffix.map(m=>m.content))
  const words=topic.toLowerCase()
  const matches=[]
  for(let i=history.length-81;i>=0&&matches.length<32;--i) {
    const m=history[i]
    if(!m.content.toLowerCase().includes(words)) continue
    matches.push({m,i})
  }
  const found=[]
  for(const {m,i} of matches) {
    if(m.role!=='user'||recent.has(m.content)||Buffer.byteLength(m.content)>640) continue
    recent.add(m.content)
    found.push({id:'u-'+i,text:m.content,updated:i+1,scope:'',enabled:true,pinned:false,tags:[topic]})
    if(found.length===4) break
  }
  return found
}

const projections={
  ...Object.fromEntries(budgets.map(b=>['sdk'+b,()=>({budget:b})])),
  recall4:f=>({budget:4096,memory:true}),
  recall24:f=>({budget:24576,memory:true}),
  page:f=>({window:80}),
  pageNotes:f=>({window:80,memory:true}),
  pageAllNotes:f=>({window:80,memory:true,limit:8192}),
  pageBalanced:f=>({window:80,memory:true,depth:'medium'}),
  pageNoTags:f=>({window:80,memory:true,notes:f.notes.map(n=>({...n,tags:[]}))}),
  pageUnpinned:f=>({window:80,memory:true,notes:f.notes.map(n=>({...n,pinned:false}))}),
  topical8:f=>({window:80,budget:8192,policy:'broad',memory:true,memoryLimit:4,
                  notes:historyCandidates(f.history,f.question,f.task.topic)}),
  topical4:f=>({window:80,budget:4096,policy:'broad',memory:true,memoryLimit:4,
                  notes:historyCandidates(f.history,f.question,f.task.topic)})
}

for(const [pairs,bank] of sizes) {
  for(const task of plan.cases) {
    const f=fixture(task,pairs,bank)
    for(const [method,make] of Object.entries(projections)) {
      const q=request(f,make(f))
      const {result}=run(cli,q)
      const r=measure(f,q,result)
      matrix.push({
        id:task.id,pairs,bank,method,required:r.required,visible:r.active.length,
        visibleNoise:r.noise.length,complete:r.completeEvidence,
        kept:r.keptMessages,estimated:r.estimated,
        selected:r.selected.length,relevant:r.relevant,repeated:r.repeated
      })
    }
  }
  console.log('Measured projections for',pairs,'prior pairs and',bank,'available notes')
}

function summarize(rs) {
  const selected=sum(rs.map(x=>x.selected))
  return {
    pairs:rs[0].pairs,method:rs[0].method,bank:rs[0].bank,
    cases:rs.length,complete:rs.filter(x=>x.complete).length,
    required:sum(rs.map(x=>x.required)),visible:sum(rs.map(x=>x.visible)),
    visibleNoise:sum(rs.map(x=>x.visibleNoise)),selected,
    relevant:sum(rs.map(x=>x.relevant)),repeated:sum(rs.map(x=>x.repeated)),
    kept:sum(rs.map(x=>x.kept)),source:rs.length*(2*rs[0].pairs+1),
    maxEstimate:Math.max(...rs.map(x=>x.estimated))
  }
}
const aggregate=sizes.flatMap(([pairs])=>Object.keys(projections).map(method=>
  summarize(matrix.filter(r=>r.pairs===pairs&&r.method===method))))

function raw(q) {
  return JSON.parse(execFileSync(cli,['1'],{input:JSON.stringify(q)+'\n',encoding:'utf8',maxBuffer:16*1024*1024})).result
}

const probes={}
const recall=items=>({op:'retrieve',query:'What is the current Aspen archive code?',memories:items,memory_mode:'broad'})
const current={id:'m',text:'Current Aspen archive code W-23.',updated:20}
const old={id:'m',text:'Old Aspen archive code W-12.',updated:10}
const other={id:'other',scope:'different',text:'Current Aspen archive code X-19.',updated:30,pinned:true}
probes.latestRevision=raw(recall([current,old])).records.map(r=>r.text)
probes.disabledRevision=raw(recall([old,{...current,enabled:false}])).used_memories
probes.otherScope=raw({...recall([other,current]),scope:'selected'}).used_memories
probes.expiryFieldOnly=raw(recall([{...old,id:'expired',expiresAt:1,pinned:true},current])).used_memories
probes.noMemory=raw({...recall([current]),memory_enabled:false}).used_memories
assert.deepEqual(probes.latestRevision,[current.text])
assert.deepEqual(probes.disabledRevision,[])
assert.deepEqual(probes.otherScope,['m'])
assert.deepEqual(probes.noMemory,[])

const oldNote='A historical marker, available only from a saved checkpoint.'
const f=fixture(plan.cases[3],512,350)
const checkpoint=(window,budget)=>{
  const q=request(f,{window,budget,checkpoint:oldNote})
  const r=raw(q)
  return {window,budget,omitted:r.omitted_messages,used:r.notes.includes('checkpoint'),
          visible:r.messages.some(m=>m.content.includes(oldNote))}
}
probes.checkpoint=[checkpoint(80,24576),checkpoint(80,4096),checkpoint(1024,24576)]

const bundle=f.history.flatMap((m,i)=>{
  if(m.role!=='user'||i%12!==0)return [m]
  const id='find-'+i
  return [m,{role:'assistant',content:'',calls:[{id,name:'document_find',arguments:{query:'synthetic'}}]},
    {role:'tool',tool_call_id:id,name:'document_find',content:'No match. '.repeat(36)}]
})
probes.tools=[]
for(const budget of [4096,8192,24576]) {
  const q=request({...f,history:bundle},{budget,tools:true})
  const r=raw(q)
  const next=raw({op:'advance',messages:r.messages})
  const calls=r.messages.filter(m=>m.calls).length
  const replies=r.messages.filter(m=>m.role==='tool').length
  assert.equal(calls,replies)
  assert.equal(next.action,'model')
  probes.tools.push({budget,calls,replies,kept:r.messages.length,action:next.action})
}
probes.oversized=[]
for(const budget of [4096,8192,16384,24576,32768]) {
  const r=raw({op:'prepare',budget,depth:'low',messages:[f.question,
    {role:'assistant',content:'',calls:[{id:'t',name:'document_find',arguments:{query:'synthetic'}}]},
    {role:'tool',tool_call_id:'t',content:'x'.repeat(70000)}]})
  probes.oversized.push({budget,ok:r.ok,error:r.error?.code??null,estimate:r.estimated_tokens??null})
}
const records={hashes:{implementation:fileHash('../../vendor/agents-sdk/src/agents.cpp'),
   fixtures:fileHash('fixtures.mjs'),offline:fileHash('offline.mjs')},aggregate,probes,matrix}
writeFileSync(out,JSON.stringify(records,null,2)+'\n')

for(const [pairs,bank] of sizes) {
  const f=fixture(plan.cases[3],pairs,bank)
  for(const method of ['sdk24576','page','pageNotes','pageAllNotes','topical8']) {
    const q=request(f,projections[method](f))
    const {result,metrics}=run(cli,q,21)
    profiles.push({pairs,bank,method,...metrics,estimated:result.estimated_tokens})
  }
}
const stress=fixture(plan.cases[4],2048,1200)
const q=request(stress,projections.pageNotes(stress))
const long=run(cli,q,300)
profiles.push({pairs:2048,bank:1200,method:'pageNotesStress',...long.metrics,estimated:long.result.estimated_tokens})
writeFileSync(profileOut,JSON.stringify(profiles,null,2)+'\n')
console.log('Completed',matrix.length,'deterministic projections and',profiles.length,'resource profiles.')
