// SPDX-License-Identifier: MIT
// Offline stress probes. Every response is generated locally. The function
// below never loads the external delivery module or opens a network connection.
import {strict as assert} from 'node:assert'
import {spawn} from 'node:child_process'
import {createInterface} from 'node:readline'
import {fileURLToPath} from 'node:url'
import {readFileSync,mkdtempSync,rmSync} from 'node:fs'
import {dirname,join,resolve} from 'node:path'
import {tmpdir} from 'node:os'

const root=dirname(fileURLToPath(import.meta.url))
const design=JSON.parse(readFileSync(join(root,'cases.json'),'utf8'))
const [binary]=process.argv.slice(2)
if(!binary)throw Error('Usage: node budgets.mjs HOST')

function answer(id,text,status) {
  return {id,ok:status!=='transport',response:{
    model:'deepseek-flash',choices:[{index:0,finish_reason:status==='limit'?'length':'stop',
      message:{role:'assistant',content:text}}],usage:{prompt_tokens:1,completion_tokens:1}}}
}
async function trial(scenario,budget,condition) {
  const folder=mkdtempSync(join(tmpdir(),'vey-research-'))
  const child=spawn(resolve(binary),[folder],{env:{LANG:'en_US.UTF-8'},stdio:['pipe','pipe','ignore']})
  const closed=new Promise(resolve=>child.once('close',resolve))
  const output=createInterface({input:child.stdout})
  const timer=setTimeout(()=>child.kill(),30000)
  const setup={provider:'deepseek',depth:'high',research:true,question:scenario.question,
               docs:scenario.docs,budget,outputCap:design.outputCap}
  let final=false,requests=0,estimate=null,partialIncluded=false,tailIncluded=false,missingReports=false
  child.stdin.write(JSON.stringify(setup)+'\n')
  try {
    for await (const line of output) {
      const data=JSON.parse(line)
      if (data.kind==='failure')break
      if (data.kind==='parent')estimate=data.estimate
      if (data.kind==='final'){final=data.complete;break}
      if (data.kind!=='request')continue
      requests++
      const parent=estimate!==null
      const send=message=>child.stdin.write(JSON.stringify(message)+'\n')
      if(parent) {
        const content=data.body.messages.at(-1).content
        partialIncluded=content.includes('PARTIAL_RECORD')
        tailIncluded=content.includes('END_OF_REVIEW')
        missingReports=content.includes('Missing reports')
        send(answer(data.id,'Done','ok'))
      } else if(condition==='oneLimit'&&requests===1) {
        send(answer(data.id,'PARTIAL_RECORD','limit'))
      } else if(condition==='oneFailure'&&requests===1) {
        send(answer(data.id,'','transport'))
      } else if(condition==='allFailed') {
        send(answer(data.id,'','transport'))
      } else {
        const phrase=scenario.id==='voice'?'Synthetic text. ':'离线材料。'
        const times=condition==='wide'?300:12
        send(answer(data.id,phrase.repeat(times)+'END_OF_REVIEW','ok'))
      }
    }
    assert.ok(requests>=3 && requests<=4)
    return {id:scenario.id,condition,budget,requests,estimate,final,partialIncluded,tailIncluded,missingReports}
  } finally{
    clearTimeout(timer)
    child.stdin.end()
    if(child.exitCode===null)child.kill()
    await closed
    rmSync(folder,{recursive:true,force:true})
  }
}
const results=[]
for(const scenario of design.scenarios) {
  for(const budget of [4096,8192,24576]) {
    for(const condition of ['short','wide'])results.push(await trial(scenario,budget,condition))
  }
  for(const condition of ['oneLimit','oneFailure','allFailed'])
    results.push(await trial(scenario,24576,condition))
}
console.log(JSON.stringify(results,null,2))
