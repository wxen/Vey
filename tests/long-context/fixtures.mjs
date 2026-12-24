// SPDX-License-Identifier: MIT
import assert from 'node:assert/strict'
import {execFileSync} from 'node:child_process'
import {readFileSync} from 'node:fs'
import {fileURLToPath} from 'node:url'
import {join} from 'node:path'
import {createHash} from 'node:crypto'

export const root=fileURLToPath(new URL('.',import.meta.url))
export const plan=JSON.parse(readFileSync(join(root,'cases.json'),'utf8'))
export const hash=value=>createHash('sha256').update(value).digest('hex')
export const bytes=value=>Buffer.byteLength(JSON.stringify(value))
const clock=Date.parse(plan.day+'T00:00:00Z')

function filler(i) {
  const index=String(i+1).padStart(5,'0')
  const colors=['amber','cobalt','jade','plum','silver','copper','azure']
  const color=colors[(i*5)%colors.length]
  const place=['atelier','balcony','greenhouse','lobby','garden','kitchen','loft','pantry'][i%8]
  switch((i*7)%6) {
    case 0: return [
      'Journal '+index+'. For the '+place+', keep the '+color+' tile sample near a window. A pencil sketch should show the north wall in daylight, without artificial lighting.',
      'The daylight sketch will show the north wall. The sample stays by the window.']
    case 1:return [
      '备忘 '+index+'。盆栽第'+(i%21+1)+'号已经移到背阴处，周末要观察新叶颜色。先不要换花盆，记录一张叶面近照和一次土壤湿度。',
      '先观察叶面和土壤，保留原花盆。']
    case 2:return [
      '記録 '+index+'。今週の読書会は短編小説がテーマです。図書館に返す前に登場人物の名前と章ごとの感想をノートに残してください。',
      '読書ノートには人物の名前と各章の感想をまとめます。']
    case 3:return [
      'Archive '+index+'. The '+place+' photo set needs a neutral background. Keep the '+color+' swatch in a separate folder and mark the portrait orientation on the contact sheet.',
      'The image folder and contact sheet can be organized by orientation.']
    case 4:return [
      '备忘 '+index+'。这份菜谱用了烤番茄和罗勒，烤箱的温度刻度不清晰，下一次拍下旋钮的位置便于调整，做好后试一下冷藏的口感。',
      '下次可以记录旋钮位置和冷藏后的口感。']
    default:return [
      'Journal '+index+'. Try a quiet walk around the '+place+' before breakfast. Note the reflected light and keep the '+color+' sketchbook dry if there is heavy rain.',
      'The walking note includes a reminder to protect the sketchbook.']
  }
}

export function fixture(task,pairs=plan.livePairs,noteCount=plan.liveNotes) {
  assert.ok(pairs>=96 && noteCount>=8)
  const positions=new Map()
  for(const f of task.facts) {
    const position=f.at<0 ? pairs+f.at : Math.floor(f.at*pairs)
    assert.ok(!positions.has(position))
    positions.set(position,f)
  }
  const history=[],notes=[]
  for(let i=0;i<pairs;i++) {
    const f=positions.get(i)
    let [user,assistant]=filler(i)
    if(f) {
      user=f.text
      assistant=task.language==='ja'?'記録しました。':task.language==='zh'?'已记录。':'Recorded.'
      if(f.saved) {
        // Cross-chat copies are always verbatim earlier user statements.
        notes.push({id:f.id,text:f.text,updated:clock-(pairs-i)*60000,
          tags:[task.topic],source:'earlier-'+f.id,scope:'',pinned:!!f.pinned,enabled:true})
      }
    }
    history.push({role:'user',content:user},{role:'assistant',content:assistant})
  }
  const needed=noteCount-notes.length
  for(let i=0;i<needed;i++) {
    const fraction=(i+0.5)/needed
    notes.push({id:'index-'+i,text:filler(i+10000)[0],updated:clock-Math.round(fraction*pairs*60000),
                source:'unrelated-'+i,scope:'',pinned:false,enabled:true,tags:[]})
  }
  notes.sort((a,b)=>b.updated-a.updated||a.id.localeCompare(b.id))
  for(const f of task.facts.filter(x=>x.saved)) {
    assert.ok(history.some(m=>m.role==='user' && m.content===notes.find(n=>n.id===f.id).text))
  }
  const question={role:'user',content:task.question}
  return {task,pairs,history,notes,question}
}

export function request(f,{budget=24576,window=Infinity,memory=false,limit=350,policy=null,
                            memoryLimit=null,depth='low',notes=f.notes,checkpoint='',tools=false}={}) {
  const q={op:'prepare',depth,description:'native',tools,research:false,budget,
    messages:[...f.history.slice(-window),f.question],
    memory_enabled:memory,memories:memory?notes.filter(n=>n.enabled).slice(0,limit):[],checkpoint}
  if(policy) q.memory_mode=policy
  if(memoryLimit!==null) q.memory_limit=memoryLimit
  return q
}

export function run(cli,q,samples=1) {
  const response=JSON.parse(execFileSync(cli,[String(samples)],{
    input:JSON.stringify(q)+'\n',encoding:'utf8',maxBuffer:24*1024*1024
  }))
  if(!response.result.ok) throw Error('SDK error '+response.result.error.code)
  if(q.op==='prepare') {
    assert.ok(response.result.estimated_tokens<=q.budget)
    assert.ok(response.result.messages.at(-1).content.endsWith(q.messages.at(-1).content))
  }
  return response
}

export function measure(f,q,r) {
  const data=r.messages.map(x=>x.content??'').join('\n')
  const selected=new Set(r.used_memories)
  const types=new Map(f.task.facts.map(x=>[x.text,x.class]))
  const injected=q.memories.filter(n=>selected.has(n.id))
  const direct=new Set(r.messages.map(m=>m.content))
  const factIDs=kind=>f.task.facts.filter(x=>x.class===kind&&data.includes(x.text)).map(x=>x.id)
  const active=factIDs('active')
  const wanted=f.task.facts.filter(x=>x.class==='active').length
  const noise=['foreign','expired','superseded'].flatMap(factIDs)
  return {
    sourceMessages:f.history.length+1,
    suppliedMessages:q.messages.length,
    keptMessages:r.messages.length,
    suppliedNotes:q.memories.length,
    estimated:r.estimated_tokens,
    active,required:wanted,completeEvidence:active.length===wanted,noise,
    allFacts:active.length+noise.length===f.task.facts.length,
    selected:[...selected],
    relevant:injected.filter(n=>types.get(n.text)==='active').length,
    repeated:injected.filter(n=>direct.has(n.text)).length,
    notes:r.notes
  }
}

export function liveInputs(cli,task) {
  const f=fixture(task)
  const settings={full:{budget:65536},compact:{budget:4096},recall:{budget:4096,memory:true}}
  const outputs={}
  for(const arm of plan.arms) {
    const q=request(f,settings[arm])
    const {result}=run(cli,q)
    const metrics=measure(f,q,result)
    if(arm==='full') assert.equal(result.omitted_messages,0)
    if(task.group==='matched') assert.equal(metrics.allFacts,true)
    if(arm!=='full') assert.ok(result.omitted_messages>0)
    outputs[arm]={metrics,messages:result.messages,system:result.system}
  }
  // Hold the instruction text constant across presentations. The shared
  // contextual system string is generated by the shipped SDK for recall.
  for(const d of Object.values(outputs)) d.system=outputs.recall.system
  return outputs
}
