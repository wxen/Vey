// SPDX-License-Identifier: MIT
// Optional Android archive contract, synthetic DOM, time, port and input only.
"use strict";
const assert=require("node:assert/strict"),{setup}=require("./context.cjs");
const turn=()=>new Promise(resolve=>setImmediate(resolve));
const row=(suffix,partial=false)=>({clip:"take_1700000000000_24000_"+Number(partial)+"_"+suffix.repeat(32),
  partial,saved:1700000000000,samples:24000});
const a=row("a"),b=row("b"),cut=row("c",true);
const cap={recordings:true,archiveDictation:1,dictation:false};
const has=(node,text)=>node.walk().some(e=>e.kind==="button"&&(e.attrs["aria-label"]===text||e.textContent===text));
const stored=(job,data)=>job.emit("voiceStored",{clip:data.clip,partial:data.partial});
function fixture(lang) {
  const app=setup("android",lang,{prefs:{hold:true}});
  const {api,ids,bridge,ctx}=app;
  const {state,platform}=api.scope();
  Object.assign(platform,cap);
  const jobs=[],ends=[],ops=[],timers=new Map();
  const history={rows:[a,b],minutes:0,retry:true,more:false,offset:0};
  let seq=0,now=0,view;
  ctx.performance={now:()=>now};
  ctx.setTimeout=(fn,delay)=>{timers.set(++seq,{fn,at:now+delay});return seq;};
  ctx.clearTimeout=id=>timers.delete(id);
  function advance(delta) {
    const end=now+delta;
    for(;;) {
      const [item]=[...timers].sort((x,y)=>x[1].at-y[1].at);
      if(!item||item[1].at>end)break;
      timers.delete(item[0]);now=item[1].at;item[1].fn();
    }
    now=end;
  }
  bridge.listen=(q,reply,emit)=>jobs.push({q,reply,emit});
  bridge.finishListening=(q,reply)=>{ends.push(q);reply(true);};
  bridge.recordings=(q,reply,emit)=>{
    ops.push({q,reply,emit});
    if(q.action==="open")view=q.view;
    assert.equal(q.view,view);
    if(q.action!=="close")assert.deepEqual([q.temporary,q.private,q.localOnly],[false,false,false]);
    if(["open","list"].includes(q.action))reply(structuredClone(history));
    else if(["close","end"].includes(q.action))reply(true);
    else assert(["retry","play"].includes(q.action));
  };
  api.setupInput();api.renderControls();
  app.document.getElementById("dictation");
  ids.draft.value="draft";
  return {...app,platform,state,history,jobs,ends,ops,advance};
}

async function composer(lang) {
  const {api,platform,ids,events,button,t,requests,history,panel,store,ops,jobs,ends,advance,decide}=fixture(lang);
  const draft=ids.draft,box=ids.dictation;
  const recent=()=>has(ids.modes,t("archiveRecent"));
  const shortcut=()=>button("archiveRecent",ids.modes).click();
  assert(ids.modes.textContent.includes(t("archiveLabel"))&&!recent());
  assert(has(ids.actions,t("archiveMic")));
  await button("more",ids.actions).click();
  assert(has(panel,t("archiveTitle"))&&!has(panel,t("clipSystem")));
  api.closePanel();
  const start=button("archiveMic",ids.actions);
  let pending=start.click(),job=jobs.at(-1);
  assert.deepEqual([job.q.held,job.q.archive,job.q.temporary,job.q.private,job.q.localOnly],[false,true,false,false,false]);
  assert.equal(job.q.locale,["en-US","zh-CN","ja-JP"][lang]);
  assert(box.textContent.includes(t("archiveTap"))&&!box.querySelector("time").textContent);
  await start.click();
  assert.equal(ends.length,0);
  assert.equal(jobs.length,1);
  job.emit("voiceReady",true);job.emit("voiceSamples",24000);job.emit("voiceLevel",81);
  assert.equal(box.querySelector("time").textContent,"0:01.5");
  assert.equal(box.querySelector(".voice-level").textContent,"81%");
  advance(5000);
  assert.equal(box.querySelector("time").textContent,"0:01.5");
  assert.equal(box.querySelector(".voice-level").textContent,"");
  api.renderControls();
  await button("stop",ids.actions).click();
  assert.equal(ends.at(-1).target,job.q.id);
  assert.equal(ends.at(-1).cancel,false);
  assert(box.textContent.includes(t("clipSaving")));
  job.emit("voiceEnd",24400);job.emit("dictating","phantom");
  assert(!box.textContent.includes("phantom"));
  job.emit("voiceSaveFailed",24400);
  assert(box.classList.contains("retry-save")&&box.textContent.includes(t("archiveLost")));
  const retry=button("archiveRetrySave",box);
  advance(150000);
  await Promise.all([retry.click(),retry.click()]);
  assert.equal(ends.length,2);assert.equal(jobs.length,1);
  assert.equal(ends.at(-1).target,job.q.id);
  job.emit("voiceEnd",24400);stored(job,a);
  assert(box.textContent.includes(t("archiveTranscribing"))&&!recent());
  assert.equal(draft.value,"draft");
  advance(95000);
  assert.equal(ends.length,2);
  job.reply("one");job.reply("duplicate");await pending;
  assert.equal(draft.value,"draft\none");assert(recent());
  await shortcut();
  assert(has(panel,t("clipStart"))&&has(panel,t("clipRetry"))&&!panel.textContent.includes(t("archivePack")));
  let play=button("clipListen").click();
  assert.equal(ops.at(-1).q.clip,a.clip);ops.at(-1).reply(true);await play;
  let again=button("clipRetry").click();
  assert.equal(ops.at(-1).q.clip,a.clip);ops.at(-1).reply("one");await again;
  assert.equal(draft.value,"draft\none");
  const replace=button("archiveReplace");
  assert(panel.textContent.includes(t("archiveReplaceNote")));
  await Promise.all([replace.click(),replace.click()]);
  assert(!panel.open&&recent()&&jobs.length===1);
  assert.equal(draft.value,"draft\none");
  pending=api.startListening();job=jobs.at(-1);stored(job,b);job.reply("two");await pending;
  assert.equal(draft.value,"draft\none\ntwo");
  for(const [which,value,expected] of [[0,"longer revised one","draft\nlonger revised one\ntwo"],
      [1,"II","draft\nlonger revised one\nII"]]) {
    await shortcut();
    const rows=panel.walk().filter(n=>n.kind==="button"&&n.textContent===t("clipRetry"));
    again=rows[which].click();ops.at(-1).reply("re-read");await again;
    panel.querySelector("textarea").value=value;
    await button("archiveReplace").click();
    assert.equal(draft.value,expected);
  }
  const unchanged=draft.value;
  platform.dictation=true;api.renderControls();
  await button("more",ids.actions).click();
  const system=button("clipSystem").click();
  const textOnly=jobs.at(-1);
  assert.equal(textOnly.q.archive,undefined);
  textOnly.emit("voiceLevel",3);
  assert.equal(box.querySelector(".voice-level").textContent,"3 dB");
  textOnly.reply(null,"cancelled");await system;
  assert.equal(draft.value,unchanged);assert(recent());
  history.retry=false;await shortcut();
  assert(!has(panel,t("clipRetry"))&&panel.textContent.includes(t("clipUnsupported")));
  assert(!panel.textContent.includes(t("archivePack")));
  api.closePanel();
  await button("archiveHide",ids.modes).click();
  assert(!recent()&&!ops.some(op=>op.q.action==="delete"));
  pending=api.startListening();job=jobs.at(-1);
  stored(job,a);job.reply(null,"recording_unsupported");await pending;
  assert(ids.toast.textContent.includes(t("clipUnsupported"))&&ids.toast.textContent.includes(t("archiveSaved")));
  assert.equal(draft.value,unchanged);assert(recent());
  const aborted=api.freshChat();await decide("cancel");await aborted;
  assert(recent());
  draft.events.input();assert(!recent());
  pending=api.startListening();job=jobs.at(-1);stored(job,b);job.reply(null,"dictation_unmatched");await pending;
  assert(recent());
  history.retry=true;await shortcut();
  again=button("clipRetry").click();ops.at(-1).reply("review");await again;
  await button("clipUse").click();
  assert.equal(draft.value,unchanged+"\nreview");
  const switching=api.freshChat();await decide("yes");await switching;
  assert(!recent()&&!draft.value);
  assert(!requests.some(q=>["chat","copy","share","write","export","speak"].includes(q.op)));
  assert(!requests.some(q=>["text","path","audio","pcm","base64","bytes"].some(k=>k in q)));
  assert(!JSON.stringify(store).includes("review")&&!JSON.stringify(store).includes(a.clip));
}

async function races(lang) {
  const {api,ids,events,button,t,document,state,jobs,ends,advance}=fixture(lang);
  const draft=ids.draft,box=ids.dictation;
  const recent=()=>has(ids.modes,t("archiveRecent"));
  const down=()=>draft.events.pointerdown({isPrimary:true,pointerId:8,pointerType:"touch",button:0,screenY:380,screenX:25,clientY:376});
  const hold=()=>{down();advance(460);return jobs.at(-1);};
  const up=(screenY=380)=>events.pointerup({pointerId:8,screenY});
  const move=screenY=>events.pointermove({pointerId:8,screenY,screenX:25});
  down();advance(459);up();advance(100);assert.equal(jobs.length,0);
  let job=hold();
  assert(job.q.held&&job.q.archive);
  assert.equal(box.style["--voice-anchor"],"280px");
  assert(box.textContent.includes(t("archiveRelease")));
  up();assert.equal(ends.at(-1).cancel,false);
  job.reply(null,"dictation_silent");await turn();
  assert(!recent()&&box.hidden);
  job=hold();job.emit("voiceSamples",960000);job.emit("voiceLimit",false);
  assert(box.textContent.includes("1:00.0")&&box.textContent.includes(t("archiveLimit")));
  advance(120000);move(230);api.renderControls();up(230);
  assert(ends.at(-1).discard&&ends.at(-1).target===job.q.id);
  stored(job,a);job.reply("discarded");await turn();
  assert(!recent()&&draft.value==="draft");
  job=hold();job.emit("voiceLimit",true);move(230);up(380);
  assert(!ends.at(-1).cancel&&!box.classList.contains("cancelling"));
  stored(job,cut);job.reply(null,"dictation_audio");await turn();
  assert(recent()&&ids.toast.textContent===t("archiveIncomplete"));
  draft.events.input();
  job=hold();events.pointercancel({pointerId:8});
  assert(ends.at(-1).cancel&&!ends.at(-1).discard);
  stored(job,cut);job.reply("stale");await turn();
  assert(recent()&&draft.value==="draft");
  draft.events.input();
  job=hold();
  document.hidden=true;events.visibilitychange();document.hidden=false;
  job.reply(null,"cancelled");stored(job,a);await turn();
  assert(recent()&&draft.value==="draft");
  api.receive({data:{event:"recordings.expired",value:b.clip}});assert(recent());
  api.receive({data:{event:"recordings.expired",value:a.clip}});assert(!recent());
  job=hold();up();draft.events.beforeinput();draft.value="edited";draft.events.input();
  stored(job,a);job.reply("stale");await turn();
  assert(!recent()&&draft.value==="edited");
  let pending=api.startListening();job=jobs.at(-1);
  const discard=button("archiveDiscard",box);
  await discard.click();await pending;
  assert(ends.at(-1).cancel&&ends.at(-1).discard);
  pending=api.startListening();const next=jobs.at(-1);
  await discard.click();stored(job,a);job.reply("old");await turn();
  assert(!box.hidden&&ends.at(-1).target===job.q.id);
  stored(next,b);await button("archiveSkip",box).click();await pending;
  next.reply("already stopped");await turn();
  assert(ends.at(-1).cancel&&!ends.at(-1).discard&&recent()&&draft.value==="edited");
  draft.events.input();
  pending=api.startListening();job=jobs.at(-1);
  stored(job,a);api.receive({data:{id:job.q.id,ok:true,value:"in flight"}});
  events.keydown({key:"Escape"});await pending;
  assert.equal(ends.at(-1).target,job.q.id);
  assert(ends.at(-1).discard&&!recent()&&draft.value==="edited");
  pending=api.startListening();job=jobs.at(-1);
  stored(job,b);advance(110001);await pending;
  assert(ends.at(-1).cancel&&!ends.at(-1).discard&&recent());
  job.reply("late");await turn();assert.equal(draft.value,"edited");
  draft.events.input();
  pending=api.startListening();job=jobs.at(-1);
  stored(job,b);job.emit("voiceExpired",true);job.reply(null,"cancelled");await pending;
  assert(!recent());
  pending=api.startListening();job=jobs.at(-1);
  job.emit("voiceStored",{clip:"../../wrong",partial:false});
  job.emit("voiceStored",{clip:a.clip,partial:true});
  job.reply("unverified");await pending;
  assert(!recent()&&draft.value==="edited");
  pending=api.startListening();job=jobs.at(-1);
  api.settings();job.reply("hidden");await pending;
  assert.equal(ends.at(-1).target,job.q.id);
  assert(!ends.at(-1).discard&&draft.value==="edited");
  api.closePanel();
  pending=api.startListening();job=jobs.at(-1);stored(job,a);
  state.temporary=true;api.renderControls();
  job.reply("hidden");await pending;
  assert(!recent()&&draft.value==="edited"&&!has(ids.actions,t("archiveMic")));
  assert(!has(ids.actions,t("dictate")));
}
async function afterSend(lang) {
  const {api,ids,t,bridge,jobs,ops,panel,button,requests,store,decide,platform,events,document}=fixture(lang);
  const draft=ids.draft;
  const recent=()=>has(ids.modes,t("archiveRecent"));
  const chat=[];
  bridge["context.preview"]=(q,done)=>done({source:q.serviceId,id:q.serviceId,switched:false,
    input_budget:16384,estimated:20,toolScope:{tools:false,mcpId:"",searchId:"",readId:""}});
  bridge.chat=(q,done)=>{chat.push(q);done({text:"Received",info:{}});};
  draft.value="";
  let pending=api.startListening(),job=jobs.at(-1);
  stored(job,a);job.reply("from take");await pending;
  assert.equal(draft.value,"from take");
  assert(recent()&&chat.length===0);
  let send=api.sendMessage();await decide("cancel");await send;
  assert(recent()&&chat.length===0&&draft.value==="from take");
  send=api.sendMessage();await decide("send");await send;
  assert.equal(chat.length,1);
  assert.equal(chat[0].messages.at(-1).content,"from take");
  assert.equal(draft.value,"");
  assert(recent()&&!JSON.stringify(chat).includes(a.clip)&&!JSON.stringify(store).includes(a.clip));
  await button("archiveRecent",ids.modes).click();
  const again=button("clipRetry").click();ops.at(-1).reply("second pass");await again;
  assert(!draft.value&&!has(panel,t("archiveReplace"))&&chat.length===1);
  await button("clipUse").click();
  assert.equal(draft.value,"second pass");
  assert(recent()&&chat.length===1&&jobs.length===1);
  // A retry editor bound to an old chat must never populate the next draft.
  await button("archiveRecent",ids.modes).click();
  const retry=button("clipRetry").click(),late=ops.at(-1);
  api.closePanel();
  const switching=api.freshChat(true);await decide("yes");await switching;
  late.reply("wrong chat");await retry;
  assert(!recent()&&!draft.value&&!panel.open&&api.scope().state.temporary);
  assert(!has(ids.actions,t("archiveMic"))&&!has(ids.actions,t("dictate")));
  platform.dictation=true;api.renderControls();
  pending=api.startListening();job=jobs.at(-1);
  assert.equal(job.q.archive,undefined);
  stored(job,a);job.reply("temporary text only");await pending;
  assert(!recent()&&draft.value==="temporary text only");
  const next=api.freshChat();await decide("yes");await next;
  assert(!recent()&&!draft.value);
  // A save receipt can be delayed until after a different chat opens.
  pending=api.startListening();job=jobs.at(-1);
  document.hidden=true;events.visibilitychange();document.hidden=false;await pending;
  await api.freshChat();stored(job,b);job.reply("late draft");await turn();
  assert(!recent()&&!draft.value&&chat.length===1);
  assert.equal(requests.filter(q=>q.op==="chat").length,1);
  assert(!JSON.stringify(store).includes("temporary text only"));
  assert(!JSON.stringify(requests.filter(q=>q.op!=="recordings")).includes(a.clip));
}
async function scope(lang) {
  for(const thread of [{temporary:true},{private:true},{privateMode:true},{localOnly:true},{offlineDemo:true},{calculator:true}]) {
    const {api,requests,panel,t,bridge,ids}=setup("android",lang,{thread});
    Object.assign(api.scope().platform,cap);
    api.renderControls();api.settings();assert(!has(panel,t("archiveTitle")));api.closePanel();
    assert(!has(ids.actions,t("archiveMic"))&&!has(ids.actions,t("dictate")));
    api.scope().platform.dictation=true;
    bridge.listen=(q,reply)=>reply("system");
    await api.startListening();
    assert(!requests.some(q=>q.archive||q.op==="recordings"));
    if(thread.localOnly||thread.offlineDemo)assert(!requests.some(q=>q.op==="listen"));
  }
  for(const version of [false,true,0,2,"1",null,undefined]) {
    const {api,requests,bridge,ids,t}=setup("android",lang);
    Object.assign(api.scope().platform,{...cap,dictation:true,archiveDictation:version});
    api.renderControls();assert(has(ids.actions,t("clipSystem")));
    bridge.listen=(q,reply)=>reply("system");
    await api.startListening();
    assert(!requests.some(q=>q.archive));
  }
}
(async()=>{
  for(let lang=0;lang<3;lang++) {await composer(lang);await races(lang);await scope(lang);await afterSend(lang);}
  console.log("Optional Android composer passed in three languages. Single capture, verified save, gestures, retry replacement, scope, delayed callbacks and explicit send boundaries.");
})().catch(e=>{console.error(e);process.exitCode=1;});
