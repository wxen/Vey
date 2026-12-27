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
async function scenario(platform,lang,mode) {
  const {api,bridge,ids,store,t,requests,button,panel}=start(platform,lang,mode==="single"?"guided":"native");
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
  if(mode!=="empty"&&mode!=="unoffered") {
    packets.push(...read(link));
    const count=mode==="direct"||mode==="previous"?0:mode==="single"?1:mode==="partial"?5:2;
    expected.push([{stage:"reading",...(count?{count}:{})},count===0?"readingPage":count===1?"readingResult":"readingOneResult"]);
    if(mode==="timeout")packets[packets.length-1]={to:"read",error:"timeout"};
    if(mode==="unavailable")packets.at(-1).body={results:[],failed_results:[{url:link}]};
    if(mode==="partial")packets.at(-1).body.results[0].raw_content="PrivateMarker".repeat(1000);
    if(!failure)expected.push([{stage:"pageReceived"},"pageReceived"]);
  }
  if(!failure)packets.push(model("Complete."));
  bridge.chat=(command,done,emit)=>{
    const proc=spawnSync(driver,[],{encoding:"utf8",input:JSON.stringify({testProfile,testWeb:packets,command})+"\n"});
    assert.equal(proc.status,0,proc.stderr);
    const {events,reply,calls}=JSON.parse(proc.stdout);
    assert.equal(calls,packets.filter(p=>p.to==="model").length);
    assert.doesNotMatch(JSON.stringify(events),/https:|library hours|opening hours|PrivateMarker|raw_content/);
    let outcome="";
    for(const {event,value} of events) {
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
  assert.doesNotMatch(JSON.stringify(store),/webStatus|PrivateMarker|pageReceived|toolActivity|proposed|started/);
  if(failure)return;
  const row=api.turn(result,1),before=requests.length;
  assert(!row.textContent.includes(t("toolCallsStarted")));
  await button("diagnostics",row).click();
  assert.equal(requests.length,before);
  const labels=["toolsInFirstRequest","toolCallsProposed","toolCallsStarted"];
  if(lang===0)assert.deepEqual(labels.map(t),["Tools in the first request","Tool calls proposed","Tool calls started"]);
  assert.doesNotMatch(panel.textContent,/https:|calculate|web_search|page_read|PrivateMarker|raw_content/);
  const starts=packets.filter(p=>p.to!=="model").length;
  const counts=[2,mode==="unoffered"?1:starts,starts];
  for(const [i,key] of labels.entries()) {
    assert.notEqual(key,t(key));
    const label=panel.walk().find(e=>e.kind==="span"&&e.textContent===t(key));
    assert.equal(label?.parentNode.querySelector("strong")?.textContent,mode==="partial"?undefined:String(counts[i]));
  }
  assert.equal(panel.textContent.includes(t("toolStartNote")),mode!=="partial"&&starts>0);
  if(mode==="unoffered")assert.equal(result.info.calls,0);
  api.closePanel();
  api.scope().preferences.metrics=true;
  const metrics=api.turn(result,1).textContent;
  assert(!metrics.includes(t("toolsInFirstRequest"))&&!metrics.includes(t("toolCallsProposed")));
  assert.equal(metrics.includes(t("toolCallsStarted")+" · "+starts),mode!=="partial");
  if(mode==="matched") {
    await api.branch(1);
    await button("diagnostics",api.turn(api.scope().state.messages[1],1)).click();
    assert(!panel.textContent.includes(t("toolCallsStarted")),"branch reuses message objects, never the live counts");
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
(async()=>{
  for(const platform of ["windows","android"])for(let lang=0;lang<3;lang++) {
    await checkSavedRoute(platform,lang);
    for(const mode of ["matched","single","partial","direct","previous","empty","unoffered","timeout","unavailable"])
      await scenario(platform,lang,mode);
    await pendingFrame(platform,lang);
    await longOutput(platform,lang);
  }
  console.log("Web progress, exact result matching, empty searches, timeouts, queued frames and cancellation passed on both profiles in three languages.");
})().catch(e=>{console.error(e);process.exitCode=1;});
