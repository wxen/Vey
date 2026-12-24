// SPDX-License-Identifier: MIT
// Offline synthetic exercise and replay. No HTTP implementation is present.
import fs from "node:fs";
import {deepStrictEqual as equal,ok} from "node:assert/strict";
import {cases, run, schedule} from "./session.mjs";
const [bin, file] = process.argv.slice(2);
ok(bin, "path to host directory required");
const records = file && fs.readFileSync(file, "utf8").trim().split("\n").map(line => JSON.parse(line));
if (records) equal(records.map(({id,arm}) => ({id,arm})), schedule);
const first = new Map();
let documents = 0, calculators = 0;
function packet(msg, finish, usage={prompt_tokens:20,completion_tokens:3,prompt_cache_hit_tokens:0}) {
  return {ms:0,status:200,data:{choices:[{message:msg,finish_reason:finish}],usage}};
}
function simulate(name, fields, n) {
  return packet({role:"assistant",content:null,reasoning_content:"fixture-" + n,
    tool_calls:[{id:"x" + n,type:"function",function:{name,arguments:JSON.stringify(fields)}}]},"tool_calls");
}
for (const [i,task] of schedule.entries()) {
  const target = cases.find(c=>c.id===task.id);
  const outcome = await run(task, bin, (body,t,n) => {
    if (n===1) first.set(t.id+"-"+t.arm, body);
    if (records) {
      const step = records[i].calls[n-1];
      if (step.status!==200) return {status:step.status,ms:0};
      const msg = {...step.message};
      if(step.continuation) msg.reasoning_content="fixture-"+n;
      return packet(msg,step.finish,{prompt_tokens:step.prompt,completion_tokens:step.reply,prompt_cache_hit_tokens:step.cached});
    }
    if (n===1 && body.tools) {
      ok(body.tools.some(t=>t.function.name==="document_find"));
      return simulate("document_find",{query:target.slug},n);
    }
    if (n===2) {
      ok(body.messages.at(-1).role==="tool" && body.messages.at(-1).content.includes(target.slug));
      documents++;
      if (body.tools?.some(t=>t.function.name==="calculate")) return simulate("calculate",{expression:"(3+5)*9"},n);
    }
    if (n===3) {
      equal(body.messages.at(-1).content,"72");
      calculators++;
    }
    return packet({role:"assistant",content:"TEST"},"stop");
  });
  if (records) {
    const expected=records[i];
    outcome.elapsed=expected.elapsed;
    outcome.calls.forEach((c,n)=>c.ms=expected.calls[n].ms);
    equal(outcome,expected);
  } else {
    equal(outcome.state,"complete");
    equal(outcome.denied,0);
  }
}
for(const c of cases) {
  const a=first.get(c.id+"-A"), experiment=first.get(c.id+"-C");
  if (experiment) {
    equal(experiment.tools.filter(x=>x.function.name==="calculate").length,1);
    equal({...experiment,tools:experiment.tools.filter(x=>x.function.name!=="calculate")},a);
  }
}
if(!records) {
  equal(documents,26);
  equal(calculators,10);
}
console.log("Verified",schedule.length,records?"recorded outcomes and visible bodies":"synthetic sessions",
            "including eight isolated calculator additions.");
