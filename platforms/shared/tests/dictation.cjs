// SPDX-License-Identifier: MIT
// Synthetic bridge events and pointer coordinates only. No device or microphone.
"use strict";
const assert=require("node:assert/strict"),{setup}=require("./context.cjs");
const turn=()=>new Promise(resolve=>setImmediate(resolve));

async function test(host,lang) {
  const {api,t,ids,ctx,document,events,requests,store,button,panel,bridge}=setup(host,lang,{prefs:{hold:true}});
  const {platform,preferences:prefs,state}=api.scope();
  platform.dictation=true;
  let now=0,next=0,lowMotion=false,frames=0,top=0;
  const timers=new Map(),jobs=[],stops=[];
  ctx.performance={now:()=>now};
  ctx.setTimeout=(fn,delay)=>{timers.set(++next,{fn,at:now+delay});return next;};
  ctx.clearTimeout=id=>timers.delete(id);
  ctx.matchMedia=()=>({matches:lowMotion});
  ctx.window.removeEventListener=(name,fn)=>{if(events[name]===fn)delete events[name];};
  function advance(duration) {
    const end=now+duration;
    for(;;) {
      const first=[...timers].sort((a,b)=>a[1].at-b[1].at)[0];
      if(!first||first[1].at>end)break;
      const [id,{fn,at}]=first;
      timers.delete(id);now=at;fn();
    }
    now=end;
  }
  bridge.listen=(q,reply,emit)=>jobs.push({q,reply,emit});
  bridge.finishListening=(q,reply)=>{stops.push(q);reply(true);};
  api.setupInput();
  const draft=ids.draft;
  draft.selectionStart=draft.selectionEnd=3;
  draft.value="Keep my draft";
  draft.scrollHeight=57;
  draft.focus=()=>document.activeElement=draft;
  draft.blur=()=>document.activeElement=document.body;
  draft.closest=()=>({getBoundingClientRect:()=>({top}),animate:()=>frames++});
  draft.focus();
  api.renderControls();
  const down=(overrides={})=>draft.events.pointerdown({pointerId:1,isPrimary:true,pointerType:"touch",
    screenX:30,screenY:300,clientY:299,button:0,...overrides});
  const move=(y,x=30)=>events.pointermove({pointerId:1,screenY:y,screenX:x,clientY:101});
  const up=(y=300)=>events.pointerup({pointerId:1,screenY:y,clientY:102});
  const hold=()=>{down();advance(460);return jobs.at(-1);};
  const empty={target:{matches:sel=>sel.includes("#stream")},button:0,preventDefault(){this.prevented=true;}};
  assert(api.savedPreferences({}).dismissKeyboard);
  assert(!api.savedPreferences({}).lowerKeyboard);
  events.click({target:{matches:()=>false}});
  ctx.window.getSelection=()=>({isCollapsed:false});events.click(empty);
  assert.equal(document.activeElement,draft);
  ctx.window.getSelection=()=>({isCollapsed:true});events.click(empty);
  assert.equal(document.activeElement,document.body);
  assert.equal(draft.value,"Keep my draft");
  draft.focus();
  down();advance(459);up();advance(100);
  down();move(300,47);advance(480);up();
  down();move(284);advance(480);up();
  down();events.pointercancel({pointerId:1});advance(480);
  draft.selectionEnd=6;down();advance(500);up();draft.selectionEnd=3;
  draft.events.compositionstart();down();advance(500);up();draft.events.compositionend();
  assert.equal(jobs.length,0,"typing, selection and scrolling still belong to the editor");
  const first=hold(),box=ids.dictation;
  assert.equal(first.q.locale,["en-US","zh-CN","ja-JP"][lang]);
  assert(!box.hidden&&box.textContent.includes(t("voiceStarting"))&&!box.textContent.includes("0:00"));
  assert(!draft.readOnly&&draft.style.height==="57px"&&document.activeElement===draft);
  assert.equal(draft.placeholder,t("message"));
  first.emit("voiceReady",true);advance(1250);
  assert(box.textContent.includes("0:01")&&box.textContent.includes(t("listening")));
  first.emit("voiceLevel",7);
  assert(box.textContent.includes(host==="android"?"7 dB":"7%"));
  advance(600);assert(!box.querySelector(".voice-level").textContent);
  first.emit("voiceSpeech",true);
  assert(box.textContent.includes(t("voiceHeard")));
  first.emit("dictating","<script>text</script>");
  assert(!box.querySelector("script")&&box.textContent.includes("<script>text</script>"));
  assert.equal(draft.value,"Keep my draft");
  move(232);assert(box.textContent.includes(t("voiceCancel")));
  first.reply("Early transcript");await turn();
  assert.equal(draft.value,"Keep my draft");up(232);
  assert(box.hidden&&!box.textContent&&draft.value==="Keep my draft");
  const second=hold();
  second.emit("voiceReady");move(230);move(299);up();
  assert(!stops.at(-1).cancel&&stops.at(-1).target===second.q.id);
  second.emit("dictating","new interim");second.reply("Final");await turn();
  assert.equal(draft.value,"Keep my draft\nFinal");
  const third=hold();events.pointercancel({pointerId:1});await turn();
  assert(stops.at(-1).cancel&&stops.at(-1).target===third.q.id);
  const fourth=hold();third.emit("dictating","obsolete");third.reply("obsolete");
  api.receive({data:{event:"dictating",value:"unbound"}});
  await turn();assert(!box.textContent.includes("obsolete")&&!box.textContent.includes("unbound"));
  fourth.emit("dictating","real partial");fourth.emit("voiceEnd");
  fourth.emit("voiceLevel",75);
  assert(!box.querySelector(".voice-level").textContent);
  up();fourth.reply(null,"dictation_unmatched");await turn();
  assert(box.textContent.includes(t("voiceUnclear"))&&box.textContent.includes("real partial"));
  assert.equal(draft.value,"Keep my draft\nFinal");
  const use=button("voiceUse",box);await use.click();await use.click();
  assert.equal(draft.value,"Keep my draft\nFinal\nreal partial");
  const saved=draft.value;
  await api.behavior(()=>api.closePanel());
  const toggle=async(key,on)=>{
    const row=panel.walk().find(e=>e.kind==="label"&&e.textContent.startsWith(t(key)));
    const input=row.querySelector("input");input.checked=on;await input.events.change();
  };
  await toggle("dismissKeyboard",false);await toggle("lowerKeyboard",true);
  await panel.querySelector("form").events.submit({preventDefault(){}});
  assert.equal(store.prefs.dismissKeyboard,false);assert.equal(store.prefs.lowerKeyboard,true);
  draft.focus();events.mousedown(empty);events.click(empty);
  assert(empty.prevented&&document.activeElement===draft);
  const fifth=hold();top=275;events.resize();move(300);
  assert.equal(box.style["--voice-anchor"],"203px","keyboard movement leaves the prompt above the initial touch");
  assert(!box.textContent.includes(t("voiceCancel")));
  up();
  assert(document.activeElement!==draft&&frames===1&&!stops.at(-1).cancel);
  fifth.reply("After resize");await turn();
  assert.equal(draft.value,saved+"\nAfter resize");
  assert.notEqual(document.activeElement,draft);
  lowMotion=true;draft.focus();const sixth=hold();top=425;events.resize?.();up();sixth.reply("Done");await turn();
  assert.equal(frames,1,"honor reduced motion");
  prefs.lowerKeyboard=false;
  for(const [error,key] of Object.entries({permission:"errorPermission",dictation_silent:"voiceSilent",
    dictation_audio:"voiceInput",dictation_language:"voiceLanguage",dictation_unmatched:"voiceUnclear",
    dictation_service:"voiceService",dictation_granted:"voiceGranted"})) {
    const listening=api.startListening();
    jobs.at(-1).reply(null,error);await listening;
    assert(ids.toast.textContent.includes(t(key)),key);
  }
  const permission=hold();permission.emit("voicePermission",true);
  const n=stops.length;
  events.blur();api.receive({data:{event:"speech.hide"}});advance(12000);up();
  assert.equal(stops.length,n);
  permission.reply(null,"dictation_granted");await turn();
  assert(ids.toast.textContent.includes(t("voiceGranted")));
  const background=hold();
  background.emit("dictating","private");
  document.hidden=true;events.visibilitychange();document.hidden=false;
  background.reply("Hidden");await turn();
  assert(box.hidden&&!box.textContent&&!draft.value.includes("Hidden"));
  up();
  const old=hold();old.emit("dictating","old pending");
  up();old.reply(null,"dictation_service");await turn();
  const stale=button("voiceUse",box);
  draft.events.beforeinput();await stale.click();
  assert(!draft.value.includes("old pending"));
  const interrupted=hold();events.blur();interrupted.reply("Wrong");await turn();
  assert(!draft.value.includes("Wrong"));
  const frozen=hold();up();advance(10001);await turn();
  assert(stops.at(-1).cancel&&stops.at(-1).target===frozen.q.id&&box.hidden);
  const restricted=hold();state.localOnly=true;api.renderControls();
  restricted.reply("Restricted");up();await turn();
  const count=jobs.length;
  await api.startListening();down();advance(900);up();
  assert.equal(count,jobs.length);
  assert(!draft.value.includes("Restricted")&&!requests.some(q=>q.op==="chat"));
  assert(!JSON.stringify(store).includes("real partial"));
}

(async()=>{
  for(const host of ["android","windows"])for(let lang=0;lang<3;lang++)await test(host,lang);
  console.log("Keyboard preferences, gestures, actual status, partial recovery and stale events passed on two hosts in three languages.");
})().catch(e=>{console.error(e);process.exitCode=1;});
