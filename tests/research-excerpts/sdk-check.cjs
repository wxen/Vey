"use strict";
const {corpus}=require("./corpus.cjs");
const {policies,estimate,message,sources,query}=require("./policies.cjs");
const assert=require("node:assert/strict");
const fs=require("node:fs");
const {spawnSync}=require("node:child_process");
const totals=require("./totals.json");
const counts={},frames=new Set();
let workers=0,checks=0,actual=0;
function send(packets) {
  const r=spawnSync("./native-check",[],{input:packets.map(row=>JSON.stringify(row)).join("\n")+"\n",encoding:"utf8",maxBuffer:32*1024*1024});
  assert.equal(r.status,0,r.stderr);
  const rows=r.stdout.trim().split("\n").map(JSON.parse);
  assert.equal(rows.length,packets.length);
  return rows;
}
function inspect(batch){
 const probes=[],aliases=[];
 for(const row of batch){
   const unique=new Map();
   const all=policies(row.text);
   for(const name of ["A","P","B","C","D","E"]){
     const projected=all[name];
     if(!unique.has(projected)){
       unique.set(projected,probes.length);
       probes.push({id:"m"+row.id+name,report:name==="A"?row.text:projected,projected});
     }
     aliases.push({name,row,index:unique.get(projected),baseline:unique.get(all.A)});
   }
 }
 const merged=send(probes.map(p=>({op:"merge",id:p.id,query,reports:[{id:"worker",text:p.report,sources}]})));
 const requests=merged.map((r,i)=>{
   const p=probes[i];assert.equal(r.calls,0);assert(r.reply.ok);
   const v=r.reply.value;
   assert.deepEqual(v.source_ids,sources);
   assert.deepEqual(v.messages,[message(p.projected)]);
   return {op:"chat",id:"q"+p.id,serviceId:"local",approvedService:"local",approvedRevision:3,memories:[],research:true,budget:16384,
     retrievalQuery:query,instructions:v.system,messages:v.messages};
 });
 const native=send(requests);
 const measurements=native.map((r,i)=>{
   assert.equal(r.calls,1);assert(r.reply.ok);
   const current=r.sent.messages.at(-1);
   assert.deepEqual(current,requests[i].messages[0]);
   const data=JSON.parse(current.content.split("\n")[1]);
   assert.equal(data[0].text,probes[i].projected);
   const tokens=r.reply.value.info.estimated;
   frames.add(tokens-estimate(current));
   return {tokens,text:data[0].text};
 });
 for(const {name,row,index,baseline} of aliases){
   const got=measurements[index],prior=measurements[baseline];
   const delta=got.tokens-prior.tokens;
   const t=counts[name]??={n:0,up:0,min:0,max:0,sum:0,random:0,anchor:0,dense:0,edge:0};
   t.n++;t.up+=delta>0;t.max=Math.max(t.max,delta);t.min=Math.min(t.min,delta);t.sum+=delta;
   t[row.group]+=row.marks.every(([,fact])=>got.text.includes(fact));
   checks++;
 }
 actual+=native.length;
 workers+=batch.length;
 if(workers%720===0)console.log("Verified",workers,"reports through the real SDK");
}
let batch=[];
for(const row of corpus()){batch.push(row);if(batch.length===36){inspect(batch);batch=[];}}
if(batch.length)inspect(batch);
assert.equal(frames.size,1);
for(const [name,v] of Object.entries(counts)){
 const a=totals.all[name];
 for(const key of ["n","up","min","max","sum"])assert.equal(v[key],a[key]);
 for(const key of ["anchor","dense"])assert.equal(v[key],totals[key][name].full);
 for(const key of ["random","edge"])assert.equal(v[key],totals[key][name].hit);
}
console.table(counts);
console.log(workers,"reports,",checks,"policy outputs,",actual,"distinct per-document native synthesis calls using in-memory transport. Identical outputs reused within each report.");
console.log("Token estimates matched projected user-message charge plus",Array.from(frames)[0],"framing and instruction units in every case.");
console.log("All retention totals and estimate deltas verified.");
