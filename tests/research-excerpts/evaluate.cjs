"use strict";
const {corpus,seed}=require("./corpus.cjs");
const {policies,gap,omit,estimate,message}=require("./policies.cjs");
const assert=require("node:assert/strict");
const fs=require("node:fs");
const totals={},rows=[];
function track(key,name,v,old,hits,baseline,tokens,prior) {
  const t=(totals[key]??={})[name]??={n:0,head:0,mid:0,end:0,hit:0,win:0,loss:0,full:0,dual:0,up:0,min:0,max:0,sum:0,bytes:0};
  t.n++;t.bytes+=Buffer.byteLength(v);
  if(hits.length===3){t.head+=hits[0];t.mid+=hits[1];t.end+=hits[2];t.full+=hits.every(Boolean);}
  else t.hit+=hits[0];
  const i=hits.length===3?1:0;
  t.win+=hits[i]&&!baseline[i]?1:0;t.loss+=baseline[i]&&!hits[i]?1:0;
  t.dual+=v===old;t.up+=tokens>prior;t.max=Math.max(t.max,tokens-prior);t.min=Math.min(t.min,tokens-prior);t.sum+=tokens-prior;
}
for(const {id,lang,form,size,group,text,marks} of corpus()) {
  const all=policies(text);
  const hit=s=>marks.map(([pos,fact])=>Number(s.includes(fact)));
  const base=hit(all.A),prior=estimate(message(all.A));
  const result={id,lang,form,size,group,offsets:marks.map(row=>row[0])};
  for(const [name,v] of Object.entries(all)) {
    assert(Buffer.byteLength(v)<=4096);assert(!v.includes("�"));
    if(name!=="P")assert(v===all.A?v.split(gap).length===2:v.split(omit).length===3);
    const hits=hit(v),tokens=estimate(message(v));
    for(const key of [group,group+"-"+lang,group+"-"+size,"all"])track(key,name,v,all.A,hits,base,tokens,prior);
    result[name]=[hits.join(""),tokens-prior,Buffer.byteLength(v)];
  }
  rows.push(result);
}
fs.writeFileSync("totals.json",JSON.stringify(totals,null,2)+"\n");
fs.writeFileSync("scores.ndjson",rows.map(JSON.stringify).join("\n")+"\n");
console.log("Seed",seed,"Rows",rows.length);
for(const key of ["anchor","random","random-en","random-zh","random-ja","edge","dense","all"]){console.log(key);console.table(totals[key]);}
