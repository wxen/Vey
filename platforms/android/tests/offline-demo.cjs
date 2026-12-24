// SPDX-License-Identifier: MIT
// Exercise the production renderer and native coordinator without Android, storage or a network.
"use strict";
const assert=require("node:assert/strict");
const {spawnSync}=require("node:child_process");
const {setup}=require("../../shared/tests/context.cjs");
const driver=require("../../shared/tests/driver-path.cjs")("demo-driver");
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const codes=["en","zh","ja"];
let runs=0,turns=0;
function native(command,options={}) {
  const proc=spawnSync(driver,[],{input:JSON.stringify({command,...options})+"\n",encoding:"utf8"});
  assert.equal(proc.status,0,proc.stderr);
  runs++;
  return JSON.parse(proc.stdout);
}
function nativeChecks() {
  const q={id:"preview",op:"demo.preview",text:"行😀\r\nOne\rTwo\n",file:"",lang:"en",counts:[1,2]};
  const expected={characters:12,lines:4,kind:"text",samples:2};
  assert.deepEqual(native(q).reply.value,expected);
  for(const opt of [{android:false},{screen:false}])assert.equal(native(q,opt).reply.error,"local_route");
  for(const extra of [{lang:"xx"},{counts:[-1]},{counts:[2.5]},{counts:[1048577]},
      {counts:Array(16321).fill(1)},{file:"x".repeat(262145)},{text:"X".repeat(1048577)},
      {serviceId:"other"},{proxyId:"hidden"},{instructions:"secret"},{memories:[]},{imageToken:"test"}])
    assert(!native({...q,...extra}).reply.ok);
  for(const key of ["text","file"])assert.equal(native({...q,[key]:"SYNTHETIC-BLOCK"}).reply.error,"restricted_request");
  const chat={...q,op:"demo.chat",approved:expected};
  assert.equal(native({...chat,approved:{...expected,lines:3}}).reply.error,"consent");
  const blocked=native(chat,{blockReply:true});
  assert.equal(blocked.reply.error,"restricted_reply");assert.equal(blocked.events.length,0);
  const interrupted=native(chat,{interrupt:true});
  assert.equal(interrupted.reply.error,"cancelled");assert.equal(interrupted.events.length,1);
}
function connect(app) {
  for(const op of ["demo.preview","demo.chat"])app.bridge[op]=(q,reply,emit)=>{
    const keys=["id","op","lang","text","file","counts"];
    if(op==="demo.chat")keys.push("approved");
    assert.deepEqual(Object.keys(q).sort(),keys.sort());
    assert(!/SECRET|demo\.invalid|PrivateNote|PrivateService/.test(JSON.stringify(q)));
    const result=native(q);
    if(op==="demo.preview")assert.equal(result.events.length,0);
    else if(result.reply.ok) {
      turns++;
      assert.equal(result.events.length,3);
      assert(result.events.every(x=>x.id===q.id&&x.event==="delta"));
      assert.equal(result.events.map(x=>x.value).join(""),result.reply.value.text);
      assert(result.screens>=2);
    }
    for(const event of result.events)emit(event.event,event.value);
    reply(result.reply.value,result.reply.error);
  };
}
async function send(app,text,kind="demoText") {
  const {ids,api,decide,t}=app;
  ids.draft.value=text;
  const turn=api.sendMessage();
  await decide("demoRun",modal=>{
    assert.equal(modal.attrs["aria-label"],t("offlineDemo"));
    assert(modal.textContent.includes(t("demoPrivacy"))&&modal.textContent.includes(t(kind)));
    assert(modal.textContent.includes(t(api.scope().state.temporary?"privateNote":"demoSaved")));
    assert(!/SECRET|\.invalid|PrivateNote/.test(modal.textContent));
  });
  await turn;
  const reply=api.scope().state.messages.at(-1);
  assert.equal(reply.role,"assistant");assert.equal(reply.model,t("offlineDemo"));
  assert(!reply.info&&!reply.failure&&reply.text);
  return reply;
}
async function fresh(lang) {
  const app=setup("android",lang);
  const {api,bridge,button,ids,t,decide,store,requests}=app;
  bridge.ready=(_,done)=>done({platform:"android",locale:codes[lang]});
  bridge.config=(_,done)=>done({revision:0,services:[],proxies:[]});
  connect(app);
  await api.reopen();
  requests.length=0;
  assert(!api.service());
  ids.draft.value="Draft";
  await button("startDemo",ids.welcome).click();
  const state=()=>api.scope().state;
  assert(state().offlineDemo&&state().localOnly&&!state().temporary);
  assert.equal(ids.draft.value,"Draft");
  const cancel=api.sendMessage();await decide("cancel");await cancel;
  assert.equal(ids.draft.value,"Draft");assert.equal(state().messages.length,0);
  assert(!requests.some(q=>q.op==="demo.chat"||q.op==="write"));
  ids.draft.value="";
  await button("demoExample",ids.welcome).click();assert.equal(ids.draft.value,t("demoExampleText"));
  const first=await send(app,"Hi😀\n好");
  assert.equal(first.demoCount,5);assert(first.text.includes(" · 2"));
  const id=state().id;
  assert(store["thread-"+id].offlineDemo&&store["thread-"+id].localOnly);
  assert(store.index.items[0].offlineDemo);
  const row=api.turn(first,1);
  assert(!row.textContent.includes("PrivateNote"));
  assert(!row.walk().some(e=>e.attrs["aria-label"]===t("saveNote")||e.attrs["aria-label"]===t("speak")));
  const flag=button("reportAI",row).click();
  await decide("cancel",modal=>assert(modal.textContent.includes(t("reportNetwork"))));await flag;
  assert(!requests.some(q=>q.op==="reportAI"));
  const second=await send(app,"abc");
  assert.equal(second.demoCount,3);assert(second.text.endsWith(" · -2"));
  const total=await send(app,"/total","demoTotal");
  assert(total.text.includes(" · 8")&&total.text.includes(" · 2")&&!Object.hasOwn(total,"demoCount"));
  await button("branch",api.turn(first,1)).click();
  assert(state().offlineDemo&&state().localOnly&&state().id!==id&&state().messages.length===2);
  bridge.open=(q,done)=>{assert.equal(q.offlineDemo,true);done("一😀\r\nAB");};
  await button("attach",ids.actions).click();
  const file=await send(app,"Count this file","demoAttachment");
  assert.equal(file.demoCount,6);assert(file.text.endsWith(" · +1"));
  assert(!file.text.includes("一😀"));
  const retry=button("retry",api.turn(file,3)).click();
  await decide("demoRun",modal=>assert(modal.textContent.includes(t("demoAttachment"))));await retry;
  assert.equal(state().messages.at(-1).demoCount,6);
  assert(!app.ctx.VeyTransferUI.projection({thread:state(),notes:[],prefs:api.scope().preferences,
    labels:api.lexicon.attachment}).profile.chat);
  const saved=state().id;
  await api.freshChat(true);
  assert(state().temporary&&state().offlineDemo&&state().localOnly);
  const savedBytes=JSON.stringify(store);
  await send(app,"Temporary");
  await api.branch(1);assert(state().temporary&&state().offlineDemo);
  assert.equal(JSON.stringify(store),savedBytes);
  const leave=button("endDemo",ids.actions).click();
  await decide("yes");await leave;
  assert(!state().offlineDemo&&!state().messages.length&&!ids.draft.value);
  assert(!api.service()&&!app.transport.length);
  const retained=store["thread-"+saved];
  assert(retained.offlineDemo&&retained.localOnly);
  const label=t("offlineDemo")+" · "+retained.title;
  await ids.history.walk().find(x=>x.kind==="button"&&x.textContent===label).click();
  assert(state().offlineDemo&&state().localOnly&&state().id===saved);
  assert((await send(app,"/total","demoTotal")).text.includes(" · 11"));
  assert(!requests.some(q=>!["demo.preview","demo.chat","read","write","open"].includes(q.op)),JSON.stringify(requests.map(q=>q.op)));
  assert(!requests.some(q=>q.op==="read"&&!q.record.startsWith("thread-")));
}
async function configured(lang) {
  const app=setup("android",lang,{prefs:{notes:true,instructions:"PRIVATE-SECRET",mcpId:"mcp",
    routeLonger:true,searchId:"search",confirmEvery:false},notes:[{id:"secret",text:"PrivateNote"}],
    thread:{messages:[{role:"user",text:"SECRET-HISTORY"},{role:"assistant",text:"SECRET-HISTORY"}]}});
  const {api,button,t,ids,requests,bridge,decide}=app;
  const before=JSON.stringify(api.scope().preferences);
  connect(app);
  await button("more",ids.actions).click();
  await button("startDemo").click();
  assert(api.scope().state.offlineDemo&&!api.scope().state.messages.length);
  assert(!ids.actions.textContent.includes("Fixture")&&!ids.modes.textContent.includes(t("webSearch")));
  assert(!ids.footnote.textContent.includes("invalid"));
  ids.draft.value="SYNTHETIC-BLOCK";
  await assert.rejects(api.sendMessage(),e=>e.error==="restricted_request");
  assert.equal(ids.draft.value,"SYNTHETIC-BLOCK");
  ids.draft.value="review";
  const stale=api.sendMessage();await decide("demoRun",()=>{ids.draft.value="changed";});
  await assert.rejects(stale,e=>e.error==="consent");
  assert(!requests.some(q=>q.op==="write"||q.op==="demo.chat"));
  await send(app,"New sample");
  assert.equal(JSON.stringify(api.scope().preferences),before);
  let finish;
  bridge["demo.chat"]=(_q,reply,emit)=>{emit("delta","pending");finish=reply;};
  ids.draft.value="stop";
  const stop=api.sendMessage();await decide("demoRun");await tick();
  assert.equal(ids.output.textContent,"pending");
  await api.stopRunning();finish({text:"must not appear"});await stop;
  assert.equal(api.scope().state.messages.at(-1).failure.error,"cancelled");
  assert(!JSON.stringify(app.store).includes("must not appear"));
  assert(!requests.some(q=>!["write","demo.preview","demo.chat","cancel"].includes(q.op)));
  assert(!JSON.stringify(requests).includes("SECRET")&&!app.transport.length);
  await button("endDemo",ids.actions).click();
  assert(!api.scope().state.offlineDemo&&!api.scope().state.messages.length);
  assert.equal(JSON.stringify(api.scope().preferences),before);
  assert.equal(api.service().id,"local");
  // The ordinary outbound driver registers just the model. Drop the synthetic
  // connector IDs after verifying that the demo left the real preferences intact.
  api.setConfig({...api.scope().config,services:[api.service()]});
  ids.draft.value="ordinary message";
  const normal=api.sendMessage();await decide();await normal;
  assert.equal(app.transport.length,1);
  assert(!/New sample|SECRET-HISTORY/.test(JSON.stringify(app.transport[0].sent)));
}
async function boundaries(lang) {
  const app=setup("android",lang,{prefs:{persistent:true}});
  const {api,button,ids,requests,decide,store,t}=app;
  connect(app);
  await button("startDemo",ids.welcome).click();
  ids.draft.value="  留白 😀  ";
  const demo=api.scope().state;
  await button("calculator",ids.welcome).click();api.closePanel();
  assert.equal(api.scope().state,demo);assert.equal(ids.draft.value,"  留白 😀  ");
  const reply=await send(app,ids.draft.value);
  assert.equal(reply.demoCount,8);
  assert(!api.scope().preferences.home);
  const row=api.turn(demo.messages[0],0);
  for(const key of ["copy","share"]) {
    const decline=button(key,row).click();
    await decide("cancel",modal=>assert(modal.textContent.includes(t("externalCopyNote"))));await decline;
  }
  for(const op of ["share","export"]) {
    const decline=api.shareVisible(demo,op);
    await decide("cancel");assert.equal(await decline,false);
  }
  assert(!requests.some(q=>["share","copy","export"].includes(q.op)));
  const exportText=api.shareVisible(demo,"export");
  await decide("export");assert(await exportText);
  assert.equal(requests.filter(q=>q.op==="export").length,1);
  assert(requests.at(-1).text.includes("留白")&&!requests.at(-1).text.includes("demoCount"));
  const projection=app.ctx.VeyTransferUI.projection({thread:{...demo,localOnly:false},notes:[],
    prefs:api.scope().preferences,labels:api.lexicon.attachment});
  assert(!projection.profile.chat&&projection.excluded.includes("localTransfer"));
  const imported={version:1,notes:[],chat:{title:"Imported",messages:[{role:"user",text:"IMPORTED-TEXT"}]}};
  await assert.rejects(api.importTransfer({...imported,chat:{...imported.chat,offlineDemo:true}}));
  await api.importTransfer(imported);
  assert.equal(api.scope().state,demo);
  assert(!JSON.stringify(demo).includes("IMPORTED-TEXT"));
  const newId=api.scope().index.items.find(x=>x.title==="Imported").id;
  assert(!store["thread-"+newId].offlineDemo&&!JSON.stringify(store["thread-"+newId]).includes("留白"));
  await button("endDemo",ids.actions).click();
  assert(!store.index.last&&!api.scope().state.offlineDemo);
  const history=ids.history.walk().find(x=>x.kind==="button"&&x.textContent.startsWith(t("offlineDemo")+" · "));
  const saved=store["thread-"+demo.id];
  delete saved.offlineDemo;await history.click();
  assert(!api.scope().state.messages.length&&ids.toast.textContent===t("errorVault"));
  saved.offlineDemo=true;saved.localOnly=false;await history.click();
  assert(!api.scope().state.messages.length);
  assert(!requests.some(q=>["context.preview","chat","probe","catalog","mcp","reportAI"].includes(q.op)));
}
(async()=>{
  nativeChecks();
  for(let lang=0;lang<3;lang++) {
    const win=setup("windows",lang);win.api.setConfig({services:[],proxies:[]});
    assert(!win.ids.welcome.textContent.includes(win.t("startDemo")));
    await win.button("more",win.ids.actions).click();
    assert(!win.panel.textContent.includes(win.t("startDemo")));
    await fresh(lang);await configured(lang);await boundaries(lang);
  }
  console.log("Offline demo passed across three languages.",runs,"native requests,",turns,"completed turns. Windows controls unchanged.");
})().catch(e=>{console.error(e);process.exitCode=1;});
