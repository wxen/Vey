// SPDX-License-Identifier: MIT
// The production renderer runs against local DOM and native bridge doubles.
"use strict";
const {setup}=require("./context.cjs");
const tick=()=>new Promise(resolve=>setImmediate(resolve));
let checks=0;
const check=(ok,why)=>{++checks;if(!ok)throw Error("Web tools: "+why);};
const model={id:"local",provider:"openai",name:"Assistant",model:"demo",baseURL:"https://model.example/v1"};
const exa={id:"exa",provider:"exa",name:"Lookup",baseURL:"https://api.exa.ai",hasKey:true};
const trial={id:"trial",provider:"tavily",name:"Extract",baseURL:"https://api.tavily.com",keyless:true,hasKey:false};
const paid={...trial,id:"paid",name:"Paid",hasKey:true,keyless:false};
const brave={id:"brave",provider:"brave",name:"Temporary",baseURL:"https://api.search.brave.com",hasKey:true};
const services=[model,exa,paid,trial,brave,{...exa,id:"custom",baseURL:"https://lookup.example"},
  {...paid,id:"no-key",hasKey:false},{...trial,id:"untrusted",baseURL:"https://mirror.example"},
  {...trial,id:"ambiguous",hasKey:true}];
const profile={revision:4,services,proxies:[]};
function start(platform,lang,prefs={},temporary=false) {
  const app=setup(platform,lang,{thread:{temporary},prefs:{tools:false,confirmEvery:true,...prefs}});
  app.api.setConfig(profile);
  return app;
}
function field(app,key) {
  const input=app.panel.walk().find(e=>e.attrs["aria-label"]===app.t(key));
  check(input,"localized "+key+" control");
  return input;
}
async function change(box,value) {
  box[typeof value==="boolean"?"checked":"value"]=value;
  await box.events.change({});
}
const toggle=(app,key)=>app.panel.walk().find(e=>e.kind==="label"&&e.textContent.startsWith(app.t(key))).querySelector("input");
async function settings(platform,lang) {
  const app=start(platform,lang,{modelVersion:0});
  const {api,t,ids,bridge,panel}=app;
  check(api.reason({error:"http",status:429})===t("errorRate")+" 429","HTTP rate limit explanation");
  check(api.reason({error:"http",status:404})===t("errorHttp")+" 404","separate HTTP errors");
  const prefs=()=>api.scope().preferences;
  check(!prefs().searchId&&!prefs().readId&&api.service().id==="local","both web bindings initially off");
  api.selectModel();
  check(!panel.textContent.includes("api.tavily.com")&&!panel.textContent.includes("Lookup"),"web services excluded from model list");
  api.tools();
  const search=field(app,"webSearch"),reader=field(app,"pageRead");
  const values=box=>box.children.map(c=>c.value).join(",");
  check(values(search)===",exa,paid,trial,brave,custom"&&values(reader)===",exa,paid,trial,+direct",
    "each supported service once, with a direct choice only for reading");
  check(search.textContent.includes(t("webTemporary"))&&reader.textContent.includes(t("webTrial"))&&
    panel.textContent.includes(t("webBraveNote"))&&panel.textContent.includes(t("webOptions")),"sensitive route labels");
  const first=api.permissionKey(api.service());
  await change(search,"exa");
  const second=api.permissionKey(api.service());
  await change(reader,"trial");
  check(first!==second&&second!==api.permissionKey(api.service()),"separate text approval scopes");
  check(ids.modes.textContent.includes(t("webSearch"))&&ids.modes.textContent.includes(t("sourceReader")),
    "independent sources are available");
  api.closePanel();
  const summary=ids.modes.querySelector(".source-summary");
  check(summary&&summary.attrs["aria-haspopup"]==="dialog"&&summary.attrs["aria-label"].includes(t("viewSources")),
    "localized inspection action");
  const before=JSON.stringify(prefs()),calls=app.requests.length;
  ids.draft.value="Unsaved draft";
  await summary.click();
  check(panel.classList.contains("chat-tools-overview")&&panel.textContent.includes("api.exa.ai")&&
    panel.textContent.includes("api.tavily.com"),"inspect both available providers");
  check(JSON.stringify(prefs())===before&&app.requests.length===calls&&ids.draft.value==="Unsaved draft",
    "viewing the source summary performs no writes, discovery or submission");
  await app.button("manageTools").click();
  await change(field(app,"pageRead"),"");
  check(!prefs().readId&&prefs().searchId==="exa","explicitly disabling reads preserves search");
  await change(field(app,"pageRead"),"trial");
  await change(field(app,"webSearch"),"brave");
  check(!ids.modes.textContent.includes(t("webSearch"))&&ids.modes.textContent.includes(t("sourceReader")),
    "Brave inactive in a saved conversation");
  api.setConfig({...profile,services:[model,{...trial,keyless:false}]});
  check(!prefs().readId&&!prefs().searchId,"removed or dormant selections cleared");

  api.setConfig(profile);
  api.serviceEditor({provider:"mcp"},api.closePanel);
  const format=field(app,"format"),key=field(app,"api"),url=field(app,"url");
  check(values(format)==="mcp,exa,tavily,brave","connector formats");
  await change(format,"tavily");
  const trialBox=toggle(app,"webTrial");
  check(!trialBox.checked&&!trialBox.disabled&&url.readOnly&&url.value===trial.baseURL&&key.required,
    "official origin and paid mode by default");
  key.value="ONLY_IN_EDITOR";
  await change(trialBox,true);
  check(key.disabled&&!key.value&&!key.required,"opt-in clears typed secret");
  await change(format,"brave");
  check(url.value===brave.baseURL&&!trialBox.checked&&key.required&&!key.disabled,"no trial inheritance");
  await change(format,"tavily");
  check(!trialBox.checked,"returning to Tavily does not enable trial");
  await change(trialBox,true);
  bridge["service.save"]=(q,reply)=>{
    check(q.value.keyless&&!q.value.apiKey&&q.value.baseURL===trial.baseURL,"no secret on trial save");
    reply({...profile,revision:5,services:[model,{...trial,id:q.value.id}]});
  };
  await panel.querySelector("form").events.submit({preventDefault(){}});
  check(!prefs().searchId&&!prefs().readId&&api.scope().config.revision===5,"saving never selects a service");
  api.setConfig(profile);
  api.serviceEditor(paid,api.closePanel);
  const switchTrial=toggle(app,"webTrial");
  check(switchTrial.disabled&&!switchTrial.checked,"saved paid key prevents an accidental trial");
  await change(toggle(app,"clearKey"),true);
  await change(switchTrial,true);
  check(switchTrial.checked&&field(app,"api").disabled,"explicit key removal permits trial");
}
async function approval(platform,lang,temporary) {
  const app=start(platform,lang,{searchId:"brave",readId:"trial"},temporary);
  const {api,t,ids,bridge,decide,store,confirm,requests}=app;
  let pending;
  const reader={...trial,proxyName:"Relay",proxyHost:"proxy.example:443",fallback:true};
  const link="https://example.com/PrivateMarker";
  const query="PrivateMarker \u202e <img>";
  bridge.chat=(q,done,emit)=>{
    check(q.readId==="trial"&&q.searchId===(temporary?"brave":""),"ordinary route eligibility");
    pending={done,emit,id:q.id};
    emit("permission",{challenge:"one",service:"Extract",tool:"page_read",arguments:{url:link},
      web:{service:reader,model}});
  };
  bridge.answer=(q,reply)=>{
    reply(true);
    check(q.target===pending.id,"approval bound to pending call");
    if(q.challenge==="one") {
      check(q.allow,"reader granted once");
      pending.emit("webPartial",true);
      if(temporary)return pending.emit("permission",{challenge:"two",service:"Temporary",tool:"web_search",
        arguments:{query},web:{service:brave,model}});
    } else check(q.challenge==="two"&&!q.allow,"second lookup independently declined");
    pending.done({text:"Completed.",info:{}});
  };
  ids.draft.value="Look this up.";
  const turn=api.sendMessage();
  await decide("send",dialog=>{
    check(dialog.textContent.includes("api.tavily.com")&&dialog.textContent.includes("model.example")&&
      dialog.textContent.includes("api.search.brave.com")===temporary,"actual recipients at send time");
    check(dialog.textContent.includes(t("webPrivacy"))&&dialog.textContent.includes(t("webTrial")),
      "privacy and trial disclosure");
  });
  await decide("allow",dialog=>{
    for(const marker of [link,"api.tavily.com","proxy.example:443","model.example",t("webTrial"),
      t("fallbackNote"),t("webReturn"),t("webReadNote"),t("webPrivacy")])
      check(dialog.textContent.includes(marker),"reader approval includes "+marker);
  });
  if(temporary)await decide("deny",dialog=>{
    check(dialog.textContent.includes("api.search.brave.com")&&dialog.textContent.includes(t("webBraveNote")),
      "GET query disclosure");
    check(!dialog.textContent.includes("\u202e")&&dialog.textContent.includes("\\u202e")&&
      !dialog.querySelector("img"),"untrusted characters stay visible text");
  });
  await turn;
  const state=api.scope().state;
  check(!confirm.open&&!confirm.oncancel&&!confirm.textContent&&requests.filter(q=>q.op==="answer").length===(temporary?2:1),
    "one challenge per tool, prompt cleared");
  check(api.turn(state.messages.at(-1),1).textContent.includes(t("webPartial")),"persistent partial-result notice");
  check(!JSON.stringify(store).includes("PrivateMarker")&&!api.markdown(state).includes("PrivateMarker")&&
    !JSON.stringify(state).includes("PrivateMarker")&&!JSON.stringify(requests).includes("PrivateMarker"),
    "approval payload not repeated in records, exports or bridge commands");
  if(temporary)check(!store["thread-current"]&&!store.index,"temporary thread not persisted");
}
async function interrupted(platform,lang,mode) {
  const {api,bridge,ids,requests,confirm,decide,t}=start(platform,lang,{readId:"trial"});
  let finish;
  bridge.chat=(q,done,emit)=>{
    finish=done;
    emit("permission",{challenge:"one",service:"Extract",tool:"page_read",
      arguments:{url:"https://example.com/PrivateMarker"},web:{service:trial,model}});
  };
  bridge.cancel=(_,reply)=>{reply(true);finish(null,"cancelled");};
  ids.draft.value="Review";
  const turn=api.sendMessage();await decide("send");await tick();
  check(confirm.open&&confirm.textContent.includes("PrivateMarker"),"pending permission");
  check(ids.progress.textContent===t("awaitingWebApproval"),"no page read claimed before permission");
  if(mode==="cancel")await api.stopRunning();
  else if(mode==="timeout")finish(null,"timeout");
  else {
    api.setConfig({...profile,revision:5});
    await decide("allow");
  }
  await turn;await tick();
  check(!confirm.open&&!confirm.oncancel&&!confirm.textContent&&!requests.some(q=>q.op==="answer"),"no stale approval after "+mode);
  check(api.scope().state.messages.at(-1).failure?.error===(mode==="timeout"?"timeout":"cancelled"),"stale operation stopped");
}
async function research(platform,lang,mode) {
  const {api,bridge,ids,t,decide,requests,confirm,panel,store}=start(platform,lang,{readId:"exa",searchId:"trial"});
  const source=mode==="trial"?trial:mode==="paid"?paid:null;
  const query="港".repeat(510)+"🧭末";
  const opening=api.chooseResearch();await decide("yes",dialog=>{
    const count=dialog.querySelector("select");
    count.value="3";count.events.change({});
  });await opening;
  check(!ids.modes.textContent.includes(t("webSearch"))&&!ids.modes.textContent.includes(t("sourceReader")),
    "ordinary connectors hidden");
  bridge.research=(q,reply)=>{
    check(!q.tools,"ordinary web configuration does not activate research tools");
    reply({jobs:q.topics.map((name,i)=>({id:"w"+i,system:"review",messages:[{role:"user",content:name}]})),parallelism:3});
  };
  bridge.merge=(_,reply)=>reply({system:"merge",failed:[],messages:[{role:"user",content:"question"}]});
  const completed={text:"Completed.",info:{}};
  bridge.chat=(q,reply,emit)=>{
    if(!source||q.reviewPosition!==1)return reply(completed);
    bridge.answer=(answer,done)=>{
      check(answer.target===q.id&&answer.allow&&answer.challenge==="query","query approved separately");
      done(true);reply(completed);
    };
    emit("permission",{tool:"web_search",challenge:"query",arguments:{query},web:{service:source,model}});
  };
  ids.draft.value="Research";
  const turn=api.sendMessage();
  await tick();
  const picker=confirm.querySelector("select");
  check(picker?.attrs["aria-label"]===t("researchSource")&&!picker.value&&
    picker.children.map(o=>o.value).join(",")===",exa,paid,trial,custom","eligible research choices, off by default");
  check(!confirm.querySelector("input")&&confirm.textContent.includes(t("researchNoSearch")),"no inherited approval");
  if(mode!=="off") {
    await change(picker,"exa");await change(confirm.querySelector("input"),true);
    await change(picker,source?.id||"trial");
    const box=confirm.querySelector("input"),card=box.parentNode.parentNode;
    check(!box.checked&&card.textContent.includes("https://api.tavily.com")&&
      card.textContent.includes(t(mode==="paid"?"api":"webTrial")),"changed service requires fresh plan approval");
    if(mode!=="unchecked")await change(box,true);
    if(mode==="removed")api.setConfig({...profile,revision:5,services:[model,paid]});
  }
  await decide("send");
  if(mode==="removed") {
    let failure;
    try {await turn;} catch(e){failure=e.error;}
    check(failure==="consent"&&!requests.some(q=>q.op==="chat"),"removed service never substitutes a paid one");
    return;
  }
  if(source)await decide("allow",dialog=>{
    const preview=dialog.querySelector(".web-arguments");
    check(JSON.parse(preview.textContent).query===query&&dialog.textContent.includes(source.baseURL)&&
      dialog.textContent.includes(t(source.keyless?"webTrial":"api")),"complete 512-scalar query and actual recipient");
  });
  await turn;
  const calls=requests.filter(q=>q.op==="chat");
  check(calls.length===4&&calls.slice(0,-1).every(q=>q.researchWorker&&!q.readId&&!q.mcpId&&!q.approvedMainTools&&
    (source?q.approvedResearchSearch===source.id&&q.searchId===source.id:!q.searchId&&!q.approvedResearchSearch)),
    "only authorized reviewers receive a search service");
  const main=calls.at(-1);
  check(!main.approvedResearchSearch&&main.searchId==="trial"&&main.readId==="exa"&&
    main.approvedMainTools.searchId===main.searchId&&main.approvedMainTools.readId===main.readId,
    "main reply uses its own explicitly selected services");
  const state=api.scope().state;
  await api.turn(state.messages.at(-1),1).querySelector(".research-button").click();
  check(panel.textContent.includes("api.tavily.com")===!!source&&!JSON.stringify(store).includes(query)&&
    !JSON.stringify(store).includes("api.tavily.com")&&api.scope().preferences.searchId==="trial"&&
    api.scope().preferences.readId==="exa","session-only indicator and ordinary choices preserved");
}
async function deepSeek(platform,lang,mode) {
  const app=setup(platform,lang,{prefs:{tools:false,confirmEvery:mode==="strict",modelVersion:4}});
  const {api,bridge,t,ids,decide,confirm,requests}=app;
  const selected={...model,provider:"deepseek",baseURL:"https://api.deepseek.com",hasKey:true,routeVersion:4};
  const use=(...services)=>api.setConfig({...profile,services});
  if(mode==="auto") {
    for(const override of [{provider:"openai",model:"deepseek-v4-flash"},{baseURL:"https://api.deepseek.com.other"},
      {baseURL:selected.baseURL+"/proxy"},{baseURL:selected.baseURL+":443"},{hasKey:false},{routeVersion:5},
      {proxyId:"missing"},{localOnly:true},{keyless:true},{disabled:true}]) {
      use({...selected,...override});
      check(!ids.modes.textContent.includes(t("webSearch"))&&!ids.modes.textContent.includes(t("sourceReader")),
        "unavailable or unselected model cannot expose DeepSeek web");
    }
    use(selected,trial);
    check(!ids.modes.textContent.includes(t("webSearch")),"an unselected saved connector wins");
    for(const path of ["","/v1","/chat/completions","/v1/chat/completions"]) {
      use({...selected,baseURL:selected.baseURL+path});
      check(ids.modes.textContent.includes(t("webSearch"))&&ids.modes.textContent.includes(t("sourceReader")),
        "both automatic choices on canonical model paths");
    }
    api.tools();
    const search=field(app,"webSearch"),read=field(app,"pageRead");
    check(search.value==="+deepseek"&&read.value==="+deepseek"&&app.panel.textContent.includes(t("deepSeekWeb")),
      "automatic selection and shared cost disclosure");
    await change(search,"");
    check(!ids.modes.textContent.includes(t("webSearch"))&&ids.modes.textContent.includes(t("sourceReader")),
      "individual search opt-out");
    await change(search,"+deepseek");
    check(!("searchVersion" in api.scope().preferences),"restore automatic choice");
    api.closePanel();
  }
  use(selected);
  const device=mode==="device",workers=mode==="auto"||device;
  if(device) {
    api.tools();
    await change(field(app,"pageRead"),"+direct");
    api.closePanel();
  }
  const opening=api.chooseResearch();await decide("yes",dialog=>{
    const count=dialog.querySelector("select");
    count.value="3";count.events.change({});
  });await opening;
  bridge.research=(q,reply)=>reply({jobs:q.topics.map((name,i)=>({id:"w"+i,system:"review",
    messages:[{role:"user",content:name}]})),parallelism:3});
  bridge["context.preview"]=(q,reply)=>reply({source:q.serviceId,id:q.serviceId,switched:false,estimated:150,input_budget:16384,
    toolScope:{tools:false,web:true,searchId:q.searchId,readId:q.readId,mcpId:""}});
  bridge["web.begin"]=(_,reply)=>reply(71);
  bridge["web.end"]=(_,reply)=>reply(true);
  bridge.chat=(q,reply,emit)=>{
    const result={text:"Done.",info:{}};
    if(q.researchWorker&&q.searchId&&q.reviewPosition<=2) {
      const address="https://example.com/docs/"+q.reviewPosition;
      emit("searchResults",{count:1,sources:[address]});
      result.researchMaterials=[{id:"S"+q.reviewPosition,address,text:"Schedule."}];
    }
    reply(result);
  };
  bridge.merge=(_,reply)=>reply({system:"merge",failed:[],source_ids:["[S1]","[S9]"],
    messages:[{role:"user",content:"question"}]});
  ids.draft.value="Find library hours.";
  const turn=api.sendMessage();
  await tick();
  const picker=confirm.querySelector("select");
  check(picker?.value===(mode==="strict"?"":selected.id)&&!confirm.querySelector("input")&&
    confirm.textContent.includes(t("deepSeekWeb")),"reviewer search uses same approved recipient only for ordinary questions");
  if(mode==="off")await change(picker,"");
  await decide("send");await turn;await tick();
  const calls=requests.filter(q=>q.op==="chat"),begins=requests.filter(q=>q.op==="web.begin");
  check(begins.length===1&&begins[0].workers===workers&&begins[0].search&&begins[0].read===!device&&
    calls.length===4&&calls.every(q=>q.webTurn===71)&&requests.filter(q=>q.op==="web.end"&&q.webTurn===71).length===1,
    "one budget across reviewers and synthesis");
  check(calls.slice(0,3).every(q=>q.researchWorker&&!q.readId&&q.searchId===(workers?selected.id:"")&&
    q.approvedResearchSearch===q.searchId)&&calls[3].searchId===selected.id&&calls[3].readId===(device?"+direct":selected.id),
    "reviewer opt-out preserves main tools, workers never read pages");
  check((calls[3].committedSources||[]).join(",")===(mode==="auto"?"S1":"")&&
    !JSON.stringify(calls[3]).includes("example.com/docs"),"only accepted and merged source labels go to native synthesis");
}
async function chatOverview(platform,lang) {
  const mcp={id:"bridge",provider:"mcp",name:"External\u202e tools",baseURL:"https://bridge.invalid/hidden-path",
    excludedMethods:"PrivateMethod"};
  const {api,t,ids,panel,button,requests}=setup(platform,lang,{prefs:{
    disabledChatTools:["calculate"],searchId:brave.id,readId:trial.id,mcpId:mcp.id,sustainedTokens:65536}});
  const config=(s,connector=mcp)=>api.setConfig({...profile,services:[s,connector,brave,trial]});
  const access=()=>ids.actions.querySelector(".chat-tools");
  const active=()=>ids.actions.querySelector(".sustained-active");
  const checkList=async expected=>{
    const start=requests.length;
    await access().click();
    check(panel.classList.contains("chat-tools-overview")&&!panel.querySelector("input"),"read-only overview");
    check(panel.walk().map(e=>e.attrs["data-tool"]).filter(Boolean).join(",")===expected,"exact usable tool set");
    check(requests.length===start,"no discovery, storage or preflight when opening chat tools");
    check(!panel.textContent.includes("hidden-path")&&!panel.textContent.includes("PrivateMethod")&&
      !panel.textContent.includes("\u202e"),"no raw path, excluded method or directional override");
  };
  config(model);
  check(active()&&active().attrs["aria-label"].includes(t("sustained")),"selected hosted budget");
  await checkList("local_time,page_read");
  const connection=panel.querySelector(".chat-connector");
  check(connection?.textContent.includes(t("selectedMcp"))&&connection.textContent.includes(t("connectorConsent"))&&
    !connection.attrs["data-tool"]&&!panel.textContent.includes(t("connected")),"a selected server does not certify a function");
  check(!panel.textContent.includes(t("webSearch"))&&!panel.textContent.includes(t("chatCalculate"))&&
    panel.textContent.includes("api.tavily.com"),"a saved chat has no temporary-only search");
  await button("manageTools").click();
  await change(toggle({panel,t},"chatMcp"),false);
  api.back();
  check(!panel.querySelector(".chat-connector")&&!panel.textContent.includes("bridge.invalid"),"MCP off hides its server");
  api.closePanel();
  api.scope().state.temporary=true;api.renderControls();
  await checkList("local_time,web_search,page_read");
  check(!panel.querySelector(".chat-connector")&&panel.textContent.includes("api.search.brave.com"),"temporary search available");
  api.closePanel();
  config({...model,localOnly:true,hasKey:true,images:true});
  await checkList("local_time");
  check(!active()&&!ids.modes.textContent.includes(t("sourceReader")),"local chat excludes remote choices and paid indicator");
  api.closePanel();
  await ids.actions.querySelector(".depth").click();
  check(!panel.querySelector(".sustained-control"),"no hosted budget in a local conversation");
  api.closePanel();
  config({...model,routeVersion:4});
  check(!active()&&access(),"a changed route does not inherit paid activation");
  for(const change of [{disabled:true},{enabled:false},{proxyId:"missing"}]) {
    config({...model,...change});
    check(!active()&&!access()&&!ids.modes.textContent.includes(t("sourceReader")),"unusable model has no active tools");
  }
  const attachment=async(s,eligible,image)=>{
    config(s);
    check(!!access()===eligible&&!!active()===eligible,"chat eligibility follows the authenticated origin");
    await button("more",ids.actions).click();
    check(panel.textContent.includes(t("attachImage"))===image,"only usable vision inputs are offered");
    api.closePanel();
  };
  for(const [provider,baseURL] of [["openai","https://api.openai.com/v1"],["openai-responses","https://api.openai.com:443/v1"],
    ["anthropic","https://api.anthropic.com/v1"],["google","https://generativelanguage.googleapis.com/v1beta"],
    ["deepseek","https://api.deepseek.com/v1"]]) {
    const hosted={...model,provider,baseURL,images:true};
    await attachment({...hosted,hasKey:false},false,false);
    await attachment({...hosted,hasKey:true},true,provider!=="deepseek");
    await attachment({...hosted,hasKey:false,baseURL:"https://api.openai.com.custom.invalid/v1"},true,provider!=="deepseek");
  }
  api.scope().platform.speech=false;
  check(!api.turn({role:"assistant",text:"Example"},0).walk().some(e=>e.attrs["aria-label"]===t("speak")),
    "an unavailable system voice is absent");
  config(model);
  api.scope().state.localOnly=true;api.renderControls();
  check(!active()&&!access(),"a local transcript cannot gain a hosted tool budget");
  api.scope().state.localOnly=false;
  api.setConfig({services:[mcp,trial],proxies:[]});
  check(!active()&&!access()&&!ids.modes.textContent.includes(t("sourceReader")),"connectors alone are not a chat model");
  const only=setup(platform,lang,{prefs:{tools:false,mcpId:mcp.id}});
  only.api.setConfig({...profile,services:[model,mcp]});
  await only.ids.actions.querySelector(".chat-tools").click();
  check(only.panel.querySelector(".chat-connector")&&!only.panel.querySelector(".chat-tool-list")&&
    !only.panel.textContent.includes(t("chatToolsNote")),"an MCP-only selection promises no discovered methods");
  only.api.closePanel();
  only.api.setConfig({...profile,services:[model,{...mcp,enabled:false}]});
  check(!only.ids.actions.querySelector(".chat-tools")&&!only.ids.modes.textContent.includes("MCP"),"inactive server hidden");
}
async function modelEditor(platform,lang) {
  const first={...model,provider:"deepseek",baseURL:"https://api.deepseek.com",model:"deepseek-flash",
    hasKey:false,routeVersion:4};
  const second={...model,id:"other",name:"Other",routeVersion:3};
  const cfg=(s,other=second)=>({revision:Math.max(s.routeVersion,other.routeVersion),services:[s,other],proxies:[]});
  const app=setup(platform,lang,{prefs:{modelVersion:4,notes:false,confirmEvery:false}});
  const {api,bridge,t,ids,panel,requests,store}=app;
  const prefs=()=>api.scope().preferences;
  const edit=s=>api.serviceEditor(s,api.closePanel);
  const button=k=>panel.walk().find(e=>e.kind==="button"&&e.textContent===t(k));
  const submit=which=>panel.querySelector("form").events.submit({preventDefault(){},submitter:which&&button(which)});
  const both=()=>ids.modes.textContent.includes(t("webSearch"))&&ids.modes.textContent.includes(t("sourceReader"));
  api.setConfig(cfg(first));
  ids.draft.value="Draft stays local";
  edit(first);
  check(button("saveAndUse")?.type==="submit"&&panel.textContent.includes(t("useModelNote")),
    "existing model can be selected explicitly");
  check(panel.walk().filter(e=>e.type==="submit")[0]===button("save"),"keyboard submit only saves");
  await submit("saveAndUse");
  check(!requests.length&&!both()&&panel.textContent.includes(t("modelUnavailable")),
    "an incomplete official route cannot be activated");
  const active={...first,hasKey:true,routeVersion:5};
  bridge["service.save"]=(_q,reply)=>reply(cfg(active));
  field(app,"api").value="fixture-value";
  await submit();
  check(!both()&&prefs().modelVersion===4&&store.prefs.modelVersion===4,"plain save retains old approval");
  api.tools();
  const choose=panel.walk().find(e=>e.kind==="button"&&e.textContent.startsWith(t("selectAgain")));
  check(choose&&t("selectAgain")!=="selectAgain","tools explain a stale model selection");
  await choose.click();
  check(panel.attrs["aria-label"]===t("model")&&!panel.walk().some(e=>e.classList.contains("sel")),
    "a stale displayed choice does not have a checkmark");
  api.closePanel();edit(second);
  const changed={...second,routeVersion:6};
  bridge["service.save"]=(_q,reply)=>reply(cfg(active,changed));
  await submit("save");
  check(prefs().model===first.id&&prefs().modelVersion===4&&store.prefs.model===first.id,
    "editing another model keeps the choice");
  edit(active);
  const later={...active,routeVersion:7};
  bridge["service.save"]=(_q,reply)=>reply(cfg(later,changed));
  await submit("saveAndUse");
  check(both()&&prefs().model===first.id&&prefs().modelVersion===7&&store.prefs.modelVersion===7&&
    !JSON.stringify(store).includes("fixture-value"),"activation uses the saved version and no credential");
  check(ids.draft.value==="Draft stays local"&&!requests.some(q=>["chat","web.begin","probe","probe.reply"].includes(q.op)),
    "editing never submits the draft or checks a provider");
  for(const entry of [{},exa,trial,{provider:"mcp",id:"tools",baseURL:"https://tool.example"}]) {
    edit(entry);check(!button("saveAndUse"),"only existing models get a second action");
  }
  api.closePanel();api.tools();await change(field(app,"pageRead"),"");
  prefs().confirmEvery=true;
  const updated={...later,routeVersion:8};
  bridge["service.save"]=(_q,reply)=>reply(cfg(updated));
  edit(later);await submit("saveAndUse");
  check(store.prefs.readVersion===0&&store.prefs.confirmEvery===true&&
    ids.modes.textContent.includes(t("webSearch"))&&!ids.modes.textContent.includes(t("sourceReader")),
    "activation preserves strict review and explicit Off");
  api.scope().state.localOnly=true;
  api.renderControls();
  check(!ids.modes.textContent.includes(t("webSearch")),"local conversation still has no network tools");
}
async function interruptedModelEditor(platform,lang) {
  const other={...model,id:"other",routeVersion:6};
  const app=setup(platform,lang,{prefs:{modelVersion:3}});
  const {api,panel,button,bridge,ids,t,requests,store}=app;
  const profile={revision:5,services:[{...model,routeVersion:3},other],proxies:[]};
  api.setConfig(profile);
  const edit=()=>api.serviceEditor(other,api.closePanel);
  const save=()=>panel.querySelector("form").events.submit({preventDefault(){},submitter:button("saveAndUse")});
  const unchanged=()=>api.scope().preferences.model===model.id&&api.scope().preferences.modelVersion===3;
  const next={...profile,revision:6};
  edit();
  bridge["service.save"]=(_q,reply)=>reply(null,"vault");
  await save();
  check(unchanged()&&panel.textContent.includes(t("errorVault"))&&!store.prefs,"failed native save keeps choice");
  bridge["service.save"]=(_q,reply)=>reply(next);
  bridge.write=(_q,reply)=>reply(null,"vault");
  await save();
  check(unchanged()&&panel.textContent.includes(t("errorVault"))&&!store.prefs,"failed selection keeps choice");
  delete bridge.write;
  let finish;
  bridge["service.save"]=(_q,reply)=>{finish=reply;};
  const saving=save();await tick();
  const count=requests.length;
  await save();
  check(count===requests.length&&button("save").disabled&&button("saveAndUse").disabled,"double submit blocked");
  api.closePanel();api.tools();
  const content=panel.textContent;
  finish({...next,revision:7});
  await saving;
  check(unchanged()&&!store.prefs&&panel.textContent===content,"late save leaves replacement panel and selection intact");
  bridge["service.save"]=(_q,reply)=>reply({...next,revision:8});
  bridge.write=(q,reply)=>{
    if(q.value.model===other.id)finish=()=>{store.prefs=q.value;reply(true);};
    else {store.prefs=q.value;reply(true);}
  };
  edit();
  const choosing=save();await tick();
  check(unchanged(),"a pending selection is not visible");
  api.closePanel();api.tools();
  finish();await choosing;
  check(unchanged()&&store.prefs?.model===model.id&&store.prefs.modelVersion===3&&panel.textContent===content&&
    !ids.modes.textContent.includes(t("webSearch")),"dismissal during preference write restores the original selection");
  delete bridge.write;
  bridge["service.save"]=(_q,reply)=>{finish=reply;};
  edit();
  const late=save();await tick();
  api.setConfig({...profile,revision:10,services:[model]});
  finish({...next,revision:9});await late;
  check(unchanged()&&api.scope().config.revision===10&&!api.scope().config.services.some(s=>s.id===other.id)&&
    store.prefs.model===model.id,"older save cannot revive a removed recipient");
}
// Load the production startup path. No service catalog, provider or device is reached.
async function setupReader(platform,lang,stored={},config={services:[],proxies:[]}) {
  const app=setup(platform,lang);
  const {api,bridge,store}=app;
  bridge.ready=(_,reply)=>reply({platform,locale:["en-US","zh-CN","ja-JP"][lang]});
  bridge.config=(_,reply)=>reply(JSON.parse(JSON.stringify(config)));
  Object.assign(store,stored);
  await api.reopen();
  return app;
}
async function deviceSettings(platform,lang) {
  const app=await setupReader(platform,lang);
  const {api,t,ids,store,requests,bridge,panel}=app;
  const showsReader=(view=app)=>!!view.ids.modes.textContent.includes(view.t("sourceReader"));
  const prefs=()=>api.scope().preferences;
  check(!showsReader()&&!store.prefs&&prefs().devicePage==="auto","empty profile has no route or unsolicited write");
  api.serviceEditor({},api.closePanel);
  field(app,"modelId").value=model.model;
  field(app,"url").value=model.baseURL;
  let selected;
  bridge["service.save"]=(q,reply)=>{
    selected={...model,id:q.value.id,routeVersion:6};
    reply({revision:6,services:[selected],proxies:[]});
  };
  await panel.querySelector("form").events.submit({preventDefault(){}});
  check(store.prefs.devicePage==="auto"&&!store.prefs.readId&&!("readVersion"in store.prefs)&&
    store.prefs.model===selected.id&&store.prefs.modelVersion===6,"new service persists automatic reading");
  check(showsReader()&&!ids.modes.textContent.includes(t("webSearch")),"a device reader is not a search service");
  check(api.scope().config.services.length===1&&!JSON.stringify(store).includes("+direct"),
    "the virtual operation never becomes a stored service");
  const directModel={revision:6,services:[selected],proxies:[]};
  const reload=await setupReader(platform,lang,{prefs:store.prefs},directModel);
  check(showsReader(reload),"automatic availability survives restart");
  const before=requests.length;
  ids.draft.value="Draft stays on this device";
  await ids.modes.querySelector(".source-summary").click();
  check(panel.textContent.includes(t("deviceReader"))&&panel.textContent.includes(t("deviceReaderNote"))&&
    panel.walk().filter(e=>e.attrs["data-tool"]==="page_read").length===1,"device reader in ordinary tools");
  check(!panel.textContent.includes("undefined")&&!panel.textContent.includes("+direct")&&before===requests.length,
    "opening a summary has no endpoint, activation or discovery side effect");
  await app.button("manageTools").click();
  const menu=field(app,"pageRead");
  check(menu.value==="+auto"&&menu.children.some(v=>v.value==="+direct")&&
    !field(app,"webSearch").children.some(v=>v.value==="+direct"),"reading choices distinct from search");
  await change(menu,"");
  check(!showsReader()&&!prefs().readId&&prefs().readVersion===0&&!prefs().devicePage,
    "Off suppresses automatic reading");
  check(!showsReader(await setupReader(platform,lang,{prefs:store.prefs},directModel)),"Off remains off across restart");
  await change(menu,"+direct");
  check(showsReader()&&store.prefs.devicePage==="direct"&&store.prefs.readId===""&&store.prefs.readVersion===0,
    "explicit direct mode recorded without service binding");
  check(showsReader(await setupReader(platform,lang,{prefs:store.prefs},directModel)),"explicit direct mode survives restart");
  const noDirect=()=>{
    api.tools();
    const available=field(app,"pageRead").children.some(v=>v.value==="+direct");
    api.closePanel();
    return !showsReader()&&!available;
  };
  api.closePanel();
  for(const edit of [{proxyId:"p"},{fallback:true},{localOnly:true,hasKey:true},{routeVersion:7},
    {baseURL:"https://api.openai.com/v1",hasKey:false},{enabled:false},{disabled:true}]) {
    api.setConfig({...directModel,services:[{...selected,...edit}],proxies:[{id:"p",name:"Relay"}]});
    check(noDirect(),"ineligible model does not expose direct reading");
  }
  api.setConfig(directModel);
  api.scope().state.localOnly=true;api.renderControls();
  check(noDirect(),"no remote tools in device-only conversations");
  api.scope().state.localOnly=false;api.renderControls();
  check(showsReader()&&ids.draft.value==="Draft stays on this device","restored route leaves the draft intact");
  api.tools();
  await change(field(app,"pageRead"),"+auto");
  check(prefs().devicePage==="auto"&&!("readVersion"in prefs()),"automatic mode can be restored");
  api.closePanel();
  for(const connector of [exa,trial,brave,{...exa,hasKey:false}]) {
    api.setConfig({...directModel,services:[selected,connector]});
    check(!showsReader(),"saved provider, even unavailable, prevents implicit direct use");
  }
  api.setConfig({...directModel,services:[selected,trial]});
  api.tools();
  await change(field(app,"pageRead"),trial.id);
  check(prefs().readId===trial.id&&!prefs().devicePage,"hosted selection replaces automatic device preference");
  api.closePanel();api.setConfig(directModel);
  check(!showsReader()&&!prefs().readId&&prefs().readVersion===0,"deleted connector never falls back to direct");
  api.tools();
  const stale=field(app,"pageRead");
  api.closePanel();api.tools();
  await change(stale,"+direct");
  check(!showsReader()&&!prefs().devicePage,"a removed picker cannot activate device access");
  bridge.write=(_,reply)=>reply(null,"vault");
  await change(field(app,"pageRead"),"+direct");
  check(!showsReader()&&!prefs().devicePage&&field(app,"pageRead").value==="","failed direct save leaves no active grant");
  let release;
  bridge.write=(q,reply)=>{
    if(q.value.devicePage)release=()=>{store.prefs=q.value;reply(true);};
    else {store.prefs=q.value;reply(true);}
  };
  const waiting=field(app,"pageRead"),activating=change(waiting,"+direct");
  await tick();
  check(!showsReader()&&waiting.disabled&&typeof release==="function","no premature activation during protected save");
  api.closePanel();release();await activating;
  check(!showsReader()&&!prefs().devicePage&&!store.prefs.devicePage&&store.prefs.readVersion===0,
    "closing the panel during activation restores the old reader on disk");
  api.setConfig({...directModel,services:[selected,trial]});api.tools();
  const hosted=field(app,"pageRead");
  await change(hosted,trial.id);
  bridge.write=(_,reply)=>reply(null,"vault");
  await change(hosted,"+direct");
  check(prefs().readId===trial.id&&hosted.value===trial.id&&store.prefs.readId===trial.id,
    "a failed switch never silently replaces the chosen service");
  api.closePanel();
  for(const saved of [{prefs:{}},{index:{items:[]}},{memory:[]}]) {
    const prior=await setupReader(platform,lang,saved);
    check(!("devicePage"in prior.api.scope().preferences),"stored data cannot be a fresh install");
  }
  const legacy=await setupReader(platform,lang,{},directModel);
  check(!("devicePage"in legacy.api.scope().preferences)&&!showsReader(legacy),
    "an old catalog alone never opts into direct reading");
  await legacy.api.selectModel();
  await legacy.panel.walk().find(e=>e.kind==="button"&&e.textContent.includes(selected.name)).click();
  check(!showsReader(legacy),"selecting a legacy model keeps its old reader scope");
  legacy.api.tools();
  await change(field(legacy,"pageRead"),"+direct");
  check(showsReader(legacy),"manual activation works for legacy profiles");
  const unbound=await setupReader(platform,lang,{prefs:{model:model.id,devicePage:"auto"}},
    {revision:1,services:[model],proxies:[]});
  unbound.api.tools();
  check(!showsReader(unbound)&&unbound.panel.textContent.includes(t("selectAgain"))&&
    !field(unbound,"pageRead").children.some(e=>e.value==="+direct"),
    "a legacy selection missing its saved route version cannot authorize device access");
}
async function deviceTurn(platform,lang,mode) {
  const scoped=mode==="current",switched=mode==="switch",strict=mode==="strict",temporary=mode==="private";
  const custom=mode==="search",deep=mode==="deepseek";
  const primary={...model,provider:deep?"deepseek":"openai",hasKey:true,
    baseURL:deep?"https://api.deepseek.com":"https://model.example/v1",contextWindow:8192};
  const longer={...model,id:"wide",name:"Wider",baseURL:"https://other.example/v1",contextWindow:65536};
  const mcp={id:"ext",name:"External",provider:"mcp",baseURL:"https://server.invalid/v1"};
  const app=setup(platform,lang,{prefs:{notes:mode==="notes",tools:false,confirmEvery:strict,
    devicePage:"direct",readVersion:0,modelVersion:0,searchId:custom?trial.id:"",routeLonger:switched,
    mcpId:mode==="mcp"?mcp.id:""},thread:{temporary,private:mode==="oldPrivate",privateMode:mode==="privateMode"},
    notes:mode==="notes"?[{id:"note",text:"Local test",updated:2,pinned:true,enabled:true}]:[]});
  const {api,ids,bridge,t,confirm,decide,requests,store}=app;
  const endpoint="https://example.com",url=endpoint+"/public/report";
  api.setConfig({...profile,services:[primary,longer,...(custom?[trial]:mode==="mcp"?[mcp]:[])]});
  ids.draft.value=mode==="sensitive"?"Account OTP 123456":scoped?"Use only this message.":"Read "+url;
  const asks=["strict","private","oldPrivate","privateMode","sensitive","mcp","notes","switch"].includes(mode);
  bridge["context.preview"]=(q,done)=>{
    check(q.readId==="+direct"&&q.serviceId===primary.id&&!("devicePage"in q)&&!("readVersion"in q),
      "only a virtual ID enters local preflight");
    done({source:primary.id,id:switched?longer.id:primary.id,switched,estimated:200,input_budget:16384,
      usesNotes:mode==="notes",toolScope:{tools:false,web:!scoped,readId:switched||scoped?"":"+direct",
        searchId:q.searchId,mcpId:q.mcpId,currentOnly:scoped,noMemory:scoped,noRecord:scoped}});
  };
  bridge["web.begin"]=(q,done)=>{
    check(deep&&q.search&&!q.read&&!q.workers,"a device reader does not draw on the paid page allowance");done(7);
  };
  bridge["web.end"]=(_,done)=>done(true);
  let pending;
  bridge.chat=(q,done,emit)=>{
    check(q.readId===(switched||scoped?"":"+direct")&&q.readId===q.approvedContext.toolScope.readId,
      "only the approved reader reaches the model");
    check(q.searchId===(custom?trial.id:deep?primary.id:"")&&!!q.webTurn===deep,
      "reading is independent from the current search service");
    check(q.publicReads===(!asks&&!scoped),"strict, protected, isolated or switched context cannot auto-read");
    if(strict||temporary) {
      pending={id:q.id,done};
      emit("permission",{challenge:"device-read",tool:"page_read",arguments:{url},
        web:{model:primary,service:{name:"example.com",baseURL:endpoint,provider:"device-page",model:"",fallback:false}}});
      return;
    }
    done({text:"Complete.",info:{}});
  };
  bridge.answer=(q,done)=>{
    check(q.target===pending.id&&q.challenge==="device-read"&&!q.allow,
      "decline applies only to the current source challenge");
    done(true);pending.done({text:"Skipped.",info:{}});
  };
  const send=api.sendMessage();
  if(asks)await decide("send",dialog=>{
    check(dialog.textContent.includes(t("deviceReaderNote"))===!switched,"disclose device access only on the selected route");
    check(!dialog.textContent.includes("+direct")&&!dialog.textContent.includes("undefined"),"internal markers stay private");
  });
  if(strict||temporary)await decide("deny",dialog=>{
    for(const label of [t("deviceReader"),t("deviceReaderNote"),url,t("webReturn"),new URL(primary.baseURL).host])
      check(dialog.textContent.includes(label),"direct permission names the website and model");
    check(!dialog.textContent.includes(t("webReadNote"))&&!dialog.textContent.includes("+direct"),
      "no hosted-service notice or virtual ID");
  });
  await send;await tick();
  check(!confirm.open&&requests.filter(q=>q.op==="chat").length===1&&
    requests.filter(q=>q.op==="answer").length===(strict||temporary?1:0),"single dispatch and prompt lifecycle");
  check(!JSON.stringify(store).includes("+direct")&&!JSON.stringify(store).includes("device-page"),
    "a thread contains no built-in reader descriptor");
}
async function trialShortcut(platform,lang) {
  function entry(prefs={},thread={},others=[],change={}) {
    const test=setup(platform,lang,{prefs:{modelVersion:0,confirmEvery:false,...prefs},thread});
    test.api.setConfig({...profile,services:[{...model,...change},...others]});
    test.ids.draft.value="Unsent input";
    test.api.tools();
    return test;
  }
  const visible=host=>host.panel.walk().some(v=>v.kind==="button"&&v.textContent===host.t("startSearchTrial"));
  for(const host of [entry({searchVersion:0}),entry({},{temporary:true}),entry({},{private:true}),
      entry({},{privateMode:true}),entry({},{localOnly:true}),entry({}, {},[trial]),entry({}, {},[paid]),
      entry({}, {},[brave]),entry({}, {},[exa]),entry({modelVersion:-1}),entry({}, {},[],{proxyId:"unavailable"}),
      entry({}, {},[],{fallback:true}),entry({}, {},[],{localOnly:true}),entry({}, {},[],{provider:"deepseek",
        baseURL:"https://api.deepseek.com",hasKey:true})]) {
    check(!visible(host),"never suggest an external service over an existing, private, pinned or unavailable path");
    check(!host.requests.some(q=>q.op==="service.save"),"no provider change on inspection");
  }
  for(const variant of ["auto","off","legacy","stored","failed","closed","interrupted","edited","keyed","stale","overlap","late-off","late-enable"]) {
    const automatic=!["off","legacy","late-enable"].includes(variant);
    const host=entry(automatic?{devicePage:"auto"}:variant==="off"?{readVersion:0}:{});
    const {api,bridge,panel,button,ids,store,requests,t}=host;
    const current=()=>api.scope().preferences;
    check(visible(host)&&panel.textContent.includes(t("trialSetupNote")),
      "keyless trial explains the recipient and independent page choice");
    const start=button("startSearchTrial");
    if(variant==="late-off")await change(field(host,"pageRead"),"");
    if(variant==="late-enable")await change(field(host,"pageRead"),"+direct");
    let finish,writing,id;
    bridge["service.save"]=(q,done)=>{
      const value=q.value;
      id=value.id;
      check(value.baseURL===trial.baseURL&&value.name==="Tavily"&&value.provider==="tavily"&&
         value.keyless===true&&!value.apiKey&&!value.model&&!value.proxyId&&!value.fallback,"fixed account-free endpoint");
      if(variant==="failed"){done(null,"vault");return;}
      finish=()=>done({revision:variant==="stale"?7:5,services:[model,{...value,
         ...(variant==="keyed"?{hasKey:true,keyless:false}:{hasKey:false}),routeVersion:5}],proxies:[]});
    };
    let writes=0;
    bridge.write=(q,done)=>{
      writes++;
      if(variant==="stored"){done(null,"vault");return;}
      const commit=()=>{store[q.record]=q.value;done(true);};
      if(variant==="interrupted"&&writes===1){writing=commit;return;}
      commit();
    };
    const launched=start.click();await tick();
    if(variant!=="failed"){
      check(start.disabled&&!!finish,"action is disabled during native save");
      await start.click();
      if(variant==="closed")api.closePanel();
      if(variant==="edited")api.setConfig({...profile,revision:6,services:[{...model,model:"other",routeVersion:6}]});
      if(variant==="overlap")current().depth="high";
      finish();await tick();
      if(variant==="interrupted"){
        check(!!writing,"preference write deliberately paused");api.closePanel();writing();
      }
    }
    await launched;
    const applied=["auto","off","legacy","late-off","late-enable"].includes(variant);
    check((current().searchId===id)===applied,"only the exact completed trial selection applies: "+variant);
    if(applied) {
      check(current().searchVersion===5&&store.prefs.searchId===id&&field(host,"webSearch").value===id,
        "saved route persists and shows the standard connector");
      check(!visible(host),"no duplicate suggestion");
      const keep=variant==="auto"||variant==="late-enable";
      check(current().readId===""&&(!keep||current().devicePage==="direct")&&
        field(host,"pageRead").value===(keep?"+direct":""),"reader unchanged · "+variant);
      if(variant==="off"||variant==="late-off")
        check(current().readVersion===0&&!current().devicePage,"explicit reader Off survives");
    } else {
      check(!current().searchId&&!store.prefs?.searchId,"no silent grant on cancellation, stale route or failure");
      check(!writes||variant==="stored"||variant==="interrupted","no extra preference writes");
      if(variant==="stored")check(ids.toast.textContent===t("trialIncomplete")&&!visible(host)&&
        field(host,"webSearch").value==="","saved connector and failed selection have a recovery path");
      if(variant==="failed")check(ids.toast.textContent===t("errorVault")&&visible(host)&&!start.disabled,
        "a protected connector save failure remains retryable");
      if(variant==="edited")check(api.service().model==="other","late response cannot replace a newer route");
    }
    check(requests.filter(q=>q.op==="service.save").length===1&&ids.draft.value==="Unsent input",
      "one save and unchanged draft");
    check(!requests.some(q=>["chat","probe","probe.reply","web.begin","answer","mcp"].includes(q.op)),
      "setting up never calls a provider or tool");
  }
}

async function main() {
  for(const platform of ["windows","android"])for(let lang=0;lang<3;lang++) {
    await deviceSettings(platform,lang);
    await trialShortcut(platform,lang);
    for(const mode of ["plain","current","strict","private","oldPrivate","privateMode","sensitive","notes","mcp","switch","search","deepseek"])
      await deviceTurn(platform,lang,mode);
    await modelEditor(platform,lang);
    await interruptedModelEditor(platform,lang);
    await chatOverview(platform,lang);
    await settings(platform,lang);
    for(const mode of ["auto","off","strict","device"])await deepSeek(platform,lang,mode);
    for(const temporary of [true,false])await approval(platform,lang,temporary);
    for(const mode of ["cancel","timeout","revision"])await interrupted(platform,lang,mode);
    for(const mode of ["off","unchecked","paid","trial","removed"])await research(platform,lang,mode);
  }
  console.log(checks+" offline web UI checks passed in both host profiles and all three languages.");
}
const watchdog=setTimeout(()=>{throw Error("Pending simulated permission");},15000);
main().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>clearTimeout(watchdog));
