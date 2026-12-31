// SPDX-License-Identifier: MIT
// Exercise the actual transfer screens, confirmation and storage queue in a DOM double.
// All model and file bridges are in memory. Failure messages contain labels only.
"use strict";
const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm");
const {webcrypto}=require("node:crypto");
const src=path.resolve(__dirname,"../ui");
let checks=0;
function check(pass,label) {checks++;if(!pass)throw Error("Transfer UI check failed: "+label);}
class Element {
  constructor(kind="div") {
    this.kind=kind;this.children=[];this.attrs={};this.events={};this.dataset={};
    this.style={setProperty:(k,v)=>this.style[k]=v};this.open=false;this.className="";
    this.classList={contains:key=>this.className.split(/\s+/).includes(key),toggle:(key,force)=>{
      const names=new Set(this.className.split(/\s+/).filter(Boolean));
      const on=force===undefined?!names.has(key):!!force;
      if(on)names.add(key);else names.delete(key);
      this.className=[...names].join(" ");
      return on;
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
  addEventListener(type,fn){this.events[type]=fn;}
  dispatchEvent(e){return (this["on"+e.type] || this.events[e.type])?.(e);}
  setAttribute(key,value){this.attrs[key]=String(value);}
  get textContent(){return this.children.map(x=>x?.textContent??String(x??"")).join("");}
  set textContent(x){this.replaceChildren(x);}
  querySelector(q){return this.walk().find(e=>q.startsWith(".")?e.classList.contains(q.slice(1)):e.kind===q);}
  walk(){return [this,...this.children.flatMap(x=>x instanceof Element?x.walk():[])];}
  showModal(){this.open=true;}close(){this.open=false;}
  focus(){}select(){}scrollIntoView(){}
  click(){return !this.disabled&&this.events.click?.({});}
}
function setup(platform,lang) {
  const ids={},timers=new Map(),events={},requests=[];
  let timerId=0,compact="",waitOpen=false,resume;
  const listen=(event,fn)=>{events[event]=fn;};
  const document={body:new Element(),documentElement:new Element(),createElement:k=>new Element(k),
    createElementNS:(_,k)=>new Element(k),getElementById:key=>ids[key]??(ids[key]=new Element()),
    addEventListener:listen,querySelector:()=>new Element()};
  const ctx=vm.createContext({window:{addEventListener:listen},document,navigator:{language:"en-US"},
    matchMedia:()=>({matches:false,addEventListener:()=>{}}),URL,TextEncoder,TextDecoder,btoa,atob,
    crypto:webcrypto,Event,performance,queueMicrotask,
    setTimeout:(fn,ms)=>{timers.set(++timerId,{fn,ms});return timerId;},
    clearTimeout:id=>timers.delete(id),requestAnimationFrame:x=>x(),cancelAnimationFrame:()=>{}});
  const read=name=>fs.readFileSync(path.join(src,name+".js"),"utf8");
  for(const name of ["words","transfer","transfer-ui"])vm.runInContext(read(name),ctx);
  const js=read("app"),tail=js.lastIndexOf("})();");
  const hooks=`
    globalThis.hooks={settings,closePanel,t,lexicon,receive,memories,paste,usableNote,back,disclosure,
      sendMessage,visibleTurns,
      scope:()=>({state,preferences,index,notes}),
      init:(data,send)=>{
        const seed=JSON.parse(data);
        locale=seed.lang;
        platform={platform:seed.platform,locale:locales[locale]};
        preferences={...defaults,...seed.prefs};notes=seed.memory;index=seed.index;state=seed.thread;
        initialized=true;render=()=>{};channel=send;
        $("draft").value="Unsent draft";
      },
      simulateSend:async()=>{
        config.services=[{id:"fixture",baseURL:"https://synthetic.invalid",model:"fixture",name:"Fixture"}];
        approveSend=async()=>true;
        renderMessages=autoSize=renderControls=renderHistory=()=>{};
        $("draft").value="What do we know?";
        await sendMessage();
      }
    };
  `;
  vm.runInContext(js.slice(0,tail)+hooks+js.slice(tail),ctx);
  const api=ctx.hooks,{t}=api;
  const thread={id:"current",title:"Visible chat",excludedNoteIds:["extra"],messages:[
    {role:"user",text:"North pier"},{role:"assistant",text:"<img src='https://synthetic.invalid/'>"},
    {role:"user",text:"Question\n\n"+api.lexicon.attachment[(lang+1)%3]+"\n\nOMIT_FILE"},
    {role:"assistant",text:"OMIT_SUMMARY"},{role:"user",text:"OMIT_PHOTO",photo:{width:20}},
    {role:"assistant",text:"OMIT_IMAGE_TEXT"},{role:"user",text:"OMIT_ABORTED"},
    {role:"assistant",text:"OMIT_PARTIAL",partial:true}
  ]};
  const store={
    "thread-current":thread,index:{last:"current",items:[{id:"current",title:thread.title}]},
    memory:[{id:"legacy",text:"Harbor 21"},{id:"disabled",enabled:false,text:"OMIT_MUTED"},
      {id:"scoped",scope:"elsewhere",text:"OMIT_SCOPED"},{id:"expired",expiresAt:1,text:"OMIT_EXPIRED"},
      {id:"sensitive",text:"password=OMIT_SYNTHETIC"},{id:"extra",title:"Another",text:"Skip this one"}],
    prefs:{theme:"dark",glass:true,size:20,replyEmphasis:"standard",accent:"forest",home:"current",instructions:"OMIT_INSTRUCTIONS",
      model:"configured-service",notes:true,language:["en","zh","ja"][lang]}
  };
  const channel=raw=>{
    const q=JSON.parse(raw);
    requests.push(q);
    const reply=(value,error)=>queueMicrotask(()=>api.receive({data:JSON.stringify({id:q.id,ok:!error,value,error})}));
    switch(q.op) {
      case "transfer.guard":case "bars":reply(true);break;
      case "transfer.save":compact=q.text;reply(true);break;
      case "transfer.open":
        if(waitOpen){waitOpen=false;resume=()=>reply(compact);}else reply(compact);
        break;
      case "read":reply(store[q.record]??null);break;
      case "write":store[q.record]=q.value;reply(true);break;
      case "erase":delete store[q.record];reply(true);break;
      case "context.preview":reply({id:q.serviceId,source:q.serviceId,switched:false,
        estimated:200,input_budget:q.budget,needs_compaction:false,offset:q.historyOffset});break;
      case "chat":reply({text:"Synthetic answer",info:{}});break;
      default:reply(null,"unsupported");
    }
  };
  api.init(JSON.stringify({platform,lang,thread,...store}),channel);
  const panel=ids.panel,confirm=ids.confirm;
  const button=(key,root=panel)=>{
    const result=root.walk().find(e=>e.kind==="button"&&e.textContent===t(key));
    check(!!result,"button "+key);
    return result;
  };
  const choices=()=>panel.walk().filter(e=>e.type==="checkbox");
  const home=async()=>{api.settings();await button("transfer").click();};
  async function decide(key,yes,during) {
    const request=button(key).click();
    await new Promise(resolve=>setImmediate(resolve));
    check(confirm.open,"separate confirmation");
    if(during)during();
    if(confirm.open)await button(yes?key:"cancel",confirm).click();
    await request;
    check(!confirm.open,"confirmation closed");
  }
  return {api,t,ctx,ids,document,events,requests,store,button,panel,choices,home,decide,timers,
    current:()=>compact,defer:()=>{waitOpen=true;},release:()=>resume()};
}
async function toggle(e,value=true) {
  check(e&&!e.disabled,"available scope");e.checked=value;await e.events.change({});
}
async function exercise(platform,lang) {
  const app=setup(platform,lang);
  const {api,t,ctx,ids,document,events,requests,store,button,panel,choices,home,decide,timers}=app;
  const saves=()=>requests.filter(q=>q.op==="transfer.save");
  const writes=()=>requests.filter(q=>q.op==="write"||q.op==="erase");
  await home();
  await button("transferExport").click();
  check(panel.textContent.includes("North pier")&&!panel.textContent.includes("OMIT_"),"visible preview only");
  check(choices().length===4&&choices().every(c=>!c.checked)&&button("transferSave").disabled,"empty outgoing selection");
  // Changing eligibility before final confirmation must invalidate the preview.
  await toggle(choices()[2]);
  await decide("transferSave",true,()=>api.scope().notes[0].expiresAt=1);
  check(!saves().length&&ids.toast.textContent===t("transferChanged")&&choices().every(x=>!x.checked),"expired after review");
  delete api.scope().notes[0].expiresAt;
  api.back();
  await button("transferExport").click();
  for(const c of choices().slice(0,3))await toggle(c);
  await decide("transferSave",false);
  check(!saves().length&&!writes().length,"cancelled export");
  await decide("transferSave",true);
  check(saves().length===1&&!writes().length,"save envelope only");
  const compact=app.current();
  check(Object.keys(saves()[0]).sort().join(",")==="id,op,text"&&compact.split(".").length===5,"minimal encrypted bridge");
  const field=panel.querySelector(".transfer-key");
  check(field&&field.readOnly&&!field.value&&field.autocomplete==="off","separate hidden key");
  await button("transferReveal").click();
  let key=field.value;
  check(/^[A-Za-z0-9_-]{43}$/.test(key),"key shape");
  const profile=await ctx.VeyTransfer.open(compact,key);
  check(!("excludedNoteIds" in profile.chat)&&!JSON.stringify(profile).includes('"extra"'),"local note choices omitted");
  check(Object.keys(profile.appearance).sort().join(",")==="glass,size,theme","emphasis stays on this device");
  check(profile.notes.length===1&&profile.notes[0].text==="Harbor 21"&&profile.chat.messages.length===2&&
    profile.appearance.theme==="dark"&&!JSON.stringify(profile).includes("OMIT_"),"exact exported scopes");
  await button("transferConceal").click();
  check(!field.value,"conceal erases field");
  await button("transferReveal").click();
  if(lang===0)[...timers.values()].find(x=>x.ms===120000).fn();
  else if(lang===1){document.hidden=true;events.visibilitychange();document.hidden=false;}
  else events.pagehide();
  check(!field.value&&!panel.open&&!panel.children.length,"key cleared on timer or exit");
  check(!JSON.stringify(requests).includes(key)&&!JSON.stringify(store).includes(key),"key stayed in memory");
  await api.paste(compact);
  check(ids.draft.value==="Unsent draft"&&ids.toast.textContent===t("transferWrongPicker"),"regular paste refuses transfer");
  const wrapped="Forwarded transfer\\n"+compact;
  await api.paste(wrapped);
  check(ids.draft.value==="Unsent draft"&&ids.toast.textContent===t("transferWrongPicker"),"wrapped share refused");
  check(!api.usableNote({text:wrapped}),"ordinary notes do not forward envelopes");
  const clean=api.visibleTurns([{role:"user",text:wrapped},{role:"assistant",text:"a derivative"},
      {role:"user",text:"Available text"}]);
  check(clean.length===1&&clean[0].content==="Available text","legacy transfer and related answer excluded");
  ids.draft.value=wrapped;
  const before=requests.length;
  await api.sendMessage();
  check(ids.toast.textContent===t("transferWrongPicker")&&requests.length===before,"ordinary send refused");
  ids.draft.value="Unsent draft";
  await home();
  app.defer();
  const pending=button("transferImport").click();
  api.closePanel();app.release();await pending;
  check(!panel.open,"late file result ignored");
  async function unlock(incorrect=false) {
    await home();await button("transferImport").click();
    const box=panel.querySelector(".transfer-key");
    check(box.type==="password"&&box.autocomplete==="off","masked input");
    if(incorrect) {
      box.value="incorrect";await button("transferUnlock").click();
      check(!box.value&&ids.toast.textContent===t("transferAuth")&&!writes().length,"wrong key");
    }
    box.value=" "+key+"\n";await button("transferUnlock").click();
    check(!box.value&&button("transferCommit").disabled&&choices().length===3&&choices().every(x=>!x.checked),"empty incoming selection");
    check(!panel.querySelector("img")&&!panel.querySelector("a")&&panel.textContent.includes("<img"),"inert text preview");
  }
  await unlock(true);
  await toggle(choices()[0]);
  await decide("transferCommit",true,()=>api.receive({data:{event:"transfer.hide"}}));
  check(!panel.open&&!writes().length,"hidden preview cancels pending confirmation");
  await unlock();
  api.scope().preferences.theme=store.prefs.theme="light";
  api.scope().preferences.size=store.prefs.size=17;
  api.scope().preferences.replyEmphasis=store.prefs.replyEmphasis="plain";
  await toggle(choices()[0]);await toggle(choices()[2]);
  await decide("transferCommit",false);
  check(!writes().length,"cancelled import");
  await decide("transferCommit",true);
  check(!panel.open&&writes().length===3,"chat, memory and index only");
  const added=store.index.items[0].id,note=store.memory[0];
  check(!store["thread-"+added].excludedNoteIds&&api.scope().state.excludedNoteIds[0]==="extra",
    "imported chat has no local exclusions and preserves original chat settings");
  check(added!=="current"&&store.index.last==="current"&&store.index.items.length===2&&
    store["thread-"+added].messages.length===2&&store["thread-current"].messages.length===8,"fresh chat alongside original");
  check(api.scope().state.id==="current"&&ids.draft.value==="Unsent draft"&&store.prefs.theme==="light"&&
    store.prefs.size===17&&store.prefs.home==="current"&&store.prefs.notes===true,"no switch, appearance or global memory change");
  check(note.enabled===false&&note.id!=="legacy"&&!api.usableNote(note),"note starts disabled");
  await unlock();
  await toggle(choices()[1]);
  await decide("transferCommit",true);
  check(writes().length===4&&store.prefs.theme==="dark"&&store.prefs.size===20&&store.prefs.model==="configured-service"&&
    store.prefs.instructions==="OMIT_INSTRUCTIONS"&&store.memory.length===7&&store.index.items.length===2,"appearance only");
  check(store.prefs.replyEmphasis==="plain"&&api.scope().preferences.replyEmphasis==="plain"&&
    store.prefs.accent==="forest","import keeps local emphasis and accent");
  check(!JSON.stringify(requests).includes(key)&&!JSON.stringify(store).includes(key),"no key sent or persisted");
  key="";
  api.scope().state.temporary=true;await home();await button("transferExport").click();
  check(panel.textContent.includes(t("transferPrivate"))&&!panel.textContent.includes("North pier"),"private chat omitted");
  api.scope().state.temporary=false;api.closePanel();
  const guards=requests.filter(q=>q.op==="transfer.guard");
  check(platform==="android"?guards.length>1&&guards[0].privateView&&!guards.at(-1).privateView:!guards.length,"platform guard");
  check(requests.every(q=>["read","write","erase","bars","transfer.save","transfer.open","transfer.guard"].includes(q.op)),
    "transfer never invokes model, network or clipboard");
  // Separate, deliberate synthetic sends observe the actual model request boundary.
  await api.simulateSend();
  const last=()=>requests.filter(q=>q.op==="chat").at(-1).memories;
  check(!last().some(n=>n.id==="extra"),"local exception survives import");
  check(last().some(n=>n.id==="legacy")&&!last().some(n=>n.id===note.id),"disabled note omitted from requests");
  api.memories();await button("edit").click();
  const active=choices()[0];
  check(!active.checked,"note editor requires opt-in");await toggle(active);
  await panel.querySelector("form").events.submit({preventDefault(){}});
  api.closePanel();
  await api.simulateSend();
  check(last().some(n=>n.id===note.id),"explicitly enabled note included");
}
(async()=>{
  for(const platform of ["android","windows"])for(const lang of [0,1,2])await exercise(platform,lang);
  console.log(checks+" synthetic transfer UI checks passed across two hosts and three languages.");
})().catch(error=>{
  console.error(error?.message?.startsWith("Transfer UI check failed:")?error.message:"Transfer UI fixture failed.");
  process.exitCode=1;
});
