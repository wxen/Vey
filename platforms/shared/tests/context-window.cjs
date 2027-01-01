// SPDX-License-Identifier: MIT
// Actual UI, native route planner, preparation and provider encoder. The
// transport double handles only synthetic .invalid domains in memory.
"use strict";
const assert=require("node:assert/strict");
const {spawnSync}=require("node:child_process");
const {setup}=require("./context.cjs");
const driverPath=require("./driver-path.cjs");
const flowLimitMs=120000;
function native(name,input) {
  // A synchronous helper can block the event loop that guards an approval.
  const proc=spawnSync(driverPath(name),[],{input,encoding:"utf8",maxBuffer:16*1024*1024,timeout:flowLimitMs});
  assert.equal(proc.status,0,String(proc.error||proc.stderr));
  return proc.stdout;
}
const pair=(u,a)=>[{role:"user",text:u},{role:"assistant",text:a}];
const short={id:"local",model:"basic",name:"Selected",provider:"openai",baseURL:"https://demo.invalid/v1",
  stream:false,contextWindow:4096};
const long={...short,id:"larger",model:"wide",name:"Alternative",baseURL:"https://long.invalid/v1",
  contextWindow:1050000,proxyId:"relay",fallback:true};
const proxy={id:"relay",name:"Relay"};
const baseline=pair("Old marker","A".repeat(24000));
function fixture(host,lang,{first=short,second=long,messages=baseline,temporary=false,prefs={},response=""}={}) {
  const app=setup(host,lang,{prefs:{budget:1048576,routeLonger:true,tools:false,...prefs},
    thread:{messages,temporary},notes:[{id:"pinned",text:"PRIVATE_NOTE",pinned:true,updated:7}]});
  const config={revision:8,services:[first,second],proxies:[proxy]};
  app.api.setConfig(config);
  const testProfile={...config,services:config.services.map(s=>({...s,apiKey:""})),
    proxies:[{...proxy,url:"https://fixture:unused@relay.invalid:443"}]};
  app.bridge["context.preview"]=app.bridge.chat=(command,done,emit)=>{
    const input=JSON.stringify({testProfile,testResponse:response,command})+"\n";
    const row=JSON.parse(native("outbound",input));
    if(command.op==="chat")app.transport.push(row);
    else {
      assert.equal(row.calls,0);
      assert(!JSON.stringify(row).includes("PRIVATE_NOTE"));
      app.preview=row.reply.value;
    }
    for(const e of row.events)emit(e.event,e.value);
    done(row.reply.value,row.reply.error);
  };
  app.ids.draft.value="Current request";
  return app;
}
const control=(app,key)=>app.panel.walk().find(el=>el.attrs["aria-label"]===app.t(key));
const toggle=(app,key)=>app.panel.walk().find(el=>el.kind==="label"&&el.textContent.startsWith(app.t(key))).querySelector("input");
const change=async(el,value)=>{el[typeof value==="boolean"?"checked":"value"]=value;await el.events.change({});};
const submit=app=>app.panel.querySelector("form").events.submit({preventDefault(){}});
async function settings(host,lang) {
  const app=setup(host,lang),{api,bridge,store}=app;
  const prefs=api.scope().preferences;
  assert.equal(prefs.budget,16384);assert.equal(prefs.routeLonger,false);
  api.advanced(api.closePanel);
  const budget=control(app,"inputBudget");
  assert.equal(Number(budget.max),1048576);
  budget.value="1048577";await submit(app);assert.equal(prefs.budget,16384);
  budget.value="1048576";await change(toggle(app,"routeLonger"),true);await submit(app);
  assert.equal(store.prefs.budget,1048576);assert.equal(store.prefs.routeLonger,true);
  const original=api.service();
  let saved;
  bridge["service.save"]=(q,done)=>{
    saved=q.value;
    done({services:[saved],proxies:[],revision:7});
  };
  api.serviceEditor(original,api.closePanel);
  const choose=control(app,"contextWindow"),precise=control(app,"contextPrecise");
  assert.equal(choose.value,"0");assert(precise.disabled);
  for(const n of ["1000000","1048576","1050000","4000000"])assert(choose.children.some(c=>c.value===n));
  await change(choose,"custom");assert(!precise.disabled);
  for(const value of ["","-1","1e6","1023","1234.5","4000001"]) {
    precise.value=value;await submit(app);assert(!saved);
  }
  precise.value="1049999";await change(toggle(app,"routeEligible"),false);await submit(app);
  assert.equal(saved.contextWindow,1049999);assert.equal(saved.routeEligible,false);
  api.serviceEditor(saved,api.closePanel);
  assert.equal(control(app,"contextWindow").value,"custom");
  assert.equal(Number(control(app,"contextPrecise").value),1049999);
  await change(control(app,"contextWindow"),"1000000");await submit(app);
  assert.equal(saved.contextWindow,1000000);
  api.serviceEditor(saved,api.closePanel);
  control(app,"modelId").events.input();
  assert.equal(control(app,"contextWindow").value,"0");
  api.serviceEditor({provider:"mcp"},api.closePanel);
  assert(!control(app,"contextWindow")&&!control(app,"contextPrecise"));
}
async function review(host,lang) {
  const app=fixture(host,lang),{api,t,transport,decide,requests,ids}=app;
  const original=api.scope().preferences.model;
  api.scope().preferences.confirmEvery=false; // A window switch must still prompt.
  const inspect=dialog=>{
    for(const text of [t("contextOnce"),t("contextCost"),t("contextEstimate"),t("contextReserve"),
        "Alternative","wide","https://long.invalid/v1","Relay","relay.invalid:443",t("fallbackNote"),"3,072"])
      assert(dialog.textContent.includes(text),text);
    assert(!/unused|PRIVATE_NOTE|Old marker/.test(dialog.textContent));
  };
  let turn=api.sendMessage();await decide("cancel",inspect);await turn;
  assert.equal(ids.draft.value,"Current request");assert.equal(api.scope().state.messages.length,2);
  assert(!requests.some(q=>q.op==="chat"||q.op==="write"));
  turn=api.sendMessage();await decide("send",inspect);await turn;
  const first=transport[0];
  assert.equal(first.calls,1);assert(first.proxied);assert.equal(first.sent.model,"wide");
  assert.equal(first.sent.max_completion_tokens,8192);
  assert.equal(first.sent.messages.at(1).content,"Old marker");
  assert.equal(api.scope().preferences.model,original);
  assert.equal(api.scope().state.messages.at(-1).model,"Alternative");
  assert.equal(api.scope().state.messages.at(-1).info.switched,true);
  ids.draft.value="Next";turn=api.sendMessage();await decide("cancel",inspect);await turn;
  assert.equal(transport.length,1);
  turn=api.sendMessage();await decide("send",()=>api.scope().config.revision++);
  await assert.rejects(turn,e=>e.error==="consent");
  assert.equal(transport.length,1);assert.equal(ids.draft.value,"Next");
  const disabled=fixture(host,lang,{prefs:{routeLonger:false}});
  turn=disabled.api.sendMessage();await disabled.decide("send",dialog=>{
    assert(dialog.textContent.includes(t("contextCompact"))&&!dialog.textContent.includes("Alternative"));
  });await turn;
  assert.equal(disabled.transport[0].sent.model,"basic");
  assert.equal(disabled.transport[0].reply.value.info.omitted,2);
  const old=fixture(host,lang,{first:{...short,contextWindow:undefined}});
  turn=old.api.sendMessage();await old.decide();await turn;
  assert.equal(old.transport[0].sent.model,"basic");assert(!("max_completion_tokens" in old.transport[0].sent));
  const temporary=fixture(host,lang,{temporary:true,prefs:{olderEvidence:true}});
  turn=temporary.api.sendMessage();await temporary.decide("send",inspect);await turn;
  assert(!temporary.requests.some(q=>q.op==="write"));
  const chat=temporary.requests.find(q=>q.op==="chat");
  assert(!chat.memories.length&&!chat.recoverHistory&&!chat.historyEvidence.length);
  assert(!JSON.stringify(temporary.transport[0]).includes("PRIVATE_NOTE"));
}
async function large(name,messages,question,expected,second=long) {
  const app=fixture("windows",0,{messages,second,prefs:{notes:false}});
  app.ids.draft.value=question;
  const pending=app.api.sendMessage();await app.decide("send");await pending;
  const request=app.transport[0],info=request.reply.value.info;
  const wire=request.sent.messages;
  assert.equal(request.calls,1);assert.equal(request.sent.model,"wide");
  assert.equal(info.omitted,expected);assert(info.estimated>980000&&info.estimated<=info.inputBudget);
  assert.equal(wire[1].role,"user");
  // Native compaction can prepend an opening excerpt to the intact question.
  if(expected)assert(wire.at(-1).content.endsWith("\nRequest\n"+question));
  else assert.equal(wire.at(-1).content,question);
  for(const [i,m] of messages.slice(expected).entries())assert.equal(wire[i+1].content,m.text);
  const sent=Buffer.byteLength(JSON.stringify(request.sent));
  assert(sent>1500*1024);
  console.log(name,JSON.stringify({sent,estimate:info.estimated,omitted:expected,reserved:info.reserve}));
}
async function limits(host) {
  const app=fixture(host,0,{messages:[]});
  app.ids.draft.value="界".repeat(1400000);
  await assert.rejects(app.api.sendMessage(),e=>e.error==="context_message");
  assert(!app.requests.length&&app.ids.draft.value.length===1400000);
  app.ids.draft.value="q".repeat(4*1024*1024);
  await assert.rejects(app.api.sendMessage(),e=>e.error==="context_message");
  for(const text of ["界".repeat(4194304),"a".repeat(12*1024*1024)])
    await assert.rejects(app.api.rpc("copy",{text}),e=>e.error==="context_bridge");
  assert(!app.requests.length);
  app.api.scope().state.messages=pair("user","x".repeat(10*1024*1024));
  app.ids.draft.value="safe draft";
  await assert.rejects(app.api.sendMessage(),e=>e.error==="context_record");
  assert(!app.requests.length&&app.ids.draft.value==="safe draft");
  const history=Array.from({length:8200},()=>pair("q","a")).flat();
  const suffix=app.api.boundedHistory([...history,{role:"user",text:"latest"}],"latest",1048576,false);
  assert.equal(suffix.messages.length,16319);assert.equal(suffix.historyOffset,82);
  assert.equal(suffix.messages[0].role,"user");
  const skipped=fixture(host,0,{temporary:true,messages:pair("DROP","x".repeat(4*1024*1024)),prefs:{notes:false}});
  const pending=skipped.api.sendMessage();
  await skipped.decide("send",dialog=>assert(dialog.textContent.includes(skipped.t("contextSkipped"))));
  await pending;
  assert.equal(skipped.transport[0].reply.value.info.omitted,2);
  assert(!JSON.stringify(skipped.transport[0]).includes("DROP"));
}
async function routedWeb() {
  const app=fixture("android",1);
  const search={id:"search",provider:"exa",name:"Search",baseURL:"https://api.exa.ai",hasKey:true};
  app.api.scope().preferences.searchId=search.id;
  app.api.setConfig({...app.api.scope().config,services:[short,long,search]});
  let finish;
  app.bridge.chat=(q,reply,emit)=>{
    assert.equal(q.serviceId,long.id);assert.equal(q.searchId,search.id);
    finish=reply;
    emit("permission",{challenge:"one",service:"Search",tool:"web_search",arguments:{query:"marker"},
      web:{service:search,model:long}});
  };
  app.bridge.answer=(q,reply)=>{assert(q.allow);reply(true);finish({text:"OK",info:{switched:true}});};
  const turn=app.api.sendMessage();
  await app.decide("send",dialog=>assert(dialog.textContent.includes("api.exa.ai")));
  await app.decide("allow",dialog=>assert(dialog.textContent.includes(long.baseURL)&&
    !dialog.textContent.includes(short.baseURL)));
  await turn;
  assert.equal(app.api.scope().state.messages.at(-1).text,"OK");
  assert.equal(app.api.service().id,short.id);
  assert.equal(app.requests.filter(q=>q.op==="answer").length,1);
}

async function completedEvidence() {
  const messages=[...pair("Record the LANTERN73 gate.","The LANTERN73 gate is QUARTZ-9284."),...baseline];
  for(const [recover,temporary] of [[true,false],[false,false],[true,true]]) {
    const app=fixture("windows",0,{messages,temporary,prefs:{olderEvidence:recover,notes:false,routeLonger:false}});
    app.ids.draft.value="Which gate did we choose for LANTERN73?";
    const pending=app.api.sendMessage();await app.decide();await pending;
    const wire=app.transport[0],active=wire.sent.messages.at(-1).content;
    assert.equal(app.preview.input_budget,3072);
    assert.equal(app.preview.offset,0);
    assert(app.preview.needs_compaction);
    assert.equal(active.includes("QUARTZ-9284"),recover&&!temporary);
    assert.equal(wire.reply.value.info.recovered,Number(recover&&!temporary));
    assert.equal(wire.reply.value.info.omitted,4);
    assert(wire.reply.value.info.estimated<=3072);
  }
}

// A fresh VM runs the real startup path with only the saved records.
// A deliberate send after reopening checks the preflight and provider wire.
async function restart(host,records) {
  const app=fixture(host,0,{messages:[]});
  Object.assign(app.store,records);
  app.store.prefs={model:short.id,budget:1048576,notes:false,olderEvidence:true,tools:false};
  app.bridge.ready=(_,done)=>done({platform:host,locale:"en-US"});
  app.bridge.config=(_,done)=>done(app.api.scope().config);
  await app.api.reopen();
  assert(app.requests.some(q=>q.op==="read"&&q.record==="thread-current"));
  assert.equal(app.api.scope().state.id,"current");
  return app;
}
async function nextTurn(app,forbidden,required,unknownRecipient=false) {
  app.ids.draft.value="Look up LANTERN73 gate again.";
  const p=app.api.sendMessage();
  await new Promise(resolve=>setImmediate(resolve));
  if(unknownRecipient)await app.decide("send",dialog=>
    assert(dialog.textContent.includes(app.t("historyRouteReview")),"legacy replay must identify the unknown recipient"));
  else if(app.preview?.offset||app.preview?.needs_compaction)await app.decide();
  else assert(!app.confirm.open,"a dormant history option does not require approval");
  await p;
  const chat=app.requests.find(q=>q.op==="chat"),preview=app.requests.find(q=>q.op==="context.preview");
  assert(chat&&preview);
  for(const packet of [preview,chat,app.transport[0].sent]) {
    const text=JSON.stringify(packet);
    for(const item of forbidden)assert(!text.includes(item),item);
    for(const item of required)assert(text.includes(item),item);
  }
}
async function legacyRestart(host) {
  const hidden=["ORPHAN_1","ORPHAN_2","SKIP_PROMPT","SKIP_REPLY","NO_RESULT","UNFINISHED","PENDING","IGNORED"];
  const list=[...pair("KEEP_Q","KEEP_A"),{role:"user",text:hidden[0]},
    ...pair("ANOTHER_Q","ANOTHER_A"),
    {role:"user",text:hidden[2]},{role:"assistant",text:hidden[3],failure:{error:"cancelled"}},
    {role:"user",text:hidden[4]},{role:"assistant",text:hidden[5],complete:false},
    {role:"user",text:hidden[6],pending:true},{role:"assistant",text:hidden[7]},
    {role:"user",text:hidden[1]}];
  const app=await restart(host,{index:{last:"current",items:[{id:"current",title:"Old chat"}]},
    "thread-current":{id:"current",title:"Old chat",messages:list}});
  assert.equal(app.api.scope().state.messages.length,list.length);
  assert(app.ids.messages.textContent.includes("ORPHAN_1")&&app.ids.messages.textContent.includes("ORPHAN_2"));
  await nextTurn(app,hidden,["KEEP_Q","KEEP_A","ANOTHER_Q","ANOTHER_A"],true);
}
async function failedWrite(host,error) {
  const app=fixture(host,0,{messages:[],prefs:{notes:false,routeLonger:false}});
  const prompt="UNRESOLVED LANTERN73 gate",partial="PRIVATE_PARTIAL"+"x".repeat(2000);
  const state=app.api.scope().state,limit=10*1024*1024;
  const full=error==="cancelled";
  if(full) {
    state.messages=pair("Earlier question","old");
    const pending={...state,messages:[...state.messages,{role:"user",text:prompt,pending:true}]};
    const slack=900;
    state.messages[1].text+="x".repeat(limit-slack-Buffer.byteLength(JSON.stringify(pending)));
    assert.equal(Buffer.byteLength(JSON.stringify(pending)),limit-slack);
  }
  let writes=0;
  app.bridge.write=(q,done)=>{
    if(q.record==="thread-current") {
      writes++;
      const size=Buffer.byteLength(JSON.stringify(q.value));
      if(writes===2) {
        if(full)assert(size>limit);
        return done(null,full?"large":"vault");
      }
      assert(size<=limit);
    }
    app.store[q.record]=q.value;done(true);
  };
  app.bridge.chat=(_,done,emit)=>{emit("delta",partial);done(null,error);};
  app.ids.draft.value=prompt;
  const task=app.api.sendMessage();await app.decide();await task;
  assert.equal(writes,2);
  assert.equal(state.messages.at(-1).failure.error,error);
  assert.equal(state.messages.at(-1).text,partial);
  const saved=app.store["thread-current"];
  assert.equal(saved.messages.at(-1).pending,true);
  assert.equal(saved.messages.at(-1).text,prompt);
  const recovered=await restart(host,app.store);
  assert(recovered.ids.messages.textContent.includes(prompt));
  await nextTurn(recovered,["UNRESOLVED","PRIVATE_PARTIAL"],["Look up LANTERN73"]);
}
async function unicodeRestart() {
  const app=fixture("android",0,{messages:[],prefs:{notes:false}});
  const text="x".repeat(249)+"🔭";
  app.ids.draft.value=text;
  const task=app.api.sendMessage();await app.decide();await task;
  // Let the actual C++ parser round-trip the persisted preview and thread.
  const ops=app.requests.filter(q=>q.op==="write");
  for(const q of ops.filter(q=>q.record==="index")) {
    const preview=q.value.items[0].preview;
    assert(preview.startsWith(text));
    assert.equal(Buffer.from(preview).toString("utf8"),preview);
  }
  const keys=["thread-current","index"];
  const commands=[...ops,...keys.map(record=>({id:"read-"+record,op:"read",record}))];
  const output=native("catalog",commands.map(q=>JSON.stringify(q)).join("\n")+"\n");
  const rows=output.trim().split("\n").map(row=>JSON.parse(row));
  for(const [i,r] of rows.entries()){assert(r.ok);assert.equal(r.id,commands[i].id);}
  const reopened=await restart("android",Object.fromEntries(keys.map((k,i)=>[k,rows[ops.length+i].value])));
  assert.equal(reopened.api.scope().state.messages[0].text,text);
  assert(!reopened.api.scope().state.messages[0].pending);
  await nextTurn(reopened,[],[text,"fixture"]);
}
async function partialRestart(stream) {
  const part="INCOMPLETE_TEXT";
  const response=stream?
    'data: {"choices":[{"delta":{"content":"'+part+'"},"finish_reason":"length"}]}\n\ndata: [DONE]\n\n':
    JSON.stringify({choices:[{message:{content:part},finish_reason:"length"}]});
  const app=fixture("android",2,{messages:[],first:{...short,stream},response,prefs:{notes:false}});
  app.ids.draft.value="CUT_QUESTION";
  const task=app.api.sendMessage();await app.decide();await task;
  assert.equal(app.transport.length,1);assert.equal(app.transport[0].calls,1);
  const answer=app.api.scope().state.messages.at(-1);
  assert.equal(answer.text,part);assert(answer.incomplete&&answer.failure.error==="output_limit");
  assert(app.ids.messages.textContent.includes(app.t("replyLimit")));
  const reopened=await restart("android",app.store);
  assert(reopened.ids.messages.textContent.includes(part));
  await nextTurn(reopened,["CUT_QUESTION",part],[]);
}

// A document can supersede its own first page. Check the actual provider
// body, including automatic opening and related excerpts under compaction.
async function attachmentHistory(host) {
  const text="LANTERN73 gate OLD_GATE\n"+"North quay. ".repeat(1160)+"\nLANTERN73 gate NEW_GATE";
  const typed="Review the gate.",prefix=typed+"\n\nAttached text\n\n";
  const file={role:"user",text:prefix+text,hasAttachment:true,typedEnd:typed.length,fileAt:prefix.length};
  const answer={role:"assistant",text:"Previous answer."},question="Which LANTERN73 gate applies?";
  const send=async(messages,{recover=false,route=false,temporary=false,metrics=false,only=false,ask=question}={})=>{
    const app=fixture(host,1,{messages,temporary,prefs:{budget:24576,olderEvidence:recover,routeLonger:route,notes:false,metrics}});
    const query=only?"Use only this message. "+ask:ask;
    app.ids.draft.value=query;
    const pending=app.api.sendMessage();await app.decide();await pending;
    const packet=app.requests.find(q=>q.op==="chat"),wire=app.transport[0];
    assert.equal(packet.toolQuery,query);
    assert.deepEqual(packet.attachmentTurns,packet.approvedContext.attachmentTurns);
    assert.equal(wire.calls,1);assert.equal(wire.discovery,0);
    assert(!JSON.stringify(wire.sent).includes("attachmentTurns"));
    const info=app.api.scope().state.messages.at(-1).info;
    const notice=app.ids.messages.textContent.includes(app.t("attachmentOmitted"));
    assert.equal(notice,!!info.attachmentOmitted,"the same omission is visible with or without metrics");
    return {app,packet,wire,info,body:JSON.stringify(wire.sent.messages)};
  };
  const omitted=async(messages,indices,options)=>{
    const row=await send(messages,options);
    assert.deepEqual(row.packet.attachmentTurns,indices);
    assert(row.info.omitted>0&&row.info.attachmentOmitted);
    assert(!row.body.includes("OLD_GATE")&&!row.body.includes("NEW_GATE"));
    return row;
  };
  const first=await omitted([file,answer],[0]);
  assert.equal(first.info.omitted,2);
  assert.equal(first.app.store["thread-current"].messages[0].text,file.text);
  assert(first.app.store["thread-current"].messages.at(-1).info.attachmentOmitted);
  const other=await omitted([...pair("Opening question","Earlier reply"),file,answer],[2],{metrics:true});
  assert(other.body.includes("Opening question"),"an unrelated ordinary opening still supplies its excerpt");
  await omitted([file,answer],[0],{temporary:true,recover:true});
  for(const legacy of [
    {text,hasAttachment:true},{text,attachmentExcerpt:true},{text,filename:"old.txt"},
    {text:"Earlier\n\n已附加文本\n\n"+text},{text:"添付テキスト\r\n\r\n"+text},
    {text:"Question\r\n\r\nAttached text\r\n\r\n"+text}
  ])await omitted([{role:"user",...legacy},answer],[0]);
  const typedOnly=await send(pair("I typed Attached text in a sentence. "+text,answer.text));
  assert(!typedOnly.packet.attachmentTurns&&!typedOnly.info.attachmentOmitted&&typedOnly.body.includes("OLD_GATE"));
  const narrow=await send([file,answer],{only:true});
  assert(!narrow.packet.attachmentTurns&&!narrow.info.omitted&&!narrow.info.attachmentOmitted);
  assert(!narrow.body.includes("OLD_GATE")&&!narrow.body.includes("NEW_GATE"));
  const full=await send([file,answer],{route:true});
  assert.equal(full.wire.sent.model,"wide");
  assert.equal(full.wire.sent.messages[1].content,file.text);
  assert(!full.info.omitted&&!full.info.attachmentOmitted);
  const trimmed=await omitted([{...file,text:prefix+"x".repeat(155000)},answer],undefined);
  assert.equal(trimmed.packet.historyOffset,2);
  const small={...file,text:prefix+"Retained short attachment."};
  const recovered=await send([file,answer,small,answer],{recover:true});
  assert.deepEqual(recovered.packet.attachmentTurns,[0,2]);
  assert.equal(recovered.info.recovered,1);assert.equal(recovered.info.omitted,2);
  assert(recovered.info.attachmentOmitted&&recovered.body.includes("NEW_GATE")&&!recovered.body.includes("OLD_GATE"));
  assert.equal(recovered.wire.sent.messages[1].content,small.text);

  // A short unmatched query must not recover the first attachment. A
  // match in the answer alone should still retain the latest answer.
  const unrelated="UNRELATED_START "+"Unrelated notes. ".repeat(1100);
  const otherFile={...file,text:prefix+unrelated};
  const missing=await send([otherFile,answer],{recover:true,ask:"zinc"});
  assert(!missing.info.recovered&&!missing.body.includes("UNRELATED_START"));
  assert.deepEqual(missing.packet.historyEvidence,[]);
  const matched={role:"assistant",text:"LANTERN73 gate MATCHING_ANSWER"};
  for(const prior of [otherFile,{...otherFile,text:"Attached text\n\n"+unrelated,typedEnd:0,fileAt:15}]) {
    const row=await send([...pair("LANTERN73 gate","SUPERSEDED"),prior,matched],{recover:true});
    assert(row.info.recovered===1&&row.body.includes("MATCHING_ANSWER"));
    assert(!row.body.includes("UNRELATED_START")&&!row.body.includes("SUPERSEDED"));
    assert.equal(row.packet.historyEvidence[0].index,2);
    assert.equal(row.packet.historyEvidence[0].user,prior.text.slice(0,prior.fileAt-2)+"…");
  }
  const evidence=await send([{...file,text:prefix+"LANTERN73 gate VALID_FILE_TEXT "+unrelated},matched],{recover:true});
  assert(evidence.body.includes("VALID_FILE_TEXT"));
  for(const old of [{role:"user",text:prefix+unrelated},{...otherFile,fileAt:prefix.length+1},
                    {...otherFile,importedHistory:true},{role:"user",text:unrelated}]) {
    const plain=await send([old,answer],{recover:true,ask:"zinc"});
    assert(plain.info.recovered===1&&plain.body.includes("UNRELATED_START"));
  }
  // Case conversion can add scalar values before the original file boundary.
  const expanded="İ".repeat(36)+" LANTERN73 gate";
  const heading=expanded+"\n\nAttached text\n\n";
  const folded=await send([{...otherFile,text:heading+unrelated,typedEnd:expanded.length,fileAt:heading.length},matched],{recover:true});
  assert(folded.body.includes("MATCHING_ANSWER")&&!folded.body.includes("UNRELATED_START"));
  // A completed word can use only the same number of leading spaces.
  const ending="Exclude weekend freight.",key="LANTERN73 gate ";
  const clause=key+"x".repeat(136-key.length-ending.length)+" "+ending;
  for(const lead of [" ".repeat(45),"Residents only.\n".padEnd(45," ")]) {
    const line={...file,text:prefix+"Other notes. ".repeat(1100)+lead+clause+" Next page."};
    const row=await send([line,answer],{recover:true});
    const excerpt=row.packet.historyEvidence[0].user;
    assert.equal(excerpt.slice(1,-1).length,180);
    assert(line.text.includes(excerpt.slice(1,-1)));
    if(lead.trim())assert(excerpt.includes(lead));
    else assert(excerpt.includes(ending));
    const unmarked=await send(pair(line.text,answer.text),{recover:true});
    assert(!unmarked.packet.historyEvidence[0].user.includes(ending));
  }
  // Invalid positions fail before dispatch. A valid but different policy
  // also needs a fresh approval for the same route.
  const preview=first.app.requests.find(q=>q.op==="context.preview");
  for(const attachmentTurns of [[0,0],[1],[2],[-1],[0.5],["0"],[3],true])
    await assert.rejects(first.app.api.rpc("context.preview",{...preview,attachmentTurns}),e=>e.error==="invalid");
  const stale={...first.packet,attachmentTurns:undefined};
  await assert.rejects(first.app.api.rpc("chat",stale),e=>e.error==="consent");
  assert.equal(first.app.transport.at(-1).calls,0);
}

// Instrumented builds can spend much longer than a single approval
// deadline on several independent multi-megabyte sends combined. Start
// a new timer for each flow and keep fixture text out of error labels.
async function runFlow(flow,...args) {
  const label=flow===large?args[0]:[flow.name,...args].join("/");
  let timer;
  const started=performance.now();
  try {
    const expired=new Promise((_,reject)=>{
      timer=setTimeout(()=>reject(Error("No completion for "+label)),flowLimitMs);
    });
    await Promise.race([flow(...args),expired]);
    assert(performance.now()-started<flowLimitMs,"Time limit exceeded for "+label);
  } finally {
    clearTimeout(timer);
  }
}
async function main() {
  await runFlow(completedEvidence);
  for(const host of ["android","windows"])await runFlow(attachmentHistory,host);
  console.log("Whole attachment history, legacy markers, review binding and explicit evidence passed.");
  for(const host of ["windows","android"])await runFlow(legacyRestart,host);
  for(const error of ["network","model_refused","cancelled"])await runFlow(failedWrite,"windows",error);
  await runFlow(unicodeRestart);
  for(const stream of [false,true])await runFlow(partialRestart,stream);
  console.log("Route-sized evidence, restarted legacy and failed records, supplementary previews and partial replies passed.");
  await runFlow(routedWeb);
  for(const host of ["android","windows"]) {
    for(let lang=0;lang<3;lang++){await runFlow(settings,host,lang);await runFlow(review,host,lang);}
    await runFlow(limits,host);
  }
  await runFlow(large,"ASCII history",pair("START","A".repeat(2988000)+" END"),"Keep all markers.",0);
  await runFlow(large,"Multilingual",pair("记号","東京界".repeat(220000)+" 終"),"完整保留",0);
  await runFlow(large,"One large message",[],"A".repeat(2990000)+" END",0);
  await runFlow(large,"Over 3 MiB, whole turns",[...pair("old","0".repeat(210000)),...pair("KEEP","A".repeat(2988000))],
    "Answer.",2,{...long,contextWindow:2000000});
  console.log("Window controls, consent, UTF-8 boundaries and serialized payloads passed.");
}
main().catch(e=>{console.error(e);process.exitCode=1;});
