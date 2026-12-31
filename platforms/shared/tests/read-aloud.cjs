// SPDX-License-Identifier: MIT
// Real renderer, synthetic model and silent speech bridge. Never starts audio.
"use strict";
const assert=require("node:assert/strict");
const {setup}=require("./context.cjs");
const tick=()=>new Promise(resolve=>setImmediate(resolve));
function sample(lang) {
  const [title,item,unit]=[["Plan","Tea","Price"],["安排","茶","价格"],["予定","お茶","価格"]][lang];
  const raw=["### **"+title+"**","> [Map](https://example.invalid/hidden)","1. **"+item+"**","2. `**x**`",
    "  - First child","      8. **Detail**","        - Literal depth four","  - Second child",
    "7. Last","- 35 件待确认","Total = 8","* 3","+ 2","- $12.50","+ $5.00","2**3 和 x**2 + y**2",
    "| Item | "+unit+" | Code |","| --- | ---: | --- |","| ["+item+"](https://example.invalid/private) | $2.50 | `x|y` |",
    "| B | | 4*5 |","~~~js","const value = 2**3;","~~~","\\*\\*literal\\*\\*","https://visible.invalid"].join("\r\n");
  const spoken=[title,"Map","1. "+item,"2. **x**","First child","8. Detail",
    "- Literal depth four","Second child","7. Last","35 件待确认","Total = 8","* 3","+ 2","- $12.50","+ $5.00",
    "2**3 和 x**2 + y**2","Item\t"+unit+"\tCode",item+"\t$2.50\tx|y","B\t\t4*5","const value = 2**3;",
    "**literal**","https://visible.invalid"].join("\n");
  return {raw,spoken};
}
async function savedReply(platform,lang) {
  const {raw,spoken}=sample(lang);
  const {api,bridge,button,t,requests,document}=setup(platform,lang);
  api.scope().platform.speech=true;
  const state=api.scope().state;
  const answer={role:"assistant",text:raw,searchExcerptsOnly:true,model:"Do not speak this model name"};
  state.messages.push({role:"user",text:"What should I do?"},answer);
  const before=JSON.stringify(state);
  const row=api.turn(answer,1),actions=row.querySelector(".turn-actions");
  assert(row.querySelector("table").querySelector(".link"));
  row.querySelector(".code").querySelector("button").textContent="Do not speak this action";
  const reads=[];
  bridge.speak=(q,done)=>{reads.push(q.text);done(true);};
  const create=document.createElement;
  let elements=0;
  document.createElement=tag=>{elements++;return create(tag);};
  await button("speak",actions).click();
  await tick();
  document.createElement=create;
  assert.equal(elements,0,"reading an existing reply builds no second HTML tree");
  const notice=t("searchExcerptsOnly")+"\n\n";
  assert.deepEqual(reads,[notice+spoken]);
  assert.equal(JSON.stringify(state),before);
  assert.equal(api.visibleTurns(state.messages).at(-1).content,raw);
  assert(api.markdown(state).endsWith(notice+raw));
  await button("copy",actions).click();
  assert.equal(requests.findLast(q=>q.op==="copy").text,raw);
  if(platform==="android") {
    await button("share",actions).click();
    assert.equal(requests.findLast(q=>q.op==="share").text,notice+raw);
  }
  for(const flag of ["importedHistory","partial","incomplete"]) {
    answer[flag]=true;
    await button("speak",api.turn(answer,1)).click();
    await tick();
    assert.equal(reads.at(-1),spoken,"no stale excerpt marker on "+flag);
    delete answer[flag];
  }
  delete answer.searchExcerptsOnly;
  answer.text="### Next ###\n3. Third\n7. Seventh\n2026. Year\n\n### C#";
  await button("speak",api.turn(answer,1)).click();
  await tick();
  assert.equal(reads.at(-1),"Next\n3. Third\n7. Seventh\n2026. Year\nC#");
  // Both renderer fallbacks expose literal text. Keep it intact, including
  // the final character, without a second pass through the Markdown parser.
  for(const text of ["### Literal\n"+"界".repeat(180001)+" 🛶","**visible**\n".repeat(8200)]) {
    answer.text=text;
    await button("speak",api.turn(answer,1)).click();
    await tick();
    assert.equal(reads.at(-1),text);
  }
}
async function test(platform,lang,temporary=false) {
  const app=setup(platform,lang,{thread:{temporary},prefs:{confirmEvery:false,notes:false,
    accent:"forest",theme:"light",size:19,readAloud:temporary}});
  const {api,bridge,requests,ids,document,panel,events,t,store}=app;
  const prefs=()=>api.scope().preferences;
  api.scope().platform.speech=true;
  const jobs=[],stops=[];
  bridge.speak=(q,reply)=>{
    jobs.push({q,reply});
    assert.equal(q.temporary,temporary);
    assert.equal(q.locale,["en-US","zh-CN","ja-JP"][lang]);
    assert.deepEqual(Object.keys(q).sort(),["automatic","id","locale","op","temporary","text"]);
  };
  bridge.stopSpeaking=(q,reply)=>{stops.push(q.target);reply(true);};
  const button=()=>ids.messages.children.at(-1).querySelector(".read-aloud");
  const headerStop=()=>ids.bar.querySelector(".stop-reading");
  const active=b=>b.classList.contains("current")&&b.attrs["aria-label"]===t("stopSpeaking");
  const checkOff=b=>{assert(!b.classList.contains("current"));assert.equal(b.attrs["aria-label"],t("speak"));};
  const option=()=>{
    api.settings();
    return panel.querySelector(".read-aloud-setting").querySelector("input");
  };
  const automatic=async enabled=>{
    const box=option();
    box.checked=enabled;
    await box.events.change({});
    api.closePanel();
  };
  async function send(answer="Visible answer.",error="",during=null,metadata={}) {
    ids.draft.value="Could we do this?";
    let release;
    bridge.chat=(_q,reply,emit)=>{release=()=>{
      if(error) {emit("delta","Unfinished");reply(null,error);}
      else reply({text:answer,info:{depth:"auto"},...metadata});
    };};
    const task=api.sendMessage();
    if(temporary)await app.decide("send");
    await tick();
    assert(release,"expected a synthetic chat call");
    if(during)await during();
    release();
    await task;
    await tick();
    return button();
  }
  const {raw,spoken}=sample(lang);
  const first=await send(raw);
  checkOff(first);
  assert(headerStop().hidden);
  assert.equal(jobs.length,0,"off by default or temporary");
  await first.click();
  const a=jobs.at(-1);
  assert(!a.q.automatic&&active(first));
  assert.equal(a.q.text,spoken);
  assert(!headerStop().hidden&&headerStop().attrs["aria-label"]===t("stopSpeaking"));
  api.renderControls();
  assert(!headerStop().hidden,"the current read can still be stopped after rebuilding the header");
  await headerStop().click();
  assert(headerStop().hidden);
  assert.equal(stops.at(-1),a.q.id);
  checkOff(first);
  await first.click();
  const b=jobs.at(-1);
  a.reply(null,"speech_failed");
  await tick();
  assert(active(first),"a late error cannot stop another generation");
  b.reply(true);
  await tick();
  checkOff(first);
  await first.click();
  jobs.at(-1).reply(null,"speech_failed");
  await tick();
  checkOff(first);
  assert.equal(ids.toast.textContent,t("speechFailed"));
  if(temporary) {
    await send();
    assert.equal(jobs.length,3,"no hands-free private playback");
    assert(!store["thread-current"]);
    return;
  }
  assert.equal(option().checked,false);
  api.closePanel();
  const prev=bridge.write;
  bridge.write=(_q,reply)=>reply(null,"vault");
  await automatic(true);
  assert.equal(prefs().readAloud,false,"a failed opt-in never activates");
  bridge.write=prev;
  await automatic(true);
  assert.equal(store.prefs.readAloud,true);
  assert.equal(store.prefs.accent,"forest");
  assert.equal(store.prefs.size,19);
  assert.equal(store.prefs.theme,"light");
  assert.equal(jobs.length,3,"changing the preference cannot read old replies");
  const second=await send(raw);
  assert(active(second));
  const c=jobs.at(-1);
  assert(c.q.automatic&&c.q.text===spoken);
  assert.equal(store["thread-current"].messages.at(-1).text,raw);
  assert.equal(requests.findLast(q=>q.op==="chat").messages.at(-2).content,raw);
  await automatic(false);
  assert.equal(stops.at(-1),c.q.id);
  checkOff(second);
  await second.click();
  const d=jobs.at(-1);
  await automatic(true);
  await automatic(false);
  assert(active(second),"disabling automation leaves manual reading in place");
  const older=ids.messages.children[1].querySelector(".read-aloud");
  await older.click();
  const e=jobs.at(-1);
  assert.equal(stops.at(-1),d.q.id);
  checkOff(second);
  assert(active(older));
  d.reply(true);c.reply(null,"speech");
  await tick();
  assert(active(older));
  assert.equal(jobs.at(-1),e);
  api.receive({data:{event:"speech.hide"}});
  assert.equal(stops.at(-1),e.q.id);
  checkOff(older);
  await automatic(true);
  const n=jobs.length;
  for(const failure of ["cancelled","truncated","network","model_refused","memory_revoked"])await send("",failure);
  for(const flag of ["truncated","incomplete","partial","refused"])await send("Excerpt","",null,{[flag]:true});
  await send("   ");
  for(const blank of ["> ","> \n> \t","  >    ","~~~empty\n~~~","[ ](https://example.invalid/hidden)"]) {
    const empty=await send(blank);
    await empty.click();
    checkOff(empty);
    assert(headerStop().hidden);
  }
  assert.equal(jobs.length,n,"never auto-read a blank, refused, incomplete or partial reply");
  await send("No background playback.","",async()=>{
    document.hidden=true;
    events.visibilitychange();
    document.hidden=false;
  });
  assert.equal(jobs.length,n,"backgrounding revokes an outstanding automatic read");
  await send("Never turn back on during the same answer.","",async()=>{await automatic(false);await automatic(true);});
  assert.equal(jobs.length,n,"a late opt-in applies only to future turns");
  const last=await send();
  assert(active(last));
  api.receive({data:{event:"transfer.hide"}});
  checkOff(last);
  await last.click();
  await api.saveNotes([]);
  checkOff(last);
  await last.click();
  events.pagehide();
  checkOff(last);
  await last.click();
  const f=jobs.at(-1);
  await api.freshChat();
  assert.equal(stops.at(-1),f.q.id);
  f.reply(true);
  await tick();
  assert(headerStop().hidden);
  assert(!ids.modes.textContent.includes(t("stopSpeaking")));
  assert(!requests.some(q=>q.op==="listen"),"no microphone activation");
  const local=setup(platform,lang,{thread:{localOnly:true},prefs:{readAloud:true}});
  local.api.scope().platform.speech=true;
  assert(!local.api.turn({role:"assistant",text:"Local history"},0).querySelector(".read-aloud"));
  assert(!local.requests.some(q=>q.op==="speak"));
  api.scope().platform.speech=false;api.settings();
  assert(!panel.querySelector(".read-aloud-setting"));
}
(async()=>{
  for(const os of ["android","windows"])for(const lang of [0,1,2]) {
    await savedReply(os,lang);
    await test(os,lang);
    await test(os,lang,true);
  }
  console.log("Spoken Markdown, raw history, excerpts, length fallbacks, opt-in, cancellation, late callbacks and private scope passed on two hosts in three languages.");
})().catch(e=>{console.error(e);process.exitCode=1;});
