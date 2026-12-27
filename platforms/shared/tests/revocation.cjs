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
async function chatFixture(platform,lang) {
  const app=await prepare(platform,lang),{api,store}=app;
  const thread=api.scope().state;
  thread.historyRoute={id:"local",version:0};
  thread.messages.push({role:"user",text:"Question"},{role:"assistant",text:"Visible quote",
    info:{memoryCount:1},initialContext:{version:1,notes:[{id:original.id,updated:original.updated}]}});
  await api.persist();
  store["thread-current"].localMetadata="Keep";
  const open=()=>api.contextButton(api.scope().state.messages[1]).click();
  const excluded=()=>!api.eligibleNotes().some(n=>n.id===original.id);
  const writes=()=>app.requests.filter(q=>q.op==="write"&&q.record==="thread-current").length;
  return {...app,open,excluded,writes,thread};
}
async function emptyBranchRestore(platform,lang) {
  const {api,button,open,store,requests,excluded,ids}=await chatFixture(platform,lang);
  await open();await button("excludeNoteHere").click();api.closePanel();
  await api.branch(0,true);
  const fork=api.scope().state;
  check(fork.messages.length===0&&excluded()&&ids.draft.value==="Question","unsent first-message edit inherits");
  api.memories();
  const before=requests.length;
  await button("allowNoteHere").click();
  check(!excluded()&&!fork.excludedNoteIds&&ids.draft.value==="Question","undo before sending the first edit");
  check(!store["thread-"+fork.id]&&requests.length===before,"an unsent branch stays memory only");
  check(store["thread-current"].excludedNoteIds[0]===original.id,"parent still excluded");
}
async function chatChoice(platform,lang) {
  const {api,ctx,t,panel,button,confirm,requests,store,open,thread,excluded,decide,revision}=await chatFixture(platform,lang);
  const messages=JSON.stringify(thread.messages),prefs=JSON.stringify(api.scope().preferences);
  const before=api.permissionKey(api.service()),start=requests.length;
  await open();
  const stale=button("excludeNoteHere");
  check(panel.textContent.includes(t("chatNoteEffect"))&&!panel.textContent.includes(original.text),"explain before exclusion");
  await stale.click();
  const saved=store["thread-current"];
  check(excluded()&&!confirm.open&&panel.textContent.includes(t("excludedHere"))&&
    !panel.textContent.includes(t("availableNow")),"one tap, accurate status");
  check(JSON.stringify(saved.excludedNoteIds)===JSON.stringify([original.id])&&
    JSON.stringify(saved.messages)===messages&&JSON.stringify(thread.messages)===messages&&saved.localMetadata==="Keep"&&
    !JSON.stringify(saved).includes(original.text),"only local ID added to saved thread");
  check(requests.slice(start).filter(q=>q.op==="write").every(q=>q.record==="thread-current")&&
    JSON.stringify(api.scope().preferences)===prefs&&revision()===17&&
    !JSON.stringify(store.index).includes(original.id),"no preference, index or global note mutation");
  const after=api.permissionKey(api.service());
  check(before!==after&&!after.includes(original.id)&&!after.includes(original.text),"invalidate without storing an ID in approvals");
  const restore=button("allowNoteHere");
  await stale.click();
  check(excluded()&&api.permissionKey(api.service())===after,"no inversion from detached action");
  const projected=ctx.VeyTransferUI.projection({thread,notes:api.scope().notes,
    prefs:api.scope().preferences,labels:api.lexicon.attachment}).profile;
  check(projected.notes.length===1&&projected.notes[0].text===original.text&&
    !JSON.stringify(projected).includes(original.id)&&!JSON.stringify(projected).includes("excludedNoteIds")&&
    !JSON.stringify(projected.chat).includes(original.text)&&api.markdown(thread).includes("Visible quote")&&
    !api.markdown(thread).includes(original.id),"explicit note transfer independent of visible transcript and exclusions");
  api.closePanel();
  await api.freshChat();
  check(!excluded(),"new chat remains eligible");
  await api.openChat(thread.id);
  check(excluded(),"reopen restores local exclusion");
  await api.branch(0);
  const child=api.scope().state;
  check(excluded()&&child.excludedNoteIds!==thread.excludedNoteIds&&child.messages.length===1,"independent branch without receipt");
  api.memories();
  await restore.click();
  check(excluded()&&store["thread-current"].excludedNoteIds.length===1,"stale parent action cannot touch either chat");
  await button("allowNoteHere").click();
  check(!excluded()&&!store["thread-"+child.id].excludedNoteIds&&store["thread-current"].excludedNoteIds.length===1&&
    !confirm.open&&!panel.textContent.includes(t("excludeNoteHere")),"notebook can restore this branch alone");
  api.closePanel();
  await api.openChat(thread.id);
  await open();
  await button("disableNote").click();
  check(excluded()&&store.memory[0].enabled===false&&panel.textContent.includes(t("disabledNow")),"global disable remains separate");
  const enable=button("enableNote").click();await decide("enableNote");await enable;
  check(excluded()&&panel.textContent.includes(t("excludedHere")),"re-enabling globally preserves local exclusion");
  await api.saveNotes([replacement]);
  await button("allowNoteHere").click();
  check(excluded(),"stale note version cannot be restored");
  await open();
  check(panel.textContent.includes(t("noteChangedSince"))&&excluded(),"edits preserve ID exclusion");
  await button("allowNoteHere").click();
  check(api.eligibleNotes()[0].text===replacement.text&&!store["thread-current"].excludedNoteIds,"restore edited version");
  await button("excludeNoteHere").click();
  const remove=button("delete").click();await decide("delete");await remove;
  check(panel.textContent.includes(t("noteUnavailable"))&&!panel.textContent.includes(t("allowNoteHere")),
    "deleted note has no actions");
  await api.saveNotes([{...replacement,id:"another"}]);
  check(api.eligibleNotes()[0].id==="another","new note with matching text has its own identity");
}
async function multipleExclusions(platform) {
  const {api,button,thread,panel,store}=await chatFixture(platform,0);
  const second={...original,id:"same-text"};
  await api.saveNotes([original,second]);
  // Legacy receipts are exact IDs, even when the saved texts are identical.
  thread.messages[1]={role:"assistant",text:"Earlier reply",info:{memories:[original.id,second.id]}};
  await api.persist();
  const badge=api.contextButton(thread.messages[1]);
  await badge.click();await button("excludeNoteHere").click();
  check(api.eligibleNotes().length===1&&api.eligibleNotes()[0].id===second.id,"only selected ID excluded");
  await button("excludeNoteHere").click();
  check(!api.eligibleNotes().length&&thread.excludedNoteIds.length===2,"multiple exclusions");
  api.closePanel();await api.branch(1);
  await badge.click();
  check(!panel.open,"a detached parent badge cannot open over a branch with shared rows");
  api.memories();await button("allowNoteHere").click();
  check(api.eligibleNotes().length===1&&api.eligibleNotes()[0].id===original.id&&
    store["thread-current"].excludedNoteIds.length===2,"branch restore leaves its sibling note and parent untouched");
}
async function chatWriteRace(platform) {
  const {api,events,ids,bridge,button,requests,panel,store,open,thread,excluded,writes}=await chatFixture(platform,0);
  const write=bridge.write,read=bridge.read,initial=JSON.stringify(store["thread-current"]);
  await open();
  const action=button("excludeNoteHere");
  bridge.write=(_,done)=>done(null,"vault");
  await action.click();
  check(!excluded()&&JSON.stringify(store["thread-current"])===initial,"failed exclusion stays uncommitted");
  bridge.write=write;
  const count=writes();
  for(const saved of [null,{...thread,id:"other"},{...thread,temporary:true},{...thread,excludedNoteIds:["other"]},
    {...thread,messages:[thread.messages[0]]}]) {
    bridge.read=(_,done)=>done(saved);
    await action.click();
    check(writes()===count&&!excluded(),"do not recreate or overwrite a missing or changed record");
  }
  let resume;
  bridge.read=(q,done)=>{resume=()=>read(q,done);};
  const abandoned=action.click();await tick();
  api.closePanel();resume();await abandoned;
  check(writes()===count&&!excluded(),"closed sheet invalidates pending read");
  bridge.read=read;
  await open();
  bridge.write=(q,done)=>{resume=()=>write(q,done);};
  const save=button("excludeNoteHere").click();await tick();
  ids.draft.value="Keep this draft";
  await api.sendMessage();await api.freshChat();await button("excludeNoteHere").click();
  check(!excluded()&&writes()===count+1&&api.scope().state===thread&&!requests.some(q=>q.op==="context.preview"),
    "no duplicate, branch switch or dispatch during the pending save");
  events.pagehide();resume();await save;
  check(!panel.open&&excluded()&&ids.draft.value==="Keep this draft","acknowledge late save without reopening sheet");
  api.memories();
  bridge.write=(_,done)=>done(null,"vault");
  await button("allowNoteHere").click();
  check(excluded()&&store["thread-current"].excludedNoteIds[0]===original.id,"failed restore stays excluded");
  bridge.write=write;
  await button("allowNoteHere").click();
  check(!excluded(),"successful retry after write error");
}
async function chatBusy(platform) {
  const {api,ids,bridge,button,decide,open,excluded,writes}=await chatFixture(platform,0);
  let resume;
  bridge.chat=(_,done)=>{resume=()=>done({text:"Late",info:{memoryCount:0}});};
  ids.draft.value="New request";
  const pending=api.sendMessage();await tick();
  await open();
  const action=button("excludeNoteHere"),count=writes();
  await action.click();
  check(!excluded()&&writes()===count,"no change during send confirmation");
  await decide();await tick();
  const active=writes();
  await action.click();await api.stopRunning();await action.click();
  check(!excluded()&&writes()===active,"no change during sending or cancellation");
  resume();await pending;
  await open();await button("excludeNoteHere").click();
  check(excluded(),"available again once cancellation completes");
}
async function chatEligibility(platform) {
  const {api,t,panel,button,bridge,ids,thread,excluded,open,writes,decide}=await chatFixture(platform,0);
  const reply=thread.messages[1],count=writes();
  const noAction=()=>!panel.textContent.includes(t("excludeNoteHere"))&&!panel.textContent.includes(t("allowNoteHere"));
  const index=api.scope().index.items;
  const entry=index.pop();
  await open();
  check(noAction(),"unsaved conversation cannot be changed");
  index.push(entry);
  for(const flag of ["temporary","private","privateMode","offlineDemo","calculator","deleted","restricted","scope"]) {
    thread[flag]=true;
    api.memories();
    check(noAction()&&!api.contextButton(reply)&&!api.eligibleNotes().length,"ineligible chat "+flag);
    delete thread[flag];
  }
  for(const ids of [null,"entry",[null],[{}],["a".repeat(257)],Array(513).fill("entry")]) {
    thread.excludedNoteIds=ids;
    await open();
    check(excluded()&&noAction(),"malformed local exceptions fail closed");
  }
  thread.excludedNoteIds=[original.id];
  const messages=thread.messages;
  thread.messages=[];
  api.memories();
  check(noAction()&&excluded(),"empty branch honors exclusions but cannot edit them");
  thread.messages=messages;
  delete thread.excludedNoteIds;
  for(const change of [{private:true},{scope:"other"},{temporary:true},{deleted:true},{enabled:false},{expiresAt:1}]) {
    await api.saveNotes([{...original, ...change}]);
    await open();
    check(noAction()&&excluded(),"ineligible note cannot be added as a local exception");
  }
  await api.saveNotes([{...original},{...original,enabled:false}]);await open();
  check(noAction()&&excluded(),"duplicate ID is not a recoverable note");
  await api.saveNotes([{...original}]);await open();
  const action=button("excludeNoteHere");
  thread.messages[1]={...reply};
  await action.click();
  check(!excluded()&&writes()===count,"replaced receipt cannot authorize a stale action");
  thread.messages[1]=reply;
  await open();
  await button("excludeNoteHere").click();
  api.memories();
  const toggle=panel.querySelector("input");
  toggle.checked=false;await toggle.events.change({});
  toggle.checked=true;await toggle.events.change({});
  check(excluded()&&api.scope().preferences.notes,"global permission cycle retains chat exclusion");
  api.closePanel();
  bridge.chat=(q,done)=>{
    check(q.memories.length===0&&!q.memoryRevision,"excluded after permission change");
    done({text:"Visible",info:{memoryCount:1},initialContext:reply.initialContext});
  };
  ids.draft.value="Continue";const send=api.sendMessage();
  await decide("send",dialog=>check(!dialog.textContent.includes(t("sendMemory")),"nothing to include in disclosure"));
  await send;
  check(!thread.messages.at(-1).initialContext,"unrequested receipt cannot add a new historical link");
}
async function main() {
  for(const platform of ["windows","android"])for(let lang=0;lang<3;lang++) {
    await chatChoice(platform,lang);
    await emptyBranchRestore(platform,lang);
    for(const mode of ["edit","disable","delete","off","permission","unselected"])
      await waiting(platform,lang,mode);
  }
  for(const platform of ["windows","android"]) {
    await multipleExclusions(platform);await chatWriteRace(platform);await chatBusy(platform);await chatEligibility(platform);
  }
  await beforeConsent();await beforeSynthesis();await transfer(false);await transfer(true);
  console.log(checks+" renderer checks passed for memory changes, cancellation, consent and transfer.");
}
const watchdog=setTimeout(()=>{throw Error("An approval or response was left pending");},20000);
main().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>clearTimeout(watchdog));
