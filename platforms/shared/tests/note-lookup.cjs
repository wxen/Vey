// SPDX-License-Identifier: MIT
// Drive the shared renderer and real local coordinator with synthetic
// notes. The fixture has no live transport, credentials or device profile.
"use strict";
const assert=require("node:assert/strict");
const {setup}=require("./context.cjs");
const plain={id:"town",text:"Hazelwood leaves from Bay 17 on Thursdays.",updated:17};
const held={id:"restricted",text:"OTP 234567",updated:19};
const legacy={id:"legacy",text:"Coralwood meets at the blue gate.",updated:8,expiresAt:"2200-01-01"};
const lookup="memory_search",query="Explain how snow forms.";
const countKey="lookupNotes";
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const choose=async(panel,t,key,on)=>{
  const row=panel.walk().find(e=>e.kind==="label"&&e.textContent.startsWith(t(key)));
  assert(row,key);const box=row.querySelector("input");
  assert(!box.disabled);box.checked=on;await box.events.change({});
  return box;
};
const requestOf=(requests,op)=>requests.filter(q=>q.op===op).at(-1);
const actual=answer=>answer.info?.[countKey];
async function real(launch,platform,lang){
  const records={"data-prefs":{notes:true,confirmEvery:false,tools:false,disabledChatTools:["mcp"]},
    "data-memory":[plain,held,legacy]};
  const host=await launch(platform,records,true,lang);
  const {api,t,button,ids,requests,panel,confirm,ctx,decide}=host.app;
  const chat=()=>requestOf(requests,"chat"),preview=()=>requestOf(requests,"context.preview");
  const url="https://selected.invalid/v1/chat/completions";
  const response=(message,finish_reason)=>({raw:JSON.stringify({choices:[{message,finish_reason}]})});
  const feed=async terms=>host.run("fixture.feed",{feeds:{[url]:[
    ...terms.map((term,n)=>response({role:"assistant",content:"",tool_calls:[{id:"find"+n,type:"function",
      function:{name:lookup,arguments:JSON.stringify({query:term})}}]},"tool_calls")),
    response({role:"assistant",content:"OK"},"stop")
  ]}});
  const inventory=async()=>{
    const tools=ids.actions.querySelector(".chat-tools");
    if(!tools)return [];
    await tools.click();
    const names=panel.walk().map(e=>e.attrs["data-tool"]).filter(Boolean);
    api.closePanel();return names;
  };
  const saveGrant=async()=>{
    api.memories();await choose(panel,t,"autoNotes",true);api.closePanel();
  };
  const reviews=[];
  const show=confirm.showModal;
  confirm.showModal=function(){
    show.call(confirm);
    if(confirm.attrs["aria-label"]===t("sendToModel"))
      reviews.push({lookup:confirm.textContent.includes(t("lookupDisclosure")),
        leaked:[plain,held,legacy].some(n=>confirm.textContent.includes(n.text))});
  };
  try {
    await host.choose();
    assert.deepEqual(await inventory(),[lookup],"independent of both device tools and MCP");
    await feed(["Hazelwood"]);
    assert.equal(await host.turn(query,false),1);
    assert.deepEqual(reviews.pop(),{lookup:true,leaked:false});
    assert(!chat()&&!(await host.run("fixture.trace")).length);
    assert.equal(await host.turn(query),1);
    assert.deepEqual(reviews.pop(),{lookup:true,leaked:false});
    const thread=api.scope().state,first=thread.messages.at(-1);
    assert.equal(first.info.memoryCount,0);
    assert(!first.initialContext&&!api.contextButton(first));
    assert.equal(actual(first),1);
    assert.equal(first.info.toolCount,1);
    assert.equal(chat().lookupConsent,"reviewed");
    assert(!chat().tools&&!chat().automaticNotes&&!chat().publicReads);
    assert.deepEqual(chat().noteLookup,{owner:thread.id,version:api.service().routeVersion});
    assert(chat().approvedContext.toolScope.noteLookup);
    assert.deepEqual(preview().noteLookup,chat().noteLookup);
    assert.equal(preview().memoryRevision,chat().memoryRevision);
    assert.deepEqual(preview().memories,chat().memories);
    assert(chat().memories.find(n=>n.id===held.id).review);
    assert(chat().memories.find(n=>n.id===legacy.id).lookupExcluded);
    assert(!preview().lookupConsent);
    assert(api.details(first).textContent.includes(t("initialNoteCount")+" · 0"));
    assert(api.details(first).textContent.includes(t("lookupCount")+" · 1"));
    const projection=ctx.VeyTransferUI.projection({thread,notes:[],prefs:api.scope().preferences,labels:api.lexicon.attachment});
    assert(projection.excluded.includes("visibleQuotes"));
    assert(!JSON.stringify([projection.profile,api.markdown(thread)]).includes(countKey));
    assert(!/Hazelwood|234567|Coralwood|lookupConsent|noteLookup/.test(JSON.stringify([thread,
      api.details(first).textContent,projection.profile,await host.run("read",{record:"thread-"+thread.id})])));
    const exportTask=api.shareVisible(thread,"export");
    await decide("cancel",dialog=>assert(dialog.textContent.includes(t("visibleQuotes"))));
    assert(!await exportTask&&!requests.some(q=>q.op==="export"));
    if(platform==="android"){
      const task=button("share",api.turn(first,1)).click();
      await decide("cancel",dialog=>assert(dialog.textContent.includes(t("visibleQuotes"))));
      await task;assert(!requests.some(q=>q.op==="share"));
    }
    assert.equal(await host.turn("Same topic.",false),1,"reviewed once is not a saved grant");
    await saveGrant();
    await feed(["Hazelwood","Hazelwood"]);
    assert.equal(await host.turn("Explain that again."),0);
    assert(chat().automaticNotes&&chat().lookupConsent==="saved"&&!chat().publicReads);
    assert.equal(actual(thread.messages.at(-1)),1,"repeated result counted once");
    await api.freshChat();
    await feed(["Hazelwood"]);
    assert.equal(await host.turn(query),0,"saved grant in a new chat");
    assert(!chat().automaticNotes&&chat().lookupConsent==="saved"&&chat().memories.length===3);
    assert.equal(actual(api.scope().state.messages.at(-1)),1);
    await api.freshChat();
    await feed(["Hazelwood"]);
    const noRecord=["Do not remember this.","不要记住这条消息。","この件は記憶しないでください。"][lang];
    assert.equal(await host.turn(noRecord),0);
    assert(chat().approvedContext.toolScope.noRecord&&chat().noteLookup);
    const privateChat=api.scope().state,redacted=privateChat.messages.at(-1);
    assert(redacted.lookupContext===true&&!actual(redacted)&&!redacted.initialContext);
    assert(!api.details(redacted).textContent.includes(t("lookupCount")));
    const transfer=ctx.VeyTransferUI.projection({thread:privateChat,notes:[],prefs:api.scope().preferences,labels:api.lexicon.attachment});
    assert(transfer.excluded.includes("visibleQuotes")&&!JSON.stringify(transfer.profile).includes("lookupContext"));
    assert(!/Hazelwood|234567|Coralwood|lookupConsent|noteLookup/.test(JSON.stringify(privateChat)));
    await feed(["Coralwood"]);
    assert.equal(await host.turn(query),0);
    assert(!actual(api.scope().state.messages.at(-1)),"legacy dates remain initial-only");
    api.tools();await choose(panel,t,"lookupTool",false);api.closePanel();
    assert((await host.run("read",{record:"prefs"})).disabledChatTools.includes(lookup));
    assert(api.scope().preferences.notes&&!api.scope().preferences.tools);
    assert.deepEqual(await inventory(),[]);
    await host.run("fixture.feed",{feeds:{}});
    assert.equal(await host.turn("Where does Hazelwood leave from?"),0);
    assert(!preview().noteLookup&&!chat().noteLookup&&!chat().lookupConsent);
    assert.equal(api.scope().state.messages.at(-1).initialContext.notes[0].id,plain.id);
    api.tools();await choose(panel,t,"lookupTool",true);api.closePanel();
    assert.deepEqual(await inventory(),[lookup]);
    assert.equal(await host.turn("Use only this message. Name a color."),0);
    assert(!chat().lookupConsent&&!chat().noteLookup&&!chat().memories.length);
    await api.freshChat(true);
    assert.equal(await host.turn(query),1);
    assert(!chat().noteLookup&&!chat().lookupConsent&&!preview().noteLookup);
    assert.deepEqual(await inventory(),[]);
  }finally{await host.close();}
}
async function mixed(launch,platform) {
  const root="https://api.deepseek.com/v1",url=root+"/chat/completions";
  const service={id:"fixture",name:"Selected",baseURL:url,provider:"deepseek",stream:false,
    model:"deepseek-v4-flash",apiKey:"deepseek-fixture-only"};
  const host=await launch(platform,{"data-prefs":{notes:true,confirmEvery:false},"data-memory":[plain]},service);
  const {api,requests,panel,t}=host.app;
  const result=(message,finish_reason)=>({raw:JSON.stringify({choices:[{message,finish_reason}]})});
  const call=(name,query)=>result({role:"assistant",content:"",tool_calls:[{
    id:name,type:"function",function:{name,arguments:JSON.stringify({query})}}]},"tool_calls");
  const done=result({role:"assistant",content:"OK"},"stop");
  const lookupCall=call(lookup,"Hazelwood"),search=call("web_search","library hours");
  const page=root+"/tools/search";
  const entries={raw:JSON.stringify({type:"text",results:[{url:"https://example.com/library",snippet:"Public hours"}]})};
  const feed=calls=>host.run("fixture.feed",{feeds:{[url]:calls,[page]:entries}});
  const question="Find the library hours.";
  try {
    await host.choose();api.memories();await choose(panel,t,"autoNotes",true);api.closePanel();
    await host.run("fixture.declineWeb",{});
    await feed([search,done]);
    assert.equal(await host.turn(question),0);
    const initial=requestOf(requests,"chat");
    assert(initial.noteLookup&&initial.lookupConsent==="saved"&&initial.publicReads&&initial.reviewWebSources);
    assert.deepEqual((await host.run("fixture.trace")).map(r=>r.url),[url,page,url]);
    assert.equal(await host.run("fixture.declinedWeb",{}),0);
    await api.freshChat();
    await feed([lookupCall,search,done]);
    assert.equal(await host.turn(question),0);
    const next=requestOf(requests,"chat");
    assert(next.noteLookup&&next.lookupConsent==="saved"&&next.publicReads&&next.reviewWebSources);
    assert.equal(actual(api.scope().state.messages.at(-1)),1);
    const after=(await host.run("fixture.trace")).slice(3);
    assert.deepEqual(after.map(r=>r.url),[url,url,url],"no separate search recipient after refusal");
    assert.deepEqual(after[0].readerSchema.required,["ref"]);
    assert.deepEqual(after[1].readerSchema.required,["url"]);
    assert.equal(await host.run("fixture.declinedWeb",{}),1);
    await host.run("fixture.feed",{feeds:{}});
    assert.equal(await host.turn("What about Sundays?"),0);
    const follow=requestOf(requests,"chat");
    assert(follow.noteLookup&&follow.lookupConsent==="saved"&&!follow.publicReads&&!follow.reviewWebSources);
  } finally {await host.close();}
}
// Delayed bridge callbacks let these checks interrupt a request while
// holding only a single in-memory profile. No provider or disk is used.
function fixture(platform,lang,mode="saved",items=[plain]) {
  const prefs={notes:true,modelVersion:0,confirmEvery:mode==="strict",tools:false,
    disabledChatTools:["calculate","local_time","mcp"]};
  if(mode==="saved")prefs.noteRoute={id:"local",version:0};
  const app=setup(platform,lang,{prefs,notes:items});
  const {api,ids,requests,store,bridge}=app;
  api.setupInput();
  ids.draft.value=query;
  const current=()=>api.scope().preferences;
  bridge.read=(q,done)=>done(q.withRevision?{revision:0,previous:0,value:current()}:store[q.record]);
  bridge["context.preview"]=(q,done)=>done({source:"local",id:"local",estimated:50,input_budget:16384,
    switched:false,usesNotes:false,reviewNotes:false,toolScope:{mcpId:"",readId:"",searchId:"",
      tools:!!q.tools,capabilityRevision:0,...(q.noteLookup?{noteLookup:true}:{})}});
  bridge.chat=(q,done)=>done({text:"Answer",info:{memoryCount:0,lookupNotes:1}});
  return {...app,chat:()=>requestOf(requests,"chat"),preview:()=>requestOf(requests,"context.preview")};
}
async function interrupt(platform,lang) {
  for(const mode of ["failed","closed"]) {
    const {api,bridge,store,t,panel,chat}=fixture(platform,lang);
    api.tools();
    let writes=0,release;
    bridge.write=(q,done)=>{
      if(!writes++)return done(null,"vault");
      store[q.record]=q.value;done(true);
    };
    await choose(panel,t,"lookupTool",false);
    assert(writes===2&&store.prefs.disabledChatTools.includes(lookup));
    bridge.write=(q,done)=>{
      if(mode==="failed")return done(null,"vault");
      const record=()=>{store[q.record]=q.value;done(true);};
      if(q.value.disabledChatTools.includes(lookup))record();else release=record;
    };
    const setting=choose(panel,t,"lookupTool",true);
    await tick();
    assert(api.scope().preferences.disabledChatTools.includes(lookup));
    api.closePanel();
    if(mode==="closed")release();
    const box=await setting;
    assert(!box.checked&&store.prefs.disabledChatTools.includes(lookup));
    delete bridge.write;
    await api.sendMessage();
    assert(!chat().noteLookup);
  }
  for(const mode of ["failed","cancelled","empty","revoked","unused"]) {
    const {api,bridge,decide,ctx,t,store}=fixture(platform,lang);
    bridge.chat=(_q,done,emit)=>{
      emit("prepared",{memoryCount:0});
      if(mode!=="unused")emit("tool",lookup);
      if(mode!=="empty")emit("delta","Fragment");
      done(null,mode==="revoked"?"memory_revoked":mode==="cancelled"?"cancelled":"network");
    };
    await api.sendMessage();
    const {state:thread,preferences:prefs}=api.scope(),answer=thread.messages.at(-1);
    const protectedText=mode==="failed"||mode==="cancelled";
    assert(answer.failure&&!answer.info&&!answer.initialContext);
    assert.equal(!!answer.lookupContext,protectedText);
    assert.equal(!!store["thread-current"].messages.at(-1).lookupContext,protectedText);
    assert.equal(api.markdown(thread).includes("Fragment"),protectedText||mode==="unused");
    if(protectedText) {
      const project=value=>ctx.VeyTransferUI.projection({thread:value,notes:[],prefs,labels:api.lexicon.attachment});
      assert(project(thread).excluded.includes("transferNoChat"));
      const projection=project({...thread,messages:[
        {role:"user",text:"Earlier"},{role:"assistant",text:"Hello"},...thread.messages]});
      assert(projection.excluded.includes("visibleQuotes")&&!/Fragment|lookupContext/.test(JSON.stringify(projection.profile)));
      const pending=api.shareVisible(thread,"export");
      await decide("cancel",dialog=>assert(dialog.textContent.includes(t("visibleQuotes"))));
      assert(!await pending);
      assert(!api.turn(answer,1).walk().some(e=>e.attrs["aria-label"]===t("diagnostics")));
    }
  }
  for(const mode of ["preference","tool","grant","edit"]) {
    const {api,bridge,ids,t,requests,panel,chat}=fixture(platform,lang);
    let release;
    bridge.chat=(q,done,emit)=>{
      emit("prepared",{memoryCount:0});emit("tool",lookup);
      release=()=>done({text:"Stale text",info:{memoryCount:0,lookupNotes:1}});
    };
    const task=api.sendMessage();await tick();
    assert(chat().noteLookup&&!chat().automaticNotes&&api.scope().running.usesNotes);
    assert.equal(ids.progress.textContent,t("lookupProgress"));
    if(mode==="edit")await api.saveNotes([]);
    else {
      if(mode==="tool")api.tools();else api.memories();
      await choose(panel,t,mode==="tool"?"lookupTool":mode==="grant"?"autoNotes":"notes",false);
      api.closePanel();
    }
    release();await task;
    const answer=api.scope().state.messages.at(-1);
    assert(!answer.text&&!actual(answer)&&answer.failure?.error==="memory_revoked");
    assert.deepEqual(requests.filter(q=>q.op==="cancel").map(q=>q.target),[chat().id]);
  }
  for(const mode of ["hidden","expiry","edit","withdraw","model"]) {
    const {api,bridge,ids,chat,events,document,button,confirm,ctx}=fixture(platform,lang,"reviewed",
        [{...plain,expiresAt:Date.now()+100000}]);
    const pending=api.sendMessage().then(()=>null,error=>error.error);
    await tick();assert(confirm.open);
    if(mode==="hidden") {document.hidden=true;events.visibilitychange();}
    else {
      if(mode==="expiry")require("node:vm").runInContext("Date.now=()=>9100000000000",ctx);
      if(mode==="edit")api.scope().notes[0].text="Newer text";
      if(mode==="model")api.scope().config.revision++;
      if(mode==="withdraw")bridge.read=(_q,reply)=>reply({revision:1,value:{notes:false}});
      await button("send",confirm).click();
    }
    const stopped=await pending;
    assert(mode==="hidden"?!stopped:["memory_revoked","consent"].includes(stopped),mode);
    assert(!confirm.open&&!chat()&&ids.draft.value===query&&!api.scope().state.messages.length,mode);
  }
}
async function projection(platform,lang) {
  for(const mode of ["no-ack","off","unavailable","strict","notes-off","old-date","sensitive"]) {
    const {api,bridge,confirm,chat,preview,decide,t}=fixture(platform,lang,mode==="strict"?"strict":"saved",
      mode==="old-date"?[legacy]:mode==="sensitive"?[held]:[plain]);
    if(mode==="off")api.scope().preferences.disabledChatTools.push(lookup);
    if(mode==="notes-off")api.scope().preferences.notes=false;
    if(mode==="unavailable")api.scope().state.excludedNoteIds=[plain.id];
    if(mode==="no-ack") {
      const native=bridge["context.preview"];
      bridge["context.preview"]=(q,reply)=>native(q,value=>{delete value.toolScope.noteLookup;reply(value);});
    }
    const task=api.sendMessage();
    if(mode==="strict")await decide("send",dialog=>assert(dialog.textContent.includes(t("lookupDisclosure"))));
    await task;
    assert(!confirm.open);
    if(mode==="strict")assert.equal(chat().lookupConsent,"reviewed");
    else {
      assert.equal(!!preview().noteLookup,mode==="no-ack",mode);
      assert(!chat().noteLookup&&!chat().lookupConsent&&!actual(api.scope().state.messages.at(-1)),mode);
    }
  }
  {
    const {api,requests,bridge,decide,chat,t}=fixture(platform,lang);
    const configuration=api.scope().config;
    configuration.services[0].contextWindow=8192;
    configuration.services.push({...configuration.services[0],id:"large",name:"Other",contextWindow:65536});
    api.scope().preferences.routeLonger=true;
    const inspect=bridge["context.preview"];
    bridge["context.preview"]=(q,done)=>inspect(q,result=>done({...result,id:"large",switched:true}));
    const pending=api.sendMessage();
    await decide("send",dialog=>assert(!dialog.textContent.includes(t("lookupDisclosure"))));
    await pending;
    const checks=requests.filter(q=>q.op==="context.preview");
    assert.equal(checks.length,2);assert(checks[0].noteLookup&&!checks[1].noteLookup);
    assert(!chat().noteLookup&&!chat().lookupConsent&&chat().serviceId==="large");
  }
  for(const count of [0,1,64,65,-1,true,3.25,"1",null]){
    const {api,bridge,t,store}=fixture(platform,lang,"saved",
      count===64?Array.from({length:64},(_,i)=>({...plain,id:"r"+i,text:"Title "+i})):[plain]);
    bridge.chat=(_q,done)=>done({text:"Answer",info:{memoryCount:0,lookupNotes:count,query:"HiddenQuery",results:[plain.text]}});
    await api.sendMessage();
    const last=api.scope().state.messages.at(-1);
    const valid=count===1||count===64;
    assert.equal(actual(last),valid?count:undefined);
    assert.equal(api.details(last).textContent.includes(t("lookupCount")),valid);
    assert(!/HiddenQuery|Hazelwood/.test(JSON.stringify(store["thread-current"])));
  }
}
module.exports=async function noteLookup(launch,platform,lang) {
  await real(launch,platform,lang);
  await interrupt(platform,lang);
  await projection(platform,lang);
  if(!lang)await mixed(launch,platform);
};
