// SPDX-License-Identifier: MIT
// Shared renderer + actual local SDKs and provider packets. The in-memory
// fixture handles every model response and the two MCP discovery messages.
"use strict";
const assert=require("node:assert/strict");
const {spawnSync}=require("node:child_process");
const {setup}=require("./context.cjs");
const driver=require("./driver-path.cjs")("outbound");
const routes={searchId:"search",readId:"reader",mcpId:"mcp",tools:true};
const local=["calculate","local_time"];
const web=[...local,"page_read","web_search"];
const all=[...web,"remote__lookup"];
const names=row=>(row.sent.tools||[]).map(t=>t.function.name);
function native(q,error="") {
  const proc=spawnSync(driver,[],{encoding:"utf8",input:JSON.stringify(q)+"\n"});
  assert.equal(proc.status,0,proc.stderr);
  const result=JSON.parse(proc.stdout);
  assert.equal(result.reply.ok,!error,JSON.stringify(result.reply));
  if(error)assert.equal(result.reply.error,error);
  return result;
}
function open(platform,lang,temporary=false,preferences=routes) {
  const app=setup(platform,lang,{prefs:{...preferences,confirmEvery:false},thread:{temporary}});
  const config=app.api.scope().config;
  app.api.setConfig({...config,services:[...config.services,{id:"reader",name:"Reader",
    provider:"tavily",keyless:true,baseURL:"https://api.tavily.com"}]});
  for(const op of ["effort.preview","research","merge"])app.bridge[op]=(q,done)=>{
    const result=native(q);
    assert.equal(result.calls+result.discovery,0);
    done(result.reply.value);
  };
  return app;
}
async function choose(app,count="auto",custom="") {
  const opening=app.api.chooseResearch();
  await app.decide("yes",dialog=>{
    const box=dialog.querySelector("select");
    assert.equal(box.value,"auto");
    box.value=count;box.events.change({});
    if(custom) {
      const first=dialog.querySelector("textarea");
      first.value=custom;first.events.input({});
    }
  });
  await opening;
}
async function run(platform,lang,query,count,manual="auto",custom="",temporary=false) {
  const app=open(platform,lang,temporary);
  const {ids,t,api,requests,transport,store}=app;
  await choose(app,manual,custom);
  ids.draft.value=query;
  const send=api.sendMessage();
  await app.decide("send",dialog=>{
    assert(dialog.textContent.includes(t("researchPlannedCalls")+" · "+(count+1)));
    assert(dialog.textContent.includes("lookup.invalid")&&dialog.textContent.includes("mcp.invalid"));
    assert(dialog.textContent.includes("api.tavily.com")&&dialog.textContent.includes(t("connectorConsent")));
    assert.equal(!!dialog.querySelector("select"),!!count);
    assert.equal(!!dialog.querySelector(".research-worker"),!!count);
    if(custom)assert(dialog.textContent.includes(custom));
    assert.equal(transport.length,0);
  });
  await send;
  const jobs=requests.filter(x=>x.op==="chat");
  assert.equal(jobs.length,count+1);
  assert.equal(requests.filter(x=>x.op==="merge").length,Number(count>0));
  for(const [i,job] of jobs.slice(0,-1).entries()){
    assert(job.researchWorker&&!job.mcpId&&!job.readId&&!job.searchId&&!job.approvedMainTools);
    assert(job.approvedWorker.count===count&&!job.memories.length&&!job.historyEvidence.length);
    assert.deepEqual(names(transport[i]),local);
    assert.equal(transport[i].discovery,0);
  }
  const main=jobs.at(-1);
  assert(!main.researchWorker&&!main.approvedResearchSearch);
  assert.equal(main.research,count>0);
  assert.equal(main.mcpId,"mcp");assert.equal(main.searchId,"search");assert.equal(main.readId,"reader");
  if(count)assert.equal(main.approvedMainTools.readId,"reader");
  assert.equal(transport.at(-1).discovery,2);
  assert.deepEqual(names(transport.at(-1)),all);
  const reply=api.scope().state.messages.at(-1);
  assert(!reply.failure&&reply.text==="fixture");
  assert.equal(!!api.turn(reply,1).querySelector(".research-button"),count>0);
  if(temporary)assert.deepEqual(store,{});
}
async function scopes(platform,lang) {
  const app=open(platform,lang),{api,ids,requests,transport,bridge,t}=app;
  ids.draft.value="Do not use tools. Say hello.";
  let action=api.sendMessage();
  await new Promise(resolve=>setImmediate(resolve));
  assert(!app.confirm.open,"a dormant connector does not require a model prompt");
  await action;
  const scoped=requests.find(q=>q.op==="chat");
  assert(!scoped.mcpId&&!scoped.searchId&&!scoped.readId);
  assert.deepEqual(names(transport[0]),[]);assert.equal(transport[0].discovery,0);
  assert(!requests.find(q=>q.op==="chat").publicReads);
  ids.draft.value="What tools can you use?";
  action=api.sendMessage();
  await app.decide("send",d=>assert(d.textContent.includes("mcp.invalid")));
  await action;
  assert.deepEqual(names(transport[1]),all);
  ids.draft.value="Offline only. Calculate 12 × 5.";
  action=api.sendMessage();
  await new Promise(resolve=>setImmediate(resolve));assert(!app.confirm.open);
  await action;
  assert.deepEqual(names(transport[2]),local);assert.equal(transport[2].discovery,0);

  const withFile=open(platform,lang);
  withFile.bridge.open=(_,reply)=>reply("Three independent reviews. Do not use tools. Attachment marker.");
  await withFile.button("attach",withFile.ids.footnote).click();
  await choose(withFile);
  withFile.ids.draft.value="Summarize this text.";
  action=withFile.api.sendMessage();await withFile.decide();await action;
  assert.equal(withFile.transport.length,1);
  assert.deepEqual(names(withFile.transport[0]),all);
  const packet=withFile.requests.find(x=>x.op==="chat");
  assert.equal(packet.toolQuery,"Summarize this text.");
  assert(packet.messages.at(-1).content.includes("Attachment marker."));
  assert(!JSON.stringify(withFile.transport[0].sent.messages.slice(0,-1)).includes("Attachment marker."));
  assert(requests.every(q=>q.op!=="research"));
}
async function lengthFallback(platform,lang,mode) {
  const instructions="Write two sentences.";
  const app=open(platform,lang,false,{tools:false,notes:false,instructions});
  const {api,ids,t,bridge,requests,panel}=app;
  await choose(app,mode==="manual"?"2":"auto");
  const question=mode==="three"?"Three independent reviews":"多角度核对证据";
  ids.draft.value=question;
  bridge.chat=(q,reply,emit)=>{
    if(q.researchWorker) {
      if(mode!=="oneAttempt"||q.reviewPosition===1)emit("requestAttempt","model");
      if(mode==="declined")emit("searchDeclined",true);
      if(q.reviewPosition===1&&["worker_refused","restricted_reply","cancelled","timeout"].includes(mode))
        return reply(null,mode);
      return reply(null,"worker_length");
    }
    if(mode==="mainFailure")return reply(null,"timeout");
    const result=native(q);
    assert.equal(result.calls,1);
    assert.equal(result.discovery,0);
    for(const e of result.events)emit(e.event,e.value);
    reply(result.reply.value);
  };
  const send=api.sendMessage();
  await app.decide("send");await send;
  const calls=requests.filter(q=>q.op==="chat"),workers=calls.filter(q=>q.researchWorker);
  const main=calls.filter(q=>!q.researchWorker),answer=api.scope().state.messages.at(-1);
  const fallback=["two","three","mainFailure","manual"].includes(mode);
  assert.equal(workers.length,mode==="three"?3:2);
  assert.equal(main.length,Number(fallback));
  assert(!requests.some(q=>q.op==="merge"));
  if(fallback) {
    const q=main[0];
    assert.equal(q.messages.length,1);assert.equal(q.messages[0].content,question);
    assert.equal(q.instructions,instructions);
    assert.equal(!!q.countOnlyReply,mode==="manual");
    assert(!q.mcpId&&!q.readId&&!q.searchId&&!q.workerMode&&!q.approvedWorker&&!q.committedSources&&
      !q.approvedMainTools.mcpId&&!q.approvedMainTools.searchId&&!q.approvedMainTools.readId);
    if(mode==="mainFailure")return assert.equal(answer.failure.error,"timeout");
    assert(answer.partial&&answer.workerLimitFallback&&!answer.failure);
    const row=api.turn(answer,1);
    assert(row.textContent.includes(t("workerLimitFallback"))&&!row.textContent.includes(t("partial")));
    await row.querySelector(".research-button").click();
    assert(panel.textContent.includes(t("researchSkipped"))&&panel.textContent.includes(t("workerLength")));
  } else {
    assert.equal(answer.failure.error,({worker_refused:"worker_refused",restricted_reply:"restricted_reply",
      cancelled:"cancelled",timeout:"provider"})[mode]||"research_output_limit");
  }
}
// Exercise the new confirmation against actual parsed length failures, including
// pre-existing recipient approval, missing scope, and a stray tool request.
async function countOnly(platform,lang,mode) {
  const app=open(platform,lang);
  const {api,ids,t,bridge,requests}=app;
  const profile={revision:3,services:api.scope().config.services.map(s=>({...s,apiKey:"",stream:false})),proxies:[]};
  if(mode==="cap")bridge["effort.preview"]=(q,done)=>done({...native(q).reply.value,restriction:"custom"});
  if(mode==="oldScope")bridge["context.preview"]=(q,done)=>{
    const preview=native(q).reply.value;
    delete preview.toolScope.researchPlan;
    done(preview);
  };
  await choose(app,"3",mode==="angle"?"Challenge the wording":"");
  ids.draft.value="Quartz Station hours";
  bridge.chat=(command,reply,emit)=>{
    if(command.researchWorker) {
      assert(!command.countOnlyReply);
      const testResponse=JSON.stringify({choices:[{message:{role:"assistant",content:"OMIT_PARTIAL"},finish_reason:"length"}]});
      const result=native({testProfile:profile,testResponse,command},"worker_length");
      assert.equal(result.calls,1);
      for(const e of result.events)emit(e.event,e.value);
      if(mode==="declined")emit("searchDeclined",true);
      if(mode==="priorRound")emit("requestAttempt","model");
      if(mode==="mixed"&&command.reviewPosition===2)return reply(null,"timeout");
      return reply(null,"worker_length");
    }
    assert(command.countOnlyReply&&!command.committedSources&&command.approvedMainTools.mcpId==="mcp");
    assert.equal(command.messages.at(-1).content,"Quartz Station hours");
    assert(!JSON.stringify(command).includes("OMIT_PARTIAL"));
    for(const changed of [{approvedMainTools:null},{research:false},{committedSources:["S1"]}]) {
      const result=native({...command,...changed},"consent");
      assert.equal(result.calls+result.discovery,0);
    }
    const call={id:"synthetic",type:"function",function:{name:"calculate",arguments:'{"expression":"3*6"}'}};
    const testResponse=JSON.stringify({choices:[{message:{role:"assistant",tool_calls:[call]},finish_reason:"tool_calls"}]});
    const result=mode==="tool"?native({testProfile:profile,testResponse,command},"loop"):native(command);
    assert.equal(result.calls,1);
    assert.equal(result.discovery,0);
    assert.deepEqual(names(result),[]);
    reply(result.reply.value,result.reply.error);
  };
  const sending=api.sendMessage();
  await app.decide(mode==="cancel"?"cancel":"send",d=>{
    assert(d.textContent.includes(t("researchPlannedCalls")+" · 4"));
    assert.equal(d.textContent.includes(t("researchCountLimit")),!["angle","cap","oldScope"].includes(mode));
  });
  await sending;
  const calls=requests.filter(q=>q.op==="chat"),answer=api.scope().state.messages.at(-1);
  if(mode==="cancel")return assert.equal(calls.length,0);
  assert(!requests.some(q=>q.op==="merge")&&!JSON.stringify(answer).includes("OMIT_PARTIAL"));
  assert.equal(calls.length,["ok","tool"].includes(mode)?4:3);
  if(mode==="ok")assert(answer.partial&&answer.workerLimitFallback&&!answer.failure);
  else assert.equal(answer.failure.error,({tool:"loop",mixed:"provider"})[mode]||"research_output_limit");
}
async function usage() {
  const profile={revision:3,services:[{id:"local",provider:"deepseek",name:"Flash",model:"deepseek-flash",
    apiKey:"",stream:false,baseURL:"https://demo.invalid/v1"}],proxies:[]};
  const app=open("windows",0,false,{tools:true});
  for(const [usage,expected] of [[{},{}],[{prompt_tokens:0,prompt_cache_hit_tokens:0,prompt_cache_miss_tokens:0},
    {inputTokens:0,cachedTokens:0,cacheMissTokens:0}],[{prompt_tokens:12,prompt_cache_hit_tokens:8,prompt_cache_miss_tokens:4},
    {inputTokens:12,cachedTokens:8,cacheMissTokens:4}]]) {
    const item=open("android",0,false,{tools:true});
    item.bridge.chat=(command,done)=>{
      const testResponse=JSON.stringify({choices:[{message:{role:"assistant",content:"ok"},finish_reason:"stop"}],usage});
      const result=native({testProfile:profile,testResponse,command});
      done(result.reply.value);
    };
    item.ids.draft.value="Test usage";
    await item.api.sendMessage();
    assert.deepEqual(JSON.parse(JSON.stringify(item.api.scope().state.messages.at(-1).info.usage)),expected);
  }
  const prefixes=[];
  for(const text of ["你好","18 * 24","What tools can you use?"]) {
    app.ids.draft.value=text;
    const sending=app.api.sendMessage();
    await sending;
    const body=app.transport.at(-1).sent;
    assert.deepEqual(names(app.transport.at(-1)),local);
    prefixes.push(JSON.stringify([body.messages[0],body.tools]));
  }
  assert.equal(new Set(prefixes).size,1);
}
(async()=>{
  for(const platform of ["windows","android"])for(let lang=0;lang<3;lang++){
    await run(platform,lang,"When does the library open?",0);
    await run(platform,lang,"多角度核对证据",2);
    await run(platform,lang,"Three independent reviews",3,"auto","",true);
    await run(platform,lang,"Three independent reviews",1,"1");
    await run(platform,lang,"Simple question",1,"auto","Only check the date");
    await scopes(platform,lang);
    for(const mode of ["ok","tool","cancel","cap","angle","oldScope","mixed","declined","priorRound"])
      await countOnly(platform,lang,mode);
    for(const mode of ["two","three","manual","oneAttempt","declined","worker_refused","restricted_reply",
      "cancelled","timeout","mainFailure"])await lengthFallback(platform,lang,mode);
  }
  await usage();
  console.log("Two host profiles, three languages, automatic and explicit plans, tool scopes, attachments, prefixes and usage passed.");
})().catch(e=>{console.error(e);process.exitCode=1;});
