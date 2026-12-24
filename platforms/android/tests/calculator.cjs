// SPDX-License-Identifier: MIT
// Real WebView UI code via the shared DOM double and real native arithmetic
// via the in-memory catalog fixture. No Android SDK, accounts or sockets.
"use strict";
const assert=require("node:assert/strict");
const {spawnSync}=require("node:child_process");
const {setup}=require("../../shared/tests/context.cjs");
const driver=require("../../shared/tests/driver-path.cjs")("catalog");

function native(...commands) {
  const input=[...commands,{op:"fixture.trace"}].map(c=>JSON.stringify(c)).join("\n")+"\n";
  const run=spawnSync(driver,[],{input,encoding:"utf8"});
  assert.equal(run.status,0,run.stderr||run.error?.message);
  const rows=run.stdout.trim().split("\n").map(s=>JSON.parse(s));
  assert.deepEqual(rows.pop().value,[],"unexpected transport");
  return rows;
}
function connect(app) {
  app.bridge.calculate=(q,done)=>{
    assert.deepEqual(Object.keys(q).sort(),["a","b","id","op","operation"]);
    const [reply]=native(q);
    done(reply.value,reply.error);
  };
}
const enter=app=>app.button("calculator",app.ids.welcome).click();
const box=app=>app.panel.querySelector("input");
const results=app=>app.panel.walk().filter(e=>e.classList.contains("assistant")).map(e=>e.querySelector(".prose").textContent);
async function evaluate(app,text) {
  box(app).value=text;
  await app.panel.querySelector("form").events.submit({preventDefault(){}});
}
async function local(lang) {
  const app=setup("android",lang,{prefs:{persistent:true}}),{api,ids,panel,store,button,t,requests}=app;
  api.setConfig({revision:1,services:[],proxies:[]});
  const original=JSON.stringify(api.scope().state);
  ids.draft.value="Untouched draft";
  connect(app);
  assert.equal(t("calculator"),["Calculator","计算器","計算機"][lang]);
  await enter(app);
  assert(panel.open&&panel.textContent.includes(t("calculatorNote")));
  await evaluate(app,"18 * 24");
  assert.deepEqual(results(app),["432"]);
  await button("copy").click();
  assert.equal(requests.at(-1).text,"432");
  const first=store.index.items[0],originalRecord="thread-"+first.id;
  assert(first.calculator&&store[originalRecord].localOnly&&store[originalRecord].calculator);
  assert(!store.index.last&&!store.prefs);
  const projected=app.ctx.VeyTransferUI.projection({thread:store[originalRecord],notes:[],prefs:{},labels:api.lexicon.attachment});
  assert(!projected.profile.chat);
  await evaluate(app,"−5 + .5");
  assert.deepEqual(results(app),["432","-4.5"]);
  await button("branch").click();
  const branch=store.index.items[0].id;
  assert.notEqual(branch,first.id);
  assert.deepEqual(store["thread-"+branch].branch,{id:first.id,position:1});
  assert.deepEqual(results(app),["432"]);
  await evaluate(app,"６ ÷ ３");
  assert.deepEqual(results(app),["432","2"]);
  assert.equal(store[originalRecord].messages.at(-1).text,"-4.5");
  api.closePanel();
  await ids.history.walk().find(e=>e.kind==="button"&&e.textContent===first.title).click();
  assert.deepEqual(results(app),["432","-4.5"]);
  api.closePanel();
  assert.equal(ids.draft.value,"Untouched draft");
  assert.equal(JSON.stringify(api.scope().state),original);
  assert(!JSON.stringify(requests).includes("Untouched draft"));
  assert(requests.every(q=>["read","write","copy","calculate"].includes(q.op)));
  const share=api.shareVisible(store[originalRecord],"share");
  await app.decide("cancel");await share;
  assert(!requests.some(q=>q.op==="share"));
}
async function temporary() {
  const app=setup("android",0,{thread:{temporary:true},prefs:{mcpId:"mcp",searchId:"search",instructions:"Hidden"}});
  const {ids,api,bridge,requests,panel,button}=app;
  api.service().images=true;
  bridge.open=(_,done)=>done("Attached file");
  bridge.image=(_,done)=>done({token:"ImageToken",width:12,height:7,bytes:64,preview:""});
  await button("attach",ids.footnote).click();
  await api.attachImage();
  const attachments=ids.attachment.textContent;
  assert(attachments&&!ids.attachment.hidden);
  ids.draft.value="Original message";
  requests.length=0;
  connect(app);await enter(app);
  assert(panel.textContent.includes(app.t("privateNote")));
  box(app).value="12";
  await panel.walk().find(e=>e.kind==="button"&&e.textContent==="×").click();
  assert.equal(box(app).value,"12×");
  await evaluate(app,"12×3");
  await button("branch").click();
  await evaluate(app,"0.1 + 0.2");
  assert.deepEqual(results(app),["36","0.3"]);
  api.back();
  assert(!panel.open&&api.scope().state.temporary);
  assert.equal(ids.draft.value,"Original message");
  assert.equal(ids.attachment.textContent,attachments);
  assert(requests.every(q=>q.op==="calculate"));
  assert.deepEqual(app.store,{});
}
async function errors() {
  const app=setup("android",1),{api,panel,store,requests,bridge}=app;
  connect(app);await enter(app);
  for(const invalid of ["","2+3+4","2^3","1e3+1","(2+3)","3%2","1".repeat(101), "12² + 1"]) {
    await evaluate(app,invalid);
    assert(panel.textContent.includes(app.t("calculatorFormat")));
  }
  assert.equal(requests.length,0);
  await evaluate(app,"7 / -0");
  assert(panel.textContent.includes(app.t("calculatorZero")));
  await evaluate(app,"1234567890123456 + 1");
  assert(panel.textContent.includes(app.t("calculatorRange")));
  assert.deepEqual(store,{});
  bridge.write=(q,done)=>{
    if(q.record==="index")return done(null,"vault");
    store[q.record]=q.value;done(true);
  };
  bridge.erase=(q,done)=>{delete store[q.record];done(true);};
  await evaluate(app,"8-3");
  assert.deepEqual(store,{});
  assert.equal(api.scope().index.items.length,0);
  assert.equal(box(app).value,"8-3");
  assert(panel.textContent.includes(app.t("errorVault")));
  let release;
  bridge.calculate=(_,done)=>{release=()=>done(5);};
  const pending=evaluate(app,"8-3"),count=requests.length;
  api.closePanel();release();await pending;
  assert.equal(requests.length,count);
  assert(!panel.open&&api.scope().index.items.length===0);
}
async function storage() {
  const app=setup("android",2),{api,panel,store,bridge,requests,ids,t}=app;
  connect(app);
  await enter(app);await evaluate(app,"8-3");
  const original=JSON.stringify(store),entry=store.index.items[0];
  bridge.write=(q,done)=>{
    if(q.record==="index")return done(null,"vault");
    store[q.record]=q.value;done(true);
  };
  await evaluate(app,"12 / 3");
  assert.deepEqual(results(app),["5"]);
  assert.equal(JSON.stringify(store),original,"prior thread restored after an index failure");
  delete bridge.write;
  // Simulate a full history index. Don't leave an unreachable thread.
  const index=api.scope().index;
  index.padding="x".repeat(10*1024*1024);
  requests.length=0;
  await evaluate(app,"7 + 1");
  assert(panel.textContent.includes(t("contextRecord")));
  assert(!requests.some(q=>q.op==="write"));
  delete index.padding;
  api.closePanel();
  await api.freshChat(true);
  requests.length=0;
  await ids.history.walk().find(e=>e.kind==="button"&&e.textContent===entry.title).click();
  assert(panel.textContent.includes(t("privateNote")));
  await evaluate(app,"8 + 3");
  assert.deepEqual(results(app),["5","11"]);
  assert.equal(JSON.stringify(store),original);
  assert(requests.every(q=>q.op==="read"||q.op==="calculate"));
}
(async()=>{
  const q={id:"calc",op:"calculate",operation:"subtract",a:9,b:4};
  const rows=native(q,{...q,operation:"unknown"},{...q,a:false},{...q,extra:true},
    {...q,operation:"multiply",a:1e308,b:100},{op:"fixture.platform",platform:"windows"},q);
  assert.deepEqual(rows.map(r=>r.error||r.value),[5,"invalid","invalid","invalid","calculator_range",true,"invalid"]);
  for(let lang=0;lang<3;lang++) {
    assert(!setup("windows",lang).ids.welcome.querySelector(".calculator-entry"));
    assert(!setup("android",lang,{thread:{messages:[{role:"user",text:"Online"}]}}).ids.welcome.querySelector(".calculator-entry"));
    await local(lang);
  }
  await temporary();await errors();await storage();
  console.log("Offline calculator checks passed across three languages, normal and temporary sessions, and both host profiles.");
})().catch(e=>{console.error(e);process.exitCode=1;});
