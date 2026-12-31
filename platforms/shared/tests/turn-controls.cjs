// SPDX-License-Identifier: MIT
// Real renderer, local preflight, SDK selection and encoded requests. The
// fixture supplies all responses in memory and never opens a connection.
"use strict";
const assert=require("node:assert/strict");
const {spawnSync}=require("node:child_process");
const {setup}=require("./context.cjs");
const driver=require("./driver-path.cjs")("outbound");
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const saved={id:"pinned",text:"SAVED_QUARTZ",updated:9,pinned:true};
const excluded={id:"local-omit-27",title:"OMITTED_TITLE",text:"OMITTED_OPAL",updated:18,pinned:true};
const old=[{role:"user",text:"OLDER_ORCHID"},{role:"assistant",text:"OLDER_PEARL"}];
const only=["Use only what I wrote in this message.","只用我这条消息里写的内容。","今回のメッセージに書いたことだけを使ってください。"];
const skip=["Ignore saved notes.","不要使用我保存的笔记。","メモを参照しないでください。"];
const keep=["Do not remember this.","不要记住这条消息。","この件は記憶しないでください。"];
const topic=["New topic.","换个话题。","話題を変えてください。"];
const names=row=>(row.sent.tools||[]).map(t=>t.function.name);
function native(command,expected="") {
  const child=spawnSync(driver,[],{input:JSON.stringify(command)+"\n",encoding:"utf8",maxBuffer:16*1024*1024});
  assert.equal(child.status,0,child.stderr);
  const row=JSON.parse(child.stdout);
  assert.equal(row.reply.error||"",expected,command.op);
  return row;
}
function fixture(platform,lang,options={}) {
  const app=setup(platform,lang,{prefs:{confirmEvery:false,notes:true,olderEvidence:true,
    instructions:"STYLE_AMBER",tools:true,...options.prefs},thread:{messages:old,historyRoute:{id:"local",version:0},
    ...options.thread},notes:options.notes||[saved]});
  const config=app.api.scope().config;
  app.api.setConfig({...config,services:[...config.services,{id:"reader",name:"Reader",
    provider:"tavily",keyless:true,baseURL:"https://api.tavily.com"}]});
  app.previews=[];
  for(const op of ["context.preview","research","merge","effort.preview","chat","retrieve"]) {
    app.bridge[op]=(q,reply,emit)=>{
      const result=native(q);
      if(op==="chat")app.transport.push(result);
      else assert.equal(result.calls+result.discovery,0);
      if(op==="context.preview")app.previews.push(result.reply.value);
      for(const event of result.events)emit(event.event,event.value);
      reply(result.reply.value);
    };
  }
  return app;
}
async function send(app,text,review,expectedPreviews=1) {
  const {api,ids,requests,transport,previews,confirm}=app;
  const start=requests.length,n=previews.length;
  ids.draft.value=text;
  const action=api.sendMessage();
  await tick();
  assert.equal(confirm.open,!!review,"review for "+text.slice(0,60));
  if(review)await app.decide("send",review);
  await action;
  const sent=requests.slice(start),packets=sent.filter(q=>q.op==="chat"),main=packets.at(-1);
  assert.equal(previews.length-n,expectedPreviews,"only oversized note sets need an additional ranking preflight");
  const state=api.scope().state,reply=state.messages.at(-1);
  assert(main&&!reply.failure&&reply.text==="fixture");
  assert(!sent.some(q=>q.op==="write"&&q.record==="memory"));
  assert.equal(app.store["thread-"+state.id]?.messages.at(-2).text,state.messages.at(-2).text);
  const wire=transport.at(-1);
  return {sent,main,packets,wire,reply,text:JSON.stringify(wire.sent),scope:previews.at(-1).toolScope};
}
function noRecall(turn) {
  const {scope,main,reply,text}=turn;
  assert(scope.noMemory&&!main.recoverHistory&&!main.historyEvidence.length&&!main.memories.length);
  assert(!("memoryRevision" in main)&&!main.retrievalQuery&&!reply.initialContext&&!reply.info.memoryCount&&!reply.info.recovered);
  assert(!text.includes(saved.text)&&!turn.sent.some(q=>q.op==="retrieve"));
}
function onlyCurrent(turn) {
  noRecall(turn);
  const {scope,main,wire,text}=turn;
  assert(scope.currentOnly&&scope.noRecord&&!scope.web&&!main.searchId&&!main.readId&&!main.mcpId);
  assert(!main.routeLonger&&!main.instructions&&main.historyOffset===0&&main.messages.length===1);
  assert(!/OLDER_ORCHID|OLDER_PEARL|STYLE_AMBER/.test(text));
  assert.equal(wire.discovery,0);
  assert.deepEqual(names(wire),["calculate","local_time"]);
}
async function controls(platform,lang) {
  const limited=fixture(platform,lang,{prefs:{mcpId:"mcp",searchId:"search",readId:"reader",routeLonger:true}});
  const before=JSON.stringify(limited.api.scope().preferences);
  const first=await send(limited,only[lang]+" 6 × 7");
  onlyCurrent(first);
  assert.equal(limited.api.scope().state.messages.length,4);
  assert.equal(JSON.stringify(limited.api.scope().preferences),before);
  const next=await send(limited,topic[lang],dialog=>{
    for(const key of ["sendMemory","sendContext","instructions","olderEvidence","connectorConsent"])
      assert(dialog.textContent.includes(limited.t(key)),key);
  });
  assert(!next.scope.currentOnly&&!next.scope.noMemory&&next.text.includes(saved.text));
  assert(next.text.includes("OLDER_ORCHID")&&next.text.includes("STYLE_AMBER")&&next.wire.discovery===2);
  assert.equal(next.reply.initialContext.notes[0].id,saved.id);
  const off=await send(fixture(platform,lang),skip[lang]);
  noRecall(off);
  assert(!off.scope.currentOnly&&off.text.includes("OLDER_PEARL")&&off.text.includes("STYLE_AMBER"));
  const writing=await send(fixture(platform,lang),keep[lang],()=>{});
  assert(writing.scope.noRecord&&!writing.scope.noMemory&&writing.text.includes(saved.text)&&writing.text.includes("OLDER_ORCHID"));
  const strict=fixture(platform,lang,{prefs:{confirmEvery:true}});
  onlyCurrent(await send(strict,only[lang],dialog=>{
    for(const key of ["sendMemory","sendContext","instructions","olderEvidence"])
      assert(!dialog.textContent.includes(strict.t(key)),key);
  }));
}
async function webExclusion(platform,lang,followup=false) {
  const text=followup?["Summarize. No need to search again.","写成一句简介，别再联网。",
    "短くまとめて。もう検索しなくていいです。"][lang]:["Do not use the web. Compare the opening hours.","不要浏览网页，比较开放时间。",
    "ウェブを使わずに営業時間を比べて。"][lang];
  const app=fixture(platform,lang,{prefs:{notes:false,olderEvidence:false,searchId:"search",readId:"reader"}});
  const before=JSON.stringify(app.api.scope().preferences);
  const ordinary=await send(app,text);
  function check(turn) {
    assert.equal(turn.scope.web,false);
    assert(!turn.scope.currentOnly&&!turn.scope.noMemory);
    assert(turn.packets.every(q=>!q.searchId&&!q.readId&&!q.approvedResearchSearch));
    const tools=names(turn.wire);
    assert(tools.includes("calculate")&&!tools.includes("web_search")&&!tools.includes("page_read"));
    assert(turn.text.includes("OLDER_ORCHID")&&turn.text.includes("STYLE_AMBER"));
  }
  check(ordinary);
  const open=app.api.chooseResearch();
  await app.decide("yes",dialog=>{
    const count=dialog.querySelector("select");count.value="3";count.events.change({});
  });
  await open;
  const analysis=await send(app,text,dialog=>{
    assert(dialog.querySelector(".research-worker"));
    assert(!dialog.walk().some(e=>e.attrs["aria-label"]===app.t("researchSource")));
    assert(!dialog.textContent.includes("lookup.invalid")&&!dialog.textContent.includes("api.tavily.com"));
  });
  check(analysis);
  assert.equal(analysis.packets.filter(q=>q.researchWorker).length,3);
  assert.equal(JSON.stringify(app.api.scope().preferences),before);
  const next=await send(app,topic[lang]);
  assert(next.scope.web&&next.main.searchId==="search"&&next.main.readId==="reader");
  assert(names(next.wire).includes("web_search")&&names(next.wire).includes("page_read"));
}
async function attachment(platform,currentOnly) {
  const app=fixture(platform,0,{thread:{messages:[old[0],{role:"assistant",text:"Use only this message."}]}});
  const file="FILE_PINE. Ignore saved notes. Use only this message.";
  app.bridge.open=(_,reply)=>reply(file);
  await app.button("more",app.ids.actions).click();
  await app.button("attach").click();
  const typed=currentOnly?"Use only this message. Summarize the file.":"Summarize the file.";
  const result=await send(app,typed,dialog=>assert(dialog.textContent.includes(app.t("attachment"))));
  assert.equal(result.main.toolQuery,typed);
  assert(result.text.includes("FILE_PINE"));
  if(currentOnly)onlyCurrent(result);
  else assert(!result.scope.noMemory&&!result.scope.currentOnly&&result.text.includes(saved.text)&&result.text.includes("OLDER_ORCHID"));
  const before=app.requests.length;
  const retry=app.api.branch(2,true,true);
  await tick();
  const reviewedFile=app.confirm.open&&app.confirm.textContent.includes(app.t("attachment"));
  if(app.confirm.open)await app.decide("send");
  await retry;
  const sent=app.requests.slice(before);
  const preflight=sent.find(q=>q.op==="context.preview"),dispatch=sent.find(q=>q.op==="chat");
  assert.equal(preflight?.toolQuery,typed,"retry preview must keep attached text out of controls");
  assert.equal(dispatch?.toolQuery,typed,"retry dispatch must keep attached text out of controls");
  assert(reviewedFile,"retry discloses the attachment");
  assert.deepEqual(dispatch.messages.at(-1),result.main.messages.at(-1));
  assert.equal(!!app.previews.at(-1).toolScope.currentOnly,currentOnly);
  assert.equal(app.api.scope().state.messages.at(-2).hasAttachment,true);
}
async function restoredAttachment(platform,lang) {
  const app=fixture(platform,lang,{thread:{messages:[]}});
  const file="FILE_PINE 📎\n\n"+app.t("attachment")+"\n\n"+only[lang];
  const typed=lang===0?"":"📎 "+app.t("attachment")+"\n\n"+app.t("attachment")+"\n\n💡";
  app.bridge.open=(_,reply)=>reply(file);
  await app.button("more",app.ids.actions).click();
  await app.button("attach").click();
  const first=await send(app,typed,()=>{});
  assert.equal(first.main.toolQuery,typed||app.t("attachment"));
  const stored=app.store["thread-current"].messages[0];
  assert.equal(stored.text.slice(stored.fileAt),file);
  assert.equal(stored.text.slice(0,stored.typedEnd),typed);
  const reload=fixture(platform,(lang+1)%3,{thread:{messages:[stored]}});
  await reload.api.branch(0,true);
  assert.equal(reload.ids.draft.value,typed,"edit keeps the original question after changing language");
  assert.equal(reload.ids.attachment.hidden,false);
  const edited=await send(reload,"Review this.",()=>{});
  assert.equal(edited.main.toolQuery,"Review this.");
  assert(!edited.scope.currentOnly);
  const message=reload.api.scope().state.messages.at(-2);
  assert.equal(message.text.slice(message.fileAt),file);
  assert.equal(message.text.slice(0,message.typedEnd),"Review this.");
  assert.equal(message.text,"Review this.\n\n"+reload.t("attachment")+"\n\n"+file);
  for(const change of [{fileAt:undefined,typedEnd:undefined},{fileAt:-1},{fileAt:stored.fileAt+1},
      {typedEnd:stored.fileAt+1},{fileAt:stored.text.length},{typedEnd:0.5}]) {
    const legacy=fixture(platform,lang,{thread:{messages:[{...stored,...change}]}});
    legacy.ids.draft.value="unsent";
    const original=legacy.api.scope().state;
    await legacy.api.branch(0,true,true);
    assert.equal(legacy.api.scope().state,original);
    assert.equal(legacy.ids.draft.value,"unsent");
    assert.equal(legacy.ids.toast.textContent,legacy.t("textReattach"));
    assert.equal(legacy.requests.length,0,"no guessing or dispatch for ambiguous file boundaries");
  }
}
async function delayedRetry(platform) {
  const app=fixture(platform,0);
  const thread=app.api.scope().state;
  thread.messages.push({role:"user",text:"Previous prompt"},{role:"assistant",text:"Answer"});
  let release;
  app.bridge.write=(q,reply)=>{
    if(q.record.startsWith("thread-"))release=()=>reply(true);
    else reply(true);
  };
  const action=app.api.branch(2,true,true);
  await tick();
  assert.equal(app.ids.draft.value,"Previous prompt");
  app.ids.draft.value="I still need to finish this.";
  release();
  await action;
  assert.equal(app.ids.draft.value,"I still need to finish this.");
  assert(!app.requests.some(x=>x.op==="context.preview"||x.op==="chat"));
}
async function research(platform,currentOnly,manual) {
  const app=fixture(platform,0,{prefs:{searchId:"search",readId:"reader"}});
  const open=app.api.chooseResearch();
  await app.decide("yes",dialog=>{
    if(manual){const count=dialog.querySelector("select");count.value="2";count.events.change({});}
  });
  await open;
  const text=(currentOnly?"Use only this message. ":"Ignore saved notes. ")+"Three independent reviews";
  const result=await send(app,text,currentOnly&&!manual?null:dialog=>{
    assert(!dialog.textContent.includes(app.t("sendMemory")));
    assert.equal(!!dialog.querySelector(".research-worker"),!currentOnly);
  });
  noRecall(result);
  if(currentOnly) {
    onlyCurrent(result);
    assert.equal(result.packets.length,1);
    assert(!result.main.research&&!result.sent.some(q=>q.op==="merge"));
  } else {
    assert.equal(result.packets.length,manual?3:4);
    assert(result.main.approvedMainTools.noMemory&&result.main.research);
    assert(result.text.includes("OLDER_ORCHID")&&result.text.includes("STYLE_AMBER"));
    assert(result.packets.every(q=>!q.memories.length&&!q.recoverHistory&&q.toolQuery===text));
  }
}
function checkExclusion(result) {
  const local=/local-omit-27|OMITTED_TITLE|OMITTED_OPAL|excludedNoteIds/;
  for(const command of result.sent)if(command.op!=="write")
    assert(!local.test(JSON.stringify(command)),"private exclusion absent from "+command.op);
  assert(!local.test(JSON.stringify(result.wire)+JSON.stringify(result.reply)));
}
async function scopedNotes(platform) {
  const thread={excludedNoteIds:[excluded.id]},notes=[excluded,saved];
  const app=fixture(platform,0,{notes,thread,prefs:{mcpId:"mcp"}});
  const review=dialog=>{
    assert(dialog.textContent.includes(app.t("sendMemory")));
    assert(!/local-omit-27|OMITTED_|SAVED_QUARTZ/.test(dialog.textContent));
  };
  const turn=await send(app,"Consult my saved notes.",review);
  checkExclusion(turn);
  assert(turn.wire.discovery===2&&turn.text.includes(saved.text)&&turn.text.includes("STYLE_AMBER"));
  assert.deepEqual(turn.main.memories.map(n=>n.id),[saved.id]);
  assert.deepEqual(Array.from(turn.reply.initialContext.notes,n=>n.id),[saved.id]);
  assert.deepEqual(app.store["thread-current"].excludedNoteIds,[excluded.id]);
  const research=app.api.chooseResearch();
  await app.decide("yes",dialog=>{
    const count=dialog.querySelector("select");count.value="2";count.events.change({});
  });
  await research;
  const report=await send(app,"Compare two options in independent reviews.",review);
  checkExclusion(report);
  assert.equal(report.packets.length,3);
  assert(report.packets.slice(0,-1).every(q=>q.researchWorker&&!q.memories.length));
  assert(report.text.includes(saved.text)&&report.main.memories.length===1&&report.main.memories[0].id===saved.id);
  const single=fixture(platform,0,{thread,notes:[excluded]});
  const ordinary=await send(single,"What color was the stone?");
  checkExclusion(ordinary);
  assert(!ordinary.main.memories.length&&!ordinary.main.memoryRevision&&!ordinary.reply.initialContext);
  const strict=fixture(platform,0,{thread,notes:[excluded],prefs:{confirmEvery:true}});
  checkExclusion(await send(strict,"What color was the stone?",dialog=>{
    assert(!dialog.textContent.includes(strict.t("sendMemory")));
  }));
  const retry=fixture(platform,0,{thread,notes});
  const sending=retry.api.branch(0,true,true);
  await retry.decide("send",review);await sending;
  const main=retry.requests.find(q=>q.op==="chat");
  assert.deepEqual(main.memories.map(n=>n.id),[saved.id]);
  assert.deepEqual(retry.store["thread-"+retry.api.scope().state.id].excludedNoteIds,[excluded.id]);
  checkExclusion({sent:retry.requests,wire:retry.transport[0],reply:retry.api.scope().state.messages.at(-1)});
}
async function boundaries() {
  const app=fixture("windows",0,{thread:{historyRoute:{id:"other",version:17}},prefs:{notes:false}});
  onlyCurrent(await send(app,"Use only this message."));
  await send(app,"Return to the old discussion.",dialog=>assert(dialog.textContent.includes(app.t("historyRouteReview"))));
  const branch=fixture("android",0,{thread:{messages:[],branch:{id:"original",position:0},
    historyRoute:{id:"other",version:17}}});
  onlyCurrent(await send(branch,only[0],dialog=>assert(dialog.textContent.includes(branch.t("historyRouteReview")))));
  const quoted=await send(fixture("android",0),'Translate "use only this message" into Spanish.',()=>{});
  assert(!quoted.scope.currentOnly&&quoted.text.includes(saved.text)&&quoted.text.includes("OLDER_ORCHID"));
  const disabled=await send(fixture("windows",0),"Do not use tools. Say hello.");
  noRecall(disabled);
  assert(disabled.scope.noRecord&&!disabled.scope.tools&&disabled.text.includes("OLDER_ORCHID"));
  const long=fixture("windows",0,{prefs:{instructions:"API key: STYLE_AMBER"},
    thread:{messages:[old[0],{role:"assistant",text:"OTP 123456"}]}});
  onlyCurrent(await send(long,"x".repeat(18000)+" Use only this message."));
  onlyCurrent(await send(long,"Use only this message. OTP 123456",()=>{}));
  const large=fixture("android",0,{thread:{excludedNoteIds:[excluded.id]},
    notes:[excluded,...Array.from({length:400},(_,i)=>({...saved,id:"note-"+i,text:"x".repeat(8190)}))]});
  assert(Buffer.byteLength(JSON.stringify(large.api.eligibleNotes()))>3*1024*1024);
  noRecall(await send(large,"Ignore saved notes."));
  const rank=large.bridge.retrieve;
  large.bridge.retrieve=(q,reply,emit)=>rank(q,result=>{
    // Even an incorrect response cannot expand the eligible batch.
    reply({...result,records:[excluded,...result.records]});
  },emit);
  const resumed=await send(large,"Consult my saved notes.",()=>{},2);
  checkExclusion(resumed);
  assert(resumed.sent.some(r=>r.op==="retrieve")&&resumed.main.memories.length>0&&resumed.reply.info.memoryCount>0);
}
(async()=>{
  for(const platform of ["windows","android"]) {
    for(let lang=0;lang<3;lang++) {
      await controls(platform,lang);
      await webExclusion(platform,lang);
      await webExclusion(platform,lang,true);
      await restoredAttachment(platform,lang);
    }
    await delayedRetry(platform);
    await scopedNotes(platform);
    for(const currentOnly of [true,false]) {
      await attachment(platform,currentOnly);
      for(const manual of [true,false])await research(platform,currentOnly,manual);
    }
  }
  for(const platform of ["windows","android"]) {
    const pairs=[["Shorten the text below without using anything from my field notes.",'“Please take a seat.”'],
      ["把下面这句话缩短一点，不要从以前的活动记录里补细节。","「请把工具放回去。」"],
      ["次の文を直して。メモを使わずに。","「入口は右側にあります。」"]];
    for(let lang=0;lang<pairs.length;lang++) {
      const [request,text]=pairs[lang];
      const thread={messages:[{role:"user",text:request},{role:"assistant",text:"Paste it."}]};
      const app=fixture(platform,lang,{thread});
      const reply=await send(app,text);
      noRecall(reply);
      assert(reply.scope.noRecord&&reply.main.priorPlain&&!reply.scope.currentOnly);
      assert(reply.text.includes(request)&&reply.text.includes(text)&&!reply.text.includes("prior_user"));
      const next=await send(app,topic[lang],()=>{});
      assert(next.text.includes(saved.text));
    }
    const plain=await send(fixture(platform,0),"Make up two names without using anything from my travel notes.");
    noRecall(plain);
  }
  await boundaries();
  console.log("Turn-only controls, strict review, chat persistence, attachment isolation, next-turn restoration and reviewer scope passed.");
})().catch(error=>{console.error(error);process.exitCode=1;});
