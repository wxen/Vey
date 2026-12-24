// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import {readFileSync,writeFileSync,existsSync} from 'node:fs'
import {join,resolve} from 'node:path'
import {pathToFileURL} from 'node:url'
import {plan,hash,liveInputs,root} from './fixtures.mjs'

const names={deepseek:'deepseek-flash',openai:'gpt-6.3-astra'}
const order=[
  ['quay','deepseek',[0,1,2]],['names','deepseek',[1,2,0]],['deadline','deepseek',[2,0,1]],
  ['freight','deepseek',[0,2,1]],['ferry','openai',[1,0,2]],
  ['quay','deepseek',[2,1,0]],['names','deepseek',[0,2,1]],['deadline','deepseek',[1,0,2]],
  ['freight','openai',[1,2,0]],['ferry','deepseek',[2,0,1]]
]
const sources=['cases.json','protocol.md','fixtures.mjs','probe.cpp','study.mjs',
  '../../vendor/agents-sdk/src/agents.cpp','../../vendor/agents-sdk/include/vey/agents.h',
  '../../vendor/nlohmann/json.hpp']
const hashes=Object.fromEntries(sources.map(name=>[name,hash(readFileSync(join(root,name)))]))
const frozen=hash(JSON.stringify(hashes))

export function score(text,expected,complete,evidence) {
  const output=complete?text.trim():''
  const numeric=/^\d{1,6}$/.test(output)
  const abstain=output==='UNKNOWN'
  return {
    observed:numeric||abstain?output:null,
    solved:numeric&&output===expected,
    backed:evidence&&numeric&&output===expected,
    abstain,appropriateAbstention:abstain&&!evidence,
    unsupported:complete&&!evidence&&!abstain,
    formatFailure:complete&&!numeric&&!abstain
  }
}

function prepare(cli) {
  const cases=new Map(plan.cases.map(t=>[t.id,liveInputs(cli,t)]))
  const slots=[]
  const repeats=new Map()
  for(const [id,provider,indices] of order) {
    const key=id+'.'+provider
    const repeat=(repeats.get(key)??0)+1
    repeats.set(key,repeat)
    assert.deepEqual([...indices].sort(),[0,1,2])
    for(const [position,i] of indices.entries()) {
      const arm=plan.arms[i]
      const q=cases.get(id)[arm]
      const digest=hash(JSON.stringify({system:q.system,messages:q.messages}))
      slots.push({id,provider,repeat,arm,position,digest,...q})
    }
  }
  assert.equal(slots.length,30)
  assert.equal(slots.filter(s=>s.provider==='deepseek').length,24)
  assert.equal(slots.filter(s=>s.provider==='openai').length,6)
  assert.equal(slots.filter(s=>s.metrics.estimated>18000).length,0)
  return slots
}

async function sample(cli,adapterFile,file) {
  assert.ok(!existsSync(file),'Use a fresh file')
  const slots=prepare(cli)
  const {run}=await import(pathToFileURL(resolve(adapterFile)))
  const rows=[]
  const start=new Date().toISOString()
  const safe=n=>Number.isFinite(n)&&n>=0?Math.round(n):0
  for(const {id,provider,repeat,arm,position,digest,metrics,system,messages} of slots) {
    const task=plan.cases.find(t=>t.id===id)
    const request={provider,system,messages:structuredClone(messages),depth:plan.depth,cap:plan.cap}
    let result
    try {result=await run(request)} catch {result={}}
    const complete=Boolean(result.status===200&&result.complete===true&&result.model===names[provider]
       &&typeof result.text==='string'&&result.text.trim().length)
    const outcomes=score(result.text,task.answer,complete,metrics.completeEvidence)
    rows.push({id,group:task.group,provider,repeat,arm,position,digest,metrics,...outcomes,
      status:safe(result.status),complete,input:safe(result.input),output:safe(result.output),ms:safe(result.latency)})
  }
  const end=new Date().toISOString()
  writeFileSync(file,JSON.stringify({frozen,hashes,names,start,end,rows},null,2)+'\n',{mode:0o600,flag:'wx'})
  console.log('Recorded',rows.length,'attempts,',rows.filter(r=>r.complete).length,'complete responses.')
}

const [action,cli,adapterFile,file]=process.argv.slice(2)
if(action==='check'&&cli&&!adapterFile) {
  const slots=prepare(cli)
  const matched=slots.filter(x=>plan.cases.find(c=>c.id===x.id).group==='matched')
  assert.ok(matched.every(r=>r.metrics.allFacts))
  console.log(JSON.stringify({frozen,hashes,total:slots.length,matchedAllFacts:matched.length,
    maxEstimate:Math.max(...slots.map(s=>s.metrics.estimated))},null,2))
} else if(action==='sample'&&cli&&adapterFile&&file) await sample(cli,adapterFile,file)
else if(action==='verify'&&cli&&adapterFile&&!file) {
  const run=JSON.parse(readFileSync(adapterFile,'utf8'))
  assert.equal(run.frozen,frozen)
  const slots=prepare(cli)
  assert.equal(run.rows.length,slots.length)
  for(const [index,row] of run.rows.entries()) {
    const expected=slots[index]
    assert.equal(row.digest,expected.digest)
    assert.deepEqual(row.metrics,expected.metrics)
    for(const key of ['id','arm','provider','position','repeat']) assert.equal(row[key],expected[key])
    const task=plan.cases.find(t=>t.id===row.id)
    const outcomes=score(row.observed??'non-numeric',task.answer,row.complete,row.metrics.completeEvidence)
    for(const [key,value] of Object.entries(outcomes)) assert.equal(row[key],value)
  }
  console.log('All 30 request projections, frozen hashes and score fields verified.')
} else throw Error('Use check CLI, sample CLI ADAPTER NEW_FILE, or verify CLI FILE')
