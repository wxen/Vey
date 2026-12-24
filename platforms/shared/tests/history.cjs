// SPDX-License-Identifier: MIT
// Run real preselection and native codecs against a local, in-memory transport.
"use strict";
const fs=require("node:fs"),path=require("node:path"),assert=require("node:assert/strict");
const {spawnSync}=require("node:child_process");
const root=path.resolve(__dirname,"../../..");
const source=fs.readFileSync(path.join(root,"platforms/shared/ui/app.js"),"utf8");
const begin=source.indexOf("function visibleTurns(");
const end=source.indexOf("async function runResearch(",begin);
assert(begin>=0 && end>begin,"Expected the production history helpers");
const plan=new Function("transferText",source.slice(begin,end)+"\nreturn boundedHistory;")(()=>false);
const fixture=path.join(process.env.VEY_TEST_DIR||path.join(root,".build/client-tests"),"outbound");
const pair=(u,a)=>[{role:"user",text:u},{role:"assistant",text:a}];
const filler=Array.from({length:25},(_,n)=>pair("Unrelated note "+n,"Small waves moved east. ".repeat(45))).flat();
const checkpoint=pair("Keep the project log.","Ready.");
const samples=[];
function sample(name,earlier,query,desired,exclude,options={}) {
  const records=[...checkpoint,...earlier,...(options.fill||filler),...(options.late||[]),{role:"user",text:query}];
  const history=plan(records,query,options.budget||1024,options.recover!==false);
  const packet={op:"chat",id:"offline",serviceId:"local",approvedService:"local",approvedRevision:3,
    budget:options.budget||1024,memories:[],...history};
  samples.push({name,packet,query,desired,exclude,complete:options.complete});
  return packet;
}
const expected="QUARTZ-9284", decoy="GARNET-572";
for(const [lang,query,request,answer,correction] of [
  ["en","Which gate did we choose for LANTERN73?","Record the gate for LANTERN73.",
    "The LANTERN73 gate is QUARTZ-9284.","Correction. The LANTERN73 gate is QUARTZ-9284."],
  ["zh","LANTERN73 最后定的登机口是哪个？","记录 LANTERN73 的登机口。",
    "LANTERN73 的登机口是 QUARTZ-9284。","更正，LANTERN73 的登机口改为 QUARTZ-9284。"],
  ["ja","LANTERN73 の搭乗口はどこですか？","LANTERN73 の搭乗口を記録。",
    "LANTERN73 の搭乗口は QUARTZ-9284 です。","訂正。LANTERN73 の搭乗口は QUARTZ-9284 に変更。"]
]) {
  const wrong=answer.replace(expected,decoy);
  sample(lang+"/answer",pair("Record that.",answer),query,expected,decoy);
  sample(lang+"/paired",pair(request,expected),query,expected,decoy);
  sample(lang+"/late",pair(request,"備考 ".repeat(1900)+answer),query,expected,decoy);
  sample(lang+"/middle",pair("Record that.","Notes. ".repeat(1120)+answer+" More.".repeat(940)),query,expected,decoy);
  sample(lang+"/similar-id",[...pair(request,answer),...pair(request.replace("73","730"),wrong.replace("73","730"))],
    query,expected,decoy);
  sample(lang+"/missing-id",pair("Record that.",wrong.replace("73","74")),query,null,decoy);
  sample(lang+"/recent-correction",pair(wrong,"Recorded."),query,expected,decoy,{late:pair(correction,"Updated.")});
  sample(lang+"/old-correction",[...pair(request,wrong),...pair(correction,"Updated.")],query,expected,decoy);
  sample(lang+"/disabled",pair("Record that.",answer),query,null,expected,{recover:false});
  const interrupted=pair(request,wrong);
  interrupted[1].failure={error:"cancelled"};
  const safe=sample(lang+"/interrupted",interrupted,query,null,decoy);
  assert(!JSON.stringify(safe).includes(decoy));
  sample(lang+"/short",pair(request,answer),query,expected,decoy,{fill:[],complete:true});
  if(process.argv.includes("--large")) {
    const lots=Array.from({length:1140},(_,i)=>pair("Block "+i,"Unrelated background. ".repeat(370))).flat();
    const big=sample(lang+"/oversize",pair("Record that.",answer),query,expected,decoy,{fill:lots,budget:16384});
    assert(Buffer.byteLength(JSON.stringify(lots))>8*1024*1024);
    assert(Buffer.byteLength(JSON.stringify(big))<128*1024);
  }
}
const wire=samples.map(s=>JSON.stringify(s.packet)).join("\n")+"\n";
const test=spawnSync(fixture,[],{input:wire,encoding:"utf8",maxBuffer:8*1024*1024});
if(test.error)throw test.error;
assert.equal(test.status,0,test.stderr);
const rows=test.stdout.trim().split("\n").map(line=>JSON.parse(line));
assert.equal(rows.length,samples.length);
for (const [index,r] of rows.entries()) {
  const {name,packet,query,desired,exclude,complete}=samples[index];
  assert.equal(r.calls,1,name);
  assert(r.reply.ok,name);
  const messages=r.sent.messages;
  const latest=messages.at(-1);
  assert.equal(latest.role,"user",name);
  assert(latest.content.endsWith(query),name);
  const text=messages.filter(m=>m.role!=="system").map(m=>m.content).join("\n");
  if(desired)assert(text.includes(desired),name);
  if(exclude)assert(!text.includes(exclude),name);
  const sensitive=messages.filter(m=>m.role==="system").map(m=>m.content).join("\n")+JSON.stringify(r.events);
  assert(!sensitive.includes(expected)&&!sensitive.includes(decoy),name);
  assert(r.reply.value.info.estimated<=packet.budget,name);
  if(complete)assert.equal(r.reply.value.info.recovered,0,name);
}
console.log("Offline history checks passed:",rows.length,"scenarios across en, zh and ja.");
