// SPDX-License-Identifier: MIT
// Offline analysis. No provider, credential or network dependency.
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { createHash } from 'node:crypto'
import { join } from 'node:path'

const root=fileURLToPath(new URL('.',import.meta.url))
const trials=JSON.parse(readFileSync(process.argv[2]??join(root,'results.json'),'utf8'))
const protocol=JSON.parse(readFileSync(join(root,'cases.json'),'utf8'))
const digest=data=>createHash('sha256').update(data).digest('hex')
assert.equal(digest(JSON.stringify(trials.identities)),trials.freeze)
for(const filename of ['cases.json','score.mjs','protocol.md','prepare.cpp','run.mjs']) {
  assert.equal(digest(readFileSync(join(root,filename))),trials.identities[filename])
}
const rows=trials.rows
const report={freeze:trials.freeze}
const sum=ns=>ns.reduce((a,b)=>a+b,0)
const count=(group,condition)=>group.filter(condition).length
const median=ns=>{
  if(!ns.length) return null
  const xs=ns.slice().sort((a,b)=>a-b)
  return (xs[Math.floor((xs.length-1)/2)]+xs[Math.floor(xs.length/2)])/2
}
const arms=['direct','vey','candidate']
function armSummary(group) {
  return Object.fromEntries(arms.map(arm=>{
    const rs=group.filter(r=>r.arm===arm)
    return [arm,{
      n:rs.length,completed:count(rs,r=>r.complete),passed:count(rs,r=>r.pass),
      semantic:count(rs,r=>r.semantic),input:sum(rs.map(r=>r.input)),output:sum(rs.map(r=>r.output)),
      median_ms:median(rs.filter(r=>r.complete).map(r=>r.ms))
    }]
  }).filter(([,value])=>value.n))
}
const key=r=>[r.provider,r.id,r.repeat].join('/')
assert.equal(rows.length,72)
assert.equal(new Set(rows.map(r=>key(r)+'/'+r.arm)).size,72)
for(const provider of protocol.providers) for(const t of protocol.cases) {
  for(let repeat=1; repeat<=(t.focused?2:1); ++repeat) {
    const block=rows.filter(r=>r.provider===provider&&r.id===t.id&&r.repeat===repeat)
    const expected=arms.slice(0,t.focused?3:2)
    assert.deepEqual(block.map(r=>r.arm).sort(),expected.slice().sort())
    assert.deepEqual(block.map(r=>r.slot).sort(),expected.map((_,i)=>i))
  }
}
for(const r of rows) {
  assert.equal(r.pass, r.complete && Object.values(r.bits).every(Boolean))
  assert.equal(typeof r.semantic,'boolean')
}
function paired(group,treatment,control='direct',metric='pass') {
  const active=group.filter(r=>r.arm===treatment)
  const result={won:0,lost:0,bothPassed:0,bothFailed:0}
  for(const a of active) {
    const b=group.find(r=>r.arm===control&&key(r)===key(a))
    assert.ok(b)
    const label=a[metric]?(b[metric]?'bothPassed':'won'):(b[metric]?'lost':'bothFailed')
    result[label]++
  }
  return result
}
function stability(group,arm) {
  const repeated=group.filter(r=>r.arm===arm&&r.repeat===2)
  const comparisons=repeated.map(r=>{
    const prev=group.find(a=>a.arm===r.arm&&a.id===r.id&&a.provider===r.provider&&a.repeat===1)
    assert.ok(prev)
    return {provider:r.provider,id:r.id,first:prev.pass,second:r.pass}
  })
  return {pairs:repeated.length,agreement:count(comparisons,r=>r.first===r.second),
    repeatSuccess:count(comparisons,r=>r.first&&r.second),comparisons}
}
function collapsed(group,arm,metric) {
  const blocks=new Map()
  for(const r of group.filter(r=>r.arm===arm)){
    const k=r.provider+'/'+r.id
    if(!blocks.has(k)) blocks.set(k,[])
    blocks.get(k).push(Number(r[metric]))
  }
  return {n:blocks.size,passed:sum([...blocks.values()].map(xs=>sum(xs)/xs.length))}
}

report.all=armSummary(rows)
report.perProvider=Object.fromEntries(protocol.providers.map(p=>[p,armSummary(rows.filter(r=>r.provider===p))]))
report.perCase=Object.fromEntries(protocol.cases.map(t=>[t.id,armSummary(rows.filter(r=>r.id===t.id))]))
const focus=rows.filter(r=>protocol.cases.find(c=>c.id===r.id).focused)
report.focus=armSummary(focus)
report.mainPair=paired(rows,'vey')
report.semanticPair=paired(rows,'vey','direct','semantic')
report.candidateVsVey=paired(focus,'candidate','vey')
report.candidateVsDirect=paired(focus,'candidate')
report.stability=Object.fromEntries(arms.map(arm=>[arm,stability(rows,arm)]))
report.equalWeight=Object.fromEntries(['direct','vey'].map(arm=>[arm,{
  mechanical:collapsed(rows,arm,'pass'),semantic:collapsed(rows,arm,'semantic')
}]))
console.log(JSON.stringify(report,null,2))
