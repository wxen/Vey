// SPDX-License-Identifier: MIT
// Synthetic native replies. No recording, playback, model or account.
"use strict";
const assert=require("node:assert/strict"),{setup}=require("./context.cjs");
const turn=()=>new Promise(resolve=>setImmediate(resolve));
const data=()=>({rows:[],minutes:0,retry:false,offset:0,more:false});
const row={clip:"synthetic",saved:1700000000000,samples:8000,partial:true};

async function run(lang) {
  const app=setup("android",lang);
  const {api,t,ids,events,document,requests,bridge,button,panel,confirm,decide,store}=app;
  const {platform,state}=api.scope();
  const has=key=>panel.walk().some(e=>e.kind==="button"&&e.textContent===t(key));
  const actions=()=>requests.filter(q=>q.op==="recordings");
  const last=()=>actions().at(-1);
  const jobs=[];
  platform.recordings=true;
  ids.draft.value="Keep my text";
  let page=data(),view,fail=false;
  bridge.recordings=(q,reply,emit)=>{
    if(q.action==="open"){
      assert.equal(q.locale,["en-US","zh-CN","ja-JP"][lang]);
      assert.match(q.view,/^[0-9a-f]{24}$/);view=q.view;
    }
    assert.equal(q.view,view);
    if(q.action!=="close")assert.deepEqual([q.temporary,q.private,q.localOnly],[false,false,false]);
    switch(q.action) {
      case "open":case "list":
        if(fail)reply(null,"recording_io");
        else reply(structuredClone(page));
        return;
      case "record":case "retry":case "play":jobs.push({q,reply,emit});return;
      case "end":assert.equal(q.target,jobs.at(-1).q.id);reply(true);return;
      case "close":reply(true);return;
      case "delete":assert(q.confirm);page.rows=[];reply(true);return;
      case "period":assert.equal(q.previous,page.minutes);page.minutes=q.minutes;reply(true);return;
      default:throw new Error(q.action);
    }
  };
  const open=async()=>{api.settings();await button("clipTitle").click();};
  // The separate action also works when there is no system recognizer.
  platform.dictation=false;api.renderControls();
  await button("more",ids.actions).click();await button("clipTitle").click();
  assert(has("clipStart"));api.closePanel();
  platform.dictation=true;api.renderControls();assert(button("clipSystem",ids.actions));
  await open();
  assert(panel.textContent.includes(t("clipForever"))&&panel.textContent.includes(t("clipUnsupported")));
  assert(!has("clipRetry")&&has("clipStart")&&last().action==="open");
  let pending=button("clipStart").click();
  const first=jobs.at(-1);
  assert.equal(first.q.action,"record");
  assert(button("clipFinish").disabled);
  first.emit("samples",8000);
  assert(!button("clipFinish").disabled&&panel.textContent.includes("0.5 s"));
  await button("cancel").click();
  assert(last().cancel===true);
  first.reply(null,"cancelled");await pending;
  assert(panel.textContent.includes(t("clipEmpty"))&&!has("clipListen"));
  first.emit("limit",960000);
  assert(!panel.textContent.includes(t("clipLimit")));
  pending=button("clipStart").click();
  const second=jobs.at(-1);
  second.emit("interrupted",8000);
  assert(panel.textContent.includes(t("clipInterrupted")));
  await button("clipFinish").click();
  assert(!last().cancel);
  second.emit("saveFailed",8000);
  assert(panel.textContent.includes(t("clipSaveFailed"))&&!button("clipFinish").disabled);
  await button("clipFinish").click();
  page.rows=[row];second.reply(true);await pending;
  assert(has("clipListen")&&!has("clipRetry")&&panel.textContent.includes(t("clipPartial")));
  assert.equal(ids.draft.value,"Keep my text");
  pending=button("clipListen").click();
  const play=jobs.at(-1);
  assert.equal(play.q.clip,row.clip);assert.equal(play.q.action,"play");
  await button("stop").click();assert.equal(last().target,play.q.id);
  play.reply(null,"cancelled");await pending;
  const del=button("delete").click();await decide("cancel");await del;
  assert(!actions().some(q=>q.action==="delete"));
  await button("clipKeep").click();
  const toggle=panel.querySelector("input");
  const amount=panel.walk().find(e=>e.kind==="input"&&e.type==="text");
  const unit=panel.querySelector("select");
  toggle.checked=true;await toggle.events.change({});
  for(const v of ["0","2.5","-1","Infinity","0x1","9999999999"]) {
    amount.value=v;
    await button("save").click();assert(!confirm.open&&!actions().some(q=>q.action==="period"));
  }
  amount.value="2";unit.value="60";
  let proposed=button("save").click();await decide("cancel");await proposed;
  assert(!actions().some(q=>q.action==="period"));
  proposed=button("save").click();await decide("clipApply");await proposed;
  assert.equal(page.minutes,120);
  assert(actions().some(q=>q.action==="period"&&q.confirm&&q.minutes===120));
  await button("clipKeep").click();
  const disable=panel.querySelector("input");
  assert.equal(disable.checked,true);
  disable.checked=false;await disable.events.change({});
  await button("save").click();assert.equal(page.minutes,0);
  assert.equal(actions().filter(q=>q.action==="period").at(-1).confirm,false);
  page.retry=true;
  api.receive({data:{event:"recordings.changed"}});await turn();
  assert(has("clipRetry")&&panel.textContent.includes(t("clipAvailable"))&&!panel.textContent.includes(t("clipUnsupported")));
  pending=button("clipRetry").click();
  jobs.at(-1).reply(null,"dictation_unmatched");await pending;
  assert(has("clipListen")&&has("clipRetry")&&panel.textContent.includes(t("voiceUnclear")));
  assert.equal(ids.draft.value,"Keep my text");
  pending=button("clipRetry").click();
  const cancelled=jobs.at(-1);
  await button("stop").click();assert.equal(last().target,cancelled.q.id);
  cancelled.reply(null,"cancelled");await pending;
  assert(has("clipListen")&&has("clipRetry")&&!panel.querySelector("textarea"));
  pending=button("clipRetry").click();
  const retry=jobs.at(-1);
  assert.equal(retry.q.action,"retry");
  assert.equal(retry.q.clip,row.clip);
  retry.reply("genuine text");await pending;
  const editor=panel.querySelector("textarea");
  assert.equal(editor.value,"genuine text");
  assert.equal(ids.draft.value,"Keep my text");
  editor.value="Reviewed";
  const use=button("clipUse");await use.click();await use.click();
  assert.equal(ids.draft.value,"Keep my text\nReviewed");
  assert(!panel.open&&last().action==="close");
  await open();
  pending=button("clipRetry").click();
  const old=jobs.at(-1);
  state.temporary=true;api.renderControls();
  old.reply("stale response");await pending;
  assert(!panel.open&&!ids.draft.value.includes("stale response")&&last().action==="close");
  api.settings();assert(!has("clipTitle"));api.closePanel();
  state.temporary=false;await open();
  const remove=button("delete").click();
  await decide("delete");await remove;assert.equal(page.rows.length,0);
  pending=button("clipStart").click();const interrupted=jobs.at(-1);
  interrupted.emit("limit",960000);assert(panel.textContent.includes("60.0 s"));
  document.hidden=true;events.visibilitychange();document.hidden=false;
  assert(last().action==="close"&&!panel.open);
  interrupted.reply(null,"cancelled");await pending;
  await open();
  pending=button("clipStart").click();const suspended=jobs.at(-1);
  api.receive({data:{event:"speech.hide"}});
  suspended.reply(null,"cancelled");await pending;
  assert(last().action==="close"&&!panel.open);
  await open();
  pending=button("clipStart").click();const permission=jobs.at(-1);
  permission.emit("voicePermission",true);api.receive({data:{event:"speech.hide"}});
  const total=jobs.length;
  permission.reply(null,"dictation_granted");await pending;
  assert(!panel.open&&ids.toast.textContent===t("clipGranted")&&jobs.length===total);
  fail=true;await open();assert(!panel.open&&last().action==="close");
  assert.equal(ids.toast.textContent,t("clipStorage"));
  assert(!requests.some(q=>["chat","listen","speak","write","share","copy","export"].includes(q.op)));
  assert(!JSON.stringify(requests).includes("Reviewed")&&!JSON.stringify(store).includes("genuine text"));
  assert(!actions().some(q=>["pcm","audio","path","bytes","url","thread","text","base64"].some(k=>k in q)));
}
async function excluded(lang) {
  for(const host of ["windows","android"])for(const thread of [{},{temporary:true},{privateMode:true},
    {private:true},{localOnly:true},{offlineDemo:true},{calculator:true}]) {
    const {api,panel,t,requests}=setup(host,lang,{thread});
    api.scope().platform.recordings=host==="windows"||Object.keys(thread).length>0;
    api.settings();
    assert(!panel.textContent.includes(t("clipTitle")));
    assert(!requests.some(q=>q.op==="recordings"));
  }
}
(async()=>{
  for(let lang=0;lang<3;lang++){await run(lang);await excluded(lang);}
  console.log("Recordings UI passed in three languages. Scope, cancellation, recovery, playback, opt-in expiry, deletion, gated retry, draft review and stale events verified.");
})().catch(e=>{console.error(e);process.exitCode=1;});
