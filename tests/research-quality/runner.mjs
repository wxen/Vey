// SPDX-License-Identifier: MIT
// The always-offline exercise path uses only synthetic typed responses.
import assert from 'node:assert/strict'
import {spawn} from 'node:child_process'
import {createInterface} from 'node:readline'
import {createHash,randomUUID} from 'node:crypto'
import {existsSync,mkdirSync,mkdtempSync,readFileSync,rmSync,writeFileSync} from 'node:fs'
import {dirname,join,resolve} from 'node:path'
import {performance} from 'node:perf_hooks'
import {fileURLToPath,pathToFileURL} from 'node:url'

const root=dirname(fileURLToPath(import.meta.url))
const read=file=>JSON.parse(readFileSync(file,'utf8'))
const digest=s=>createHash('sha256').update(s).digest('hex')
const save=(file,data)=>writeFileSync(file,JSON.stringify(data,null,2)+'\n',{mode:0o600,flag:'wx'})
const design=read(join(root,'cases.json'))
const sourceFiles=['cases.json','rubric.md','runner.mjs','Host.swift','sources.json','build.sh']
const hashes=Object.fromEntries(sourceFiles.map(x=>[x,digest(readFileSync(join(root,x)))]))
const frozen=digest(JSON.stringify(hashes))
const size=x=>Buffer.byteLength(x,'utf8')
const number=n=>Number.isFinite(n)&&n>=0?Math.round(n):0
const ns=t=>Math.round(t*1000)
const positive=arr=>arr.filter(Boolean).length
const task=id=>design.scenarios.find(s=>s.id===id)
const maximum=22

function sourceIDs(d,text) {
  return d.docs.filter(entry=>text.includes(entry.id)).map(entry=>entry.id)
}
function flatten(value) {
  if (typeof value==='string') return value
  if (Array.isArray(value)) return value.map(flatten).join('\n')
  if (value&&typeof value==='object') return Object.values(value).map(flatten).join('\n')
  return ''
}
function response(provider,r) {
  if(provider==='deepseek') return {
    model:'deepseek-flash',
    choices:[{index:0,finish_reason:r.complete?'stop':'length',message:{role:'assistant',content:r.text}}],
    usage:{prompt_tokens:r.input,completion_tokens:r.output}
  }
  return {
    model:'gpt-6.3-astra',status:r.complete?'completed':'incomplete',
    output:[{type:'message',role:'assistant',content:[{type:'output_text',text:r.text}]}],
    usage:{input_tokens:r.input,output_tokens:r.output}
  }
}
async function synthetic() {
  await new Promise(resolve=>setTimeout(resolve,28))
  return {status:200,complete:true,input:12,output:4,cached:0,text:'Synthetic evidence A1 B1.'}
}
function workerAngle(payload) {
  return JSON.parse(payload.messages.at(-1).content.split('\n')[0]).angle
}
function makeStudy(cli,adapter,temp) {
  let attempts=0
  const workerTemplates=new Map(),singleInputs=new Map()
  const counted=async (provider,body)=>{
    if(++attempts>maximum)throw Error('attempt bound')
    try {return await adapter(provider,body)}
    catch {return {status:0,complete:false,input:0,output:0,text:''}}
  }

  async function arm(spec,position) {
    const [id,provider,depth,mode]=spec
    const d=task(id), research=mode!=='single', directory=mkdtempSync(join(temp,'vey-research-'))
    const input={provider,depth,research,question:d.question,docs:d.docs,budget:design.budget,
                 outputCap:design.outputCap}
    const child=spawn(cli,[directory],{env:{LANG:'en_US.UTF-8'},stdio:['pipe','pipe','ignore']})
    const output=createInterface({input:child.stdout})
    const closed=new Promise(resolve=>child.once('close',resolve))
    const limit=setTimeout(()=>child.kill(),350000)
    child.stdin.write(JSON.stringify(input)+'\n')
    let start,elapsedUs,answer='',complete=false,parentPhase=false,estimate=0
    const pending=[],calls=[]
    const send=async (packet,role)=>{
      const b=packet.body, isWorker=role!=='parent'
      const requested=isWorker?'medium':depth
      const applied=provider==='deepseek'?b.reasoning_effort:b.reasoning?.effort
      const expected=provider==='deepseek'?'high':requested
      assert.equal(applied,expected)
      assert.equal(b.model,provider==='deepseek'?'deepseek-flash':'gpt-6.3-astra')
      assert.equal(b.stream,false)
      assert.equal(b.max_tokens??b.max_output_tokens,design.outputCap)
      if(provider==='deepseek')assert.equal(b.thinking.type,'enabled')
      else assert.equal(b.store,false)
      assert.ok(!b.tools && !b.apiKey && !b.headers)
      const raw=JSON.stringify(b), hash=digest(raw)
      const userInput=provider==='deepseek'?b.messages.filter(m=>m.role==='user'):b.input
      const visible=flatten(userInput)
      assert.ok(visible.includes(d.question))
      const records=d.docs.filter(doc=>visible.includes(doc.text)).map(doc=>doc.id)
      if(!research||isWorker)assert.equal(records.length,d.docs.length)
      if(isWorker) {
        const key=id+'-'+role
        if(workerTemplates.has(key))assert.equal(hash,workerTemplates.get(key))
        workerTemplates.set(key,hash)
      } else if(!research) {
        const h=digest(visible.replaceAll('user\n',''))
        if(singleInputs.has(id))assert.equal(h,singleInputs.get(id))
        singleInputs.set(id,h)
      }
      const beginUs=ns(performance.now()-start)
      const result=await counted(provider,b)
      const endUs=ns(performance.now()-start)
      const text=typeof result.text==='string'?result.text:''
      const status=number(result.status)
      const ok=status===200 && text.length>0
      const finished=ok&&result.complete===true
      const item={
        role,requested,applied,requestDigest:hash,userDigest:digest(visible),requestBytes:size(raw),
        completeRecords:records,startUs:beginUs,endUs,wallUs:endUs-beginUs,status,finished,
        input:number(result.input),cached:number(result.cached),output:number(result.output),
        answerBytes:size(text),sourceMentions:sourceIDs(d,text)
      }
      calls.push(item)
      const wire={id:packet.id,ok,response:ok?response(provider,{...item,text,complete:finished}):{}}
      child.stdin.write(JSON.stringify(wire)+'\n')
    }
    try {
      for await(const line of output) {
        const item=JSON.parse(line)
        if(item.kind==='start') {start=performance.now();continue}
        if(item.kind==='parent') {parentPhase=true;estimate=item.estimate;continue}
        if(item.kind==='failure')break
        if(item.kind==='final') {
          elapsedUs=ns(performance.now()-start)
          complete=item.complete&&calls.some(c=>c.role==='parent'&&c.finished)
          answer=complete?item.text:''
          break
        }
        assert.equal(item.kind,'request')
        if(parentPhase) {await send(item,'parent');continue}
        assert.ok(research && pending.length<3)
        pending.push(item)
        if(pending.length===3) {
          // Same dispatch order and same worker bodies, only permitted overlap changes.
          const sorted=pending.slice().sort((a,b)=>workerAngle(a.body).localeCompare(workerAngle(b.body),'en'))
          if(mode==='serial') for(const [n,p] of sorted.entries())await send(p,'worker'+(n+1))
          else await Promise.all(sorted.map((p,n)=>send(p,'worker'+(n+1))))
        }
      }
      elapsedUs??=ns(performance.now()-(start??performance.now()))
    } finally {
      clearTimeout(limit)
      child.stdin.end()
      if(child.exitCode===null)child.kill()
      await closed
      rmSync(directory,{recursive:true,force:true})
    }
    const label=randomUUID().slice(0,12)
    const workers=calls.filter(c=>c.role!=='parent')
    const parent=calls.find(c=>c.role==='parent')
    const span=workers.length?Math.max(...workers.map(x=>x.endUs))-Math.min(...workers.map(x=>x.startUs)):0
    const peak=workers.length?Math.max(...workers.map(x=>positive(workers.map(y=>y.startUs<=x.startUs&&y.endUs>x.startUs)))):0
    const sum=key=>calls.reduce((n,c)=>n+c[key],0)
    const length=id==='voice'?answer.trim().split(/\s+/u).filter(Boolean).length:[...answer.trim()].length
    const info={label,position,id,mode,provider,depth,complete,length,withinLength:length<=(id==='voice'?110:180),
                wallUs:elapsedUs,workerSpanUs:span,workerSumUs:workers.reduce((s,c)=>s+c.wallUs,0),peak,
                parentEstimate:estimate,parentInput:parent?.input??0,parentUs:parent?.wallUs??0,
                totalInput:sum('input'),totalOutput:sum('output'),totalCached:sum('cached'),calls}
    return {info,blind:{label,id,complete,answer,length}}
  }
  return {arm,attempts:()=>attempts}
}

async function execute(cli,adapter,folder,offline) {
  if(existsSync(folder))throw Error('Use a fresh output folder')
  mkdirSync(folder,{mode:0o700})
  const study=makeStudy(resolve(cli),adapter,folder)
  const arms=[],masked=[]
  const started=new Date().toISOString()
  for(const [index,spec] of design.schedule.entries()){
    const {info,blind}=await study.arm(spec,index)
    arms.push(info);masked.push(blind)
    if(offline) {
      assert.equal(info.calls.length,spec[3]==='single'?1:4)
      assert.equal(info.peak,spec[3]==='parallel'?3:spec[3]==='serial'?1:0)
      assert.ok(info.complete)
    }
  }
  const ended=new Date().toISOString()
  assert.ok(study.attempts()<=maximum)
  if(offline)assert.equal(study.attempts(),maximum)
  assert.equal(new Set(masked.map(x=>x.label)).size,masked.length)
  save(join(folder,'allocation.json'),{frozen,hashes,started,ended,attempts:study.attempts(),arms})
  save(join(folder,'masked.json'),masked.sort((a,b)=>a.label.localeCompare(b.label)))
  console.log(offline?'Offline schedule validated.':'Masked notes ready for review.',frozen)
}

function reveal(folder,file) {
  const audit=read(join(folder,'audit.json'))
  const answers=read(join(folder,'masked.json'))
  assert.equal(answers.length,10)
  assert.equal(Object.keys(audit).length,answers.length)
  for(const a of answers) {
    const votes=audit[a.label]
    assert.ok(Array.isArray(votes)&&votes.length===6&&votes.every(v=>[0,1].includes(v)))
    if(!a.complete) assert.equal(positive(votes),0)
  }
  const trial=read(join(folder,'allocation.json'))
  assert.equal(trial.frozen,frozen)
  trial.judgmentDigest=digest(readFileSync(join(folder,'audit.json')))
  trial.arms=trial.arms.map(({label,...arm})=>{
    const bits=audit[label],essential=arm.id==='voice'?[1,2,3,4]:[0,1,4]
    return {...arm,bits,score:positive(bits),
            useful:arm.complete&&arm.withinLength&&positive(bits)>=5&&essential.every(i=>bits[i]===1)}
  })
  save(file,trial)
  console.log('Exported aggregate counters and per-call measurements.')
}

const [action,...args]=process.argv.slice(2)
if(action==='exercise'&&args.length===2)await execute(args[0],synthetic,args[1],true)
else if(action==='sample'&&args.length===3){
  const {deliver}=await import(pathToFileURL(resolve(args[1])))
  await execute(args[0],deliver,args[2],false)
} else if(action==='reveal'&&args.length===2)reveal(...args)
else throw Error('Use exercise CLI FOLDER, sample CLI ADAPTER FOLDER, or reveal FOLDER FILE')
