// SPDX-License-Identifier: MIT
// Exercise the real save queue, confirmation dialogs and renderer cancellation.
// The record adapter stands in for the process-local revision counter.
"use strict";
const {setup}=require("./context.cjs");
let checks=0;
const check=(ok,what)=>{++checks;if(!ok)throw Error("Memory boundary: "+what);};
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const original={id:"entry",text:"OLD_MARKER",enabled:true,pinned:true,updated:13};
const replacement={...original,text:"CURRENT_MARKER",updated:14};
async function prepare(platform,lang) {
  const app=setup(platform,lang,{notes:[original],prefs:{notes:true,confirmEvery:true}});
  const {api,bridge,store}=app;
  let revision=17;
  store.memory=[original];store.prefs={notes:true};
  const reply=(q,done,previous,value)=>done(q.withRevision?{revision,previous,value}:value);
  bridge.read=(q,done)=>reply(q,done,revision,store[q.record]??null);
  bridge.write=(q,done)=>{
    const previous=revision;
    if(q.record==="memory") {
      if(q.memoryRevision!==revision)return done(null,"memory_revoked");
      revision++;
    } else if(q.record==="prefs"&&!q.value.notes)revision++;
    if(q.record==="index"&&app.rollback) {app.rollback=false;return done(null,"vault");}
    store[q.record]=q.value;
    reply(q,done,previous,true);
  };
  await api.syncNotes();
  return {...app,revision:()=>revision,failImport:()=>{app.rollback=true;}};
}
async function waiting(platform,lang,mode) {
  const app=await prepare(platform,lang);
  const {api,t,ids,panel,confirm,requests,bridge,store,decide,button}=app;
  let resume;
  bridge.chat=(q,done,emit)=>{
    check(q.memoryRevision===17&&q.memories[0].text===original.text,"snapshot generation");
    const chosen=mode!=="unselected";
    emit("prepared",{memoryCount:Number(chosen)});
    if(chosen)emit("delta","OLD_MARKER");
    if(mode==="permission")emit("permission",{service:"Tool",tool:"inspect",challenge:"test",arguments:{}});
    resume=()=>done({text:"Late result",info:{memoryCount:Number(chosen)},
      initialContext:chosen?{version:1,notes:[{id:original.id}]}:undefined});
  };
  ids.draft.value="Test message";
  const pending=api.sendMessage();
  await decide();await tick();
  check(typeof resume==="function","paused turn");
  if(mode==="permission") {
    check(confirm.open,"permission displayed");
    await api.saveNotes([]);
  } else {
    api.memories();
    if(mode==="off") {
      const toggle=panel.querySelector("input");
      toggle.checked=false;await toggle.events.change({});
    } else if(mode==="disable")await button("disableNote").click();
    else if(mode==="delete") {
      const removal=button("delete").click();await decide("delete");await removal;
    } else {
      await button("edit").click();
      panel.querySelector("textarea").value=replacement.text;
      await panel.querySelector("form").events.submit({preventDefault(){}});
    }
    api.closePanel();
  }
  check(app.revision()===18,"committed revision");
  resume();await pending;await tick();
  const reply=api.scope().state.messages.at(-1);
  if(mode==="unselected") {
    check(reply.text==="Late result"&&!reply.failure&&!requests.some(q=>q.op==="cancel"),
      "no cancellation when the SDK selected zero notes");
    return;
  }
  check(reply.failure?.error==="memory_revoked"&&!reply.text&&!reply.initialContext,"ignore result after revocation");
  check(requests.filter(q=>q.op==="cancel").length===1&&!requests.some(q=>q.op==="answer")&&!confirm.open,
    "cancel exact pending call and dismiss prompt");
  check(!JSON.stringify(store["thread-current"]).includes(original.text)&&!api.markdown(api.scope().state).includes(original.text),
    "stale partial omitted from thread and export");
  check(api.turn(reply,1).textContent.includes(t("memoryRevoked")),"localized explanation");
  if(mode==="edit") {
    bridge.chat=(q,done)=>{
      check(q.memoryRevision===18&&q.memories[0].text===replacement.text,"fresh retry uses edited text");
      done({text:"Updated",info:{memoryCount:1},initialContext:{version:1,notes:[{id:original.id,updated:14}]}});
    };
    ids.draft.value="New request";const retry=api.sendMessage();await decide();await retry;
    check(api.scope().state.messages.at(-1).text==="Updated","fresh reply accepted");
  }
}
async function beforeConsent() {
  const {api,ids,requests,decide}=await prepare("android",1);
  ids.draft.value="Wait";
  const pending=api.sendMessage();await tick();
  await api.saveNotes([replacement]);await decide();
  let reason;
  try{await pending;}catch(e){reason=e.error;}
  check(reason==="consent"&&!requests.some(q=>q.op==="chat")&&ids.draft.value==="Wait","stale approval rejected");
}
async function beforeSynthesis() {
  const {api,ids,requests,decide,bridge}=await prepare("windows",2);
  const start=api.chooseResearch();await decide("yes",dialog=>{
    const count=dialog.querySelector("select");
    count.value="3";count.events.change({});
  });await start;
  bridge.research=(q,done)=>done({jobs:q.topics.map((name,i)=>({id:"w"+i,system:"review",messages:[
    {role:"user",content:name}]})),parallelism:3});
  bridge.merge=(_,done)=>done({system:"merge",failed:[],messages:[{role:"user",content:"question"}]});
  const resume=[];
  bridge.chat=(q,done)=>{
    check(q.researchWorker&&!q.memories.length&&q.memoryRevision===undefined,"review excludes memory");
    resume.push(()=>done({text:"review"}));
  };
  ids.draft.value="Review the options";
  const turn=api.sendMessage();await decide();await tick();
  check(resume.length===3,"three pending reviews");
  await api.saveNotes([]);
  for(const finish of resume)finish();
  await turn;
  check(requests.filter(q=>q.op==="chat").length===3&&api.scope().state.messages.at(-1).failure?.error==="consent",
    "no synthesis after note change");
}
async function transfer(rollback) {
  const app=await prepare("windows",0);
  const {api,ids,bridge,decide}=app;
  if(rollback)app.failImport();
  let failed=false;
  try {
    await api.importTransfer({version:1,notes:[{title:"Import",text:"UNAPPROVED_NOTE"}],
       chat:{title:"Copy",messages:[{role:"user",text:"Question"}]}});
  } catch {failed=true;}
  check(failed===rollback&&app.revision()===(rollback?19:18),"commit or rollback increments generation");
  bridge.chat=(q,done)=>{
    check(q.memoryRevision===app.revision()&&q.memories.length===1&&q.memories[0].text===original.text,
      "fresh receipt after import or rollback with imported notes disabled");
    done({text:"Okay",info:{memoryCount:0}});
  };
  ids.draft.value="Use current settings";const turn=api.sendMessage();await decide();await turn;
  check(api.scope().state.messages.at(-1).text==="Okay","import left chat usable");
}
async function main() {
  for(const platform of ["windows","android"])for(let lang=0;lang<3;lang++) {
    for(const mode of ["edit","disable","delete","off","permission","unselected"])
      await waiting(platform,lang,mode);
  }
  await beforeConsent();await beforeSynthesis();await transfer(false);await transfer(true);
  console.log(checks+" renderer checks passed for memory changes, cancellation, consent and transfer.");
}
const watchdog=setTimeout(()=>{throw Error("An approval or response was left pending");},20000);
main().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>clearTimeout(watchdog));
