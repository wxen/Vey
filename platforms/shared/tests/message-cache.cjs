// SPDX-License-Identifier: MIT
// Shared renderer and a synthetic, in-process RPC dispatcher. No account or browser.
"use strict";
const assert=require("node:assert/strict");
const {setup}=require("./context.cjs");
const control=(app,key)=>app.panel.walk().find(el=>el.attrs["aria-label"]===app.t(key));
const submit=app=>app.panel.querySelector("form").events.submit({preventDefault(){}});
const model={id:"local",name:"Messages",provider:"anthropic",model:"claude-sonnet-5-6",
  baseURL:"https://messages.invalid/v1",stream:false};
async function settings(host,lang) {
  const app=setup(host,lang),{api,bridge,t}=app;
  let saved;
  bridge["service.save"]=(q,done)=>{
    saved=q.value;
    done({services:[saved],proxies:[],revision:7});
  };
  const edit=(s={...model})=>{
    api.serviceEditor(s,api.closePanel);
    return control(app,"messageCache");
  };
  const cache=edit();
  assert.equal(cache.value,"auto");
  assert.deepEqual(cache.children.map(x=>x.value),["auto","off","prefix","conversation"]);
  assert(!cache.parentElement.hidden && cache.parentElement.textContent.includes(t("cacheScope")));
  cache.value="conversation";
  await submit(app);
  assert.equal(saved.messageCache,"conversation");
  const renamed=edit(saved);
  assert.equal(renamed.value,"conversation");
  control(app,"name").value="Renamed";await submit(app);
  assert.equal(saved.messageCache,"conversation");
  for(const option of ["off","prefix","conversation"])for(const field of ["modelId","url","api"]) {
    const picker=edit({...model,messageCache:option});
    const entry=control(app,field);
    entry.value=field==="url"?"https://other.invalid/v1":"changed";
    entry.events.input();
    assert.equal(picker.value,"off");
    assert(picker.children.slice(2).every(option=>option.disabled));
    await submit(app);
    assert.equal(saved.messageCache,"off");
  }
  const provider=edit({...model,messageCache:"conversation"});
  const format=control(app,"format");
  format.value="openai";format.events.change();
  assert(provider.parentElement.hidden && provider.value==="off");
  const other=edit({provider:"mcp"});
  assert(other.parentElement.hidden);
}
async function send(host,lang,temporary) {
  const app=setup(host,lang,{prefs:{tools:false,notes:false,confirmEvery:true},thread:{temporary}});
  const {api,ids,bridge,decide}=app;
  api.setConfig({revision:8,services:[{...model,messageCache:"conversation"}],proxies:[]});
  bridge["context.preview"]=(q,done)=>done({source:model.id,id:model.id,switched:false,
    input_budget:16384,estimated:20,toolScope:{tools:false,mcpId:"",searchId:"",readId:""}});
  let call;
  bridge.chat=(q,done)=>{call=q;done({text:"Ready.",info:{}});};
  ids.draft.value="Fixture";
  const sent=api.sendMessage();
  await decide();await sent;
  assert(call && !Object.hasOwn(call,"messageCache"));
  assert.equal(call.interactiveChat===true,!temporary);
}
(async()=>{
  for(const host of ["android","windows"])for(let lang=0;lang<3;lang++){
    await settings(host,lang);
    for(const temporary of [false,true])await send(host,lang,temporary);
  }
  console.log("Messages cache settings and dispatch checks passed on six host and language combinations.");
})().catch(e=>{console.error("Synthetic UI check failed",e.name,e.stack?.split("\n").find(line=>line.includes("message-cache.cjs:"))?.split(":").slice(-2).join(":"));process.exitCode=1;});
