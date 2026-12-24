// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { randomUUID, createHash } from 'node:crypto'
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { join, resolve } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'
import { score } from './score.mjs'

const here = fileURLToPath(new URL('.',import.meta.url))
const read = path => JSON.parse(readFileSync(path,'utf8'))
const study = read(join(here,'cases.json'))
const files = ['cases.json','score.mjs','prepare.cpp','protocol.md','run.mjs','../../vendor/agents-sdk/src/agents.cpp']
const digest = data => createHash('sha256').update(data).digest('hex')
const identities = Object.fromEntries(files.map(file=>[file,digest(readFileSync(join(here,file)))]))
const freeze = digest(JSON.stringify(identities))
const save = (path,value) => writeFileSync(path,JSON.stringify(value,null,2)+'\n',{mode:0o600,flag:'wx'})

const canonical = ['direct','vey','candidate']
const permutations = [
  ['direct','vey','candidate'],['candidate','vey','direct'],
  ['direct','candidate','vey'],['vey','candidate','direct'],
  ['vey','direct','candidate'],['candidate','direct','vey']
]
const order = ['included','price','venue','zone','staff','additional','doors','union','included','venue']

function plan(cli) {
  assert.equal(study.providers.length,3)
  const templates = new Map()
  for(const c of study.cases) {
    const messages=[{role:'user',content:c.prompt}]
    const input={op:'prepare',depth:study.depth,description:'native',tools:false,research:false,
                 memory_enabled:false,messages,budget:8192}
    const r=JSON.parse(execFileSync(cli,{input:JSON.stringify(input)+'\n',encoding:'utf8'}))
    assert.equal(r.ok,true)
    assert.deepEqual(r.messages,messages)
    assert.deepEqual(r.used_memories,[])
    assert.equal(r.omitted_messages,0)
    assert.equal(r.depth,study.depth)
    templates.set(c.id,{messages,systems:{direct:'',vey:r.system,candidate:r.system+study.candidate}})
  }
  const slots=[]
  for(const [i,provider] of study.providers.entries()) {
    let pair=0
    for(const [position,id] of order.entries()) {
      const repeat=position>=8?2:1
      const task=study.cases.find(c=>c.id===id)
      const arms=task.focused ? permutations[(2*i+repeat-1+(id==='venue'?2:0))%6]
        : (i+pair++)%2 ? ['vey','direct'] : ['direct','vey']
      const {messages,systems}=templates.get(id)
      assert.deepEqual([...arms].sort(),canonical.slice(0,task.focused?3:2).sort())
      for(const [slot,arm] of arms.entries()) {
        slots.push({provider,id,repeat,slot,arm,system:systems[arm],messages})
      }
    }
  }
  assert.equal(slots.length,72)
  assert.equal(slots.filter(x=>x.arm==='direct').length,30)
  assert.equal(slots.filter(x=>x.arm==='vey').length,30)
  assert.equal(slots.filter(x=>x.arm==='candidate').length,12)
  return slots
}

async function sample(cli,adapterPath,output) {
  const slots=plan(cli)
  mkdirSync(output,{mode:0o700,recursive:false})
  const adapter=await import(pathToFileURL(resolve(adapterPath)))
  const assignments=[],answers=[]
  const started=new Date().toISOString()
  const numeric=n=>Number.isFinite(n)&&n>=0?Math.round(n):0
  await Promise.all(study.providers.map(async provider=>{
    for(const q of slots.filter(x=>x.provider===provider)) {
      const key=randomUUID().slice(0,12)
      const {id,repeat,slot,arm,system,messages}=q
      const request={provider,system,messages:structuredClone(messages),depth:study.depth,cap:study.maxOutputTokens}
      let result
      try {result=await adapter.run(request)} catch {result={}}
      const complete=Boolean(study.models[provider]===result.model && result.complete===true && result.status===200 && typeof result.text==='string'
                             && result.text.trim().length && result.text.length<=8192)
      assignments.push({key,provider,id,repeat,slot,arm,complete,status:numeric(result.status),input:numeric(result.input),
                        output:numeric(result.output),ms:numeric(result.latency)})
      answers.push({key,id,text:complete?result.text:'',complete})
    }
  }))
  assert.equal(new Set(answers.map(x=>x.key)).size,72)
  answers.sort((a,b)=>a.key.localeCompare(b.key))
  save(join(output,'allocation.json'),{freeze,started,ended:new Date().toISOString(),assignments})
  save(join(output,'masked.json'),answers)
  const rated=answers.map(({id,text,complete,key})=>({key,...score({id,text,complete})}))
  save(join(output,'primary.json'),rated)
  save(join(output,'review.json'),answers.filter(x=>['price','zone','staff','doors'].includes(x.id)))
  console.log('Masked responses ready. Record secondary judgments before reveal.')
}

function reveal(output,destination) {
  const audit=read(join(output,'audit.json'))
  const primary=read(join(output,'primary.json'))
  const review=read(join(output,'review.json'))
  assert.equal(review.length,24)
  assert.equal(Object.keys(audit).length,24)
  for(const row of review) assert.equal(typeof audit[row.key],'boolean')
  const allocation=read(join(output,'allocation.json'))
  assert.equal(allocation.freeze,freeze)
  const rows=allocation.assignments.map(({key,...meta})=>{
    const {bits,pass}=primary.find(x=>x.key===key)
    return {...meta,bits,pass,semantic:audit[key]??pass}
  })
  assert.equal(rows.length,72)
  save(destination,{freeze,identities,started:allocation.started,ended:allocation.ended,rows})
  console.log('72 de-identified trial records written.')
}

const [command,...args]=process.argv.slice(2)
if(command==='check' && args.length===1) {
  const slots=plan(args[0])
  console.log(JSON.stringify({freeze,identities,count:slots.length},null,2))
} else if(command==='sample' && args.length===3) {
  await sample(...args)
} else if(command==='reveal' && args.length===2) {
  reveal(...args)
} else {
  throw Error('Use check CLI, sample CLI ADAPTER PRIVATE_DIR, or reveal PRIVATE_DIR FILE')
}
