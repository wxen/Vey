// SPDX-License-Identifier: MIT
// Offline analysis of the committed trial records. The original SDK is needed
// only when rerunning its preparation and timing probes.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {join} from 'node:path'
import {root,hash,plan} from './fixtures.mjs'

const read=name=>JSON.parse(readFileSync(join(root,name),'utf8'))
const study=read('results.json')
const offline=read('offline-results.json')
const profiles=read('profiles.json')
const store=read('store-results.json')
const sum=(rs,key)=>rs.reduce((s,r)=>s+Number(r[key]),0)
const median=xs=>{
  const a=xs.slice().sort((x,y)=>x-y)
  return (a[Math.floor((a.length-1)/2)]+a[Math.floor(a.length/2)])/2
}
const order=['full','compact','recall']
const rows=study.rows
assert.equal(rows.length,30)
assert.equal(study.frozen,hash(JSON.stringify(study.hashes)))
for(const [name,digest] of Object.entries(study.hashes)) {
  if(!name.startsWith('../')) assert.equal(digest,hash(readFileSync(join(root,name))))
}
assert.equal(offline.hashes.implementation,study.hashes['../../vendor/agents-sdk/src/agents.cpp'])
assert.equal(offline.hashes.offline,hash(readFileSync(join(root,'offline.mjs'))))
assert.equal(store.hashes['../../vendor/agents-sdk/src/agents.cpp'],offline.hashes.implementation)
for(const name of ['store.mjs','store-probe.cpp']) assert.equal(store.hashes[name],hash(readFileSync(join(root,name))))
assert.equal(offline.matrix.length,360)
assert.equal(offline.aggregate.length,72)
assert.equal(profiles.length,21)
assert.equal(store.rows.length,24)
assert.ok(store.rows.every(r=>!r.foreignThreadIncluded))
for(const row of rows) {
  const c=plan.cases.find(t=>t.id===row.id)
  assert.equal(c.group,row.group)
  if(row.group==='matched') assert.equal(row.metrics.allFacts,true)
  assert.equal(row.solved,row.complete && row.observed===c.answer)
  assert.equal(row.abstain,row.complete && row.observed==='UNKNOWN')
  assert.equal(row.backed,row.solved && row.metrics.completeEvidence)
  assert.equal(row.appropriateAbstention,row.abstain && !row.metrics.completeEvidence)
  assert.equal(row.unsupported,row.complete && !row.metrics.completeEvidence && !row.abstain)
}
for(const a of offline.aggregate) {
  const rs=offline.matrix.filter(r=>a.method===r.method&&a.pairs===r.pairs)
  assert.equal(rs.length,5)
  for(const key of ['complete','visible','required','visibleNoise','selected','relevant','repeated','kept']) {
    assert.equal(a[key],sum(rs,key))
  }
  assert.equal(a.maxEstimate,Math.max(...rs.map(r=>r.estimated)))
}
function summarize(group) {
  return Object.fromEntries(order.map(arm=>{
    const rs=group.filter(x=>x.arm===arm)
    const kept=rs.map(r=>r.metrics)
    return [arm,{n:rs.length,completed:sum(rs,'complete'),solved:sum(rs,'solved'),backed:sum(rs,'backed'),
      unknown:sum(rs,'abstain'),appropriate:sum(rs,'appropriateAbstention'),
      unsupported:sum(rs,'unsupported'),formatFailures:sum(rs,'formatFailure'),
      visible:kept.reduce((s,v)=>s+v.active.length,0),required:sum(kept,'required'),
      input:sum(rs,'input'),medianInput:median(rs.map(x=>x.input)),
      output:sum(rs,'output'),medianMs:median(rs.map(x=>x.ms))}]
  }))
}
function paired(group) {
  const comparisons={wins:0,losses:0,bothSolved:0,neitherSolved:0}
  for(const r of group.filter(x=>x.arm==='recall')) {
    const block=group.filter(x=>x.id===r.id&&x.provider===r.provider&&x.repeat===r.repeat)
    assert.deepEqual(block.map(x=>x.arm).sort(),['compact','full','recall'])
    const c=block.find(x=>x.arm==='compact')
    comparisons[r.solved ? (c.solved?'bothSolved':'wins') : (c.solved?'losses':'neitherSolved')]++
  }
  return comparisons
}
const matched=rows.filter(x=>x.group==='matched')
const recovery=rows.filter(x=>x.group==='recovery')
const all=summarize(rows)
const repeat=Object.fromEntries(order.map(arm=>{
  const pairs=plan.cases.filter(t=>t.group==='matched').map(t=>
    matched.filter(r=>r.id===t.id&&r.arm===arm).map(r=>r.observed))
  return [arm,{stable:pairs.filter(p=>p[0]===p[1]).length,total:pairs.length}]
}))
const result={
  frozen:study.frozen,start:study.start,end:study.end,all,
  matched:summarize(matched),recovery:summarize(recovery),
  deepseek:summarize(rows.filter(r=>r.provider==='deepseek')),
  openai:summarize(rows.filter(r=>r.provider==='openai')),
  recallVsCompact:{all:paired(rows),matched:paired(matched),recovery:paired(recovery)},repeat,
  defaultGate:{noMatchedLoss:paired(matched).losses===0,
    atLeastTwoRecoveryWinsAndNoLoss:paired(recovery).wins>=2&&paired(recovery).losses===0,
    noUnsupportedSpecifics:all.recall.unsupported===0,
    medianInputWithinBudget:all.recall.medianInput<=all.compact.medianInput*1.15},
  store4096:{}
}
for(const method of ['all','page','topic']) {
  const selected=store.rows.filter(r=>r.mode===method&&r.pairs===4096)
  result.store4096[method]={active:sum(selected,'active'),required:sum(selected,'required'),
    obsoleteOrOther:sum(selected,'obsoleteOrOther'),maxEstimated:Math.max(...selected.map(x=>x.estimate)),
    p95minUs:Math.min(...selected.map(x=>x.p95us)),p95maxUs:Math.max(...selected.map(x=>x.p95us)),
    peakRSS:Math.max(...selected.map(x=>x.peakRSS))}
}
console.log(JSON.stringify(result,null,2))
