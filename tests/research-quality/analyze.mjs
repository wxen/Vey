// SPDX-License-Identifier: MIT
// Offline reduction only. Each paired worker is compared by exact request hash.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {dirname,join} from 'node:path'
import {fileURLToPath} from 'node:url'
import {createHash} from 'node:crypto'

const root=dirname(fileURLToPath(import.meta.url))
const read=file=>JSON.parse(readFileSync(join(root,file),'utf8'))
const digest=data=>createHash('sha256').update(data).digest('hex')
const study=read('results.json')
const plan=read('cases.json')
assert.equal(study.frozen,digest(JSON.stringify(study.hashes)))
for(const [name,hash] of Object.entries(study.hashes))
  assert.equal(hash,digest(readFileSync(join(root,name))))
const sum=(rs,key)=>rs.reduce((n,r)=>n+r[key],0)
const parent=run=>run.calls.find(c=>c.role==='parent')
const workers=run=>run.calls.filter(c=>c.role!=='parent').sort((a,b)=>a.role.localeCompare(b.role))
const round=x=>Math.round(x*1000)/1000

assert.equal(study.arms.length,plan.schedule.length)
assert.equal(study.attempts,study.arms.reduce((n,a)=>n+a.calls.length,0))
assert.ok(study.attempts<=22)
for(const [i,r] of study.arms.entries()) {
  assert.deepEqual([r.id,r.provider,r.depth,r.mode],plan.schedule[i])
  assert.equal(r.totalInput,sum(r.calls,'input'))
  assert.equal(r.totalOutput,sum(r.calls,'output'))
  assert.equal(r.totalCached,sum(r.calls,'cached'))
  assert.equal(r.score,r.bits.reduce((n,x)=>n+x,0))
  assert.equal(r.withinLength,r.length<=(r.id==='voice'?110:180))
  const required=r.id==='voice'?[1,2,3,4]:[0,1,4]
  assert.equal(r.useful,!!r.complete&&r.withinLength&&r.score>=5&&required.every(k=>r.bits[k]===1))
  for(const call of r.calls) {
    assert.equal(call.wallUs,call.endUs-call.startUs)
    if(r.mode==='single'||call.role!=='parent')assert.equal(call.completeRecords.length,4)
    if(call.role!=='parent')assert.equal(call.requested,'medium')
    assert.equal(call.applied,r.provider==='deepseek'?'high':r.depth)
  }
}
const scenarios=[]
for(const id of plan.scenarios.map(d=>d.id)) {
  const arms=study.arms.filter(a=>a.id===id)
  const standalone=arms.filter(a=>a.mode==='single')
  const oai=standalone.filter(a=>a.provider==='openai-responses')
  const single=standalone.find(a=>a.provider==='deepseek')
  const serial=arms.find(a=>a.mode==='serial')
  const parallel=arms.find(a=>a.mode==='parallel')
  const left=workers(serial),right=workers(parallel)
  assert.equal(left.length,3)
  assert.deepEqual(left.map(c=>c.requestDigest),right.map(c=>c.requestDigest))
  assert.equal(new Set(oai.map(a=>parent(a).userDigest)).size,1)
  assert.equal(serial.peak,1)
  assert.equal(parallel.peak,3)
  const parallelRatio=parallel.wallUs/serial.wallUs
  scenarios.push({
    id,workerPromptsEqual:true,openAIUserInputEqual:true,
    serialSeconds:round(serial.wallUs/1e6),parallelSeconds:round(parallel.wallUs/1e6),
    parallelWallReductionPercent:round((1-parallelRatio)*100),
    serialWorkerSeconds:round(serial.workerSpanUs/1e6),parallelWorkerSeconds:round(parallel.workerSpanUs/1e6),
    serialParentSeconds:round(serial.parentUs/1e6),parallelParentSeconds:round(parallel.parentUs/1e6),
    parentVsSingle:{serial:round(serial.parentInput/single.parentInput),parallel:round(parallel.parentInput/single.parentInput)},
    totalInputVsSingle:{serial:round(serial.totalInput/single.totalInput),parallel:round(parallel.totalInput/single.totalInput)},
    table:arms.map(a=>({
      model:a.provider,depth:a.depth,schedule:a.mode,complete:a.complete,score:a.score,useful:a.useful,
      length:a.length,lengthOK:a.withinLength,parentInput:a.parentInput,input:a.totalInput,cached:a.totalCached,
      output:a.totalOutput,elapsedSeconds:round(a.wallUs/1e6),
      workerCompletions:workers(a).filter(x=>x.finished).length
    }))
  })
}
const armGroups={medium:[],high:[],single:[],serial:[],parallel:[]}
for(const a of study.arms)armGroups[a.provider==='deepseek'?a.mode:a.depth].push(a)
const total={}
for(const [name,rs] of Object.entries(armGroups)) total[name]={
  calls:rs.reduce((n,r)=>n+r.calls.length,0),score:sum(rs,'score'),useful:rs.filter(r=>r.useful).length,
  wallSeconds:round(sum(rs,'wallUs')/1e6),input:sum(rs,'totalInput'),cached:sum(rs,'totalCached'),
  output:sum(rs,'totalOutput'),parentInput:sum(rs,'parentInput'),
  failedWorkerResponses:rs.flatMap(workers).filter(x=>!x.finished).length
}
const calls=study.arms.flatMap(r=>r.calls)
const summary={
  frozen:study.frozen,start:study.started,end:study.ended,
  requests:calls.length,finished:calls.filter(c=>c.finished).length,http200:calls.filter(c=>c.status===200).length,
  completeAnswers:study.arms.filter(a=>a.complete).length,total,scenarios
}
console.log(JSON.stringify(summary,null,2))
