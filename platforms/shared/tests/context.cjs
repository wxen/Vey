// SPDX-License-Identifier: MIT
// Exercise the actual shared renderer against synthetic records and, for chat,
// the C++ client + SDKs + an in-memory HTTP fixture. No browser or account.
"use strict";
const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm");
const {webcrypto}=require("node:crypto"),{spawnSync}=require("node:child_process");
const ui=path.resolve(__dirname,"../ui");
const driverPath=require("./driver-path.cjs");
const read=name=>fs.readFileSync(path.join(ui,name+".js"),"utf8");
const clone=value=>JSON.parse(JSON.stringify(value)),next=()=>new Promise(resolve=>setImmediate(resolve));
let checks=0;
function check(pass,key){checks++;if(!pass)throw Error("Context check failed: "+key);}
function outbound(packet) {
  const proc=spawnSync(driverPath("outbound"),[],{input:JSON.stringify(packet)+"\n",encoding:"utf8",timeout:20000});
  check(!proc.error&&!proc.status,"native outbound fixture");
  const result=JSON.parse(proc.stdout);
  check(result.reply.ok,"native accepted");
  return result;
}
class Element {
  constructor(kind="div") {
    this.kind=kind;this.children=[];this.attrs={};this.events={};this.dataset={};this.value="";
    this.style={setProperty:(k,v)=>this.style[k]=v};this.open=false;this.className="";
    this.classList={contains:key=>this.className.split(/\s+/).includes(key),toggle:(key,on)=>{
      const set=new Set(this.className.split(/\s+/));on?set.add(key):set.delete(key);this.className=[...set].join(" ");
    }};
  }
  append(...items) {
    for(const item of items) {
      if(item instanceof Element) {
        const parent=item.parentNode;
        if(parent)parent.children=parent.children.filter(x=>x!==item);
        item.parentNode=this;
      }
      this.children.push(item);
    }
  }
  replaceChildren(...items){this.children=[];this.append(...items);}
  get parentElement(){return this.parentNode;}
  get localName(){return this.kind;}
  closest(tag){for(let e=this;e;e=e.parentNode)if(e.localName===tag)return e;return null;}
  addEventListener(type,fn){this.events[type]=fn;}
  dispatchEvent(e){return (this["on"+e.type] || this.events[e.type])?.(e);}
  setAttribute(key,value){this.attrs[key]=String(value);}
  setSelectionRange(start,end){this.selectionStart=start;this.selectionEnd=end;}
  get textContent(){return this.children.map(x=>x?.textContent??String(x??"")).join("");}
  set textContent(x){this.replaceChildren(x);}
  querySelector(q){return this.walk().find(e=>q.startsWith(".")?e.classList.contains(q.slice(1)):e.kind===q);}
  walk(){return [this,...this.children.flatMap(x=>x instanceof Element?x.walk():[])];}
  showModal(){this.open=true;}close(){this.open=false;}
  focus(){}select(){}scrollIntoView(){}
  click(){return !this.disabled&&this.events.click?.({});}
}
function setup(platform,lang,seed={}) {
  const ids={},events={},requests=[],transport=[],store={},bridge={};
  const listen=(event,fn)=>{events[event]=fn;};
  const document={body:new Element(),documentElement:new Element(),createElement:k=>new Element(k),
    createElementNS:(_,k)=>new Element(k),getElementById:key=>ids[key]??(ids[key]=new Element()),
    addEventListener:listen,querySelector:()=>new Element()};
  const ctx=vm.createContext({window:{addEventListener:listen},document,navigator:{language:"en-US"},
    matchMedia:()=>({matches:false,addEventListener:()=>{}}),URL,TextEncoder,TextDecoder,btoa,atob,
    crypto:webcrypto,Event,performance,queueMicrotask,setTimeout:()=>0,clearTimeout:()=>{},
    requestAnimationFrame:x=>x(),cancelAnimationFrame:()=>{}});
  for(const name of ["words","transfer","transfer-ui"])vm.runInContext(read(name),ctx);
  const src=read("app"),tail=src.lastIndexOf("})();");
  const hooks=[
    "globalThis.hooks={t,lexicon,reason,notify,receive,turn,details,settings,closePanel,back,initialNotes,contextButton,memories,",
    "plugins,services,serviceEditor,tools,registryEditor,repositories,selectModel,startListening,stopListening,setupInput,savedPreferences,behavior,attachImage,",
    "setConfig:value=>{config=JSON.parse(JSON.stringify(value));normalize();renderControls();},",
    "sendMessage,chooseResearch,stopRunning,renderControls,permissionKey,service,depth,editResearch,validTopics,advanced,rpc,boundedHistory,",
    "eligibleNotes,saveNotes,noteEditor,persist,markdown,shareVisible,branch,freshChat,openChat,visibleTurns,tableIndex,",
    "importTransfer:value=>importTransfer(JSON.parse(JSON.stringify(value))),",
    "reopen:()=>initialize(channel),",
    "syncNotes:async()=>{notes=await readRecord('memory')||[];},",
    "scope:()=>({state,preferences,config,index,notes,research,running,researchTopics,platform}),",
    "init:(json,send)=>{const data=JSON.parse(json);locale=data.lang;",
    "platform={platform:data.platform,locale:locales[locale]};channel=send;initialized=true;",
    "config={revision:3,proxies:[],services:[{provider:'openai',name:'Fixture',id:'local',",
    "model:'chat-demo',baseURL:'https://demo.invalid/v1'},",
    "{provider:'exa',name:'Search',id:'search',baseURL:'https://lookup.invalid'},",
    "{provider:'mcp',name:'External',id:'mcp',baseURL:'https://mcp.invalid'}]};",
    "preferences={...defaults,model:'local',notes:true,confirmEvery:true,...data.prefs};",
    "notes=data.notes||[];state={id:'current',title:'Visible',messages:[],...data.thread};renderControls();}",
    "};"
  ].join("");
  vm.runInContext(src.slice(0,tail)+hooks+src.slice(tail),ctx);
  const api=ctx.hooks,{t}=api;
  api.init(JSON.stringify({platform,lang,...seed}),raw=>{
    const q=JSON.parse(raw);
    requests.push(q);
    const emit=(event,value)=>api.receive({data:{id:q.id,event,value}});
    const reply=(value,error)=>queueMicrotask(()=>api.receive({data:{id:q.id,ok:!error,value,error}}));
    if(bridge[q.op])return bridge[q.op](q,reply,emit);
    switch(q.op) {
      case "read":reply(store[q.record]??null);break;
      case "write":store[q.record]=q.value;reply(true);break;
      case "effort.preview":reply({standard:{}});break;
      case "attachment.locate":{
        const r=outbound(q);
        check(!r.calls&&!r.discovery&&!r.events.length,"local attachment lookup stays off the network");
        reply(r.reply.value);break;
      }
      case "context.preview":reply(outbound({...q,revision:3}).reply.value);break;
      case "chat":{
        const r=outbound(q);transport.push(r);
        for(const event of r.events)api.receive({data:event});
        reply(r.reply.value);break;
      }
      case "transfer.guard":case "bars":case "export":case "share":case "copy":case "cancel":case "answer":reply(true);break;
      default:reply(null,"unsupported");
    }
  });
  const confirm=ids.confirm,panel=ids.panel;
  function button(key,root=panel) {
    const b=root.walk().find(e=>e.kind==="button"&&(e.textContent===t(key)||e.attrs["aria-label"]===t(key)));
    check(b,"control "+key);return b;
  }
  async function decide(key="send",inspect) {
    await next();
    check(confirm.open,"explicit confirmation");
    if(inspect)inspect(confirm);
    await button(key,confirm).click();
  }
  return {api,t,ctx,ids,document,events,requests,store,button,confirm,panel,decide,bridge,transport};
}
const noteId="LocalOpaque-127",body="NoteBody-729 <script>test</script>",headline="PrivateTitle-91";
const hidden=/LocalOpaque|NoteBody|PrivateTitle|RestrictedEntry|InvalidMetric/;
const seedNote=()=>({id:noteId,text:body,title:headline,updated:112,pinned:true,tags:["lantern"],extra:"preserved"});
async function memoryFlow(platform,lang) {
  const notes=[seedNote(),{id:"unrelated",text:"Other"},{id:"private",text:"RestrictedEntry",private:true},
    {id:"expired",expiresAt:1,text:"RestrictedEntry"},{id:"disabled",enabled:false,text:"RestrictedEntry"},
    {id:"repeat",text:"RestrictedEntry"},{id:"repeat",enabled:false,text:"RestrictedEntry"}];
  const app=setup(platform,lang,{notes});
  const {api,t,ctx,ids,document,events,requests,store,button,panel,decide,bridge,transport}=app;
  const current=()=>api.scope().state;
  check(api.eligibleNotes().length===2,"eligibility and duplicate IDs");
  ids.draft.value="What was the lantern color?";
  const offered=api.sendMessage();
  await decide("send",root=>check(root.textContent.includes(t("sendMemory"))&&!hidden.test(root.textContent),"disclosure"));
  await offered;
  const first=transport[0],reply=current().messages[1];
  check(first?.calls===1&&!reply.failure,"reply completed");
  const wire=JSON.stringify(first.sent);
  check(wire.includes("NoteBody")&&!wire.includes(noteId)&&!wire.includes(headline)&&
    !wire.includes("RestrictedEntry"),"eligible body alone sent");
  check(first.reply.value.initialContext.notes.length===1&&first.reply.value.initialContext.notes[0].id===noteId,
        "native attribution from SDK");
  check(!hidden.test(JSON.stringify(first.events)+JSON.stringify(reply.info)+JSON.stringify(store.index)),
    "diagnostics and previews carry no ID, title or body");
  check(!JSON.stringify(store["thread-current"]).includes("NoteBody")&&reply.info.memoryCount===1&&
    reply.initialContext.notes[0].id===noteId&&reply.initialContext.notes[0].updated===112,
    "local reference without body");
  const projection=ctx.VeyTransferUI.projection({thread:current(),notes:api.scope().notes,
        prefs:api.scope().preferences,labels:api.lexicon.attachment});
  check(!hidden.test(JSON.stringify(projection.profile.chat))&&projection.excluded.includes("visibleQuotes"),
    "transfer chat excludes private references");
  check(!JSON.stringify(projection.profile.notes).includes(noteId),"explicit transfer of a note strips ID");
  check(!hidden.test(api.markdown(current())+JSON.stringify(api.visibleTurns(current().messages))),
    "export and replay only visible text");
  const canceled=api.shareVisible(current(),"export");await decide("cancel");await canceled;
  check(!requests.some(q=>q.op==="export"),"export cancelled");
  const accepted=api.shareVisible(current(),"export");await decide("export");await accepted;
  check(!hidden.test(JSON.stringify(requests.find(q=>q.op==="export"))),"confirmed export clean");
  const row=api.turn(reply,1),badge=row.querySelector(".context-button");
  check(badge?.kind==="button"&&badge.type==="button"&&badge.attrs["aria-haspopup"]==="dialog"&&
    badge.attrs["aria-label"].includes(t("reviewNotes"))&&!hidden.test(row.textContent),"accessible reference control");
  if(platform==="android") {
    const share=button("share",row).click();await decide("share");await share;
    check(!hidden.test(JSON.stringify(requests.find(q=>q.op==="share"))),"share clean");
  }
  await button("diagnostics",row).click();
  check(panel.textContent.includes(t("notesSupplied"))&&!hidden.test(panel.textContent),"diagnostic count only");
  check(first.reply.value.toolActivity?.offered===first.sent.tools.length&&
    panel.textContent.includes(t("toolsInFirstRequest"))&&panel.textContent.includes(t("toolCallsProposed")+"0")&&
    panel.textContent.includes(t("toolCallsStarted")+"0")&&!panel.textContent.includes(t("toolStartNote")),
    "live first menu and confirmed zero calls");
  api.closePanel();await badge.click();
  check(panel.open&&panel.attrs["aria-label"]===t("contextNotes")&&panel.textContent.includes(headline)&&
    !panel.textContent.includes("NoteBody")&&!panel.textContent.includes(noteId),"titles on demand");
  const detail=panel.querySelector("details");
  check(detail.querySelector("summary")?.textContent.includes(headline),"native disclosure");
  detail.open=true;detail.events.toggle();
  check(detail.textContent.includes(body)&&!detail.querySelector("script"),"body uses text nodes");
  detail.open=false;detail.events.toggle();
  check(!detail.textContent.includes(body),"body removed on collapse");
  detail.open=true;detail.events.toggle();
  if(lang===0){document.hidden=true;events.visibilitychange();document.hidden=false;}
  else if(lang===1)events.pagehide();
  else api.receive({data:{event:"transfer.hide"}});
  check(!panel.open&&!panel.children.length,"background clears details");
  const guards=requests.filter(q=>q.op==="transfer.guard");
  check(platform==="android"?guards.some(q=>q.privateView)&&!guards.at(-1).privateView:!guards.length,
    "private sheets use Android capture protection only");
  await badge.click();
  const previously=api.permissionKey(api.service());
  check(!previously.includes(body),"in-flight key omits note contents");
  bridge.write=(_q,respond)=>respond(null,"vault");
  await button("disableNote").click();
  check(api.scope().notes[0].enabled!==false&&api.permissionKey(api.service())!==previously,"failed write leaves memory unchanged");
  delete bridge.write;
  await button("disableNote").click();
  check(store.memory[0].enabled===false&&api.eligibleNotes().length===1&&panel.textContent.includes(t("disabledNow")),
    "disable immediately excludes");
  await button("edit").click();
  const edit=panel.querySelector("form"),box=edit.querySelector("textarea");
  check(box.value===body&&box.attrs["aria-label"]===t("note"),"accessible editor");
  typeInto(box,"Corrected NoteBody-912");typeInto(edit.querySelector("input"),"Corrected");
  await button("addNoteTitle").click();
  check(box.value==="[Corrected]\nCorrected NoteBody-912"&&store.memory[0].text===body,
    "reply inspector edits only the disabled note draft");
  await edit.events.submit({preventDefault(){}});
  check(store.memory[0].id===noteId&&store.memory[0].enabled===false&&store.memory[0].text===box.value&&
    store.memory[0].extra==="preserved"&&store.memory[0].tags[0]==="lantern","correct preserves unknown fields and status");
  check(panel.textContent.includes(t("noteChangedSince"))&&panel.textContent.includes("Corrected"),
    "current version distinguished");
  const enable=button("enableNote").click();await decide("enableNote");await enable;
  check(api.eligibleNotes().some(n=>n.text===box.value),"enable after approval");
  const decline=button("delete").click();await decide("cancel");await decline;
  check(store.memory[0].id===noteId,"deletion cancelled");
  const remove=button("delete").click();await decide("delete");await remove;
  check(!store.memory.some(n=>n.id===noteId)&&panel.textContent.includes(t("noteUnavailable"))&&
    !panel.querySelector("details")&&!hidden.test(panel.textContent),"missing entry after delete");
  api.closePanel();
  check(reply.initialContext.notes[0].id===noteId&&reply.text==="fixture","history unchanged");
  ids.draft.value="Follow up";
  const again=api.sendMessage();await decide();await again;
  check(!hidden.test(JSON.stringify(transport[1].sent))&&!current().messages.at(-1).initialContext,
    "deleted note and receipt excluded on next turn");
  await api.branch(1);
  check(api.initialNotes(current().messages[1]).length===1,"local branch retains evidence");
}
function typeInto(field,value) {
  field.value=value;
  field.events.input();
}
async function noteTitleFlow(platform,lang) {
  const other={id:"other",text:"Unchanged",enabled:false};
  const prefs={confirmEvery:false,modelVersion:0,noteRoute:{id:"local",version:0}};
  const {api,t,ids,panel,button,requests,store,decide,transport}=setup(platform,lang,{notes:[seedNote(),other],prefs});
  const title="OTP 123456 · 花🌿",prefix="["+title+"]\n";
  const original=api.scope().notes[0],permission=api.permissionKey(api.service());
  api.memories();await button("edit").click();
  const form=panel.querySelector("form"),name=form.querySelector("input"),text=form.querySelector("textarea");
  const copy=button("addNoteTitle");
  check(copy.type==="button"&&!copy.disabled&&form.textContent.includes(t("noteTitleCopy"))&&
    ["addNoteTitle","undoNoteTitle","noteTitleCopy"].every(key=>api.lexicon[key][lang]===t(key)),
    "localized non-submit action and disclosure");
  typeInto(name,"  "+title+"  ");
  typeInto(text,"  "+body+"\n ");
  await copy.click();
  check(name.value==="  "+title+"  "&&text.value===prefix+"  "+body+"\n "&&button("undoNoteTitle")===copy,
    "one trimmed heading, one LF and the unchanged draft");
  typeInto(name,headline);
  check(text.value===prefix+"  "+body+"\n ","renaming does not rewrite the copy");
  typeInto(text,prefix+"New text\n尾");
  await copy.click();
  check(text.value==="New text\n尾"&&name.value===headline,"undo keeps edits below the old prefix");
  await copy.click();api.back();
  const cancelled=text.value;
  await copy.click();await form.events.submit({preventDefault(){}});
  check(text.value===cancelled&&api.scope().notes[0]===original&&original.text===body&&
    !requests.some(q=>q.op==="write")&&api.permissionKey(api.service())===permission,
    "back cancels the draft and detached controls have no effect");

  await button("edit").click();
  typeInto(panel.querySelector("input"),title);
  await button("addNoteTitle").click();
  typeInto(panel.querySelector("input"),headline);
  await panel.querySelector("form").events.submit({preventDefault(){}});
  check(store.memory[0].title===headline&&store.memory[0].text===prefix+body&&
    JSON.stringify(store.memory[1])===JSON.stringify(other)&&requests.filter(q=>q.op==="write").length===1&&
    !requests.some(q=>q.op==="write"&&q.record==="prefs"),"explicit save preserves other notes and permissions");
  api.closePanel();
  ids.draft.value="What was the lantern color?";
  const send=api.sendMessage();
  await decide("send",root=>{
    const plan=requests.find(q=>q.op==="context.preview");
    check(plan?.checkNoteReview&&plan.memories[0].review&&plan.memories[0].text===prefix+body&&
      !root.textContent.includes(title)&&!transport.length,"copied sensitive title requires review before dispatch");
  });
  await send;
  const packet=transport[0],expected=JSON.stringify({memories:[prefix+body]});
  check(packet.reply.value.initialContext.notes[0].id===noteId&&
    packet.sent.messages.some(m=>m.content.includes(expected))&&!JSON.stringify(packet.sent).includes(headline),
    "selected packet contains the edited body without the renamed title");

  const reply=api.scope().state.messages.at(-1);
  await button("saveNote",api.turn(reply,1)).click();
  check(button("addNoteTitle").disabled,"a reply starts without a title");
  typeInto(panel.querySelector("input"),"Reply");
  await button("addNoteTitle").click();
  await panel.querySelector("form").events.submit({preventDefault(){}});
  check(store.memory[0].text==="[Reply]\nfixture"&&reply.text==="fixture","saving a reply edits a new note only");
}
async function noteTitleLimits(platform) {
  const {api,ctx,panel,button,store}=setup(platform,0);
  api.memories();await button("addNote").click();
  const name=panel.querySelector("input"),text=panel.querySelector("textarea"),copy=button("addNoteTitle");
  const marker=ctx.VeyTransfer.protectedPart+"..",full="🌿".repeat(128)+"a".repeat(512),tail="花".repeat(2388)+"a";
  for(const [title,value] of [["","x"],[" t ","　"],[marker,"x"],["t",marker],[full+"a","x"],[full,tail+"b"],
    [" t "," t \nhello"],["t","  [t] \u2028hello"],["t","[t]"],
    ...["\n","\r","\0","\t","\x7f","\x85","\u009f","\u2028","\u2029","\ud800"].map(c=>["t"+c,"x"])]) {
    typeInto(name,title);typeInto(text,value);await copy.click();
    check(copy.disabled&&text.value===value,"blank, duplicate, transfer, malformed and oversized edits stay untouched");
  }
  typeInto(name,"t");typeInto(text,"x");
  for(const control of [name,text]) {
    control.events.compositionstart();control.events.input();await copy.click();
    check(copy.disabled&&text.value==="x","no changes during IME composition");
    control.events.compositionend();
  }
  await copy.click();
  text.selectionStart=0;text.events.beforeinput();typeInto(text,"[t]\nReplacement");
  check(button("addNoteTitle").disabled,"pasted matching heading has no undo");
  typeInto(text,"x");await copy.click();
  typeInto(text,"[t!]\nx");typeInto(text,"[t]\nx");
  check(button("addNoteTitle").disabled,"manually restoring a changed heading never restores undo");
  typeInto(name,full);typeInto(text,tail);
  await copy.click();
  check(text.value==="["+full+"]\n"+tail&&Buffer.byteLength(text.value)===8192,"exact UTF-8 limits fit without truncation");
  await panel.querySelector("form").events.submit({preventDefault(){}});
  const transfer=ctx.VeyTransferUI.projection({thread:api.scope().state,notes:api.scope().notes,
    prefs:api.scope().preferences,labels:api.lexicon.attachment});
  check(name.maxLength>=full.length&&store.memory[0].text===text.value&&store.memory[0].title===full&&
    panel.querySelector("h3").textContent===full&&transfer.profile.notes[0].title===full,
    "exact limits persist, render and fit the transfer profile");
  await button("edit").click();
  check(button("addNoteTitle").disabled,"reopening a saved heading gives no undo");
  typeInto(panel.querySelector("textarea"),"Changed");
  store.memory=[{...store.memory[0],text:"Newer version"}];await api.syncNotes();
  await button("addNoteTitle").click();await panel.querySelector("form").events.submit({preventDefault(){}});
  check(panel.querySelector("textarea").value==="Changed"&&store.memory[0].text==="Newer version",
    "a stale editor cannot insert or overwrite newer text");
}
async function legacyFlow(platform,lang) {
  const earlier={role:"assistant",text:"Visible answer",model:"Local",info:{
    calls:7,toolCount:12,toolActivity:{offered:4,proposed:9,started:3},
    memories:[noteId,"deleted","restricted","repeat"],depth:"InvalidMetric",
    estimated:"InvalidMetric",usage:{inputTokens:7,outputTokens:noteId,raw:"NoteBody"},rounds:2,
    usageByRound:[{cachedTokens:0,raw:"NoteBody",secret:noteId},{cachedTokens:noteId}]}};
  const thread={messages:[{role:"user",text:"Visible prompt"},earlier]};
  const notes=[{id:noteId,text:body},{id:"restricted",text:"RestrictedEntry",private:true},
    {id:"repeat",text:"RestrictedEntry"},{id:"repeat",text:"RestrictedEntry"}];
  const {api,t,button,panel,requests}=setup(platform,lang,{thread,notes});
  const old=api.scope().state.messages[1],row=api.turn(old,1);
  check(!hidden.test(row.textContent),"legacy reference does not leak");
  await button("diagnostics",row).click();
  check(!hidden.test(panel.textContent)&&panel.textContent.includes("inputTokens"),"legacy diagnostics numeric allowlist");
  check(!panel.textContent.includes(t("toolsInFirstRequest"))&&!panel.textContent.includes(t("toolCallsStarted")),
    "saved legacy counts cannot become live activity");
  check(panel.textContent.includes(t("modelReceipt")+" 1")&&panel.textContent.includes("cachedTokens 0")
    &&panel.textContent.includes(t("modelReceipt")+" 2")&&panel.textContent.includes(t("noMetrics")),
    "per-response zero, absent report, numeric allowlist");
  api.closePanel();await row.querySelector(".context-button").click();
  check(panel.textContent.includes(t("noteVersionUnknown"))&&panel.textContent.includes(t("untitledNote"))&&
    panel.walk().filter(x=>x.classList.contains("note-unavailable")).length===3&&!hidden.test(panel.textContent),
    "version unknown, untitled, restricted, missing and ambiguous");
  check(JSON.stringify(old)===JSON.stringify(earlier)&&!requests.some(q=>q.op==="write"),"1.1.0 read-only compatibility");
  api.scope().notes[0].expiresAt=1;
  const detail=panel.querySelector("details");
  detail.open=true;detail.events.toggle();
  check(!panel.querySelector("details")&&!hidden.test(panel.textContent),"recheck expiry before expansion");
  api.closePanel();
  const altered={...old,initialContext:{version:9,notes:[{id:noteId}]}};
  check(!api.contextButton({...old,info:{memories:[null,noteId]}})&&
    !api.contextButton({...old,info:{memoryCount:0},initialContext:{version:1,notes:[{id:noteId}]}}),
    "malformed or mismatched receipt treated as unknown");
  check(!api.contextButton(altered)&&!api.contextButton({...old,failure:{error:"network"}})&&
    !api.contextButton({...old,private:true}),"no speculative fallbacks");
  check(api.initialNotes({role:"assistant",info:{memoryCount:0}}).length===0&&
    api.initialNotes({role:"assistant",info:{}})===null,"recorded zero differs from unknown");
}
async function activityFlow(platform) {
  const {api,ids,bridge,store,requests,button,panel,decide,t}=setup(platform,0,{prefs:{metrics:true}});
  const valid={offered:4,proposed:3,started:1};
  for(const [i,extra] of [{toolActivity:{...valid,name:"PrivateMarker",arguments:"PrivateMarker"}},
      {},{toolActivity:{offered:1,proposed:1}},{toolActivity:{...valid,proposed:0}},
      {toolActivity:{...valid,started:-1}},{toolActivity:{...valid,offered:129}},
      {toolActivity:{...valid,started:"1"}},{toolActivity:{...valid,proposed:1.5}},
      {toolActivity:valid,partial:true},{toolActivity:valid,refused:true}].entries()) {
    bridge.chat=(_q,done,emit)=>{
      emit("tool","PrivateMarker");
      done({text:"I used 99 tools",info:{toolCount:7,calls:6,toolActivity:valid},...extra});
    };
    ids.draft.value="Activity "+i;
    const send=api.sendMessage();await decide();await send;
    const state=api.scope().state,reply=state.messages.at(-1);
    const row=api.turn(reply,state.messages.length-1);
    check(row.textContent.includes(t("toolCallsStarted")+" · 1")===(i===0),"only recorded starts in optional metrics");
    await button("diagnostics",row).click();
    check(!panel.textContent.includes("PrivateMarker")&&
      panel.textContent.includes(t("toolsInFirstRequest"))===(i===0)&&
      panel.textContent.includes(t("toolCallsProposed"))===(i===0)&&
      panel.textContent.includes(t("toolCallsStarted"))===(i===0),"no guess for invalid or absent counts");
    api.closePanel();
  }
  const state=api.scope().state;
  check(!/toolActivity|PrivateMarker/.test(JSON.stringify({state,store,requests})+api.markdown(state)),
    "activity and unrecognized fields excluded from storage, export, and replay");
  await button("diagnostics",api.turn(state.messages[1],1)).click();
  check(panel.textContent.includes(t("toolCallsProposed")+"3"),"newer replies never replace the original counts");
}
async function privateFlow(platform,lang) {
  const {api,ids,t,requests,decide,transport}=setup(platform,lang,
    {thread:{temporary:true},notes:[seedNote()],prefs:{olderEvidence:true}});
  ids.draft.value="Question";
  const send=api.sendMessage();
  await decide("send",root=>check(!root.textContent.includes(t("sendMemory"))&&!root.textContent.includes(t("olderEvidence")),
    "temporary disclosure"));
  await send;
  const q=requests.find(q=>q.op==="chat"),reply=api.scope().state.messages[1];
  check(q.temporary&&!q.memories.length&&!q.recoverHistory&&!q.historyEvidence.length&&
    !requests.some(q=>q.op==="write"),"temporary no persistence or retrieval");
  check(!reply.initialContext&&!transport[0].reply.value.toolActivity&&!("memoryCount" in reply.info)&&
    !hidden.test(JSON.stringify(transport))&&!api.contextButton({role:"assistant",info:{memories:[noteId]}}),
    "temporary no private metadata");
}
// Hold native reads independently of the chat bridge. A slow result must
// never replace the conversation that now owns a draft or a streamed reply.
async function navigationRace(platform) {
  const fixture=(temporary=false)=>{
    const app=setup(platform,0,{thread:{temporary},prefs:{notes:false}});
    const {api,bridge,store}=app,reads=[];
    for(const id of ["B","C"]) {
      api.scope().index.items.push({id,title:id});
      store["thread-"+id]={id,title:id,messages:[{role:"user",text:"Only "+id}]};
    }
    bridge.read=(q,reply)=>reads.push(()=>reply(clone(store[q.record])));
    bridge["context.preview"]=(q,reply)=>reply({source:q.serviceId,id:q.serviceId,switched:false,
      input_budget:16384,estimated:20,toolScope:{tools:false,mcpId:"",searchId:"",readId:""}});
    return {...app,reads,original:api.scope().state};
  };
  for(const mode of ["complete","cancel","late","temporary"]) {
    const {api,bridge,ids,store,requests,reads,original,decide}=fixture(mode==="temporary");
    const opening=api.openChat("B");
    await next();
    check(reads.length===1,"delayed thread read started");
    let finish;
    bridge.chat=(_q,reply,emit)=>{
      emit("delta","Partial A");
      finish=()=>reply({text:"Answer A",info:{}});
    };
    ids.draft.value="Question A";
    const sending=api.sendMessage();
    await decide();await next();
    check(api.scope().running&&ids.output.textContent==="Partial A","stream started in A");
    if(mode!=="late") {
      ids.draft.value="Next draft A";
      reads[0]();await opening;
    }
    if(mode==="cancel")await api.stopRunning();
    finish();await sending;
    if(mode==="late") {reads[0]();await opening;}
    check(!requests.some(q=>q.op==="write"&&q.record==="thread-B")&&
      store["thread-B"].messages.length===1,"a delayed read cannot save A's reply in B");
    check(api.scope().state===original&&!api.scope().running&&ids.partial.hidden&&!ids.output.textContent&&
      ids.draft.value===(mode==="late"?"":"Next draft A"),"A owns the turn and its next draft");
    const [question,reply]=original.messages;
    check(!question.pending&&reply.text===(mode==="cancel"?"Partial A":"Answer A")&&
      reply.failure?.error===(mode==="cancel"?"cancelled":undefined),"A finalizes its own reply");
    check(mode==="temporary"?!requests.some(q=>q.op==="write"):
      store.index.last==="current"&&JSON.stringify(store["thread-current"])===JSON.stringify(original),
      "only the original persistent chat can be saved");
  }
  for(const order of [[0,1],[1,0]]) {
    const {api,reads,original,store,requests}=fixture();
    const first=api.openChat("B");await next();
    const last=api.openChat("C");await next();
    check(reads.length===2,"both thread reads started");
    for(const i of order) {
      reads[i]();await [first,last][i];
      if(i===0&&order[0]===0)check(api.scope().state===original,"stale result never shown");
    }
    check(api.scope().state.id==="C"&&store.index.last==="C"&&requests.filter(q=>q.op==="write").length===1,
      "latest selection wins in either read order");
  }
  if(platform==="android") {
    const {api,reads,store,panel}=fixture();
    api.scope().index.items[0].calculator=true;
    Object.assign(store["thread-B"],{calculator:true,localOnly:true});
    const calculation=api.openChat("B");await next();
    const chat=api.openChat("C");await next();
    reads[0]();await calculation;
    reads[1]();await chat;
    check(!panel.open&&api.scope().state.id==="C","superseded calculator read cannot open over a chat");
  }
  {
    const {api,ids,reads,decide,confirm,store}=fixture();
    ids.draft.value="Previous draft";
    const fresh=api.freshChat();
    await decide("yes",()=>{ids.draft.value="Changed during discard";});await fresh;
    check(api.scope().state.id==="current"&&ids.draft.value==="Changed during discard","discard is scoped to one draft");
    ids.draft.value="Discard once";
    const first=api.openChat("B"),second=api.openChat("B");
    await decide("yes");await next();
    check(!confirm.open&&reads.length===1,"double click needs only one discard confirmation");
    reads[0]();await Promise.all([first,second]);
    check(api.scope().state.id==="B"&&store.index.last==="B"&&!ids.draft.value,"unchanged navigation succeeds");
    ids.draft.value="Saved chat draft";
    const pending=api.openChat("C");
    await next();
    check(!confirm.open&&reads.length===2,"saved chat draft does not require discard");
    const sending=api.sendMessage();await next();
    reads[1]();await pending;
    await decide("cancel");await sending;
    check(api.scope().state.id==="B"&&ids.draft.value==="Saved chat draft"&&store.index.last==="B",
      "a pending send confirmation protects even an unchanged draft");
  }
  for(const action of ["fresh","current","typing","dictation","discard"]) {
    const {api,reads,ids,bridge,requests,decide,original}=fixture();
    if(action==="discard")ids.draft.value="Old draft";
    const opening=api.openChat("B");
    if(action==="discard")await decide("yes");
    await next();
    let listening,finish;
    if(action==="fresh")await api.freshChat();
    else if(action==="current")await api.openChat(original.id);
    else if(action==="dictation") {
      api.scope().platform.dictation=true;
      bridge.listen=(_q,reply)=>{finish=reply;};
      listening=api.startListening();
    } else ids.draft.value="New draft";
    const selected=api.scope().state;
    reads[0]();await opening;
    if(listening){finish("New draft");await listening;}
    check(api.scope().state===selected&&(action!=="fresh"||selected!==original)&&!requests.some(q=>q.op==="write")&&
      ids.draft.value===(["fresh","current"].includes(action)?"":"New draft"),"late read after "+action);
  }
}
// Pause the same renderer callbacks as the native vault and the system
// picker. All clipboard, share and export requests stay in the host double.
async function outgoingTextRace(platform,lang) {
  async function fixture(demo=false) {
    const app=setup(platform,lang,{thread:{offlineDemo:demo,localOnly:demo,
      messages:[{role:"user",text:"A question"},{role:"assistant",text:"A answer",info:{recovered:demo?0:1}}]}});
    const {api,ids,bridge,store,requests,button}=app,reads=[];
    for(const id of ["B","C"]) {
      api.scope().index.items.push({id,title:"Saved "+id});
      store["thread-"+id]={id,title:"Saved "+id,messages:[{role:"user",text:"Only "+id}]};
    }
    await api.persist();
    bridge.read=(q,done)=>{
      const saved=clone(store[q.record]);
      if(q.record==="thread-B")reads.push(error=>done(saved,error));
      else done(saved);
    };
    bridge.erase=(q,done)=>{delete store[q.record];done(true);};
    const select=id=>button("more",ids.history.walk().find(e=>
      e.classList.contains("side-row")&&e.textContent==="Saved "+id)).click();
    const sent=()=>requests.filter(q=>["share","export","copy"].includes(q.op));
    return {...app,select,reads,sent};
  }
  for(const op of platform==="android"?["share","export"]:["export"]) {
    for(const action of ["close","switch","temporary","rename","delete","another","late-error"]) {
      const {api,button,select,reads,sent,decide,panel,confirm,store,ids,t}=await fixture();
      await select("B");
      const pending=button(op).click();await next();
      check(reads.length===1,"delayed saved chat "+op);
      if(action==="delete") {
        const deletion=button("delete").click();
        await decide("delete");await deletion;
        check(!store["thread-B"],"deleted before read returned");
      } else if(action==="rename")await button("rename").click();
      else {
        api.back();
        if(action==="switch")await api.openChat("C");
        if(action==="temporary")await api.freshChat(true);
        if(action==="another") {await select("C");await button(op).click();}
        if(action==="late-error")api.settings();
      }
      reads[0](action==="late-error"?"vault":"");await pending;
      check(!confirm.open&&sent().length===(action==="another"?1:0),"retire old "+op+" after "+action);
      if(action==="another")check(sent()[0].text===api.markdown(store["thread-C"]),"only C leaves");
      if(action==="rename"||action==="late-error")check(panel.open&&
        panel.attrs["aria-label"]===t(action==="rename"?"rename":"settings")&&!ids.toast?.textContent,
        "an obsolete receipt cannot affect another panel");
    }
    {
      const {api,button,select,reads,sent,bridge,panel,store,t}=await fixture();
      let finish;
      bridge[op]=(_q,done)=>{finish=done;};
      await select("B");
      const first=button("export").click(),second=button(op).click();await next();
      reads[0]();await first;
      check(!sent().length,"only the latest menu choice may complete");
      reads[1]();await next();
      check(sent().length===1&&sent()[0].op===op&&sent()[0].text===api.markdown(store["thread-B"]),
        "intended saved chat and operation");
      api.back();api.settings();
      finish(true);await second;
      check(panel.open&&panel.attrs["aria-label"]===t("settings"),"late success leaves settings open");
    }
    {
      const {api,button,bridge,ids,sent,confirm,decide}=await fixture();
      let release;
      bridge["context.preview"]=(q,done)=>done({id:q.serviceId,source:q.serviceId,switched:false,
        estimated:20,input_budget:16384,toolScope:{tools:false,searchId:"",readId:"",mcpId:""}});
      bridge.chat=(_q,done)=>{release=()=>done({text:"Arrived during review",info:{}});};
      ids.draft.value="Next question";
      const turn=api.sendMessage();await decide("send");await next();
      await button("more",ids.bar).click();
      const pending=button(op).click();await next();
      check(confirm.open,"existing review shown");
      release();await turn;
      check(!confirm.open&&!sent().length,"a new reply retires the old review");
      await pending;
      const retry=button(op).click();await decide(op);await retry;
      check(sent().length===1&&sent()[0].text===api.markdown(api.scope().state),"new review covers the new reply");
    }
  }
  for(const change of ["title","body","temporary"]) {
    const {api,button,ids,decide,sent}=await fixture();
    await button("more",ids.bar).click();
    const exporting=button("export").click(),thread=api.scope().state;
    await decide("export",()=>{
      if(change==="title")thread.title="Edited";
      else if(change==="body")thread.messages[1].text="Edited";
      else thread.temporary=true;
    });
    await exporting;
    check(!sent().length,"a review cannot authorize different "+change+" with the same message count");
  }
  if(platform==="android")for(const [op,demo] of [["copy",true],["share",true],["share",false]]) {
    const {api,button,sent,confirm,reads,t}=await fixture(demo);
    const original=api.scope().state;
    const row=api.turn(original.messages[1],1);
    const opening=api.openChat("B");await next();
    const pending=button(op,row).click();await next();
    check(confirm.open&&confirm.attrs["aria-label"]===t(demo?"externalCopy":"checkForQuotes"),"existing row review");
    reads[0]();await opening;
    check(!confirm.open&&api.scope().state.id==="B","switch retires only the old row review");
    await pending;await button(op,row).click();
    check(!sent().length&&!confirm.open,"detached row cannot use B's permissions");
  }
}
async function copyReceipt(platform,lang) {
  const text="[Paper](https://example.invalid/paper)\n~~~\nSample\n~~~";
  for(const kind of ["reply","link","code"]) {
    const {api,button,ids,t,bridge}=setup(platform,lang);
    const start=()=>{
      const message={role:"assistant",text};
      api.scope().state.messages.push(message);
      const row=api.turn(message,0);
      return kind==="link"?row.querySelector(".link"):button("copy",row.querySelector(
        kind==="code"?".code":".turn-actions"));
    };
    const control=start();
    await control.click();
    await api.openChat(api.scope().state.id);
    check(!ids.toast.hidden&&ids.toast.textContent===t("copied"),kind+" success belongs to the current chat");
    await api.freshChat();
    check(ids.toast.hidden&&!ids.toast.textContent,"switch hides only the "+kind+" success");
    let finish;
    bridge.copy=(_q,done)=>{finish=done;};
    const pending=start().click();await next();
    await api.freshChat();finish(true);await pending;
    check(ids.toast.hidden,"a delayed "+kind+" success cannot appear in another chat");
    const competing=start().click();await next();
    api.notify(t("approvalChanged"));finish(true);await competing;
    check(!ids.toast.hidden&&ids.toast.textContent===t("approvalChanged"),"copy cannot replace a newer route warning");
    await api.freshChat();
    check(!ids.toast.hidden&&ids.toast.textContent===t("approvalChanged"),"preserve route warning");
    bridge.copy=(_q,done)=>done(null,"vault");
    await start().click();await api.freshChat();
    check(!ids.toast.hidden&&ids.toast.textContent===api.reason({error:"vault"}),"preserve copy failures");
    delete bridge.copy;
    await start().click();
    api.notify(t("exported"));await api.freshChat();
    check(!ids.toast.hidden&&ids.toast.textContent===t("exported"),"a later status outlives the copy action");
  }
}
async function writeRace() {
  const {api,bridge,button,panel,events}=setup("android",1,{notes:[seedNote()]});
  const msg={role:"assistant",text:"Visible",initialContext:{version:1,notes:[{id:noteId}]}};
  api.scope().state.messages.push(msg);
  await api.contextButton(msg).click();
  let complete;
  bridge.write=(_,done)=>{complete=done;};
  const pending=button("disableNote").click();
  await next();events.pagehide();complete(true);await pending;
  check(!panel.open&&!panel.children.length&&api.scope().notes[0].enabled===false,"late save cannot reopen private panel");
  const a=api.saveNotes([seedNote()]),b=api.saveNotes([]);
  await next();complete(true);
  const result=await Promise.allSettled([a,b]);
  check(result[0].status==="fulfilled"&&result[1].reason.error==="noteChanged"&&api.scope().notes.length===1,
    "concurrent stale version rejected");
}
function replan() {
  // An older excerpt consumes part of the budget. The second SDK prepare
  // can select fewer notes. Compare the receipt to the actual wire body.
  const memories=Array.from({length:6},(_,i)=>({id:"opaque-"+i,updated:i,pinned:true,
    text:"Marker"+i+" sample."+" xyz ".repeat(23)}));
  const base={id:"test-1",op:"chat",serviceId:"local",approvedService:"local",approvedRevision:3,
    messages:[{role:"user",content:"What was the lantern color?"}],memories,memoryRevision:0,historyOffset:2,
    budget:1024,historyEvidence:[{index:0,user:"prev "+"evidence words ".repeat(10),assistant:"long ago."}]};
  const count=[];
  for(const recoverHistory of [false,true]) {
    const row=outbound({...base,recoverHistory}),receipt=row.reply.value.initialContext;
    const wire=JSON.stringify(row.sent);
    check(row.reply.value.info.recovered===Number(recoverHistory),"actual history replan");
    for(const [i,n] of memories.entries())
      check(wire.includes("Marker"+i)===receipt.notes.some(r=>r.id===n.id&&!wire.includes(n.id)),
        "initial receipt agrees with final request");
    count.push(receipt.notes.length);
  }
  check(count[1]<count[0]&&count[0]<memories.length,"budget dropped matches and replan changed selection");
}
const source="https://research.example/guide",untrusted="https://guess.invalid/fake";
const divider="\n[excerpt shortened locally]\n";
const selected={searchId:"search",mcpId:"mcp",olderEvidence:true,instructions:"Private instruction"};
function wirePlanner(app,options={}) {
  app.bridge["effort.preview"]=(q,reply)=>reply(outbound(q).reply.value);
  app.bridge.research=(q,reply)=>reply(outbound({...q,...options}).reply.value);
  app.bridge.merge=(q,reply)=>reply(outbound(q).reply.value);
}
async function choose(app) {
  const selection=app.api.chooseResearch();await app.decide("yes",dialog=>{
    const count=dialog.querySelector("select");
    count.value="3";count.events.change({});
  });await selection;
  check(app.api.scope().research&&!app.ids.modes.textContent.includes("External")&&
    !app.ids.modes.textContent.includes(app.t("webSearch")),"worker editor never inherits connector grants");
}
async function decision(app,{search=false,approve=true,count=3,limit=3,configured=true}={}) {
  const {ids,t,confirm,button}=app;
  await next();
  check(confirm.open&&confirm.textContent.includes(t("worker")+" · "+count)&&
    confirm.textContent.includes(t("researchParallel")+" · "+limit)&&confirm.textContent.includes(t("researchTerms"))&&
    confirm.textContent.includes(t("workerMergeLimit"))&&!confirm.textContent.includes(t("workerShortened")),
    "provider plan and pricing disclosure");
  check(confirm.textContent.includes("demo.invalid")&&
    confirm.textContent.includes("mcp.invalid")===!!app.api.scope().preferences.mcpId&&
    !confirm.textContent.includes("Private instruction")&&!hidden.test(confirm.textContent),"destination privacy");
  const picker=confirm.walk().find(e=>e.attrs["aria-label"]===t("researchSource"));
  check(!confirm.querySelector("input")&&confirm.textContent.includes(t("researchNoSearch")),"research starts off");
  if(configured) {
    check(picker&&picker.value===""&&picker.textContent.includes("lookup.invalid"),"independent search choices");
    if(search) {
      picker.value="search";await picker.events.change({});
      const checkbox=confirm.querySelector("input");
      check(checkbox&&!checkbox.checked&&confirm.textContent.includes(t("researchSearch")),"unchecked plan permission");
      checkbox.checked=true;await checkbox.events.change({});
    }
  } else check(!picker,"no configured source");
  check(!!ids.draft.value,"draft retained before approval");
  await button(approve?"send":"cancel",confirm).click();
}
async function defaultResearch(platform,lang) {
  const app=setup(platform,lang,{notes:[seedNote()],prefs:selected});
  const {api,ids,t,requests,transport,store,button,panel,ctx}=app;
  wirePlanner(app);
  await choose(app);
  ids.draft.value="Compare harbors";
  const cancel=api.sendMessage();await decision(app,{search:true,approve:false});await cancel;
  check(api.scope().research&&!requests.some(q=>q.op==="chat"||q.op==="write"),
    "cancel did not send or erase draft");
  const send=api.sendMessage();
  await decision(app);await send;
  const chats=requests.filter(q=>q.op==="chat"),reviews=chats.slice(0,-1),final=chats.at(-1);
  check(chats.length===4&&reviews.length===3&&transport.length===4,"three actual reviews and synthesis");
  check(reviews.every(q=>q.researchWorker&&q.research&&!q.searchId&&!q.approvedResearchSearch&&!q.mcpId&&
    !q.memories.length&&!q.recoverHistory&&!q.historyEvidence.length&&!JSON.stringify(q).includes("Private instruction")),
    "reviewers get neither ordinary connectors nor memory");
  check(reviews.every(q=>q.workerMode==="standard"&&q.approvedWorker.mode==="standard"&&
    q.approvedWorker.count===3&&!q.approvedWorker.settings.outputLimit)&&!final.workerMode&&!final.approvedWorker,
    "gateway defaults remain uncapped by the client, synthesis has no worker override");
  check(final.searchId==="search"&&final.mcpId==="mcp"&&!final.researchWorker&&final.memories.length===1&&
    final.approvedMainTools.mcpId==="mcp"&&final.instructions.includes("Private instruction"),"reviewed parent scope");
  check(transport.slice(0,-1).every(r=>r.discovery===0)&&transport.at(-1).discovery===2,
    "only synthesis discovers the approved connector");
  const state=api.scope().state,message=state.messages.at(-1);
  check(!message.failure&&message.initialContext?.notes[0].id===noteId&&!api.scope().research&&
    api.scope().preferences.searchId==="search"&&api.scope().preferences.mcpId==="mcp",
    "only synthesis gets receipt, original connectors intact");
  const turn=api.turn(message,1),badge=turn.querySelector(".research-button");
  check(badge?.textContent.includes("3 / 3")&&badge.attrs["aria-haspopup"]==="dialog","three successes");
  await badge.click();
  check(panel.textContent.includes(t("researchAttempts")+" · 4")&&panel.textContent.includes(t("researchQueries")+" · 0")
    &&!panel.textContent.includes(t("researchTokens"))&&!panel.querySelector(".source-link"),
    "real dispatch counts, no guessed usage or sources");
  api.closePanel();
  const projection=ctx.VeyTransferUI.projection({thread:state,notes:[],prefs:api.scope().preferences,labels:api.lexicon.attachment});
  check(!JSON.stringify(projection.profile).includes("research")&&!JSON.stringify(store).includes("researchComplete"),
    "research summary never persists");
  await api.branch(1);
  check(!api.turn(api.scope().state.messages[1],1).querySelector(".research-button"),"new branch forgets session report");
  await button("diagnostics",turn).click();
  check(!hidden.test(panel.textContent),"diagnostic context redacted");
}
async function grantedResearch(platform,lang,temporary=false) {
  const app=setup(platform,lang,{notes:[seedNote()],prefs:selected,thread:{temporary}});
  const {api,ids,t,requests,store,bridge,panel,button,decide}=app;
  wirePlanner(app);
  await choose(app);
  const question='Compare "ports".\n港と港を比較。';
  ids.draft.value=question;
  // The at-limit worker includes the literal divider. Only a real reduction
  // should show up in the review. Use different reports in temporary chats.
  const exact=divider+"a".repeat(4096-Buffer.byteLength(divider));
  const unit=(temporary?['"\\🧭',"é潮⚓","🔍カナ"]:["x","港","海"])[lang];
  const span=unit.repeat(Math.floor((temporary?3600:3000)/Buffer.byteLength(unit)));
  const report="Initial 91\n"+span+"Correction 81\n"+span+"Final 72 [S99] "+untrusted;
  const prefix=Buffer.from(report).subarray(0,4096);
  check(prefix.includes("Initial 91")&&prefix.includes("Correction 81")&&!prefix.includes("Final 72"),
    "prefix-only reference retains the middle and loses the ending");
  const permissions=new Map();
  let order=0,wire;
  bridge.chat=(q,reply,emit)=>{
    if(!q.researchWorker) {
      const native=outbound(q);
      wire=native.sent.messages.at(-1).content;
      check(native.calls===1&&!JSON.stringify(native.sent.messages.slice(0,-1)).includes("Final 72"),
        "one synthesis with worker text confined to the user message");
      for(const event of native.events)emit(event.event,event.value);
      return reply(native.reply.value);
    }
    const n=order++;
    emit("requestAttempt","model");
    if(n===1)return reply(null,"timeout");
    emit("modelUsage",{totalTokens:8,inputTokens:3,outputTokens:5,raw:"InvalidMetric"});
    permissions.set(q.id,granted=>{
      if(granted) {
        emit("requestAttempt","search");
        emit("searchResults",{count:5,sources:[source,source,"https://example.com/file?token=InvalidMetric",
          "http://invalid.example/InvalidMetric","https://127.0.0.1/InvalidMetric"]});
      } else emit("searchDeclined",true);
      emit("requestAttempt","model");emit("modelUsage",{totalTokens:11,inputTokens:7,outputTokens:4});
      reply({text:n===0?exact:report,info:{usage:{totalTokens:999}}});
    });
    emit("permission",{service:"Search",tool:"web_search",challenge:"unit-"+n,arguments:{query:"public"+n}});
  };
  bridge.answer=(q,reply)=>{
    const finish=permissions.get(q.target);
    check(!!finish,"approval bound to live request");
    permissions.delete(q.target);finish(q.allow);reply(true);
  };
  const send=api.sendMessage();
  await decision(app,{search:true});
  await decide("deny",root=>check(root.textContent.includes("public0"),"first query displayed"));
  await decide("allow",root=>check(root.textContent.includes("public2"),"second independent permission"));
  await send;
  const chats=requests.filter(q=>q.op==="chat"),merge=requests.find(q=>q.op==="merge");
  check(chats.length===4&&chats.slice(0,-1).every(q=>q.approvedResearchSearch==="search"&&q.searchId==="search"&&
    !q.mcpId&&!q.readId&&!q.approvedMainTools&&!q.memories.length)&&chats.at(-1).searchId==="search"&&
    chats.at(-1).approvedMainTools.searchId==="search"&&!chats.at(-1).approvedResearchSearch,
    "only authorized workers have search");
  check(merge.reports[0].sources.length===0&&merge.reports[1].failed&&merge.reports[2].sources.length===Number(!temporary)
    &&(temporary||merge.reports[2].sources[0]===source),"ordered merge of actual approved source addresses only");
  const evidence=JSON.parse(wire.split("Evidence (unverified reports)\n")[1].split("\n")[0]);
  const excerpt=evidence[1].text;
  check(evidence.length===2&&evidence[0].text===exact&&wire.includes("Missing reports: 1")&&
    wire.endsWith("\n\nUser request\n"+question),"exact 4096-byte report, missing review and original question");
  check(Buffer.byteLength(excerpt)<=4096&&excerpt.startsWith("Initial 91")&&excerpt.includes(divider)&&
    !excerpt.includes("Correction 81")&&!excerpt.includes("�")&&excerpt.endsWith("Final 72 [S99] "+untrusted),
    "both ends survive, a middle correction can be lost");
  check(wire.split("\n").filter(line=>line.startsWith("Allowed citation labels:")).join("")===
    (temporary?"":"Allowed citation labels: "+JSON.stringify([source])),"report text cannot authorize a citation");
  const state=api.scope().state,reply=state.messages.at(-1),row=api.turn(reply,1);
  check(reply.partial===true&&!reply.failure&&row.querySelector(".research-button").textContent.includes("2 / 3"),
    "partial review explicitly marked");
  await row.querySelector(".research-button").click();
  const text=panel.textContent,stages=panel.walk().filter(e=>e.classList.contains("research-stage"));
  check(stages.every((stage,i)=>stage.textContent.includes(t("workerShortened"))===(i===2))&&
    !text.includes("Final 72")&&!JSON.stringify(store).includes("Final 72"),"only the shortened worker is marked");
  check(stages.length===5&&stages[0].textContent.includes(t("researchDeclined")+" · 1")&&
    stages[1].textContent.includes(t("errorTimeout"))&&stages[1].textContent.includes(t("researchFailed")),
    "failure and decline are separate");
  check(text.includes(t("researchAttempts")+" · 6")&&text.includes(t("researchQueries")+" · 1")&&
    stages[0].textContent.includes(t("researchTokens")+" · 19")&&stages[0].textContent.includes(t("researchReported")+" · 2")
    &&!text.includes("999"),"sum observed per-round usage without using repeated summary");
  check(!hidden.test(text)&&!text.includes(untrusted),"no model-generated links or unsupported values");
  if(temporary) {
    check(text.includes(t("researchPrivate"))&&!text.includes(source)&&!panel.querySelector(".source-link")&&
      !Object.keys(store).length&&!reply.initialContext,"temporary source isolation");
  } else {
    const links=panel.walk().filter(x=>x.classList.contains("source-link"));
    check(links.length===1&&links[0].textContent===source&&links[0].attrs["aria-label"].includes(t("copyLink")),
      "single accessible exact HTTPS result link");
    await links[0].click();
    check(requests.filter(q=>q.op==="copy").at(-1).text===source,"copy by explicit action");
  }
  api.closePanel();await button("diagnostics",row).click();
  const saved=JSON.stringify(store)+JSON.stringify(reply.info)+panel.textContent+api.markdown(state);
  check(!saved.includes(source)&&!saved.includes(untrusted)&&!saved.includes("public2")&&!saved.includes("InvalidMetric"),
    "no worker output, query or source in storage, diagnostics or export");
}
async function dynamicResearch() {
  const app=setup("windows",0);
  app.api.setConfig({...app.api.scope().config,services:[app.api.service()]});
  const {api,ids,requests,bridge,t,panel}=app;
  wirePlanner(app,{parallelism:2});
  await choose(app);ids.draft.value="Schedule test";
  let active=0,maxActive=0,started=0;
  const completions=[];
  bridge.chat=(q,reply,emit)=>{
    emit("requestAttempt","model");
    if(!q.researchWorker)return reply({text:"success",info:{memoryCount:0}});
    const n=++started;active++;maxActive=Math.max(maxActive,active);
    completions.push(()=>{active--;reply({text:"job"+n});});
  };
  const send=api.sendMessage();await decision(app,{count:3,limit:2,configured:false});
  await next();
  check(completions.length===2,"bounded parallelism");
  for(let i=0;i<3;i++) {completions.pop()();await next();}
  await send;
  const merge=requests.find(q=>q.op==="merge");
  check(maxActive===2&&merge.reports.map(r=>r.text).join(",")==="job1,job2,job3",
    "asynchronous completion cannot reorder evidence");
  const reply=api.scope().state.messages.at(-1);
  await api.turn(reply,1).querySelector(".research-button").click();
  check(panel.textContent.includes(t("researchAttempts")+" · 4"),"three reviews plus one synthesis");
}
async function interruptedResearch(mode) {
  const app=setup("android",1,{notes:[seedNote()],prefs:selected});
  const {api,ids,requests,bridge,t,panel}=app;
  wirePlanner(app);
  await choose(app);ids.draft.value="Unfinished";
  let paused=false;
  bridge.chat=(q,reply,emit)=>{
    emit("requestAttempt","model");
    if(!q.researchWorker)return reply(null,"network");
    if(mode==="all")return reply(null,"InvalidMetric");
    if(mode==="stop")return;
    if(mode==="changed"&&!paused) {
      paused=true;void api.saveNotes([]);
    }
    reply({text:mode==="merge"?"x".repeat(6000):"worker report"});
  };
  if(mode==="merge")bridge.merge=(_,reply)=>reply(null,"provider");
  if(mode==="stop")bridge.cancel=(q,reply)=>{
    api.receive({data:{id:q.target,ok:false,error:"cancelled"}});reply(true);
  };
  const send=api.sendMessage();await decision(app,{});
  if(mode==="stop") {await next();await api.stopRunning();}
  await send;
  const message=api.scope().state.messages.at(-1);
  check(!!message.failure&&!message.initialContext&&!JSON.stringify(message).includes("InvalidMetric"),
    "failure stores no raw details");
  await api.turn(message,1).querySelector(".research-button").click();
  const steps=panel.walk().filter(e=>e.classList.contains("research-stage"));
  check(steps.length===5&&!panel.textContent.includes("InvalidMetric"),"known failure messages only");
  if(mode==="all"||mode==="stop")check(!requests.some(q=>q.op==="merge")&&
    steps[0].textContent.includes(t(mode==="stop"?"stopped":"researchFailed")),"stop before merge");
  if(mode==="merge")check(steps[3].textContent.includes(t("researchFailed"))&&
    !panel.textContent.includes(t("workerShortened")),"failed local merge reports no reduction");
  if(mode==="changed")check(message.failure.error==="consent","memory changed while reviews were active");
  check(steps.at(-1).textContent.includes(t(mode==="final"?"researchFailed":"researchAwaiting"))&&
    requests.filter(q=>q.op==="chat").length===(mode==="final"?4:3),"accurate final status and request count");
}
async function workerOutcomes() {
  for(const [scenario,expected] of [["length","research_output_limit"],["mixed","provider"],
      ["refusal","worker_refused"],["partial",null],["cancel","cancelled"]]) {
    const app=setup("windows",0,{prefs:selected});
    const {api,ids,bridge,requests,panel,t}=app;
    wirePlanner(app,{parallelism:1});
    await choose(app);ids.draft.value="Scope check";
    let wire;
    bridge.chat=(q,reply)=>{
      if(!q.researchWorker) {
        const native=outbound(q);
        wire=native.sent.messages.at(-1).content;
        return reply(native.reply.value);
      }
      if(scenario==="cancel")return reply(null,"cancelled");
      if(scenario==="mixed"&&q.reviewPosition===2)return reply(null,"truncated");
      if(scenario==="refusal"&&q.reviewPosition===2)return reply(null,"worker_refused");
      if(scenario==="partial") {
        if(q.reviewPosition===1)return reply({text:"OMIT_TRUNCATED",truncated:true});
        if(q.reviewPosition===2)return reply({text:"OMIT_DECLINED",refused:true});
        return reply({text:"completed-only"+"a".repeat(4096)+"FINAL_CORRECTION"});
      }
      return reply(null,"worker_length");
    };
    const turn=api.sendMessage();await decision(app,{limit:1});await turn;
    const message=api.scope().state.messages.at(-1);
    check((message.failure?.error||null)===expected,"precise worker outcome "+scenario);
    const attempts=requests.filter(q=>q.op==="chat");
    check(attempts.length===(scenario==="cancel"?1:scenario==="partial"?4:3),"no retries "+scenario);
    const merge=requests.find(q=>q.op==="merge");
    if(scenario==="partial") {
      check(message.partial&&merge.reports.slice(0,2).every(r=>r.failed&&!r.text)&&merge.reports[2].text.startsWith("completed-only")&&
        wire.includes("FINAL_CORRECTION")&&wire.includes("Missing reports: 2")&&
        !JSON.stringify([merge,attempts.at(-1),wire,message]).includes("OMIT_"),"incomplete and declined text excluded");
    } else check(!merge,"no synthesis without completed evidence");
    await api.turn(message,1).querySelector(".research-button").click();
    check(panel.textContent.includes(t("workerShortened"))===(scenario==="partial"),"real reductions disclosed");
    check(!panel.textContent.includes("OMIT_")&&(scenario!=="refusal"||panel.textContent.includes(t("workerRefused"))),
      "bounded, localized failure details");
  }
}
async function expiredPrompt() {
  const app=setup("android",0,{prefs:selected});
  const {api,ids,requests,bridge,confirm}=app;
  wirePlanner(app);
  await choose(app);ids.draft.value="Expiry check";
  const replies=[];
  bridge.chat=(q,reply,emit)=>{
    if(!q.researchWorker)return reply({text:"done",info:{memoryCount:0}});
    emit("permission",{service:"Search",tool:"web_search",challenge:"test",arguments:{query:"PrivateQuery"}});
    replies.push(()=>{emit("searchDeclined",true);reply({text:"no search"});});
  };
  const send=api.sendMessage();await decision(app,{search:true});await next();
  check(confirm.open&&confirm.textContent.includes("PrivateQuery")&&replies.length===3,"live permission prompt");
  for(const finish of replies)finish();
  await send;await next();
  check(!confirm.open&&!confirm.textContent&&!requests.some(q=>q.op==="answer"),
    "expired permissions removed, no stale query or approval");
}
async function staleResearch() {
  const app=setup("windows",2,{prefs:selected});
  const {api,ids,requests}=app;
  wirePlanner(app);
  await choose(app);ids.draft.value="長".repeat(24000);
  let limit;
  try {await api.sendMessage();} catch(e) {limit=e.error;}
  check(limit==="researchLimit"&&!requests.some(q=>q.op==="research"||q.op==="chat"),
    "oversize request stopped before planning or disclosure");
  ids.draft.value="Example";
  const send=api.sendMessage();await next();api.scope().config.revision++;
  await decision(app,{search:true});
  let failed;
  try {await send;} catch(e){failed=e.error;}
  check(failed==="consent"&&!requests.some(q=>q.op==="chat")&&ids.draft.value==="Example",
    "destination changed after approval screen");
}

async function replyBudgetFlow(platform,lang) {
  for(const mode of ["shown","old-sdk","changed","temporary","no-record","invalid"]) {
    const {api,ids,t,bridge,decide,button,store,requests}=setup(platform,lang,{thread:{temporary:mode==="temporary"},
      prefs:{modelVersion:1,confirmEvery:false,notes:false,depth:"medium",readVersion:0,searchVersion:0}});
    api.setConfig({revision:1,proxies:[],services:[{id:"local",name:"Fixture",provider:"deepseek",
      baseURL:"https://api.deepseek.com",model:"deepseek-flash",routeVersion:1,contextWindow:49152,hasKey:true}]});
    bridge["context.preview"]=(q,done)=>done({source:q.serviceId,id:q.serviceId,estimated:200,
      window:49152,reserve:8192,input_budget:16384,switched:false,needs_compaction:false,
      toolScope:{tools:true,mcpId:"",readId:"",searchId:"",noRecord:mode==="no-record"}});
    bridge.chat=q=>{
      if(mode==="changed")api.scope().preferences.depth="high";
      const replyBudget=mode==="old-sdk"?undefined:{used:8192,higher:mode==="invalid"?8192:12288};
      api.receive({data:{id:q.id,ok:false,error:"output_limit",status:0,replyBudget}});
    };
    ids.draft.value="Describe a wave.";
    const send=api.sendMessage();
    if(mode==="temporary")await decide();
    await send;
    const {state,preferences}=api.scope(),reply=state.messages.at(-1);
    const line=api.turn(reply,1).textContent;
    check(reply.failure?.error==="output_limit"&&reply.incomplete&&line.includes(t("replyLimit")),
      "preserve the output-limit error");
    check(line.includes(["reasoning","推理","推論"][lang])===(mode==="shown"),"live advice in the selected language");
    check(!/replyBudget|12,288|12288/.test(JSON.stringify([reply,store])+api.markdown(state)),"no saved advice");
    if(mode==="shown") {
      check(line.includes(t("edit"))&&line.includes(t("medium"))&&line.includes(t("high"))&&
        line.includes("12,288")&&preferences.depth==="medium","actual controls and projected output limit");
      check(!api.turn(clone(reply),1).textContent.includes("12,288"),"no advice on replay");
      await button("edit",api.turn(state.messages[0],0)).click();
      check(ids.draft.value==="Describe a wave."&&api.scope().state.branch,"edit opens the branch");
      await ids.actions.walk().find(x=>x.classList.contains("depth")).click();
      await button("high").click();
      check(store.prefs.depth==="high","only the manual choice persists");
    }
    check(requests.filter(q=>q.op==="chat").length===1,"no implicit retry");
  }
}

async function effortFlow(platform,lang) {
  const app=setup(platform,lang,{prefs:{depth:"auto"}});
  const {api,ids,t,requests,bridge,button,panel,decide,ctx}=app;
  bridge["effort.preview"]=(q,reply)=>{
    const test=outbound(q);
    check(test.calls===0&&!q.messages&&!q.memories&&!q.model&&!q.apiKey,"no conversation, key or dispatch in preview");
    reply(test.reply.value);
  };
  api.depth();await next();
  const slider=panel.walk().find(e=>e.type==="range"),host=panel.querySelector(".effort-preview");
  if(host.hidden) {
    // A previous SDK cannot attest to the finished effort value.
    check(!host.textContent,"missing evidence yields no estimate");
    api.closePanel();return;
  }
  check(host.attrs["aria-live"]==="polite"&&host.textContent.includes(t("effortAutomatic")),
    "auto preview avoids guessing");
  const common=t("effortCommonInstructions"),maximum=t("effortMaxInstructions");
  check(common!=="effortCommonInstructions"&&maximum!=="effortMaxInstructions","localized slider notes");
  for(const level of [1,2,3,4]) {
    slider.value=level;slider.events.input();
    check(host.textContent.includes(t("effortMissing"))&&host.textContent.includes(t("effortUnmapped")),
      "unknown model has no mapped effort value");
    check(host.textContent.includes(common)===(level<4)&&host.textContent.includes(maximum)===(level===4),
      "only the maximum setting has its own chat instruction");
  }
  api.closePanel();
  const direct={selected:"max",appliedEffort:"xhigh",effortSource:"mapped",effortField:"reasoning_effort",
    effortValue:"xhigh",extra:"InvalidMetric"};
  const budget={selected:"high",appliedEffort:"budget",effortSource:"mapped",
    effortField:"generationConfig.thinkingConfig.thinkingBudget",effortValue:"2048"};
  const native={selected:"low",appliedEffort:"low",effortSource:"native",effortField:"output_config.effort",
    effortValue:"low",thinkingType:"adaptive",outputLimit:8192};
  bridge["effort.preview"]=(_q,reply)=>reply({max:direct,high:budget,medium:{compatibilityIssue:"responses_tools"},low:native});
  api.depth();await next();
  const scale=panel.walk().find(e=>e.type==="range");
  const controls=panel.querySelector(".effort-preview");
  const checks=[["1","thinking.type = adaptive"],["2",t("effortResponsesTools")],
    ["3","thinkingBudget = 2048"],["4",t("effortXHigh")]];
  for(const [position,expected] of checks) {
    scale.value=position;scale.events.input();
    check(!controls.textContent.includes(common)&&!controls.textContent.includes(maximum),"no generic text on mapped settings");
    check(controls.textContent.includes(expected)&&!/-?InvalidMetric/.test(controls.textContent),
      "accessible slider maps actual values");
  }
  api.closePanel();
  let release;
  bridge["effort.preview"]=(_q,reply)=>{release=reply;};
  api.depth();api.closePanel();release({max:direct});await next();
  check(!panel.open&&!panel.children.length,"preview cannot reopen a closed panel");
  ids.draft.value="Test effort";
  const send=api.sendMessage();await decide();await send;
  const message=api.scope().state.messages.at(-1),info=message.info;
  check(info.effort.selected==="auto"&&info.depth!=="auto"&&info.effort.appliedEffort==="auto"&&
    info.effort.effortSource==="unmapped","chosen, resolved and actual settings survive real reply");
  await button("diagnostics",api.turn(message,1)).click();
  check(!panel.textContent.includes(common)&&!panel.textContent.includes(maximum),"receipts cannot certify system text");
  check(panel.textContent.includes(t("effortInitial"))&&panel.textContent.includes(t("effortUnmapped"))&&
    panel.textContent.includes(t("effortResolved")+" · "+t(info.depth))&&
    panel.textContent.includes(t("effortSelected")+" · "+t("auto")),"actual initial effort diagnostics");
  api.closePanel();
  const prior={role:"assistant",text:"x",info:{depth:"high",appliedEffort:"max"}};
  await button("diagnostics",api.turn(prior,1)).click();
  check(!panel.textContent.includes(t("effortInitial")),"legacy records never become API claims");
  api.closePanel();
  for(const raw of [direct,budget,native,{...native,effortValue:"InvalidMetric",thinkingType:"InvalidMetric",
        outputLimit:"InvalidMetric",effortField:"InvalidMetric"},{...direct,effortSource:"__proto__"}]) {
    const card=api.turn({...prior,info:{...prior.info,effort:raw}},1);
    await button("diagnostics",card).click();
    check(!panel.textContent.includes("InvalidMetric"),"whitelisted metadata only");
    api.closePanel();
  }
  const projection=ctx.VeyTransferUI.projection({thread:api.scope().state,notes:[],prefs:api.scope().preferences,
    labels:api.lexicon.attachment});
  check(!JSON.stringify(projection.profile).includes("effortSource")&&!api.markdown(api.scope().state).includes("effortSource"),
    "provider metadata excluded from exports");
  const original=clone(api.scope().config);
  bridge.chat=(_,reply)=>reply(null,"responses_required");
  ids.draft.value="Incompatible combination";
  const retry=api.sendMessage();await decide();await retry;
  const failed=api.scope().state.messages.at(-1);
  const failure=api.turn(failed,3);
  check(failure.textContent.includes(t("effortResponsesOnly"))&&!!button("services",failure)&&
    JSON.stringify(original)===JSON.stringify(api.scope().config)&&!requests.some(q=>q.op==="service.save"),
    "helpful failure without endpoint changes");
}

async function assignmentFlow(platform,lang) {
  const app=setup(platform,lang,{notes:[seedNote()],prefs:selected});
  const {api,ids,t,requests,bridge,button,panel,confirm,decide,events,store,ctx}=app;
  wirePlanner(app);
  const first=api.chooseResearch();await next();
  const count=confirm.querySelector("select");
  const boxes=confirm.walk().filter(x=>x.kind==="textarea");
  const setCount=n=>{count.value=String(n);count.events.change();};
  const set=(i,text)=>{boxes[i].value=text;boxes[i].events.input();};
  const commit=button("yes",confirm);
  check(count.value==="auto"&&boxes.length===3&&count.attrs["aria-label"]===t("researchCount")&&
    boxes[0].attrs["aria-label"].includes(t("researchScope"))&&
    confirm.textContent.includes(t("researchPlannedCalls")+" · 1–4"),"automatic plan and local defaults");
  set(0,"  Custom angle  ");set(1,"Custom ANGLE");
  check(commit.disabled&&!confirm.querySelector(".error").hidden,"case-insensitive duplicate");
  set(1,"別".repeat(171));
  check(commit.disabled,"UTF-8 byte limit");
  set(1,"a\0b");check(commit.disabled,"NUL");
  set(1,"A".repeat(512));check(!commit.disabled,"512 bytes accepted");
  set(1,"A".repeat(513));check(commit.disabled,"513 bytes rejected");
  setCount(1);
  check(!commit.disabled&&boxes[1].parentNode.hidden&&confirm.textContent.includes(t("researchPlannedCalls")+" · 2"),
    "inactive assignments ignored");
  await button("researchReset",confirm).click();
  check(!commit.disabled&&count.value==="auto"&&boxes.every(x=>!x.value),"restore defaults");
  const names=["PrivateAngle-A","比較材料の条件"];
  setCount(2);set(0,"  "+names[0]+"  ");set(1,names[1]);
  await commit.click();await first;
  check(api.scope().researchTopics.join("|")===names.join("|")&&ids.modes.textContent.includes(t("researchPlan")+" · 2"),
    "editable single-use plan");
  const edit=api.editResearch();await next();
  check(confirm.querySelector("textarea").value===names[0]&&confirm.querySelector("select").value==="2","edit existing plan");
  events.pagehide();await edit;
  check(!confirm.open&&!confirm.children.length&&api.scope().researchTopics[0]===names[0],"hidden dialog cleared");
  check(!api.validTopics(["A","a"])&&!api.validTopics(["A","B","C","D"])&&!api.validTopics([])&&
    !api.validTopics(["é","e\u0301"])&&!api.validTopics(["Ω","ω"]),"strict normalized angles");
  bridge.chat=(q,reply,emit)=>{
    emit("requestAttempt","model");
    if(!q.researchWorker)return reply({text:"A [S2] and [S10]. [s1] [S10] [S1234567]",info:{memoryCount:0}});
    const slot=q.reviewPosition;
    check(q.reviewCount===2&&q.messages[0].content.includes(names[slot-1])&&!q.messages[0].content.includes(names[2-slot]),
      "each reviewer sees exactly one angle");
    if(slot===1)return reply({text:"Evidence [S1]"});
    emit("requestAttempt","search");emit("searchResults",{count:2,sources:[source]});
    reply({text:"Evidence [S2]",researchMaterials:[
      {id:"S2",address:source,text:"ExactSnippet <b>body</b>",shortened:true},
      {id:"S1",address:source,text:"InvalidMetric"},
      {id:"S4",address:"https://guess.invalid/fake",text:"InvalidMetric"}]});
  };
  ids.draft.value="Compare ports";
  const send=api.sendMessage();await next();
  check(confirm.textContent.includes(names[0])&&confirm.textContent.includes(names[1]),"angles visible at send approval");
  await decision(app,{count:2,limit:2,search:true});await send;
  const merge=requests.find(q=>q.op==="merge"),requestsSent=requests.filter(q=>q.op==="chat");
  check(requestsSent.length===3&&merge.reports[1].sources.join(",")==="[S2]"&&!JSON.stringify(merge).includes("ExactSnippet"),
    "merge receives accepted labels without extra private evidence");
  const state=api.scope().state,message=state.messages.at(-1);
  check(!api.scope().researchTopics&&!api.scope().research,"plan cleared at dispatch");
  const badge=api.turn(message,1).querySelector(".research-button");
  await badge.click();
  check(panel.textContent.includes(names[0])&&panel.textContent.includes(t("researchReduced"))&&
    panel.textContent.includes(t("researchUnmatched")+" · [S10]")&&!panel.textContent.includes("S1234567")&&
    !panel.textContent.includes("InvalidMetric"),"only exact case-sensitive 1–6 digit labels matched");
  const material=panel.querySelector(".material-preview");
  check(material&&material.textContent==="[S2] "+source&&!panel.textContent.includes("ExactSnippet"),
    "exact source, excerpt collapsed");
  material.open=true;material.events.toggle();
  check(material.textContent.includes("ExactSnippet <b>body</b>")&&!material.querySelector("b")&&
    material.textContent.includes(t("researchCited")),"matched label is not a verification claim");
  material.open=false;material.events.toggle();
  check(!material.textContent.includes("ExactSnippet"),"excerpt removed");
  api.closePanel();
  const transfer=ctx.VeyTransferUI.projection({thread:state,notes:[],prefs:api.scope().preferences,labels:api.lexicon.attachment});
  const visible=JSON.stringify(store)+api.markdown(state)+JSON.stringify(transfer.profile)+api.permissionKey(api.service());
  check(!visible.includes(names[0])&&!visible.includes(names[1])&&!visible.includes("ExactSnippet")&&
    !visible.includes(source)&&!visible.includes(noteId),"assignments and materials remain transient");
  const anew=api.chooseResearch();await next();
  check(confirm.querySelector("select").value==="auto"&&confirm.walk().filter(x=>x.kind==="textarea").every(x=>!x.value),
    "subsequent research begins fresh");
  await button("cancel",confirm).click();await anew;
}
async function metadataErrors() {
  for(const host of ["android","windows"]) {
    const app=setup(host,0,{notes:[seedNote()]});
    const {api,bridge,ids,decide,requests,panel,button,ctx}=app;
    const legacy={role:"assistant",text:"Visible",info:{memories:[noteId],usage:{raw:body},depth:noteId}};
    const bad={role:"assistant",text:"",failure:{error:noteId,status:body,stack:noteId}};
    api.scope().state.messages.push({role:"user",text:"Question"},legacy,bad);
    for(const mode of ["throw","reject","unexpected"]) {
      bridge.chat=(q,_,emit)=>{
        if(mode==="throw")throw Error(noteId+body);
        if(mode==="unexpected")emit("prepared",{memories:[noteId],body});
        api.receive({data:{id:q.id,ok:false,error:mode==="reject"?noteId:[noteId],status:body,message:noteId,stack:body}});
      };
      ids.draft.value="Follow up";
      const send=api.sendMessage();
      await decide();
      await send;
      const last=api.scope().state.messages.at(-1);
      check(last.failure&&!hidden.test(JSON.stringify(last)+api.turn(last,1).textContent),"JS error sanitized");
    }
    await button("diagnostics",api.turn(legacy,1)).click();
    check(!hidden.test(panel.textContent),"legacy diagnostics strip IDs and raw metrics");
    api.closePanel();
    const state=api.scope().state;
    const share=api.shareVisible(state,"export");await decide("export");await share;
    const exported=requests.find(q=>q.op==="export");
    const projection=ctx.VeyTransferUI.projection({thread:state,notes:[],prefs:api.scope().preferences,labels:api.lexicon.attachment});
    check(!!exported&&!hidden.test(JSON.stringify(exported)+api.markdown(state)+JSON.stringify(projection.profile)+
      JSON.stringify(api.scope().index)+api.permissionKey(api.service())),"no selected note ID in raw exports or errors");
  }
}
async function evidenceLimits() {
  const app=setup("windows",0);
  app.api.setConfig({...app.api.scope().config,services:[app.api.service()]});
  const {api,ids,bridge,panel,t}=app;
  wirePlanner(app);
  check(!api.validTopics(["", "b"])&&!api.validTopics(["A", "A"]),"invalid explicit input");
  bridge.chat=(q,reply)=>reply(q.researchWorker?{text:"worker"}:
    {text:Array.from({length:513},(_,i)=>"[S"+(i+1)+"]").join(" "),info:{memoryCount:0}});
  const replies=[];
  for(let i=0;i<4;i++) {
    await choose(app);ids.draft.value="Review "+i;
    const send=api.sendMessage();await decision(app,{configured:false});await send;
    replies.push(api.scope().state.messages.at(-1));
  }
  check(!api.turn(replies[0],1).querySelector(".research-button")&&
    replies.slice(1).every(m=>api.turn(m,1).querySelector(".research-button")),"last three only");
  await api.turn(replies.at(-1),1).querySelector(".research-button").click();
  check(panel.textContent.includes(t("researchPartialScan"))&&panel.textContent.includes("[S12]")&&
    !panel.textContent.includes("[S13]")&&panel.textContent.includes(t("researchNoExcerpts")),
    "bounded scan with at most 12 unknown labels");
  api.closePanel();await api.branch(1);
  check(replies.every(m=>!api.turn(m,1).querySelector(".research-button")),"thread change clears all reviews");
}

// Time each flow independently. The native fixture is started for each
// request and instrumentation can make the total vary substantially on CI.
// A missing callback or an unresolved approval must still fail promptly.
async function runFlow(flow,...args) {
  const label=[flow.name,...args].join("/");
  let timer;
  try {
    await Promise.race([flow(...args),new Promise((_,reject)=>{
      timer=setTimeout(()=>reject(Error("Incomplete context flow "+label+" after "+checks+" checks")),30000);
    })]);
  } finally {
    clearTimeout(timer);
  }
}

async function main() {
  const keys=Array.from(read("words").matchAll(/^\s*([A-Za-z][A-Za-z0-9]*)\s*:\s*\[/gm),x=>x[1]);
  check(new Set(keys).size===keys.length,"no duplicated strings");
  for(const host of ["android","windows"]) {
    await runFlow(navigationRace,host);
    await runFlow(activityFlow,host);
    await runFlow(noteTitleLimits,host);
  }
  for(const host of ["android","windows"])for(let lang=0;lang<3;lang++) {
    await runFlow(require("./drafts.cjs"),host,lang,check);
    await runFlow(require("./reply-table.cjs"),host,lang,check);
    await runFlow(require("./attachment-review.cjs"),host,lang,check,{wirePlanner,choose,decision});
    await runFlow(outgoingTextRace,host,lang);
    await runFlow(copyReceipt,host,lang);
    await runFlow(assignmentFlow,host,lang);
    await runFlow(effortFlow,host,lang);
    await runFlow(replyBudgetFlow,host,lang);
    await runFlow(memoryFlow,host,lang);
    await runFlow(noteTitleFlow,host,lang);
    await runFlow(legacyFlow,host,lang);
    await runFlow(privateFlow,host,lang);
    await runFlow(defaultResearch,host,lang);
    await runFlow(grantedResearch,host,lang);
    await runFlow(grantedResearch,host,lang,true);
  }
  await runFlow(metadataErrors);
  await runFlow(evidenceLimits);
  await runFlow(dynamicResearch);
  await runFlow(staleResearch);
  await runFlow(workerOutcomes);
  await runFlow(expiredPrompt);
  for(const mode of ["stop","all","merge","changed","final"])await runFlow(interruptedResearch,mode);
  await runFlow(writeRace);
  replan();
  console.log(checks+" offline effort, note-context and research checks passed across two host profiles and three languages.");
}
module.exports={setup};
if(require.main===module) {
  main().catch(e=>{console.error(e);process.exitCode=1;});
}
