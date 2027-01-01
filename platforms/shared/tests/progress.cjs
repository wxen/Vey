// SPDX-License-Identifier: MIT
// Exercise the real coordinator and renderer with an in-memory transport.
"use strict";
const assert=require("node:assert/strict");
const {spawnSync}=require("node:child_process");
const {setup}=require("./context.cjs");
const driver=require("./driver-path.cjs")("outbound");
const testProfile={revision:3,proxies:[],services:[
  {id:"local",name:"Fixture",provider:"openai",model:"chat-demo",baseURL:"https://demo.invalid/v1",apiKey:"",stream:false},
  {id:"reader",name:"Fixture",provider:"tavily",keyless:true,baseURL:"https://api.tavily.com"}
]};
const link="https://example.com/library",other="https://example.com/other";
function start(platform,lang,description="native") {
  const app=setup(platform,lang,{prefs:{tools:false,confirmEvery:false,description,searchId:"reader",readId:"reader"}});
  app.api.setConfig(testProfile);
  app.ids.draft.value="Find the library hours.";
  return app;
}
const model=(content,call)=>({to:"model",body:{choices:[{finish_reason:call?"tool_calls":"stop",
  message:{role:"assistant",content,...(call?{tool_calls:[call]}:{})}}]}});
const tool=(id,name,args)=>model("",{type:"function",id,function:{name,arguments:JSON.stringify(args)}});
const search=(query,links)=>[tool(query[0],"web_search",{query}),
  {to:"search",body:{results:links.map(url=>({url,content:"PrivateMarker"}))}}];
const read=url=>[tool("read","page_read",{url}),{to:"read",body:{results:[{url,raw_content:"PrivateMarker"}]}}];
function checkTiming(panel,t,values) {
  assert.equal(panel.textContent.includes(t("replyElapsed")),!!values);
  for(const [i,key] of ["firstModelPrep","firstToolRequest","lastModelPrep","firstReplyText"].entries()) {
    const label=panel.walk().find(e=>e.kind==="span"&&e.textContent===t(key));
    assert.equal(label?.parentNode.querySelector("strong")?.textContent,
      values?.[i]?values[i]+" "+t("seconds"):undefined,key);
  }
}
async function replyLinks(platform,lang) {
  const hidden="https://example.com/hidden";
  const unknown="https://example.com/elsewhere";
  const cited="📝 本文。"+link+"。参照 [overview]("+other+").\n"+
    "[duplicate]("+link+")\n"+unknown+" "+link+"?personal=1 "+other+"#footer\n"+
    "\x60"+hidden+"\x60\n\x60\x60\x60\n"+hidden+"\n\x60\x60\x60";
  for(const mode of ["normal","short","no-tools","spoof","empty","repeated","partial","bounds","mismatch",
                     "no-url","unlisted","extra-invalid","extra-spoof"]) {
    const {api,bridge,ids,store,t,requests,panel}=start(platform,lang);
    const body=mode==="no-url"?"The library is open.":cited;
    const final=model(body),valid=["normal","short","no-url","unlisted"].includes(mode);
    final.body.webLinks=[[0,12,"page"]];
    const more="https://example.com/bookshop";
    const packets=mode==="no-tools"?[final]:[...search("library hours",[other,link,
      mode==="unlisted"?more:"https://example.com/profile/lee"]),...read(link),final];
    if(mode==="short")packets.at(-2).body.results[0].raw_content="PrivateMarker".repeat(1050);
    bridge.chat=(command,done,emit)=>{
      const proc=spawnSync(driver,[],{encoding:"utf8",input:JSON.stringify({testProfile,testWeb:packets,command})+"\n"});
      assert.equal(proc.status,0,proc.stderr);
      const {events,reply}=JSON.parse(proc.stdout);
      assert.equal(reply.value?.text,body,JSON.stringify(reply.error));
      assert.doesNotMatch(JSON.stringify([events,reply.value.info]),/webLinks|PrivateMarker/);
      for(const {event,value} of events)emit(event,value);
      const rows=reply.value.webLinks;
      assert.equal(reply.value.webLinksLimited,mode==="no-tools"||mode==="no-url"?undefined:true);
      if(mode==="no-url") {
        assert.equal(command.reviewWebSources,true);
        assert.equal(rows,undefined);
        assert.deepEqual(reply.value.publicWebResults,[[link,"page"],[other,"search"]]);
      } else if(mode==="no-tools")assert.equal(rows,undefined);
      else {
        if(mode==="unlisted")assert.deepEqual(reply.value.publicWebResults,[[more,"search"]]);
        else assert.equal(reply.value.publicWebResults,undefined);
        if(mode==="extra-invalid")reply.value.publicWebResults=[[more+"?id=1","search"]];
        if(mode==="extra-spoof")reply.value.publicWebResults=[[more,"unmatched"]];
        assert.deepEqual(rows.map(([start,size,kind])=>[Buffer.from(body).subarray(start,start+size).toString(),kind]),
          [[link,mode==="short"?"excerpt":"page"],[other,"search"],[unknown,"unmatched"]]);
        if(mode==="spoof")rows[0][2]="__proto__";
        if(mode==="empty")reply.value.webLinks=[];
        if(mode==="repeated")rows.push(rows[0]);
        if(mode==="partial")reply.value.partial=true;
        if(mode==="bounds")rows[1][0]=99999;
        if(mode==="mismatch")reply.value.webDelivery.pages=0;
      }
      done(reply.value,reply.error);
    };
    await api.sendMessage();
    const thread=api.scope().state,msg=thread.messages.at(-1),row=api.turn(msg,1);
    assert.equal(msg.text,body);
    assert.doesNotMatch(JSON.stringify([store,msg,requests])+api.markdown(thread),/webLinks|PrivateMarker|replyLinkNote|citations/);
    const control=row.querySelector(".reply-links");
    assert.equal(!!control,valid,mode);
    if(!valid)continue;
    const count=mode==="no-url"?2:mode==="unlisted"?4:3;
    assert.equal(control.textContent,t("replySourceList")+" · "+count);
    const before=requests.length;
    await control.click();
    assert.equal(requests.length,before);
    assert(panel.open&&panel.textContent.includes(t("replyLinkNote")));
    assert.notEqual(t("replyLinksLimited"),"replyLinksLimited");
    assert.equal(panel.textContent.includes(t("replyLinksLimited")),mode!=="no-url");
    assert(!JSON.stringify([msg,requests,store]).includes(t("replyLinksLimited")));
    assert.deepEqual(panel.walk().filter(e=>e.kind==="h3").map(e=>e.textContent),
      [t(mode==="short"?"replyExcerpt":"pageReceived"),t("replySearch"),
       ...(mode==="no-url"?[]:[t("replyUnmatched")]),...(mode==="unlisted"?[t("replySearch")]:[])]);
    assert.equal(panel.textContent.includes(t("replyProvidedSources")),mode==="no-url");
    assert.equal(panel.textContent.includes(t("replyOtherSources")),mode==="unlisted");
    assert(!panel.textContent.includes("profile/lee")&&!JSON.stringify([store,msg,requests]).includes(more));
    assert(!panel.textContent.includes(hidden)&&!panel.textContent.includes("personal"));
    panel.close();
    msg.text+=" revised";
    await control.click();
    assert(!panel.open&&!api.turn(msg,1).querySelector(".reply-links"));
    msg.text=body;
    thread.messages.push({role:"user",text:"Next"});
    await control.click();
    assert(!panel.open&&!api.turn(msg,1).querySelector(".reply-links"));
  }
}
async function scenario(platform,lang,mode) {
  const {api,bridge,ids,store,t,requests,button,panel,ctx}=start(platform,lang,mode==="single"?"guided":"native");
  // The non-streaming native fixture includes a keyless search trial.
  let clock=10000;
  ctx.performance={now:()=>clock};
  const packets=[],expected=[];
  const failure=({timeout:"timeout",unavailable:"web_failed"})[mode];
  const found=(query,links)=>{
    packets.push(...search(query,links));
    expected.push([{stage:"searching"},"searchingWeb"],
      [{stage:"results",count:links.length},links.length===0?"searchEmpty":links.length===1?"searchOne":"searchCount"]);
  };
  if(mode==="unoffered")packets.push(tool("denied","calculate",{expression:"PrivateMarker"}));
  else if(mode==="direct")ids.draft.value="Read "+link;
  else if(mode==="partial")found("library hours",[other,link,other+"/a",other+"/b",other+"/c"]);
  else found("library hours",mode==="empty"?[]:mode==="single"?[link]:[other,link]);
  if(mode==="previous")found("opening hours",[other]);
  if(!["empty","unoffered","search-only"].includes(mode)) {
    packets.push(...read(link));
    const count=mode==="direct"||mode==="previous"?0:mode==="single"?1:mode==="partial"?5:2;
    expected.push([{stage:"reading",...(count?{count}:{})},count===0?"readingPage":count===1?"readingResult":"readingOneResult"]);
    if(mode==="timeout")packets[packets.length-1]={to:"read",error:"timeout"};
    if(mode==="unavailable")packets.at(-1).body={results:[],failed_results:[{url:link}]};
    if(mode==="partial")packets.at(-1).body.results[0].raw_content="PrivateMarker".repeat(1000);
    if(!failure)expected.push([{stage:"pageReceived"},"pageReceived"]);
  }
  if(!failure)packets.push(model("Complete."));
  const expectedWeb=mode==="unoffered"||failure?undefined:{
    searches:mode==="previous"?2:["direct","empty"].includes(mode)?0:1,
    pages:["empty","search-only"].includes(mode)?0:1
  };
  bridge.chat=(command,done,emit)=>{
    const proc=spawnSync(driver,[],{encoding:"utf8",input:JSON.stringify({testProfile,testWeb:packets,command})+"\n"});
    assert.equal(proc.status,0,proc.stderr);
    const {events,reply,calls}=JSON.parse(proc.stdout);
    assert.equal(calls,packets.filter(p=>p.to==="model").length);
    assert.deepEqual(reply.value?.webDelivery,expectedWeb);
    assert(!JSON.stringify(events).includes("webDelivery"));
    assert.doesNotMatch(JSON.stringify(events),/https:|library hours|opening hours|PrivateMarker|raw_content/);
    let outcome="";
    for(const {event,value} of events) {
      if(event==="step"&&value==="request")clock=10200;
      if(event==="tool"&&clock<11000)clock=11000;
      if(event==="step"&&value==="continue")clock+=2000;
      if(event==="delta")clock=19100;
      emit(event,value);
      const displayed=ids.progress.textContent;
      if(event==="webStatus") {
        const [status,key]=expected.shift();
        assert.deepEqual(value,status);
        assert.equal(displayed,t(key).replace("{n}",value.count));
        assert.notEqual(displayed,key);
        if(["results","pageReceived"].includes(value.stage))outcome=displayed;
      }
      if(event==="step"&&value==="continue"&&mode!=="unoffered") {
        assert(outcome);
        assert.equal(displayed,outcome+" · "+t("requesting"));
        outcome="";
      }
      if(event==="delta")assert.equal(displayed,"");
      assert.doesNotMatch(displayed,/https:|web_search|page_read|PrivateMarker|raw_content|\{n\}/);
    }
    clock=19200;
    done(reply.value,reply.error);
  };
  await api.sendMessage();
  assert.deepEqual(expected,[]);
  assert.equal(requests.filter(q=>q.op==="chat").length,1);
  const result=api.scope().state.messages.at(-1);
  assert.equal(ids.progress.textContent,"");
  if(failure)assert.equal(result.failure?.error,failure);
  else assert.equal(result.text,"Complete.");
  assert.equal(!!result.webPartial,mode==="partial");
  assert.doesNotMatch(JSON.stringify(store),/webStatus|PrivateMarker|pageReceived|toolActivity|webDelivery|proposed|started/);
  if(failure)return;
  const row=api.turn(result,1),before=requests.length;
  assert(!row.textContent.includes(t("toolCallsStarted")));
  await button("diagnostics",row).click();
  assert.equal(requests.length,before);
  const labels=["toolsInFirstRequest","toolCallsProposed","toolCallsStarted"];
  if(lang===0)assert.deepEqual(labels.map(t),["Tools in the first request","Tool calls proposed","Tool calls started"]);
  assert.doesNotMatch(panel.textContent,/https:|calculate|web_search|page_read|PrivateMarker|raw_content/);
  const starts=packets.filter(p=>p.to!=="model").length;
  checkTiming(panel,t,mode==="partial"?null:["0.2",starts?"1.0":null,starts?(1+2*starts).toFixed(1):"2.2","9.1"]);
  assert.equal(result.info.ms,9200);
  const counts=[2,mode==="unoffered"?1:starts,starts];
  for(const [i,key] of labels.entries()) {
    assert.notEqual(key,t(key));
    const label=panel.walk().find(e=>e.kind==="span"&&e.textContent===t(key));
    assert.equal(label?.parentNode.querySelector("strong")?.textContent,String(counts[i]));
  }
  assert.equal(panel.textContent.includes(t("toolStartNote")),starts>0&&!expectedWeb);
  assert.equal(panel.textContent.includes(t("webDeliveryNote")),!!expectedWeb);
  for(const [key,count] of [["searchesWithResults",expectedWeb?.searches],["readsWithText",expectedWeb?.pages]]) {
    assert.notEqual(t(key),key);
    const label=panel.walk().find(e=>e.kind==="span"&&e.textContent===t(key));
    assert.equal(label?.parentNode.querySelector("strong")?.textContent,expectedWeb?String(count):undefined);
  }
  assert.doesNotMatch(JSON.stringify(requests)+JSON.stringify(result)+api.markdown(api.scope().state),/webDelivery/);
  assert.equal(panel.textContent.includes(t("toolCallNotStarted")),mode==="unoffered");
  assert(!panel.textContent.includes(t("noToolCall"))&&!panel.textContent.includes(t("firstMenuEmpty")));
  if(mode==="unoffered")assert.equal(result.info.calls,0);
  api.closePanel();
  api.scope().preferences.metrics=true;
  const metrics=api.turn(result,1).textContent;
  assert(!metrics.includes(t("toolsInFirstRequest"))&&!metrics.includes(t("toolCallsProposed")));
  assert(metrics.includes(t("toolCallsStarted")+" · "+starts));
  if(mode==="partial")assert(row.textContent.includes(t("webPartial")));
  if(mode==="matched") {
    await api.branch(1);
    await button("diagnostics",api.turn(api.scope().state.messages[1],1)).click();
    assert(!panel.textContent.includes(t("toolCallsStarted")),"branch reuses message objects, never the live counts");
    checkTiming(panel,t,null);
    assert(!panel.textContent.includes(t("webDeliveryNote")));
  }
}
// The parser rejects an entire non-empty list before any tool continuation.
// Replay the approved web turn and chat in a single, socket-free native process.
async function unusableSearch(platform,lang) {
  const service={id:"local",provider:"deepseek",model:"deepseek-v4-flash",name:"Fixture",
    baseURL:"https://api.deepseek.com/v1",routeVersion:1,stream:false};
  const profile={revision:3,proxies:[],services:[{...service,apiKey:"offline-model"}]};
  const search=results=>({to:"search",body:{type:"text",results}});
  const first=tool("one","web_search",{query:"library hours"});
  const good={url:link,snippet:"PrivateMarker"},bad={url:"http://example.com/RejectedMarker",snippet:"RejectedMarker"};
  const rejected=search([bad,{url:other,title:"RejectedMarker"}]);
  // This is a successful search. Its excerpt reaches the model, but the
  // returned address cannot acquire a reference for automatic reading.
  const noRefs=[first,search([{...good,url:link+"?id=PrivateMarker"}]),
    {...tool("read","page_read",{ref:"p1"}),excerpts:1}];
  // These simulated responses contain unexpected body metadata. They can
  // support a Fetch diagnostic but cannot authorize a new model request.
  const rejectedRead=(status,extra={})=>[first,search([good]),tool("read","page_read",{ref:"p1"}),
    {to:"read",status,errorBody:"RejectedMarker",...extra}];
  const cases={
    noRefs,oldRefs:noRefs,malformedRefs:noRefs,stopRefs:noRefs,staleRefs:noRefs,
    fetch404:rejectedRead(404),win404:rejectedRead(404,{transportError:"network"}),
    oldFetch:rejectedRead(404),malformedFetch:rejectedRead(404),stopFetch:rejectedRead(404),
    wrongOrigin:rejectedRead(404,{proxyStatus:200}),failedTLS:rejectedRead(404,{transportError:"tls"}),
    auth:rejectedRead(401),credit:rejectedRead(402),refused:rejectedRead(403),rate:rejectedRead(429),
    search404:[first,{to:"search",status:404}],
    model404:[first,search([good]),{to:"model",status:404,excerpts:1}],
    rejected:[first,rejected],
    row:[first,search([{...good,error:"RejectedMarker"}])],
    later:[first,search([good]),{...tool("two","web_search",{query:"library hours site:example.com"}),excerpts:1},rejected],
    root:[first,{to:"search",body:{...rejected.body,error:"RejectedMarker",failedCount:2}}],
    invalid:[first,{to:"search",stream:"{"}],
    read:[first,search([good]),tool("read","page_read",{ref:"p1"}),{to:"read",body:{content:""}}],
    mixed:[first,search([bad,good]),{...model("Done."),excerpts:1}],
    empty:[first,search([]),{...model("Done."),excerpts:0}]
  };
  for(const mode of [...Object.keys(cases),"missing","malformed","stop"]) {
    const {api,bridge,ids,t,store,requests,button}=setup(platform,lang,
      {prefs:{modelVersion:1,tools:false,confirmEvery:false,notes:false}});
    api.setConfig({...profile,services:[{...service,hasKey:true}]});
    const packets=cases[mode]||cases.rejected,marked=["rejected","row","later"].includes(mode)||!cases[mode];
    const status=packets.at(-1).status, fetchNote=t("deepSeekFetch404");
    const confirmed=["fetch404","win404","oldFetch","malformedFetch","stopFetch"].includes(mode);
    assert.equal(fetchNote,api.lexicon.deepSeekFetch404[lang]);
    assert(fetchNote.includes("DeepSeek Fetch")&&fetchNote.includes("HTTP 404"));
    const note=t("searchUnusable");
    assert(note===api.lexicon.searchUnusable[lang]&&note.includes("HTTPS")&&note!==t("webFailed"));
    let begin,checked=false;
    const native=(command,testWeb=[])=>{
      const input=[...(begin?[{command:begin}]:[]),{command,testWeb}].map(row=>
        JSON.stringify({testProfile:profile,testDeepSeekWeb:true,...row})).join("\n")+"\n";
      const proc=spawnSync(driver,[],{encoding:"utf8",input,timeout:10000});
      assert.equal(proc.status,0,proc.stderr||mode);
      const rows=proc.stdout.trim().split("\n").map(row=>JSON.parse(row));
      if(begin)assert.equal(rows[0].reply.value,command.webTurn);
      return rows.at(-1);
    };
    bridge["context.preview"]=q=>api.receive({data:native(q).reply});
    bridge["web.begin"]=q=>{const {reply}=native(q);begin=q;api.receive({data:reply});};
    bridge["web.end"]=(_,done)=>{begin=null;done(true);};
    bridge.chat=q=>{
      const {reply,events,calls}=native(q,packets);
      assert.equal(calls,packets.filter(p=>p.to==="model").length);
      // Only the terminal opt-in receipt may list this exact public hit.
      // A caller without the review flag retains the URL-free response.
      const {publicWebResults,...rest}=reply.value||{};
      assert.deepEqual(publicWebResults,mode==="mixed"?[[link,"search"]]:undefined);
      const hidden=/PrivateMarker|RejectedMarker|failedCount|https:|library hours/;
      assert.doesNotMatch(JSON.stringify([{...reply,value:rest},events]),hidden);
      if(mode==="mixed") {
        const ordinary=native({...q,reviewWebSources:false},packets);
        assert.doesNotMatch(JSON.stringify([ordinary.reply,ordinary.events]),hidden);
        assert.deepEqual(ordinary.reply.value,rest);
      }
      assert.equal(reply.noPageReferences,packets===noRefs?true:undefined,mode);
      if(packets===noRefs) {
        assert.deepEqual(reply,{id:q.id,ok:false,error:"web_url",status:0,noPageReferences:true});
        assert.doesNotMatch(JSON.stringify(events),/noPageReferences|permission|reading/);
        if(mode==="oldRefs")delete reply.noPageReferences;
        if(mode==="malformedRefs")reply.noPageReferences=1;
        if(mode==="staleRefs")api.scope().config.revision++;
        if(mode==="stopRefs")void api.stopRunning();
      }
      assert.equal(reply.deepSeekFetch404,confirmed?true:undefined,mode);
      if(status) {
        assert.deepEqual(reply,{id:q.id,ok:false,error:"http",status,...(confirmed?{deepSeekFetch404:true}:{})});
        if(mode==="oldFetch")delete reply.deepSeekFetch404;
        if(mode==="malformedFetch")reply.deepSeekFetch404=1;
      }
      assert.equal(reply.searchUnusable,marked?true:undefined,mode);
      if(marked)assert.deepEqual(reply,{id:q.id,ok:false,error:"web_failed",status:0,searchUnusable:true});
      let last;
      for(const event of events) {
        api.receive({data:event});
        if(event.event==="webStatus")last=event.value;
      }
      if(marked) {
        assert.deepEqual(last,{stage:"searchUnusable"});
        assert.equal(ids.progress.textContent,note);
      } else if(mode==="mixed"||mode==="empty")assert.deepEqual(last,{stage:"results",count:mode==="mixed"?1:0});
      else if(mode==="model404"||packets===noRefs)assert.deepEqual(last,{stage:"results",count:1});
      else assert.deepEqual(last,packets.at(-1).to==="read"?{stage:"reading",count:1}:{stage:"searching"});
      if(mode==="missing")delete reply.searchUnusable;
      if(mode==="malformed")reply.searchUnusable=1;
      if(mode==="stop"||mode==="stopFetch")void api.stopRunning();
      checked=true;
      api.receive({data:reply});
    };
    ids.draft.value="Find the library hours.";
    await api.sendMessage();
    assert(checked,mode);
    assert.equal(requests.filter(q=>q.op==="chat").length,1,mode);
    assert.equal(requests.filter(q=>q.op==="web.end").length,1);
    const state=api.scope().state,message=state.messages.at(-1);
    const saved=JSON.stringify([requests,store,state])+api.markdown(state);
    assert(!saved.includes(note));
    assert(!saved.includes(fetchNote)&&!saved.includes("deepSeekFetch404"));
    assert.doesNotMatch(saved,/PrivateMarker|RejectedMarker|searchUnusable|failedCount|publicWebResults|example.com/);
    assert.equal(ids.progress.textContent,"");
    assert.equal(ids.messages.textContent.includes(note),marked&&!!cases[mode],mode);
    const detailed=mode==="fetch404"||mode==="win404";
    assert.equal(ids.messages.textContent.includes(fetchNote),detailed,mode);
    const explanation=t("noPageReferences");
    assert.equal(explanation,api.lexicon.noPageReferences[lang]);
    assert.equal(ids.messages.textContent.includes(explanation),mode==="noRefs",mode);
    assert(!saved.includes(explanation)&&!saved.includes("noPageReferences"));
    if(packets===noRefs) {
      assert.equal(message.failure.error,mode==="stopRefs"?"cancelled":"web_url");
      assert.equal(ids.messages.textContent.includes(api.reason(message.failure)),mode!=="noRefs");
      assert.equal(api.visibleTurns(state.messages).length,0);
      if(mode==="noRefs") {
        api.scope().preferences.confirmEvery=true;
        assert(!api.turn(message,1).textContent.includes(explanation));
        api.scope().preferences.confirmEvery=false;
        message.failure={...message.failure};
        assert(!api.turn(message,1).textContent.includes(explanation));
      }
      continue;
    }
    if(status) {
      assert.equal(message.failure.error,mode==="stopFetch"?"cancelled":"http",mode);
      if(mode!=="stopFetch") {
        assert.equal(message.failure.status,status);
        assert(ids.messages.textContent.includes(String(status)),mode);
      }
      // Neither reloaded history nor a replacement failure inherits the live observation.
      if(detailed) {
        message.failure={...message.failure};
        const rendered=api.turn(message,state.messages.indexOf(message)).textContent;
        assert(!rendered.includes(fetchNote)&&rendered.includes("404"));
      }
    } else if(mode==="mixed"||mode==="empty") {
      assert.equal(message.text,"Done.");
      assert.equal(!!message.webPartial,mode==="mixed");
    } else {
      assert.equal(message.failure.error,mode==="stop"?"cancelled":"web_failed",mode);
      assert.equal(api.visibleTurns(state.messages).length,0);
      if(mode==="later") {
        bridge.chat=(q,done)=>{assert.equal(q.messages.length,1);done({text:"Retried",info:{}});};
        await button("retry",api.turn(message,1)).click();
        assert.equal(requests.filter(q=>q.op==="chat").length,2);
        assert.equal(api.scope().state.messages.at(-1).text,"Retried");
        assert(!ids.messages.textContent.includes(note));
      }
    }
  }
}
async function finalToolResults(platform,lang) {
  const service={id:"local",provider:"deepseek",model:"deepseek-v4-flash",name:"Fixture",
    baseURL:"https://api.deepseek.com/v1",routeVersion:1,stream:false};
  const profile={...testProfile,services:[{...service,apiKey:"offline-model"},testProfile.services[1]]};
  const packets=Array.from({length:5},(_,i)=>tool("calc"+i,"calculate",{expression:(i+1)+"*7"}));
  packets[0].body.usage={prompt_cache_hit_tokens:0};
  packets.push(model("Complete."));
  const native=(command,testWeb=[])=>{
    const input=JSON.stringify({testProfile:profile,testWeb,command})+"\n";
    const proc=spawnSync(driver,[],{encoding:"utf8",input,timeout:10000});
    assert.equal(proc.status,0,proc.stderr);
    return JSON.parse(proc.stdout);
  };
  let receipt;
  for(const test of ["live","missing","malformed","single","noStart","failed","stale","fallback","gateway","cancelled"]) {
    const {api,ctx,ids,bridge,t,requests,button,panel,store}=setup(platform,lang,
      {prefs:{modelVersion:1,confirmEvery:false,notes:false,metrics:true}});
    const selected={...service,hasKey:true};
    if(test==="gateway")selected.baseURL="https://gateway.invalid/v1";
    const visible={...profile,services:[selected,testProfile.services[1]]};
    api.setConfig(visible);
    bridge["context.preview"]=q=>api.receive({data:native(q).reply});
    bridge.chat=(q,done,emit)=>{
      if(test==="live") {
        const {reply,events,calls}=native(q,packets);
        assert.equal(calls,6);
        assert.equal(reply.value.finalToolResults,true);
        assert.doesNotMatch(JSON.stringify(events),/finalToolResults/);
        receipt=reply.value;
      }
      const result=structuredClone(receipt);
      if(test==="missing") {
        delete result.finalToolResults;
        result.info.finalToolResults=true;
        emit("finalToolResults",true);
      }
      if(test==="malformed")result.finalToolResults=1;
      if(test==="single")result.info.rounds=1;
      if(test==="noStart")result.toolActivity.started=0;
      if(test==="failed")result.failure=true;
      if(test==="stale")api.setConfig({...visible,revision:4});
      if(test==="fallback")emit("fallback","fixture");
      if(test==="cancelled")void api.stopRunning();
      done(result);
    };
    ids.draft.value="Calculate the totals.";
    await api.sendMessage();
    const state=api.scope().state,message=state.messages.at(-1),note=t("finalToolResults");
    assert(note===api.lexicon.finalToolResults[lang]&&note!=="finalToolResults");
    assert.equal(requests.filter(q=>q.op==="chat").length,1);
    const row=api.turn(message,1);
    assert(!row.textContent.includes(note));
    if(test==="cancelled") {assert.equal(message.failure.error,"cancelled");assert(!message.info);continue;}
    const before=requests.length;
    await button("diagnostics",row).click();
    assert.equal(requests.length,before);
    assert.equal(panel.textContent.includes(note),test==="live",test);
    if(test!=="live")continue;
    assert(!panel.textContent.includes(t("toolStartNote")));
    assert(panel.textContent.includes("cachedTokens 0")&&panel.textContent.includes(t("noMetrics")));
    assert(!Object.hasOwn(message.info.usage,"cachedTokens"));
    api.closePanel();
    const projection=ctx.VeyTransferUI.projection({thread:state,notes:[],prefs:api.scope().preferences,labels:api.lexicon.attachment});
    await api.shareVisible(state,"export");
    const saved=JSON.stringify([requests,state,store,projection,api.visibleTurns(state.messages)])+api.markdown(state);
    assert(!saved.includes("finalToolResults")&&!saved.includes(note));
    await button("diagnostics",api.turn({...message,importedHistory:true,finalToolResults:true},1)).click();
    assert(!panel.textContent.includes(note));
    api.closePanel();
    await api.branch(1);
    await button("diagnostics",api.turn(api.scope().state.messages[1],1)).click();
    assert(!panel.textContent.includes(note));
    api.closePanel();
    await api.openChat(state.id);
    await button("diagnostics",api.turn(api.scope().state.messages[1],1)).click();
    assert(!panel.textContent.includes(note));
  }
}
async function streamedTiming(platform,lang) {
  const {api,bridge,ids,ctx,button,panel,t}=setup(platform,lang,{prefs:{tools:false,notes:false,confirmEvery:false}});
  const profile={...testProfile,services:[{...testProfile.services[0],stream:true}]};
  api.setConfig(profile);
  const testResponse=[" ","答","案",null].map(content=>"data: "+JSON.stringify({
    choices:[{index:0,delta:content?{content}:{},finish_reason:content?null:"stop"}]})+"\n\n").join("")+"data: [DONE]\n\n";
  let clock=5000;
  ctx.performance={now:()=>clock};
  ids.draft.value="Explain this.";
  bridge.chat=(command,done,emit)=>{
    const proc=spawnSync(driver,[],{encoding:"utf8",input:JSON.stringify({testProfile:profile,testResponse,command})+"\n"});
    assert.equal(proc.status,0,proc.stderr);
    const {events,reply,sent}=JSON.parse(proc.stdout);
    assert(sent.stream);
    assert.doesNotMatch(JSON.stringify([command,sent]),/timing|firstModelPrep|firstReplyText/);
    for(const {event,value} of events) {
      if(event==="step")clock=5030;
      if(event==="delta")clock=5900;
      emit(event,value);
    }
    clock=6100;
    done(reply.value,reply.error);
  };
  await api.sendMessage();
  const reply=api.scope().state.messages.at(-1);
  assert.equal(reply.text," 答案");
  assert.equal(reply.info.ms,1100);
  await button("diagnostics",api.turn(reply,1)).click();
  checkTiming(panel,t,["<0.1",null,null,"0.9"]);
}
async function replyTiming(platform,lang) {
  const first=[100,"step","request"],answer=[1300,"delta","Answer"],plain=[first,answer];
  const empty={offered:2,proposed:0,started:0};
  const run=async({events=plain,result={},thread={},scope={},expected=null,stop=false,error,reads}={})=>{
    const {api,ctx,ids,store,t,requests,button,panel,bridge,decide}=setup(platform,lang,{thread,prefs:{metrics:true}});
    for(const key of ["replyElapsed","firstModelPrep","firstToolRequest","lastModelPrep","firstReplyText"])
      assert(api.lexicon[key][lang]&&t(key)===api.lexicon[key][lang]);
    let clock=0,count=0,frame,emit,finish;
    ctx.performance={now:()=>{count++;return clock;}};
    ctx.requestAnimationFrame=fn=>{frame=fn;return 1;};
    bridge["context.preview"]=(q,done)=>done({id:"local",source:"local",switched:false,input_budget:16384,
      estimated:40,toolScope:{tools:true,searchId:"",readId:"",mcpId:"",...scope}});
    bridge.chat=(_q,done,send)=>{emit=send;finish=done;};
    ids.draft.value="Question";
    const send=api.sendMessage();
    await decide("send",()=>{assert.equal(count,0);clock=40000;});
    await new Promise(resolve=>setImmediate(resolve));
    assert(emit);
    for(const [ms,event,value] of events) {
      clock=40000+ms;
      if(event==="paint"){frame();assert.equal(ids.output.textContent,value);continue;}
      emit(event,value);
      if(event==="permission")await decide("deny");
    }
    if(stop)await api.stopRunning();
    clock=46000;
    finish({text:"Answer",info:{rounds:1},toolActivity:empty,...result},error);
    await send;
    if(reads!==undefined)assert.equal(count,reads,"clock reads stay independent of token and frame count");
    const state=api.scope().state,message=state.messages.at(-1),row=api.turn(message,1);
    assert(!row.textContent.includes(t("replyElapsed")));
    if(stop||error) {
      assert.equal(message.failure?.error,stop?"cancelled":error);
      assert(!message.info);
      return;
    }
    assert.equal(message.info.ms,6000);
    assert(row.textContent.includes("6.0 "+t("seconds")));
    const before=requests.length;
    await button("diagnostics",row).click();
    assert.equal(requests.length,before);
    checkTiming(panel,t,expected);
    if(!expected)return;
    if(events.some(([,event])=>event==="permission")) {
      assert.equal(requests.find(q=>q.op==="answer").allow,false);
      assert(panel.textContent.includes(t("toolCallsStarted")+"0"));
    }
    api.closePanel();
    const copy=JSON.parse(JSON.stringify(message));
    copy.info.timing={request:100,text:1300};
    await button("diagnostics",api.turn(copy,1)).click();
    checkTiming(panel,t,null);
    api.closePanel();
    const projection=ctx.VeyTransferUI.projection({thread:state,notes:[],prefs:api.scope().preferences,labels:api.lexicon.attachment});
    assert.equal(projection.profile.chat.messages[1].text,message.text);
    await api.shareVisible(state,"export");
    assert.doesNotMatch(JSON.stringify([requests,store,state,projection,api.visibleTurns(state.messages)])+api.markdown(state),
      /timing|replyElapsed|firstModelPrep|lastModelPrep|firstToolRequest|firstReplyText|toolActivity|PrivateMarker/);
  };
  await run({expected:["0.1",null,null,"1.3"],reads:4});
  const tail=".".repeat(1000),text="　 答"+tail;
  const declined={text,info:{rounds:2},toolActivity:{offered:2,proposed:1,started:0,unapproved:1}};
  await run({events:[first,[200,"delta",text],[600,"tool","remote"],
      [800,"permission",{service:"Fixture",tool:"Call",challenge:"test",arguments:{}}],
      [2100,"reset",null],[2400,"step","continue"],[2600,"delta","　 "],[3100,"delta","答"],
      [3500,"paint","　 答"],...Array.from(tail,()=>[3600,"delta","."])],
    result:declined,expected:["0.1","0.6","2.4","3.1"],reads:7});
  // A provider pause can resume the same answer without resetting it.
  await run({events:[first,[500,"delta","An"],[800,"step","continue"],[900,"delta","swer"]],
    result:{info:{rounds:2}},expected:["0.1",null,null,"0.5"]});
  for(const thread of [{temporary:true},{private:true},{privateMode:true}])await run({thread,reads:2});
  for(const scope of [{noRecord:true},{noRecord:true,currentOnly:true,noMemory:true,web:false}])await run({scope,reads:2});
  for(const result of [{partial:true},{incomplete:true},{refused:true},{truncated:true},{cancelled:true},
      {complete:false},{failure:{}},{toolActivity:null},{info:{rounds:2}},{text:"Changed"}])await run({result});
  for(const events of [[],[first],[answer],[answer,first],[first,first,answer],[first,[200,"reset",null],answer],
      [first,[200,"tool","PrivateMarker"],answer],[first,[200,"webPartial",true],answer],
      [first,[90,"delta","Answer"]],[first,[7000,"delta","Answer"]],[first,[200,"delta","  "]],
      [first,[NaN,"delta","Answer"]],[first,[200,"step","tools"],answer]])await run({events});
  await run({events:[first,[200,"delta",123]],result:{text:"123"}});
  await run({events:[first,[200,"delta",text],[600,"tool","remote"],[800,"step","continue"]],result:declined});
  await run({stop:true});
  await run({error:"network"});
}
// Synthetic clock. Fire cancelled callbacks deliberately to test late delivery.
async function replyDataWait(platform,lang) {
  for(const mode of ["slow","fast","web","tool","permission","review","stop","reset","next","hidden",
                     "hiddenMore","queued","revoked","malformed","temporary"]) {
    const {api,ctx,ids,t,bridge,requests,store,decide,events}=setup(platform,lang,
      {prefs:{notes:false,tools:false,confirmEvery:false},thread:{temporary:mode==="temporary"}});
    const queue=[],jobs=[];
    ctx.setTimeout=(callback,ms)=>{
      if(ms!==600)return 0;
      queue.push({callback,removed:false});return queue.length;
    };
    ctx.clearTimeout=id=>{if(queue[id-1])queue[id-1].removed=true;};
    bridge["context.preview"]=(q,done)=>done({id:"local",source:"local",switched:false,input_budget:16384,
      estimated:40,toolScope:{tools:false,searchId:"",readId:"",mcpId:""}});
    bridge.chat=(request,reply,emit)=>jobs.push({request,reply,emit});
    const begin=async()=>{
      ids.draft.value="Fixture";
      const sending=api.sendMessage();
      await new Promise(resolve=>setImmediate(resolve));
      if(ids.confirm.open)await decide("send");
      await new Promise(resolve=>setImmediate(resolve));
      const job=jobs.at(-1);job.sending=sending;
      job.emit("step","request");return job;
    };
    const job=await begin(),{emit,reply}=job;
    const runLate=()=>{for(const entry of queue)entry.callback();};
    const hide=value=>{ctx.document.hidden=value;events.visibilitychange();};
    const changes=[],replace=ids.progress.replaceChildren.bind(ids.progress);
    ids.progress.replaceChildren=(...items)=>{replace(...items);changes.push(ids.progress.textContent);};
    assert.equal(ids.progress.textContent,t("requesting"));
    assert.notEqual(t("waitingText"),"waitingText");
    assert.notEqual(t("waitingMore"),"waitingMore");
    emit("responseDataMore",true); // No earlier observation in this round.
    emit("responseData",1);emit("responseData","true");
    assert.equal(queue.length,0);
    if(mode!=="malformed")for(let i=0;i<40;i++)emit("responseData",true);
    assert.equal(queue.length,mode==="temporary"||mode==="malformed"?0:1);
    assert.equal(ids.progress.textContent,t("requesting"));
    if(mode==="hidden"||mode==="hiddenMore")hide(true);
    if(mode==="fast"||mode==="queued") {
      emit("responseDataMore",true);
      assert.equal(ids.progress.textContent,t("requesting"));
    }
    if(mode==="revoked")api.scope().running.revoked=true;
    if(mode==="review")emit("review",true);
    if(mode==="fast")emit("delta","Answer");
    if(mode==="tool")emit("tool","calculate");
    if(mode==="permission"){
      emit("tool","remote");
      emit("permission",{challenge:"test",service:"Fixture",tool:"Call",arguments:{}});
      await decide("deny");
      assert.equal(requests.find(x=>x.op==="answer").allow,false);
    }
    if(mode==="reset"){emit("reset",null);emit("step","continue");}
    if(mode==="web"){
      emit("tool","web_search");emit("webStatus",{stage:"results",count:1});
      emit("reset",null);emit("step","continue");emit("responseData",true);
      assert.equal(queue.length,2);assert(queue[0].removed);
      queue[0].callback();assert.equal(ids.progress.textContent,t("searchOne")+" · "+t("requesting"));
    }
    if(mode==="next"||mode==="stop")await api.stopRunning();
    runLate();
    if(mode==="slow") {
      assert.equal(ids.progress.textContent,t("waitingText"));
      const area=ids.stream;
      Object.assign(area,{clientHeight:300,scrollHeight:1200,scrollTop:140,getBoundingClientRect:()=>({top:0})});
      for(const row of ids.messages.children)row.getBoundingClientRect=()=>({top:-40,bottom:80});
    }
    if(mode==="web")assert.equal(ids.progress.textContent,t("searchOne")+" · "+t("waitingText"));
    if(mode==="queued")assert.deepEqual(changes,[t("waitingMore")]);
    if(mode==="hidden"){
      assert.deepEqual(changes,[]);
      hide(false);
      assert.deepEqual(changes,[t("waitingText")]);
    }
    const before=ids.progress.textContent;
    emit("responseDataMore",1);emit("responseDataMore","true");
    assert.equal(ids.progress.textContent,before);
    for(let i=0;i<40;i++)emit("responseDataMore",true);
    if(mode==="hiddenMore")assert.deepEqual(changes,[]);
    hide(false);
    if(["slow","web","hidden","hiddenMore","queued"].includes(mode)) {
      const prefix=mode==="web"?t("searchOne")+" · ":"";
      assert.equal(ids.progress.textContent,prefix+t("waitingMore"));
      if(mode==="hiddenMore")assert.deepEqual(changes,[t("waitingMore")]);
      if(mode==="slow"){assert.equal(ids.stream.scrollTop,140);ids.stream.clientHeight=0;}
    } else assert.equal(ids.progress.textContent,before);
    const count=changes.length;
    hide(true);hide(false);runLate();
    assert.equal(changes.length,count);
    if(mode==="fast")assert.equal(ids.progress.textContent,"");
    if(mode==="tool")assert.equal(ids.progress.textContent,t("calculator"));
    if(mode==="reset")assert.equal(ids.progress.textContent,t("continuing"));
    if(mode==="permission")assert.equal(ids.progress.textContent,t("tools"));
    if(["temporary","review","revoked","malformed"].includes(mode))assert.equal(ids.progress.textContent,t("requesting"));
    if(mode==="next"||mode==="stop"){
      assert.equal(ids.progress.textContent,t("stopped"));
      reply(null,"cancelled");
    } else {
      if(mode!=="fast")emit("delta","Answer");
      emit("responseDataMore",true);hide(true);hide(false);
      assert.equal(ids.progress.textContent,"");
      reply({text:"Answer",info:{rounds:1}});
    }
    await job.sending;
    if(mode==="next"){
      const current=await begin();
      emit("responseData",true);emit("responseDataMore",true);emit("delta","STALE");runLate();
      assert.equal(ids.progress.textContent,t("requesting"));
      assert.equal(ids.output.textContent,"");
      current.reply({text:"New",info:{rounds:1}});await current.sending;
    }
    runLate();
    assert.equal(requests.filter(q=>q.op==="chat").length,mode==="next"?2:1);
    assert.equal(ids.progress.textContent,"");assert(ids.partial.hidden);
    const state=api.scope().state;
    const persisted=JSON.stringify([state,store,requests,api.visibleTurns(state.messages)])+api.markdown(state);
    assert(!persisted.includes(t("waitingText"))&&!persisted.includes(t("waitingMore"))&&
      !/textWait|responseData|waitingText|waitingMore|STALE/.test(persisted));
  }
}

async function missingApproval(platform,lang) {
  for(const [count,started,expected,offered=2] of [[1,0,true],[1,1,true],[2,0,true],[2,1,false],[3,0,false],
      [0,0,false],[-1,0,false],[1.5,0,false],["1",0,false],[true,0,false],[null,1,false],[2,0,false,0]]) {
    const {api,t,store,bridge,button,panel,requests}=start(platform,lang);
    bridge.chat=(_q,done)=>done({text:"Not approved.",info:{unapproved:8},
      toolActivity:{offered,proposed:2,started,unapproved:count}});
    await api.sendMessage();
    const active=api.scope().state;
    const row=api.turn(active.messages.at(-1),1);
    const line=t("callsWithoutApproval");
    assert.notEqual(line,"callsWithoutApproval");
    assert(!row.textContent.includes(line));
    await button("diagnostics",row).click();
    assert.equal(panel.textContent.includes(line),expected);
    if(expected)assert(panel.textContent.includes(line+count));
    assert.equal(panel.textContent.includes(t("toolCallNotStarted")),started===0&&(!expected||count!==2));
    assert(!api.markdown(active).includes(line));
    assert.doesNotMatch(JSON.stringify({store,requests,active}),/unapproved|callsWithoutApproval/);
  }
}
async function textIsNotACall(platform,lang) {
  const {api,t,bridge,button,panel,requests,store,ids}=start(platform,lang);
  const text='web_search\n{"query":"library hours"}';
  bridge.chat=(command,done,emit)=>{
    const proc=spawnSync(driver,[],{encoding:"utf8",input:JSON.stringify({
      testProfile,testWeb:[model(text)],command})+"\n"});
    assert.equal(proc.status,0,proc.stderr);
    const {events,reply,calls}=JSON.parse(proc.stdout);
    assert.equal(calls,1);
    assert(!events.some(x=>["tool","permission","webStatus"].includes(x.event)));
    assert.deepEqual(reply.value.toolActivity,{offered:2,proposed:0,started:0});
    for(const event of events)emit(event.event,event.value);
    done(reply.value,reply.error);
  };
  await api.sendMessage();
  const state=api.scope().state;
  const answer=state.messages.at(-1);
  assert.equal(answer.text,text);
  const row=api.turn(answer,1);
  const before=requests.length;
  await button("diagnostics",row).click();
  assert.equal(requests.length,before);
  assert(panel.textContent.includes(t("noToolCall")));
  assert(!panel.textContent.includes(t("firstMenuEmpty")));
  assert(!panel.textContent.includes(t("toolCallNotStarted")));
  assert(!panel.textContent.includes(text));
  assert(!row.textContent.includes(t("noToolCall")));
  assert(!JSON.stringify(store).includes(t("noToolCall")));
  assert(!api.markdown(state).includes(t("noToolCall")));
  api.closePanel();
  // Exercise a zero menu and an unavailable receipt separately.
  for(const empty of [true,false]) {
    bridge.chat=(_q,done)=>done({text,info:{},...(empty?{toolActivity:{offered:0,proposed:0,started:0}}:{})});
    ids.draft.value="One more";
    await api.sendMessage();
    const current=api.scope().state.messages;
    await button("diagnostics",api.turn(current.at(-1),current.length-1)).click();
    assert.equal(panel.textContent.includes(t("firstMenuEmpty")),empty);
    assert(!panel.textContent.includes(t("noToolCall"))&&!panel.textContent.includes(t("toolCallNotStarted")));
    api.closePanel();
  }
}
async function readFailure(platform,lang) {
  for(const mode of ["dns","http","recovered","no-counts","incomplete"]) {
    const {api,t,ids,store,bridge,button,panel}=setup(platform,lang,
      {prefs:{devicePage:"direct",readVersion:0,modelVersion:0,confirmEvery:false,notes:false}});
    const scope={tools:true,mcpId:"",searchId:"",readId:"+direct",web:true,capabilityRevision:1};
    bridge["context.preview"]=(q,done)=>{
      assert.equal(q.readId,"+direct");
      done({id:"local",source:"local",switched:false,offset:0,needs_compaction:false,
        input_budget:16384,estimated:40,toolScope:scope});
    };
    const message=mode==="http"?t("pageHTTP")+" · HTTP 429":t("pageDNS");
    bridge.chat=(q,done,emit)=>{
      assert.equal(q.readId,"+direct");
      emit("webStatus",{stage:"pageSkipped",reason:mode==="http"?"page_http":"page_dns",
        status:mode==="http"?429:"PrivateMarker",url:"PrivateMarker"});
      assert.equal(ids.progress.textContent,message);
      if(mode==="recovered")emit("webStatus",{stage:"pageReceived"});
      emit("delta","Done.");
      done({text:"Done.",info:{depth:"medium"},incomplete:mode==="incomplete",
        webDelivery:{searches:0,pages:mode==="recovered"?1:0},
        toolActivity:mode==="no-counts"?undefined:{offered:3,proposed:1,started:1}});
    };
    ids.draft.value="Read "+link;
    await api.sendMessage();
    const state=api.scope().state,result=state.messages.at(-1);
    assert.equal(result.text,"Done.");
    const row=api.turn(result,1),keep=mode==="http"||mode==="dns";
    assert.equal(row.textContent.includes(message),keep);
    await button("diagnostics",row).click();
    assert.equal(panel.textContent.includes(message),keep);
    assert.equal(panel.textContent.includes(t("webDeliveryNote")),!["no-counts","incomplete"].includes(mode));
    assert(!panel.textContent.includes("PrivateMarker"));
    assert.equal(ids.progress.textContent,"");
    api.closePanel();
    assert(!JSON.stringify([store,state]).includes(message));
    assert.doesNotMatch(JSON.stringify([store,state])+api.markdown(state),/page_(?:dns|http)|PrivateMarker|pageIssue/);
    if(keep) {
      await api.freshChat();
      assert(!api.turn(result,1).textContent.includes(message));
    }
  }
}

async function ambiguousReceipt(platform,lang) {
  // Only the native envelope for the approved web tools contributes.
  for(const webDelivery of [null,{}, {searches:1}, {searches:0,pages:-1},{searches:"1",pages:0},
     {searches:0.5,pages:0},{searches:1,pages:1},{searches:0,pages:1}]) {
    const {api,t,ids,store,bridge,button,panel}=setup(platform,lang,
      {prefs:{modelVersion:0,searchId:"reader",searchVersion:0,readId:"",readVersion:0,confirmEvery:false,notes:false}});
    api.setConfig(testProfile);
    bridge.chat=(q,done)=>{
      assert.equal(q.searchId,"reader");
      assert.equal(q.readId,"");
      done({text:"No web results.",info:{depth:"low",webDelivery:{searches:1,pages:0}},
        webDelivery,toolActivity:{offered:3,proposed:1,started:1}});
    };
    ids.draft.value="Find opening hours.";
    await api.sendMessage();
    const last=api.scope().state.messages.at(-1);
    assert.equal(last.text,"No web results.");
    await button("diagnostics",api.turn(last,1)).click();
    assert(!panel.textContent.includes(t("webDeliveryNote")));
    assert(!panel.textContent.includes(t("searchesWithResults")));
    assert(panel.textContent.includes(t("toolStartNote")));
    assert(!JSON.stringify([store,last]).includes("webDelivery"));
    api.closePanel();
  }
}
async function excerptFrame(platform,lang) {
  // A foreign search connector cannot earn a DeepSeek-specific receipt.
  {
    const {api,bridge,ids,t,store}=start(platform,lang);
    const line=t("hostedReadFetch404");
    bridge.chat=(_q,reply,emit)=>{
      emit("webStatus",{stage:"pageSkipped",reason:"reader_deepseek_404"});
      emit("delta","First");
      assert(!ids.progress.textContent.includes(line));
      reply({text:"First",info:{depth:"medium"},webDelivery:{searches:1,pages:0},
        hostedReadIssue:"reader_deepseek_404",toolActivity:{offered:2,proposed:2,started:2}});
    };
    await api.sendMessage();
    const reply=api.scope().state.messages.at(-1);
    assert(!api.turn(reply,1).textContent.includes(line));
    assert.doesNotMatch(JSON.stringify([store,reply]),/searchExcerptsOnly|reader_deepseek_404/);
  }
  for(const reason of ["reader_dns","reader_timeout"]) {
    const {api,ctx,bridge,ids,t,store}=start(platform,lang);
    let frame,emit,done;
    ctx.requestAnimationFrame=callback=>{frame=callback;return 1;};
    bridge.chat=(_q,reply,update)=>{done=reply;emit=update;};
    const send=api.sendMessage();
    await new Promise(resolve=>setImmediate(resolve));
    const line=t(reason==="reader_dns"?"hostedReadDNS":"hostedReadTimeout");
    emit("webStatus",{stage:"pageSkipped",reason,url:"PrivateMarker"});
    emit("step","continue");
    assert.equal(ids.progress.textContent,line+" · "+t("requesting"));
    emit("delta"," ");
    assert(!ids.progress.classList.contains("excerpt"));
    emit("delta","First");
    assert.equal(ids.progress.textContent,line);
    assert(ids.progress.classList.contains("excerpt"));
    emit("delta"," frame");
    frame();
    assert.equal(ids.output.textContent," First frame");
    assert.equal(ids.progress.textContent,line);
    // A status event alone cannot mark a completed row.
    done({text:"First frame",info:{depth:"medium"},webDelivery:{searches:1,pages:0},
      toolActivity:{offered:2,proposed:2,started:2}});
    await send;
    assert.equal(ids.progress.textContent,"");
    assert(!ids.progress.classList.contains("excerpt"));
    const reply=api.scope().state.messages.at(-1);
    assert(!api.turn(reply,1).textContent.includes(line));
    assert.doesNotMatch(JSON.stringify([store,reply]),/searchExcerptsOnly|reader_dns|reader_timeout|PrivateMarker/);
  }
}
async function pendingFrame(platform,lang) {
  const {api,ctx,bridge,ids,t}=start(platform,lang);
  let frame,emit,done;
  ctx.requestAnimationFrame=callback=>{frame=callback;return 1;};
  bridge.chat=(_q,reply,update)=>{done=reply;emit=update;};
  ids.draft.value="Find library hours";
  const send=api.sendMessage();
  await new Promise(resolve=>setImmediate(resolve));
  emit("step","request");
  emit("tool","page_read");
  assert(!ids.progress.textContent.includes(t("readingPage")));
  emit("webStatus",{stage:"pageSkipped"});
  emit("step","continue");
  assert.equal(ids.progress.textContent,t("pageSkipped")+" · "+t("requesting"));
  for(const [reason,key] of Object.entries({page_destination:"pageDestination",page_type:"pageType",
    page_source:"pageSource",page_unreadable:"pageUnreadable",page_limit:"pageLimit",page_dns:"pageDNS",
    page_network:"pageNetwork",page_http:"pageHTTP",page_tls:"pageTLS",page_timeout:"pageTimeout"})) {
    emit("webStatus",{stage:"pageSkipped",reason});
    assert.equal(ids.progress.textContent,t(key));
    assert.equal(api.reason({error:reason}),t(key));
    assert.notEqual(t(key),key);
    emit("step","continue");
    assert.equal(ids.progress.textContent,t(key)+" · "+t("requesting"));
  }
  for(const status of [429,302,0,-1,200,"PrivateMarker",999,500.5]) {
    emit("webStatus",{stage:"pageSkipped",reason:"page_http",status});
    const suffix=status===429||status===302?" · HTTP "+status:"";
    assert.equal(ids.progress.textContent,t("pageHTTP")+suffix);
  }
  for(const reason of ["constructor","PrivateMarker","toString",false]) {
    emit("webStatus",{stage:"pageSkipped",reason});
    assert.equal(ids.progress.textContent,t("pageSkipped"));
  }
  emit("tool","PrivateMarker");
  assert.equal(ids.progress.textContent,t("tools"));
  emit("delta"," 　");
  assert.equal(ids.progress.textContent,t("tools"),"blank deltas keep the public status");
  emit("delta","Partial");
  assert.equal(ids.progress.textContent,"");
  emit("webStatus",{stage:"reading"});
  frame();
  assert.equal(ids.output.textContent," 　Partial");
  for(const count of [-1,6,1.5,"PrivateMarker"])emit("webStatus",{stage:"results",count});
  emit("webStatus",{stage:"PrivateMarker"});
  assert.equal(ids.progress.textContent,t("readingPage"));
  emit("reset",null);
  assert.equal(ids.output.textContent,"");
  emit("delta","Visible partial");
  await api.stopRunning();
  frame();
  emit("webStatus",{stage:"pageReceived"});
  assert.equal(ids.progress.textContent,t("stopped"));
  done(null,"cancelled");
  await send;
  const result=api.scope().state.messages.at(-1);
  assert.equal(result.failure.error,"cancelled");
  assert.equal(result.text,"Visible partial");
  assert.equal(ids.progress.textContent,"");
}
async function longOutput(platform,lang) {
  const {api,ctx,bridge,ids}=start(platform,lang);
  let emit,done;
  const frames=[];
  ctx.requestAnimationFrame=cb=>{frames.push(cb);return frames.length;};
  bridge.chat=(_q,reply,update)=>{done=reply;emit=update;};
  const sending=api.sendMessage();
  await new Promise(resolve=>setImmediate(resolve));
  frames.length=0;
  const output=ids.output;
  let submitted=0,replaced=0;
  const makeText=data=>({nodeType:3,data,parentNode:output,get length(){return this.data.length;},
    appendData(text){submitted+=text.length;this.data+=text;}});
  output.append=(...parts)=>{for(const p of parts){
    if(typeof p==="string"){submitted+=p.length;output.children.push(makeText(p));}
    else output.children.push(p);
  }};
  // A tiny Text-node test double counts only code units sent to the DOM.
  // Browsers can still do additional work for layout and text shaping.
  Object.defineProperties(output,{
    firstChild:{get(){return this.children[0]??null;}},
    lastChild:{get(){return this.children.at(-1)??null;}},
    childNodes:{get(){return this.children;}},
    textContent:{get(){return this.children.map(p=>p.data).join("");},set(data){
      submitted+=data.length;
      if(!data){this.replaceChildren();return;}
      replaced++;
      this.replaceChildren(makeText(data));
    }}
  });
  const paint=()=>{
    assert.equal(frames.length,1);
    frames.shift()();
  };
  const fragment="海辺的 café 🪁 <em>文字</em> & ".padEnd(64,"·");
  const count=1024;
  for(let i=0;i<count;i++) {
    emit("delta",fragment.slice(0,5));
    emit("delta",fragment.slice(5));
    paint();
  }
  assert.equal(output.textContent,fragment.repeat(count));
  assert.equal(submitted,count*fragment.length,"streaming must not resend earlier text to the DOM");
  assert.equal(replaced,1,"one initial assignment");
  assert.equal(output.childNodes.length,64,"bounded text runs");
  const old=output.firstChild;
  for(const [left,right]of [["e","\u0301"],["\r","\n"],["👩‍","🔬"],["👩","🏽"],["🇯","🇵"],["\ud83e","\ude81"]]){
    emit("reset",null);
    emit("delta","簡".repeat(1024)+left);
    paint();
    emit("delta",right);
    paint();
    assert.equal(output.childNodes.length,1,"adjacent fragments form one grapheme");
    emit("delta","追加の文字");
    paint();
    assert.equal(output.textContent,"簡".repeat(1024)+left+right+"追加の文字");
    assert.equal(output.childNodes.length,2);
  }
  const hasIntl=Object.hasOwn(ctx,"Intl"),savedIntl=ctx.Intl;
  try {
    // Older web views have no segmenter. Preserve every code unit and
    // prefer a longer run when a boundary is uncertain.
    ctx.Intl={};
    emit("reset",null);
    emit("delta","文".repeat(1024)+"e");paint();
    emit("delta","\u0301 ");paint();
    assert.equal(output.childNodes.length,1);
    emit("delta","追記");paint();
    assert.equal(output.childNodes.length,2);
    assert.equal(output.textContent,"文".repeat(1024)+"e\u0301 追記");
  } finally {
    if(hasIntl)ctx.Intl=savedIntl;
    else delete ctx.Intl;
  }
  emit("delta","Old tool draft");
  emit("reset",null);
  emit("delta","After tool");
  paint();
  assert.equal(output.textContent,"After tool");
  assert.equal(old.data,fragment.repeat(16));
  // Replacing a node between scheduled frames must not append to it, even
  // when the new node has the same length.
  const detached=output.firstChild;
  output.textContent="x".repeat(detached.length);
  emit("delta"," · 追加");
  paint();
  assert.equal(detached.data,"After tool");
  assert.equal(output.textContent,"After tool · 追加");
  emit("delta"," end");
  await api.stopRunning();
  paint();
  assert.equal(output.textContent,"After tool · 追加");
  done(null,"cancelled");
  await sending;
  assert.equal(api.scope().state.messages.at(-1).text,"After tool · 追加 end");
  assert.equal(output.textContent,"");
}
async function checkSavedRoute(platform,lang) {
  const {api,panel,bridge,button,t}=setup(platform,lang);
  const model=api.service();
  api.serviceEditor(model);
  const field=type=>panel.walk().find(node=>node.type===type);
  const url=field("url"),key=field("password"),probe=()=>button("verify").click();
  let calls=0;
  bridge.probe=(_,done)=>{calls++;done({models:[]});};
  url.value="https://edited.invalid/v1";await probe();
  assert.equal(calls,0);assert(panel.textContent.includes(t("saveBeforeCheck")));
  url.value=model.baseURL;key.value="replacement";await probe();
  assert.equal(calls,0);
  key.value="";await probe();
  assert.equal(calls,1);assert(panel.textContent.includes(t("modelListEmpty")));
  let delayed;
  bridge.probe=(_,done)=>{delayed=done;};
  const pending=probe();
  await new Promise(resolve=>setImmediate(resolve));
  url.value="https://changed.invalid/v1";delayed({models:["stale-item"]});await pending;
  assert(!panel.textContent.includes("stale-item")&&panel.textContent.includes(t("saveBeforeCheck")));
  url.value=model.baseURL;
  bridge.probe=q=>api.receive({data:{id:q.id,ok:false,error:"http",status:404}});
  await probe();
  assert(panel.textContent.includes(t("modelListUnavailable"))&&panel.textContent.includes("404"));
}
async function checkReplyWire(platform,lang) {
  const app=start(platform,lang);
  const {api,ids,bridge,panel,button,t,store}=app;
  const original=JSON.stringify([store,ids.draft.value,api.scope().state,api.scope().preferences]);
  let calls=0,packet;
  bridge["probe.reply"]=(command,done)=>{
    const input=JSON.stringify({testProfile,testResponse:packet,command})+"\n";
    const proc=spawnSync(driver,[],{encoding:"utf8",input});
    if(proc.status!==0)throw Error("reply bridge test failed");
    const result=JSON.parse(proc.stdout);
    assert.equal(result.calls,1);
    assert.equal(result.discovery,0);
    assert.deepEqual(result.sent.messages,[{role:"user",content:"Reply with OK."}]);
    assert.equal(result.sent.max_completion_tokens??result.sent.max_tokens,128);
    assert.equal(result.sent.stream??false,false);
    assert.equal(result.sent.tools,undefined);
    assert.equal(result.sent.model,"chat-demo");
    assert(!JSON.stringify([result.events,result.reply]).includes("MODEL_MARKER"));
    ++calls;
    if(result.reply.ok)done(result.reply.value);
    else api.receive({data:result.reply});
  };
  const content="MODEL_MARKER";
  for(const [text,reason,key]of [[content,"stop","testReplyReceived"],["","stop","testReplyEmpty"],
      [content,"length","testReplyLimit"]]) {
    api.serviceEditor(api.service());
    packet=JSON.stringify({choices:[{message:{role:"assistant",content:text},finish_reason:reason}]});
    const before=calls;
    await button("testReply").click();
    assert.equal(calls,before+1,reason);
    assert(panel.textContent.includes(t(key))&&!panel.textContent.includes(content),key);
    assert.equal(JSON.stringify([store,ids.draft.value,api.scope().state,api.scope().preferences]),original);
  }
}
async function checkTestReply(platform,lang) {
  const app=setup(platform,lang,{thread:{messages:[{role:"user",text:"HISTORY_MARKER"}]},
    prefs:{instructions:"SYSTEM_MARKER",notes:true}});
  const {api,ids,panel,confirm,button,bridge,t,requests,store}=app;
  const service=api.service();
  ids.draft.value="UNSENT_MARKER";
  const original=JSON.stringify([api.scope().state,api.scope().preferences,store]);
  const show=()=>api.serviceEditor(service);
  const field=k=>panel.walk().find(x=>x.attrs["aria-label"]===t(k)&&x.kind==="input");
  const present=k=>panel.walk().some(x=>x.kind==="button"&&x.textContent===t(k));
  show();
  assert(present("testReply"),"a saved remote model has a distinct reply check");
  assert(panel.textContent.includes(t("testReplyNotice"))&&t("testReplyNotice").includes("128"));
  const reply=()=>button("testReply").click(),callLog=[];
  const accept=(q,done)=>{
    assert.deepEqual(Object.keys(q).sort(),["id","op","revision","serviceId"]);
    assert.equal(q.serviceId,service.id);
    assert.equal(q.revision,3);
    assert(!JSON.stringify(q).includes("MARKER"));
    callLog.push(q.id);
    done({received:true});
  };
  bridge["probe.reply"]=accept;
  const modelField=field("modelId");
  modelField.value="another-model";await reply();assert(panel.textContent.includes(t("saveBeforeCheck")));
  modelField.value=service.model;
  const endpoint=field("url");endpoint.value="https://other.invalid/v1";await reply();endpoint.value=service.baseURL;
  const key=panel.walk().find(x=>x.type==="password");
  key.value="unsaved";await reply();key.value="";
  const streaming=panel.walk().find(x=>x.className==="toggle"&&x.textContent.includes(t("stream"))).querySelector("input");
  streaming.checked=false;await streaming.events.change();await reply();
  streaming.checked=true;await streaming.events.change();
  assert.equal(callLog.length,0);
  await reply();
  assert.equal(callLog.length,1);
  assert(!confirm.open&&panel.textContent.includes(t("testReplyReceived")));
  for(const [error,label]of [["empty","testReplyEmpty"],["quota","errorCredit"],["balance_rejected","errorBalance"],
    ["model_key","testReplyKey"],["output_limit","testReplyLimit"],["model_refused","testReplyRefused"],["dns","errorDNS"]]) {
    bridge["probe.reply"]=q=>api.receive({data:{id:q.id,ok:false,error}});
    await reply();assert(panel.textContent.includes(t(label)),error);
    assert(!panel.textContent.includes(t("testReplyReceived")));
  }
  bridge["probe.reply"]=(_,done)=>done({received:false,text:"NOT_A_REPLY"});
  await reply();assert(!/NOT_A_REPLY/.test(panel.textContent)&&!panel.textContent.includes(t("testReplyReceived")));
  let finish,probeID;
  bridge["probe.reply"]=(q,reply)=>{finish=reply;probeID=q.id;};
  const until=()=>new Promise(r=>setImmediate(r));
  const pending=reply();await until();
  assert(button("verify").disabled&&button("testReply").disabled);
  const issued=requests.length;
  await reply();await button("verify").click();assert.equal(requests.length,issued);
  await button("stop").click();
  assert.deepEqual(requests.filter(x=>x.op==="cancel").map(x=>x.target),[probeID]);
  finish({received:true});await pending;
  assert(!panel.textContent.includes(t("testReplyReceived"))&&panel.textContent.includes(t("stopped")));
  const changing=reply();await until();
  const form=panel.walk().find(x=>x.kind==="form");
  modelField.value="edited";form.events.input();
  modelField.value=service.model;form.events.input();
  finish({received:true});await changing;
  assert(!panel.textContent.includes(t("testReplyReceived")),"restoring the text cannot revive a stale result");
  const race=reply();await until();
  api.setConfig({...api.scope().config,revision:4});
  finish({received:true});await race;
  assert(!panel.textContent.includes(t("testReplyReceived")));
  const prevCount=requests.length;
  await reply();assert.equal(requests.length,prevCount,"stale revision blocked");
  api.setConfig({...api.scope().config,revision:3});show();
  const closing=reply();await until();const closingID=probeID;
  api.closePanel();
  show();
  const oldFinish=finish;
  const fresh=reply();await until();
  assert.notEqual(probeID,closingID,"a cancelled request cannot freeze a new editor");
  oldFinish({received:true});await closing;
  assert(button("testReply").disabled,"old callback cannot unlock another probe");
  assert(requests.some(x=>x.op==="cancel"&&x.target===closingID));
  assert(!panel.textContent.includes(t("testReplyReceived")),"old request cannot update new panel");
  finish({received:true});await fresh;
  assert(panel.textContent.includes(t("testReplyReceived")));
  assert.equal(JSON.stringify([api.scope().state,api.scope().preferences,store]),original);
  assert.equal(ids.draft.value,"UNSENT_MARKER");
  assert(requests.every(x=>["probe.reply","cancel"].includes(x.op)));
  for(const v of [{},{...service,localOnly:true,baseURL:"http://127.0.0.1:19648/v1"},
    {id:"read",provider:"tavily",name:"Search",baseURL:"https://api.tavily.com"},
    {id:"mcp",provider:"mcp",name:"MCP",baseURL:"https://mcp.invalid"}]) {
    api.serviceEditor(v);assert(!present("testReply"));
  }
}
// A model 5xx and a search 5xx can share a status. Use the actual terminal
// envelope, including status, instead of the test harness's shorthand reply.
async function afterSearch(platform,lang) {
  const service={id:"local",provider:"deepseek",model:"deepseek-v4-flash",name:"Fixture",
    baseURL:"https://api.deepseek.com/v1",apiKey:"offline-model"};
  const lookup={id:"reader",name:"Lookup",provider:"exa",baseURL:"https://api.exa.ai",apiKey:"offline-search"};
  const call=(id,query)=>({id,type:"function",function:{name:"web_search",arguments:JSON.stringify({query})}});
  const first=call("one","library hours"),second=call("two","opening hours");
  const packet=(...tool_calls)=>({to:"model",body:{choices:[{finish_reason:"tool_calls",
    message:{role:"assistant",content:"",tool_calls}}]}});
  const found={to:"search",body:{results:[{url:link,highlights:["PrivateMarker. The library opens at nine."]}]}};
  const failure=(to,status=500)=>({to,status});
  const cases={
    batch:[packet(first,second),found,found,{...failure("model"),excerpts:2}],
    single:[packet(first),found,{...failure("model",503),excerpts:1}],
    later:[packet(first),found,packet(second),found,{...failure("model"),excerpts:2}],
    stream:[{to:"model",stream:"data: "+JSON.stringify({choices:[{finish_reason:"tool_calls",delta:{
      role:"assistant",content:"",tool_calls:[{...first,index:0},{...second,index:1}]}}]})+"\n\ndata: [DONE]\n\n"},
        found,found,{...failure("model"),excerpts:2}],
    initial:[failure("model")],
    search:[packet(first,second),found,failure("search")],
    laterTool:[packet(first),found,packet(second),failure("search",502)],
    empty:[packet(first),{to:"search",body:{results:[]}},failure("model")],
    mixedEmpty:[packet(first,second),found,{to:"search",body:{results:[]}},failure("model")],
    invisible:[packet(first),{to:"search",body:{results:[{url:link,highlights:["\u200b"]}]}}],
    denied:[packet(first,call("unrelated","unrelated private draft")),found,failure("model")],
    rate:[packet(first),found,failure("model",429)],
    timeout:[packet(first),found,{to:"model",error:"timeout"}],
    read:[packet(first),found,tool("read","page_read",{url:link}),failure("read")],
    readDone:[packet(first),found,tool("read","page_read",{url:link}),
      {to:"read",body:{results:[{url:link,text:"Page text"}]}},failure("model")],
    success:[packet(first),found,model("Done.")]
  };
  for(const mode of [...Object.keys(cases),"legacy","wrongType","stop","revoked","switched","fallback","pageIssue","replaced"]) {
    const {api,ids,bridge,requests,t,store,button}=start(platform,lang);
    const profile={revision:3,proxies:[],services:[{...service,stream:mode==="stream"},lookup]};
    const visible={...profile,services:profile.services.map(({apiKey,...item})=>({...item,hasKey:true}))};
    api.setConfig(visible);
    let observed,last;
    const send=(command,testWeb)=>{
      const input=JSON.stringify({testProfile:profile,testWeb,command,testDeclineWeb:mode==="denied"})+"\n";
      const proc=spawnSync(driver,[],{encoding:"utf8",input,timeout:10000});
      if(proc.status!==0)throw Error(proc.stderr||proc.error?.message||mode);
      return JSON.parse(proc.stdout);
    };
    bridge["context.preview"]=q=>api.receive({data:send(q,[]).reply});
    bridge.chat=(q,done,emit)=>{
      const packets=cases[mode]||cases.batch;
      const row=send(q,packets);
      observed=row;
      for(const event of row.events)api.receive({data:event});
      const reply={...row.reply};
      if(mode==="legacy")delete reply.modelAfterSearch;
      if(mode==="wrongType")reply.modelAfterSearch=1;
      if(mode==="stop")void api.stopRunning();
      if(mode==="revoked")api.scope().running.revoked=true;
      if(mode==="switched")api.setConfig({...visible,revision:4});
      if(mode==="fallback")emit("fallback","fixture");
      if(mode==="pageIssue")emit("webStatus",{stage:"pageSkipped",reason:"reader_timeout"});
      api.receive({data:reply});
      last=reply;
    };
    await api.sendMessage();
    assert(observed&&last,mode);
    const marked=["batch","single","later","stream"].includes(mode)||!cases[mode];
    assert.equal(observed.reply.modelAfterSearch,marked?true:undefined,mode);
    assert.equal(observed.calls,(cases[mode]||cases.batch).filter(p=>p.to==="model").length);
    assert.equal(requests.filter(q=>q.op==="chat").length,1);
    assert.equal(ids.progress.textContent,"");
    const state=api.scope().state,message=state.messages.at(-1);
    const note=t("modelAfterSearch");
    assert.notEqual(note,"modelAfterSearch");
    const rendered=()=>api.turn(message,1).textContent;
    const shown=marked&&(!!cases[mode]||mode==="replaced");
    assert.equal(rendered().includes(note),shown,mode);
    assert.equal(ids.messages.textContent.includes(note),shown,mode);
    assert(!rendered().includes("PrivateMarker"));
    assert(!JSON.stringify([state,store,requests]).includes("modelAfterSearch"));
    assert(!JSON.stringify([state,store,requests]).includes(note));
    assert(!api.markdown(state).includes(note));
    assert(!JSON.stringify(observed.events).includes("modelAfterSearch"));
    if(mode==="success") {assert.equal(message.text,"Done.");continue;}
    if(mode==="stop")assert.equal(message.failure.error,"cancelled");
    else if(mode==="revoked")assert.equal(message.failure.error,"memory_revoked");
    else {
      assert.equal(message.failure.error,observed.reply.error);
      assert.equal(message.failure.status,observed.reply.status);
      assert(rendered().includes(api.reason(message.failure)));
    }
    assert.equal(api.visibleTurns(state.messages).length,0);
    if(mode==="denied")assert(observed.events.some(e=>e.event==="permission"));
    if(mode==="replaced") {
      message.failure={error:"http",status:500};
      assert(!rendered().includes(note));
    }
    if(mode==="batch") {
      assert(rendered().includes(t("errorHttp")+" 500"));
      assert(!api.turn(JSON.parse(JSON.stringify(message)),1).textContent.includes(note));
      bridge.chat=q=>{
        api.receive({data:last});
        assert.equal(q.messages.length,1);
        api.receive({data:{id:q.id,ok:true,value:{text:"Retried",info:{}}}});
      };
      await button("retry",api.turn(message,1)).click();
      assert.equal(requests.filter(q=>q.op==="chat").length,2);
      assert.equal(api.scope().state.messages.at(-1).text,"Retried");
      assert(!ids.messages.textContent.includes(note));
      assert(!rendered().includes(note));
      assert(!JSON.stringify(requests).includes(note));
    }
    if(mode==="single"){
      await api.freshChat();
      await api.openChat(state.id);
      assert(ids.messages.textContent.includes(t("errorHttp")+" 503")&&!ids.messages.textContent.includes(note));
    }
  }
}
async function usageDetails(platform,lang) {
  const {api,t,panel,button,requests}=setup(platform,lang);
  const input=512,zero={inputTokens:input,cachedTokens:0,outputTokens:11};
  const show=async(usage,parts=[])=>{
    const info={usage,rounds:parts.length||1,usageByRound:parts};
    const message={role:"assistant",text:"Visible answer",info};
    const before=JSON.stringify(message),calls=requests.length;
    const row=api.turn(message,1);
    assert(!row.textContent.includes(t("tokenUsage")));
    await button("diagnostics",row).click();
    assert.equal(requests.length,calls);
    assert.equal(JSON.stringify(message),before);
    const card=panel.querySelector(".usage-card");
    assert(card&&card.textContent.includes(t("tokenUsage"))&&!card.textContent.includes("PRIVATE_VALUE"));
    api.closePanel();
    return card;
  };
  const empty=await show({bad:"PRIVATE_VALUE"},[{},{}]);
  assert(empty.textContent.includes(t("noMetrics"))&&!empty.textContent.includes("{}")&&!empty.querySelector("details"));
  const none=await show({inputTokens:input,outputTokens:7});
  assert(none.textContent.includes(t("noMetrics"))&&!none.textContent.includes("%"));
  const noneHit=await show(zero);
  assert.equal(noneHit.querySelector(".usage-share").textContent,t("readShare")+"0%");
  assert(!noneHit.textContent.includes(t("noMetrics")));
  const mixed=await show({inputTokens:1024,outputTokens:19},[zero,{inputTokens:512,outputTokens:8}]);
  assert(!mixed.querySelector(".usage-share")&&!mixed.querySelector(".usage-meter"));
  assert(mixed.textContent.includes(t("usagePartial").replace("{shown}","1").replace("{all}","2")));
  const full=await show({inputTokens:1024,cachedTokens:512,outputTokens:19,
    cacheWriteTokens:128,uncachedInputTokens:384},[zero,{inputTokens:512,cachedTokens:512,outputTokens:8}]);
  assert.equal(full.querySelector(".usage-share").textContent,t("readShare")+"50.0%");
  assert(full.textContent.includes(t("usageRemaining")+"512")&&full.textContent.includes(t("writtenInput")+"128"));
  assert(full.textContent.includes(t("ordinaryInput")+"384")&&full.textContent.includes("cachedTokens 0"));
  const detail=full.querySelector(".usage-requests");
  assert(!detail.open&&detail.textContent.includes("(0%)")&&detail.textContent.includes("(100%)"));
  // The aggregate must weight tokens, not each model request equally.
  const weighted=await show({inputTokens:1000,cachedTokens:900,raw:"PRIVATE_VALUE"},
    [{inputTokens:100,cachedTokens:0},{inputTokens:900,cachedTokens:900,body:"PRIVATE_VALUE"}]);
  assert.equal(weighted.querySelector(".usage-share").textContent,t("readShare")+"90.0%");
  const missingInput=await show({cachedTokens:0,cacheMissTokens:90});
  assert(!missingInput.querySelector(".usage-share")&&missingInput.textContent.includes(t("usageRead")+"0"));
  for(const [u,parts]of [
    [{inputTokens:6,cachedTokens:7}],
    [{inputTokens:6,cachedTokens:5,cacheMissTokens:2}],
    [{inputTokens:6,cachedTokens:5,cacheWriteTokens:6}],
    [{inputTokens:1024,cachedTokens:100},[zero,zero]],
    [{inputTokens:1024,cachedTokens:512},[zero,{inputTokens:512,cachedTokens:513}]]
  ]) {
    const card=await show(u,parts);
    assert(!card.querySelector(".usage-share")&&card.textContent.includes(t("usageConflict")));
  }
  for(const [n,r,quantity]of [[0,0,""],[10000,1,"<0.1%"],[10000,9999,">99.9%"],[10000,10000,"100%"]]) {
    const panel=await show({inputTokens:n,cachedTokens:r});
    assert.equal(panel.querySelector(".usage-share")?.textContent||"",quantity?t("readShare")+quantity:"");
  }
  for(const value of [-1,"PRIVATE_VALUE",false,NaN,Number.MAX_SAFE_INTEGER+1]) {
    const panel=await show({inputTokens:100,cachedTokens:value});
    assert(!panel.querySelector(".usage-share")&&panel.textContent.includes(t("noMetrics")));
  }
  const limit=await show({},new Array(73).fill(zero));
  assert.equal(limit.walk().filter(e=>e.classList.contains("usage-row")).length,73);
  const over=await show({},new Array(74).fill(zero));
  assert(!over.querySelector(".usage-requests"));
}
(async()=>{
  for(const platform of ["windows","android"])for(let lang=0;lang<3;lang++) {
    await usageDetails(platform,lang);
    await replyLinks(platform,lang);
    await unusableSearch(platform,lang);
    await finalToolResults(platform,lang);
    await afterSearch(platform,lang);
    await checkSavedRoute(platform,lang);
    await checkTestReply(platform,lang);
    await checkReplyWire(platform,lang);
    await streamedTiming(platform,lang);
    await replyTiming(platform,lang);
    for(const mode of ["matched","single","partial","direct","previous","empty","search-only","unoffered","timeout","unavailable"])
      await scenario(platform,lang,mode);
    await missingApproval(platform,lang);
    await textIsNotACall(platform,lang);
    await readFailure(platform,lang);
    await ambiguousReceipt(platform,lang);
    await excerptFrame(platform,lang);
    await pendingFrame(platform,lang);
    await replyDataWait(platform,lang);
    await longOutput(platform,lang);
  }
  console.log("Post-search model failures, original statuses, stale receipts and explicit retry passed on both profiles in three languages.");
  console.log("Saved model reply checks, reply timing, stale revisions, web progress, exact result matching, empty searches, timeouts, queued frames and cancellation passed on both profiles in three languages.");
})().catch(e=>{console.error(e);process.exitCode=1;});
