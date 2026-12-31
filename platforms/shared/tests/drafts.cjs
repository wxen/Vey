// SPDX-License-Identifier: MIT
// Exercise the shared composer with synthetic history and a delayed vault.
// The fixture never touches a device, microphone, account or real files.
"use strict";
const {setup}=require("./context.cjs");
const tick=()=>new Promise(resolve=>setImmediate(resolve));
module.exports=async function draftFlow(platform,lang,check) {
  const thread=id=>({id,title:"Room "+id,historyRoute:{id:"local",version:0},
    messages:[{role:"user",text:"Question "+id},{role:"assistant",text:"Answer "+id}]});
  async function fixture(count=4) {
    const instance=setup(platform,lang,{thread:thread("A"),prefs:{confirmEvery:false,notes:false}});
    const {api,ids,bridge,store,button,confirm}=instance;
    api.setupInput();
    for(let i=1;i<=count;i++) {
      const id=String.fromCharCode(65+i);
      api.scope().index.items.push({id,title:thread(id).title});
      store["thread-"+id]=thread(id);
    }
    await api.persist();
    bridge.erase=(q,reply)=>{delete store[q.record];reply(true);};
    const input=value=>{ids.draft.value=value;ids.draft.dispatchEvent({type:"input"});};
    const menu=id=>button("more",ids.history.walk().find(e=>
      e.classList.contains("side-row")&&e.textContent.endsWith(thread(id).title))).click();
    const open=async id=>{
      const task=api.openChat(id);await tick();
      check(!confirm.open,"no discard for a saved draft");await task;
      check(api.scope().state.id===id,"requested chat opened");
      return ids.draft.value;
    };
    return {...instance,input,menu,open};
  }
  const a="  Unsent-A 👩‍🚀\n海辺の話   ",b="Unsent-B 试写\n\n";
  {
    const {api,ids,ctx,t,requests,store,button,decide,input,menu,open}=await fixture();
    input(a);check(!await open("B"),"another chat starts empty");
    check(ids.history.textContent.includes(t("draftSession"))&&!ids.toast?.textContent,
      "explain in-memory lifetime without covering the composer");
    check(ids.history.textContent.includes(t("draftBadge")+" · Room A")&&
      !ids.history.textContent.includes("Unsent"),"only a localized badge appears");
    input(b);
    await menu("A");await button("export").click();
    check(requests.some(q=>q.op==="export"&&q.text===api.markdown(store["thread-A"])),"only stored rows exported");
    check(await open("A")===a&&await open("B")===b,"spaces, line breaks and Unicode survive a round trip");
    const {state,preferences,index}=api.scope();
    const shared=ctx.VeyTransferUI.projection({thread:state,prefs:preferences,labels:api.lexicon.attachment,notes:[]});
    check(!JSON.stringify([requests,store,index,shared,state]).includes("Unsent"),"no draft in vault, bridge or transfer");
    input("");check(await open("A")===a&&!await open("B"),"clearing a restored draft is final");
    await open("A");
    check(!ids.history.textContent.includes(t("draftSession")),"no lifetime note without parked drafts");
    await api.freshChat();
    check(!ids.draft.value&&!api.scope().state.messages.length,"new chat starts empty");
    input("New and unsaved");
    const pending=api.openChat("A");await decide("cancel");await pending;
    check(ids.draft.value==="New and unsaved","new unsaved chat cannot disappear");
    input("");check(await open("A")===a,"returning from a new chat");
    await api.freshChat(true);
    check(api.scope().state.temporary&&!ids.draft.value,"temporary chat receives no draft");
    input("Private");
    const cancel=api.openChat("A");await decide("yes");await cancel;
    check(ids.draft.value===a&&!JSON.stringify(requests).includes("Private"),"temporary text is discarded only on request");
    const edit=api.branch(0,true);await decide("cancel");await edit;
    check(ids.draft.value===a,"branching keeps a separate replace decision");
    const accepted=api.branch(0,true);await decide("yes");await accepted;
    check(ids.draft.value==="Question A","a branch gets the requested source text");
    input("");check(!await open("A"),"the replaced draft does not reappear");
  }
  {
    const {api,ids,store,bridge,confirm,input,open}=await fixture();
    input(a);await open("B");input(b);
    const reads=[];
    bridge.read=(q,reply)=>reads.push(error=>reply(store[q.record],error));
    for(const event of ["typed","undo","composition","failure"]) {
      const task=api.openChat("A");await tick();
      if(event==="typed")input(b+"!");
      if(event==="undo"){input("changed");input(b);}
      if(event==="composition") {
        ids.draft.dispatchEvent({type:"compositionstart"});
        await api.freshChat();
        ids.draft.dispatchEvent({type:"compositionend"});
      }
      reads.shift()(event==="failure"?"vault":"");
      let failure;
      try {await task;}catch(error){failure=error.error;}
      check((event==="failure"?failure==="vault":!failure)&&!confirm.open&&api.scope().state.id==="B"&&
        ids.draft.value===(event==="typed"?b+"!":b),"older read cannot replace newer input on "+event);
    }
    const first=api.openChat("A");await tick();
    const latest=api.openChat("C");await tick();
    reads.pop()();await latest;reads.pop()();await first;
    check(api.scope().state.id==="C"&&!ids.draft.value,"last selection wins before any swap");
    delete bridge.read;
    const old=store["thread-A"];
    for(const broken of [{id:"A"},{...old,localOnly:true},{...old,messages:[]}]) {
      store["thread-A"]=broken;
      let failure;
      try {await api.openChat("A");}catch(error){failure=error.error;}
      check(failure==="vault"&&api.scope().state.id==="C"&&!ids.draft.value,
        "invalid or incompatible records cannot receive a draft");
    }
    store["thread-A"]=old;
    check(await open("A")===a&&await open("B")===b,"failed and superseded reads consume neither draft");
  }
  {
    const {api,t,ids,store,bridge,button,decide,input,menu,open}=await fixture();
    const remove=async(id,choice,change)=>{
      await menu(id);
      const task=button("delete").click();
      await decide(choice,dialog=>{
        check(dialog.textContent.includes(t("deleteDraft"))&&!dialog.textContent.includes("Unsent"),"delete explains draft loss");
        change?.();
      });
      await task;
    };
    input(a);await open("B");input(b);
    await remove("A","cancel");api.closePanel();
    check(await open("A")===a&&await open("B")===b,"cancelled deletion keeps both drafts");
    bridge.write=(_q,reply)=>reply(null,"vault");
    for(const id of ["A","B"]) {
      await remove(id,"delete");api.closePanel();
      check(ids.draft.value===b&&store["thread-"+id]&&api.scope().index.items.some(row=>row.id===id),
        "failed index write keeps the chat reachable");
    }
    delete bridge.write;
    check(await open("A")===a&&await open("B")===b,"failed deletion keeps both drafts");
    await remove("A","delete");
    check(!store["thread-A"]&&!ids.history.textContent.includes(t("draftBadge"))&&ids.draft.value===b,
      "deleting another chat forgets only that chat's draft");
    await remove("B","delete",()=>input("newer"));
    check(ids.draft.value==="newer"&&store["thread-B"],"delete is scoped to the draft shown");
    api.closePanel();await remove("B","delete");
    check(!ids.draft.value&&!store["thread-B"],"explicit deletion clears the current draft");
    await open("C");input("discard this");
    bridge.write=(q,reply)=>{store[q.record]=q.value;input("typed after confirming");reply(true);};
    await remove("C","delete");
    check(!store["thread-C"]&&ids.draft.value==="typed after confirming"&&!api.scope().state.messages.length,
      "finishing deletion does not erase text typed after confirmation");
  }
  for(const change of ["model","route"]) {
    const {api,ids,requests,bridge,t,input,open,decide}=await fixture();
    bridge["context.preview"]=(q,reply)=>reply({source:q.serviceId,id:q.serviceId,switched:false,
      input_budget:16384,estimated:20,toolScope:{tools:false,mcpId:"",searchId:"",readId:""}});
    bridge.chat=(_q,reply)=>reply({text:"Sent",info:{}});
    const {config,preferences}=api.scope();
    api.setConfig({...config,services:[...config.services,{...api.service(),id:"other",name:"Other"}]});
    if(change==="model")preferences.model="other";
    else api.service().routeVersion=preferences.modelVersion=7;
    input(a);await open("B");input(b);
    preferences.model="local";api.service().routeVersion=preferences.modelVersion=0;
    await open("A");
    const review=api.sendMessage();
    await decide("cancel",dialog=>check(dialog.textContent.includes(t("draftRouteReview")),
      "a restored draft still needs review when the new selection matches only the old history"));
    await review;
    check(ids.draft.value===a&&!requests.some(q=>q.op==="chat"),"declining sends nothing");
    await open("C");await open("A");
    const again=api.sendMessage();await decide("cancel");await again;
    input("");input("Send this");await api.sendMessage();
    check(requests.filter(q=>q.op==="chat").length===1&&!JSON.stringify(requests).includes("Unsent-B"),
      "clearing removes old review state and another draft never leaves");
    check(await open("B")===b,"sending elsewhere preserves a parked draft");
    await api.sendMessage();
    check(requests.filter(q=>q.op==="chat").length===2&&!ids.draft.value,"same-route sends stay direct");
    await open("C");check(!await open("B"),"sent draft cannot reappear");
  }
  if(lang)return;
  for(const flag of ["localOnly","offlineDemo","private","privateMode","temporary","image","file","transfer"]) {
    const {api,ids,bridge,ctx,input,decide,button}=await fixture();
    if(flag==="file") {
      bridge.open=(_q,reply)=>reply("Fixture attachment");
      await button("more",ids.actions).click();await button("attach").click();
      check(!ids.attachment.hidden,"attachment present before navigation");
    } else if(flag==="image") {
      api.service().images=true;
      bridge.image=(_q,reply)=>reply({token:"Photo",preview:"",width:1,height:1,bytes:1});
      await api.attachImage();
    } else if(flag!=="transfer")api.scope().state[flag]=true;
    const text=flag==="transfer"?ctx.VeyTransfer.protectedPart+"..test":a;
    input(text);
    const task=api.openChat("B");await decide("cancel");await task;
    check(ids.draft.value===text&&api.scope().state.id==="A","preserve protected departure for "+flag);
    if(flag==="file"||flag==="image")check(!ids.attachment.hidden,"cancelling preserves the attachment");
  }
  {
    const {api,ids,t,input,open,decide}=await fixture(13);
    for(let i=0;i<12;i++) {input("draft "+i);await open(String.fromCharCode(66+i));}
    input("draft 12");
    const task=api.openChat("N");
    await decide("cancel",dialog=>check(dialog.textContent.includes(t("draftFull")),"count warning"));await task;
    check(ids.draft.value==="draft 12"&&await open("A")==="draft 0"&&await open("M")==="draft 12",
      "twelve parked drafts can still swap without eviction");
  }
  {
    const {api,t,ids,input,open,decide}=await fixture();
    const full="🐚".repeat(50000),last="海".repeat(41429)+"!";
    input(full);await open("B");input(full);await open("C");input(last);await open("D");
    input("X");
    const total=api.openChat("E");
    await decide("cancel",dialog=>check(dialog.textContent.includes(t("draftFull")),"total byte warning"));await total;
    check(ids.draft.value==="X"&&await open("C")===last,"exactly 512 KiB retained without eviction");
    input(full+"a");
    const single=api.openChat("A");
    await decide("yes",dialog=>check(dialog.textContent.includes(t("draftFull")),"single draft byte warning"));await single;
    check(ids.draft.value===full&&!await open("C"),"an oversized draft requires explicit discard and never reappears");
  }
};
