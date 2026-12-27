// SPDX-License-Identifier: MIT
// Two renderer profiles use the actual native store, catalog validator,
// provider codecs and tool coordinator. No test talks to a real service.
"use strict";
const {spawn}=require("node:child_process");
const {createInterface}=require("node:readline");
const {setup}=require("./context.cjs");
const driverPath=require("./driver-path.cjs");
const worker=spawn(driverPath("catalog"),[],{stdio:["pipe","pipe","inherit"]});
const pending=[];
let seq=0,checks=0;
const done=new Promise(resolve=>worker.on("exit",resolve));
const lines=createInterface({input:worker.stdout});
lines.on("line",line=>pending.shift()(JSON.parse(line)));
function check(ok,why) {checks++;if(!ok)throw Error("Catalog: "+why);}
const call=op=>new Promise(resolve=>{
  pending.push(resolve);
  worker.stdin.write(JSON.stringify({id:"fixture-"+(++seq),...op})+"\n");
});
async function run(op,args={},error="") {
  const packet=await call({op,...args});
  check(error?packet.error===error:packet.ok,op+" "+(packet.error||"ok"));
  return packet.value;
}
const wait=async condition=>{
  for(let i=0;i<240;i++) {
    if(condition())return;
    await new Promise(resolve=>setTimeout(resolve,5));
  }
  throw Error("Catalog render timeout");
};
const desc={en:"Check gateway",zh:"核对网关",ja:"ゲートウェイを確認"};
const row=(id="shared",adapter="openai",version="1.0.0")=>({id,name:"Same name",adapter,kind:"model-provider",
  version,description:desc});
const body=(...items)=>({raw:JSON.stringify({schema:1,plugins:items})});
const left="https://one.invalid/registry/index.json",right="https://two.invalid/registry/index.json";
const alternate="https://mirror.invalid/feed",other="https://changed.invalid/index.json";
const primary="https://raw.githubusercontent.com/wxen/vey-plugins/main/index.json";
const mirror="https://gitee.com/wxever/vey-plugins/raw/main/index.json";
const apiURL="https://model.invalid/v1";
const find=(root,key,t)=>root.walk().find(e=>e.kind==="button"&&e.textContent===t(key));
const select=(root,klass)=>root.walk().filter(e=>e.classList.contains(klass));
const registry=(id,baseURL,mirrorURL="")=>({id,baseURL,name:"Publisher",provider:"registry",mirrorURL});
const pin=(sourceId,item)=>({sourceId,entry:item,pluginId:item.id});
const binding=(sourceId,e)=>({sourceId,id:e.id,adapter:e.adapter});
const trace=()=>run("fixture.trace");
async function appFor(platform,lang) {
  await run("fixture.platform",{platform});
  const prefs=await run("read",{record:"prefs"});
  const app=setup(platform,lang,{prefs:prefs||{}});
  app.api.setConfig(await run("config"));
  for(const op of ["catalog.read","catalog.refresh","catalog.delete","plugin.install","plugin.remove","service.save",
    "service.delete","write","read","config","probe","chat","research","merge","effort.preview","context.preview"])
    app.bridge[op]=async(q,reply)=>{const answer=await call(q);reply(answer.value,answer.error);};
  const decide=app.decide;
  app.decide=async(...args)=>{await wait(()=>app.confirm.open);await decide(...args);};
  app.show=async()=>{
    app.api.plugins(null);
    await wait(()=>find(app.panel,"refresh",app.t)?.disabled===false);
  };
  app.card=(source,id)=>select(app.panel,"catalog-entry").find(e=>e.attrs["data-source"]===source&&e.attrs["data-plugin"]===id);
  app.install=async(source,id)=>{
    const b=find(app.card(source,id),"install",app.t);check(b&&!b.disabled,"install available");await b.click();
    check(find(app.card(source,id),"uninstall",app.t),"installed");
  };
  app.f=key=>find(app.panel,key,app.t);
  return app;
}
async function scenario(platform,lang) {
  await run("fixture.seed",{records:{}});
  let app=await appFor(platform,lang);
  const {api,panel,t,ids}=app;
  const config=()=>api.scope().config;
  await app.show();
  check((await trace()).length===0,"no network on open");
  const initial=select(panel,"catalog-entry");
  check(initial.length===2&&initial[0].attrs["data-plugin"]==="local-text"&&initial[1].attrs["data-plugin"]==="sub2api",
    "exact bundled order");
  await app.install("official","sub2api");
  check(config().installations.length===1,"first install");
  await find(app.card("official","sub2api"),"configure",t).click();
  check(panel.querySelector("form").walk().filter(e=>e.kind==="input"&&["url","password"].includes(e.type)).every(e=>!e.value),
    "no default destination or secret");
  check(panel.querySelector("select").children.map(o=>o.value).join(",")==="openai,openai-responses,anthropic",
    "Sub2API route choices");
  api.closePanel();
  const insert=async(profile)=>{
    api.setConfig(await run("service.save",{value:profile}));
    return config().services.find(x=>x.id===profile.id).sourceId;
  };
  const a=await insert(registry("left",left,alternate)),b=await insert(registry("right",right));
  check(a!==b&&a!=="official"&&b!=="official","stable catalog identities");
  const adapters=["openai","openai-responses","anthropic","google","deepseek","sub2api"];
  const special={...row("plain"),name:"<b>Text</b>"};
  const feed={
    [left]:body(row("shared","google"),row("sub2api","openai"),special,...adapters.map((type,i)=>row("case-"+i,type))),
    [right]:body(row("shared","anthropic"),row("sub2api","sub2api"))
  };
  await run("fixture.feed",{feeds:feed});
  await app.show();
  await app.f("refresh").click();
  check((await trace()).map(r=>r.url).join(",")===[primary,left,right].join(","),"one refresh per catalog");
  check(app.card(a,"shared")&&app.card(b,"shared")&&app.card("official","sub2api"),"collisions coexist");
  check(app.card(a,"plain").textContent.includes("<b>Text</b>")&&!app.card(a,"plain").querySelector("b"),
    "names stay inert");
  check(app.card(b,"shared").textContent.includes(desc[["en","zh","ja"][lang]]),"localized description");
  await app.install(a,"shared");
  await app.install(b,"shared");
  await app.install(a,"sub2api");
  const old=api.permissionKey({id:"before"});
  await app.install(b,"sub2api");
  check(old!==api.permissionKey({id:"before"})&&config().installations.length===5,"installations and consent invalidation");
  const search=panel.walk().find(e=>e.type==="search");
  search.value=b;search.events.input();
  check(select(panel,"catalog-entry").every(e=>e.attrs["data-source"]===b)&&select(panel,"catalog-entry").length===2,
    "filter by source");
  search.value="";search.events.input();
  const only=panel.querySelector("input").type==="checkbox"?panel.querySelector("input"):panel.walk().find(e=>e.type==="checkbox");
  only.checked=true;await only.events.change({});
  check(select(panel,"catalog-entry").length===5,"installed filter retains hidden entries");
  only.checked=false;await only.events.change({});
  const operator=config().installations.find(p=>p.sourceId===a&&p.entry.id==="shared");
  await find(app.card(a,"shared"),"configure",t).click();
  const form=panel.querySelector("form"),provider=form.querySelector("select");
  check(provider.value==="google"&&provider.children.length===1,"locked adapter");
  const fields=form.walk().filter(e=>e.kind==="input"&&e.type!=="checkbox");
  check(fields.every(e=>!e.value),"all service fields blank");
  fields[0].value="QA Google";fields[1].value=apiURL;fields[3].value="demo";
  const flag=form.walk().find(e=>e.classList.contains("toggle")&&e.textContent.startsWith(t("stream"))).querySelector("input");
  flag.checked=false;await flag.events.change({});
  await form.events.submit({preventDefault(){}});
  await wait(()=>app.card(a,"shared")&&app.f("refresh")?.disabled===false);
  const service=config().services.find(s=>s.name==="QA Google");
  check(service?.binding.sourceId===a&&service.binding.id==="shared"&&!service.plugin,"model bound to one installation");
  const before=config().revision;
  await find(app.card(a,"shared"),"uninstall",t).click();
  check(ids.toast.textContent===t("pluginInUse")&&config().revision===before,"exact used pin protected");
  await find(app.card(b,"shared"),"uninstall",t).click();
  check(find(app.card(a,"shared"),"uninstall",t)&&find(app.card(b,"shared"),"install",t),
    "other publisher removable");
  await run("plugin.remove",{...pin(a,operator.entry),revision:config().revision},"pluginInUse");
  await run("service.save",{value:{...service,provider:"openai"}},"catalog_changed");
  await run("service.save",{value:{...service,binding:binding(b,row("sub2api","sub2api"))}},"catalog_changed");
  await run("service.save",{value:{...service,binding:null}},"catalog_changed");
  // An updated feed never chooses a new adapter or rolls back an installed version.
  feed[left]=body(row("shared","openai","2.0.0"),row("sub2api","openai","1.0.1"));
  feed[right]={status:403};feed[primary]={status:503};
  await run("fixture.feed",{feeds:feed});
  await app.f("refresh").click();
  check(app.card(a,"shared").textContent.includes(t("adapterChanged"))&&app.card(a,"shared").textContent.includes("google"),
    "new adapter refused");
  check(app.card(b,"sub2api").textContent.includes(t("cachedIndex")),"last-known-good on failure");
  check((await trace()).some(r=>r.url===mirror)&&app.card("official","sub2api").textContent.includes(t("usingMirror")),
    "mirror does not replace publisher");
  await run("plugin.install",{revision:config().revision,...pin(a,row("shared","openai","2.0.0"))},"adapter_changed");
  const updateButton=()=>app.card(a,"sub2api").walk().find(e=>e.kind==="button"&&e.textContent.includes(t("updatePlugin")));
  let action=updateButton().click();await app.decide("cancel");await action;
  check(app.card(a,"sub2api").textContent.includes("1.0.0"),"declined update");
  action=updateButton().click();await app.decide("updatePlugin");await action;
  check(config().installations.some(p=>p.sourceId===a&&p.entry.version==="1.0.1"),"explicit update");
  const drift={...row("sub2api","openai","1.0.1"),name:"Republished without a version"};
  feed[left]=body(drift);
  await run("fixture.feed",{feeds:feed});await app.f("refresh").click();
  check(app.card(a,"sub2api").textContent.includes(t("pluginDrift"))&&
    !app.card(a,"sub2api").textContent.includes(drift.name)&&!updateButton(),"no silent same-version replacement");
  await run("plugin.install",{revision:config().revision,...pin(a,drift)},"catalog_changed");
  feed[left]={status:503};feed[alternate]=body(row("sub2api","openai","0.9.0"));
  await run("fixture.feed",{feeds:feed});await app.f("refresh").click();
  check(app.card(a,"shared").textContent.includes(t("pinRetained"))&&!updateButton()&&
    app.card(a,"sub2api").textContent.includes(t("olderPlugin")),"unlisted visible, downgrade blocked");
  await run("plugin.install",{revision:config().revision,...pin(a,row("sub2api","openai","0.9.0"))},"catalog_changed");
  const previous=config().revision;
  const nextSource=await insert(registry("left",other));
  check(nextSource!==a,"address change isolates previous source");
  const moved=await run("catalog.read",{sourceId:nextSource,revision:config().revision});
  check(moved.items.length===0,"no cache carried to new origin");
  await run("plugin.remove",{...pin(a,operator.entry),revision:previous},"catalog_changed");
  check(config().services.find(s=>s.id===service.id).binding.sourceId===a,"existing service not rebound");
  check(!config().services.some(s=>s.provider==="registry"&&s.sourceId===a),"previous publisher disconnected");
  api.closePanel();
  app=await appFor(platform,lang);
  await app.show();
  check(app.card(a,"shared").textContent.includes(t("detachedCatalog"))&&app.card(a,"sub2api"),
    "offline restart retains detached installations");
  const reloaded=app.api.scope().config;
  await find(app.card(a,"sub2api"),"uninstall",t).click();
  check(!app.card(a,"sub2api")&&app.card(a,"shared")&&app.card(b,"sub2api")&&app.card("official","sub2api"),
    "uninstall detached pin independently");
  const current=app.api.scope().config;
  app.api.setConfig(await run("service.delete",{value:{id:service.id}}));
  await app.show();await find(app.card(a,"shared"),"uninstall",t).click();
  check(!app.card(a,"shared")&&current.revision>reloaded.revision,"orphan removable after exact service deletion");
}
async function adapters(platform,lang) {
  await run("fixture.seed",{records:{}});
  const app=await appFor(platform,lang),{api,panel,t,ids,decide}=app;
  const config=()=>api.scope().config;
  api.setConfig(await run("service.save",{value:registry("catalog",left)}));
  const source=config().services[0].sourceId;
  const types=["openai","openai-responses","anthropic","google","deepseek","sub2api"];
  const list=types.map((format,i)=>row(i===0?"sub2api":i===1?"local-text":"adapter-"+i,format));
  await run("fixture.feed",{feeds:{[left]:body(...list)}});
  await app.show();await app.f("refresh").click();
  for(const [i,entry] of list.entries()) {
    await app.install(source,entry.id);
    await find(app.card(source,entry.id),"configure",t).click();
    const form=panel.querySelector("form");
    const type=form.querySelector("select");
    const expected=entry.adapter==="sub2api"?"openai":entry.adapter;
    check(type.value===expected&&type.children.length===(entry.adapter==="sub2api"?3:1),"declared adapter only");
    const fields=form.walk().filter(e=>e.kind==="input"&&e.type!=="checkbox");
    check(fields.length===5&&fields.every(x=>!x.value)&&fields[4].disabled,"empty service and inactive custom window");
    fields[0].value="Test model "+i;
    fields[1].value=apiURL;
    fields[3].value="model-"+i;
    const stream=form.walk().find(e=>e.classList.contains("toggle")&&e.textContent.startsWith(t("stream"))).querySelector("input");
    stream.checked=false;await stream.events.change({});
    await form.events.submit({preventDefault(){}});
    await wait(()=>app.card(source,entry.id)&&app.f("refresh")?.disabled===false);
    const active=api.service();
    check(active.provider===expected&&active.binding.sourceId===source&&active.binding.id===entry.id&&
         !active.hasKey&&active.baseURL===apiURL&&active.plugin===(i===5?"sub2api":""),"service binding and format");
    api.closePanel();
    const sent=(await trace()).length;
    ids.draft.value="Synthetic request";
    const send=api.sendMessage();
    await decide("send");
    await send;
    const request=(await trace()).slice(sent);
    const expectedPath=["/chat/completions","/responses","/messages",":generateContent","/chat/completions","/chat/completions"][i];
    check(api.scope().state.messages.at(-1).text==="OK"&&request.length===1&&request[0].method==="POST"&&
       request[0].url.startsWith("https://model.invalid/")&&request[0].url.endsWith(expectedPath),"real provider routing "+expected);
    if(i===0||i===5) {
      const before=(await trace()).length;
      const info=await run("probe",{serviceId:active.id});
      const issued=(await trace()).slice(before);
      check(issued.length===(i===0?1:2)&&issued[0].url.endsWith("/models"),"probe follows adapter, never name");
      if(i===5)check(info.usage.remaining===7&&issued[1].url.endsWith("/usage"),"Sub2API usage");
    }
    await app.show();
  }
  check(config().installations.length===6&&config().services.filter(s=>s.binding).length===6,"six installations coexist");
  // Changing the source cannot convert an already connected Sub2API profile.
  const saved=config().services.at(-1);
  const id=saved.id;
  api.setConfig(await run("service.delete",{value:{id:"catalog"}}));
  check(config().installations.length===6&&config().services.find(s=>s.id===id).binding.sourceId===source,
        "repository removal leaves pins and model connections");
  await app.show();
  check(app.card(source,list[5].id).textContent.includes(t("detachedCatalog")),"removed publisher visible");
  await run("plugin.remove",{...pin(source,list[5]),revision:config().revision},"pluginInUse");
  await run("service.save",{value:{...saved,binding:binding("official",row("sub2api","sub2api"))}},"catalog_changed");
}
async function upgrade(platform,lang) {
  const old={id:"old-model",provider:"anthropic",name:"Existing gateway",plugin:"sub2api",model:"stable",stream:false,
             baseURL:"https://old.invalid/v1",apiKey:"",proxyId:"",fallback:false};
  const prefs={plugin:{source:"publisher",registryId:"repo","id":"sub2api",name:"Sub2API",version:"1.1.2",description:desc},
               repositories:[left,right,left],model:old.id,theme:"dark",language:["en","zh","ja"][lang]};
  const records={"data-prefs":prefs,services:{revision:11,proxies:[],services:[old,registry("repo",left)]}};
  await run("fixture.seed",{records});
  const app=await appFor(platform,lang),{api,panel,t}=app;
  const config=()=>api.scope().config;
  check(config().installations.length===1&&config().installations[0].sourceId==="legacy"&&
    config().installations[0].entry.version==="1.1.2","earlier profile retained without guessed binding");
  check(config().revision===12&&config().publicCatalogs.length===2&&config().services[1].sourceId==="migrated-1",
    "one-time independent migration");
  check(api.scope().preferences.theme==="dark"&&api.service().id===old.id&&api.service().binding.sourceId==="legacy",
    "working configuration survives");
  await app.show();
  check(app.card("legacy","sub2api").textContent.includes(t("legacyInstall"))&&!(await trace()).length,
    "unknown source marked offline");
  await app.install("official","sub2api");
  await find(app.card("official","sub2api"),"uninstall",t).click();
  check(config().installations.length===1&&api.service().baseURL===old.baseURL,"new publisher never owns earlier profile");
  api.closePanel();
  api.serviceEditor(api.service(),api.closePanel);
  const form=panel.querySelector("form");
  check(form.querySelector("select").value===old.provider&&form.walk().find(e=>e.type==="url").value===old.baseURL,
    "old operator settings editable");
  await form.events.submit({preventDefault(){}});
  check(config().services[0].binding.sourceId==="legacy"&&api.service().provider==="anthropic",
    "legacy service round trip");
  const response=await run("chat",{serviceId:old.id,approvedService:old.id,approvedRevision:config().revision,
      messages:[{role:"user",content:"Synthetic"}]});
  check(response.text==="OK"&&(await trace()).at(-1).url==="https://old.invalid/v1/messages","legacy endpoint unchanged");
  const first=config().publicCatalogs[0].sourceId;
  await run("fixture.feed",{feeds:{[left]:body(row()),[right]:body(row())}});
  await app.show();await app.f("refresh").click();
  check(app.card(first,"shared")&&app.card(config().publicCatalogs[1].sourceId,"shared")&&
    app.card("migrated-1","shared"),"legacy public source identities");
  await app.install(first,"shared");
  const current=await run("catalog.delete",{sourceId:first,revision:config().revision});
  check(current.publicCatalogs.length===1&&current.installations.some(pin=>pin.sourceId===first),"public deletion preserves installs");
  const again=await run("config");
  check(again.revision===current.revision&&again.publicCatalogs.length===1,"legacy data cannot resurrect a removed source");
  // Earlier users could remove the selected catalog while keeping a bound service.
  await run("fixture.seed",{records:{services:records.services}});
  const orphan=await run("config");
  check(orphan.installations.length===1&&orphan.services[0].binding.sourceId==="legacy","legacy service with missing pin");
}
async function cacheIntegrity() {
  await run("fixture.seed",{records:{}});
  let config=await run("service.save",{value:registry("one",left,alternate)});
  const source=config.services[0].sourceId;
  const load=()=>({sourceId:source,revision:config.revision});
  await run("fixture.feed",{feeds:{[left]:body(row()),[alternate]:body(row("mirror"))}});
  const good=await run("catalog.refresh",load());
  check(good.sourceId===source&&good.items.length===1,"valid snapshot");
  for(const bad of [{raw:'{"schema":1,"plugins":[]}'},{raw:'{"schema":1,"schema":1,"plugins":[]}'},
       body(row(),{...row("extra"),url:"https://bad.invalid"}),body(row(),row("shared","google")),body({...row(),kind:"binary"}),
       body({...row(),description:{en:"Missing languages"}}),{raw:" ".repeat(512*1024+1)}]) {
    const before=(await trace()).length;
    await run("fixture.feed",{feeds:{[left]:bad,[alternate]:body(row("mirror"))}});
    await run("catalog.refresh",load(),bad.raw.length>512*1024?"large":"catalog");
    const kept=await run("catalog.read",load());
    check(JSON.stringify(kept.items)===JSON.stringify(good.items)&&(await trace()).length===before+1,
      "invalid data neither evicts valid cache nor tries mirror");
  }
  await run("plugin.install",{...load(),...pin(source,{...row(),name:"Unreviewed change"})},"catalog_changed");
  await run("read",{record:"catalog-"+source},"invalid");
  await run("write",{record:"catalog-"+source,value:{}},"invalid");
  await run("fixture.fail");
  await run("plugin.install",{...load(),...pin(source,row())},"vault");
  check(!(await run("config")).installations.length,"storage failure kept prior install list");
  config=await run("plugin.install",{...load(),...pin(source,row())});
  await run("plugin.remove",{revision:config.revision-1,...pin(source,row())},"catalog_changed");
  // Changing the publisher never carries old pins or cache into its replacement.
  config=await run("service.save",{value:registry("one",other)});
  const current=config.services[0].sourceId;
  check(current!==source&&config.installations[0].sourceId===source,"new publisher identity");
  await run("catalog.read",load(),"catalog_changed");
  const fresh=await run("catalog.read",{sourceId:current,revision:config.revision});
  check(fresh.items.length===0,"replacement cache empty");
  await run("fixture.feed",{feeds:{[primary]:body(row("local-text","google"))}});
  await run("catalog.refresh",{sourceId:"official",revision:config.revision},"catalog");
  const builtin=await run("catalog.read",{sourceId:"official",revision:config.revision});
  const local=builtin.items.find(r=>r.id==="local-text");
  config=await run("plugin.install",{...pin("official",local),revision:config.revision});
  await run("service.save",{value:{id:"escape",provider:"openai",model:"demo",name:"Disabled",
    baseURL:"https://remote.invalid/v1",binding:binding("official",local)}},"local_route");
  check((await trace()).every(r=>!r.url.includes("remote.invalid")),"no remote escape from official local profile");
}
async function localConnection(platform,lang) {
  await run("fixture.seed",{records:{"data-prefs":{model:"remote",searchId:"search",mcpId:"bridge",confirmEvery:false,
    hold:true,language:["en","zh","ja"][lang]}}});
  await run("service.save",{value:{id:"remote",provider:"openai",name:"Cloud",model:"server",apiKey:"",
    stream:false,baseURL:"https://remote.invalid/v1"}});
  for(const [id,provider] of [["search","exa"],["bridge","mcp"]])
    await run("service.save",{value:{id,provider,name:id,baseURL:"https://"+id+".invalid"}});
  const app=await appFor(platform,lang);
  const {api,ids,panel,t,decide,requests,ctx}=app;
  await app.show();await app.install("official","local-text");
  const official=app.card("official","local-text");
  check(official.textContent.includes(t(platform==="windows"?"localWindows":"localAndroid")),"host-specific requirements");
  await find(official,"configure",t).click();
  const form=panel.querySelector("form");
  const fields=form.walk().filter(e=>e.kind==="input"&&e.type!=="checkbox");
  const desktop=platform==="windows";
  const root=(desktop?"http":"https")+"://127.0.0.1:19648/v1";
  check(fields[1].value===(desktop?root:"")&&fields[3].value==="vey-local"&&fields[2].value===""&&fields[2].required,
    "only the official desktop connector prefills a local address, never a key");
  check(form.walk().find(e=>e.kind==="select"&&e.attrs["aria-label"]===t("proxy")).disabled,"local proxy disabled");
  const credential=require("node:crypto").randomBytes(20).toString("hex");
  fields[2].value=credential;
  const stream=form.walk().find(e=>e.classList.contains("toggle")&&e.textContent.startsWith(t("stream"))).querySelector("input");
  stream.checked=false;await stream.events.change({});
  if(!desktop) {
    fields[1].value="http://127.0.0.1:19648/v1";
    await form.events.submit({preventDefault(){}});
    check(form.querySelector(".error").textContent===t("localRoute")&&fields[2].value===credential,
      "Android refuses cleartext without sending");
  }
  fields[1].value=root;
  await form.events.submit({preventDefault(){}});
  await wait(()=>app.card("official","local-text")&&app.f("refresh")?.disabled===false);
  const current=api.service();
  check(current.localOnly&&current.baseURL===root&&current.binding.sourceId==="official"&&current.hasKey&&
    !current.apiKey&&!current.images&&!current.fallback&&!current.proxyId,"local classification from native endpoint");
  check(!JSON.stringify(api.scope().config).includes(credential),"operator key absent from public profile");
  api.closePanel();
  api.serviceEditor(current,api.closePanel);
  check(!find(panel,"verify",t)&&panel.walk().find(e=>e.type==="password").value==="","no service discovery or saved secret");
  api.closePanel();
  check(ids.modes.textContent.includes(t("local"))&&!ids.modes.textContent.includes("bridge")&&
      !ids.modes.textContent.includes(t("webSearch")),"no external tool badges");
  api.scope().platform.dictation=true;
  await api.startListening();await api.attachImage();
  check(!requests.some(q=>["listen","image","speak"].includes(q.op)),"no microphone, voice or camera activity");
  ids.draft.value="Local answer";
  const inspect=dialog=>{
    check(dialog.textContent.includes(root)&&dialog.textContent.includes(t("localBoundary"))&&
      !dialog.textContent.includes(credential)&&!dialog.textContent.includes("bridge.invalid")&&
      !dialog.textContent.includes("search.invalid")&&!dialog.textContent.includes("remote.invalid"),
      "only current local service identified");
    check(dialog.textContent.includes(t("localPlain"))===desktop,"plain HTTP notice");
  };
  const canceled=api.sendMessage();await decide("cancel",inspect);await canceled;
  check(!api.scope().state.localOnly&&!(await trace()).length,"cancel keeps unsent thread unrestricted");
  let sending=api.sendMessage();await decide("send",inspect);await sending;
  const local=api.scope().state;
  check(local.localOnly&&local.messages.at(-1).text==="OK"&&!requests.filter(q=>q.op==="chat").some(q=>q.publicReads),"local thread and one-time approval");
  const saved=await run("read",{record:"thread-current"});
  check(saved.localOnly&&!JSON.stringify(saved).includes("toolActivity"),"local flag persists without live tool counts");
  await app.button("diagnostics",api.turn(local.messages.at(-1),1)).click();
  check(panel.textContent.includes(t("toolsInFirstRequest")+"2")&&panel.textContent.includes(t("toolCallsProposed")+"0")&&
    panel.textContent.includes(t("toolCallsStarted")+"0")&&!panel.textContent.includes(credential),
    "the bundled local model gets both local tools and proposes neither");
  api.closePanel();
  check(!find(api.turn(local.messages.at(-1),1),"speak",t),"no implicit TTS for local history");
  const transfer=ctx.VeyTransferUI.projection({thread:local,notes:[],prefs:api.scope().preferences,labels:api.lexicon.attachment});
  check(!transfer.profile.chat&&transfer.excluded.includes("localTransfer"),"local chat cannot silently lose its boundary");
  let refused=false;
  try {ctx.VeyTransfer.validate({version:1,notes:[],chat:{localOnly:true,title:"test",messages:[{role:"user",text:"hello"}]}});}
  catch {refused=true;}
  check(refused,"transfer rejects unrecognized local scope flags");
  const exported=api.shareVisible(local,"export");await decide("cancel");await exported;
  check(!requests.some(q=>q.op==="export"),"external copy requires an explicit decision");
  const optIn=api.shareVisible(local,"export");await decide("export");await optIn;
  check(requests.filter(q=>q.op==="export").length===1,"explicit local export available");
  const research=api.chooseResearch();await wait(()=>app.confirm.open);await decide("yes",dialog=>{
    const count=dialog.querySelector("select");
    count.value="3";count.events.change({});
    check(dialog.textContent.includes(t("workerLocal"))&&dialog.walk().filter(e=>e.kind==="select").length===1,
      "on-device analysis cannot select a preset");
  });await research;
  ids.draft.value="Investigate locally";
  sending=api.sendMessage();await wait(()=>app.confirm.open);await decide("send",dialog=>{
    inspect(dialog);
    check(!dialog.walk().some(e=>e.type==="checkbox")&&!dialog.textContent.includes(t("researchSearch")),
      "research cannot opt into external search");
  });await sending;
  await app.button("diagnostics",api.turn(local.messages.at(-1),3)).click();
  check(!panel.textContent.includes(t("toolsInFirstRequest")),"research never presents one worker's menu as a turn total");
  api.closePanel();
  const sent=await trace();
  check(sent.length===5&&sent.every(r=>r.local&&r.url===root+"/chat/completions"&&r.method==="POST"),
    "single and multi-pass local dispatch only");
  check(requests.filter(q=>q.op==="chat").every(q=>q.approvedLocal&&!q.mcpId&&!q.searchId&&!q.approvedResearchSearch),
    "no hidden connector IDs in a local run");
  api.scope().preferences.model="remote";api.renderControls();
  check(ids.footnote.textContent.includes(t("localConversation")),"remote switch warning");
  ids.draft.value="Do not forward";
  let blocked="";
  try {await api.sendMessage();}catch(e){blocked=e.error;}
  check(blocked==="local_conversation"&&(await trace()).length===5,"remote continuation blocked before any RPC");
  ids.draft.value="";blocked="";
  try {await api.branch(0,true,true);}catch(e){blocked=e.error;}
  check(blocked==="local_conversation"&&(await trace()).length===5,"remote retry cannot replay local text");
  await api.branch(0,true);
  check(api.scope().state.localOnly&&ids.draft.value==="Local answer","editable branch preserves local scope");
  ids.draft.value="";await api.freshChat();
  check(!api.scope().state.localOnly&&api.scope().preferences.searchId==="search"&&api.scope().preferences.mcpId==="bridge",
    "new chat restores ordinary configured route without changing user preferences");
}

async function analysisModes(platform,lang) {
  await run("fixture.seed",{records:{}});
  for(const [id,model] of [["flash","deepseek-v4-flash"],["pro","deepseek-v4-pro"]])
    await run("service.save",{value:{id,name:id,model,provider:"deepseek",baseURL:"https://api.deepseek.com",stream:false}});
  const app=await appFor(platform,lang);
  const {api,t,ids,requests,decide,button,confirm,panel}=app;
  const prefs=api.scope().preferences;
  prefs.confirmEvery=false;
  const setting=dialog=>dialog.walk().find(e=>e.kind==="select"&&e.attrs["aria-label"]===t("workerMode"));
  const change=(box,value)=>{box.value=value;box.events.change();};
  const editor=async(inspect,commit=true)=>{
    const pending=api.scope().research?api.editResearch():api.chooseResearch();
    await wait(()=>confirm.open);
    await decide(commit?"yes":"cancel",inspect);
    await pending;
  };
  const hold=async(inspect,send=true)=>{
    const pending=api.sendMessage();
    await wait(()=>confirm.open);
    await decide(send?"send":"cancel",inspect);
    await pending;
  };
  await editor(dialog=>{
    const mode=setting(dialog);
    check(mode.value==="standard"&&mode.children.length===3&&dialog.textContent.includes(t("effortDefault")),
      "official Flash starts with inherited settings");
    change(mode,"extended");
    check(dialog.textContent.includes("max_tokens = 8192")&&dialog.textContent.includes("reasoning_effort = high")&&
      dialog.textContent.includes(t("workerExtendedNote")),"fixed limit and mapped effort disclosed");
    change(mode,"fast");
    check(dialog.textContent.includes("thinking.type = disabled")&&dialog.textContent.includes("max_tokens = 2048")&&
      !dialog.textContent.includes("reasoning_effort")&&dialog.textContent.includes(t("workerFastNote")),"fast preview");
    button("researchReset",dialog).click();
    check(mode.value==="standard","reset restores compatibility");
    change(dialog.querySelector("select"),"2");change(mode,"fast");
    dialog.querySelector("textarea").value="Angle retained";
  });
  check(!(await trace()).length&&ids.modes.textContent.includes(t("workerFast")),"preview never dispatches");
  prefs.model="pro";api.renderControls();
  await editor(dialog=>{
    check(setting(dialog).value==="standard"&&setting(dialog).children.length===2&&
      dialog.querySelector("textarea").value==="Angle retained"&&dialog.querySelector("select").value==="2",
      "model change clears only the preset");
  },false);
  prefs.model="flash";api.renderControls();
  await editor(dialog=>{
    check(setting(dialog).value==="standard","switching back does not revive stale consent");
    change(setting(dialog),"fast");
  });
  const inspect=dialog=>{
    check(dialog.textContent.includes(t("workerFast"))&&dialog.textContent.includes(t("workerScope"))&&
      dialog.textContent.includes("thinking.type = disabled")&&dialog.textContent.includes("max_tokens = 2048")&&
      dialog.textContent.includes(t("researchPlannedCalls")+" · 3")&&dialog.textContent.includes(t("researchTerms"))&&
      dialog.textContent.includes(t("sendNotice")),"one-turn mode and price disclosure");
  };
  ids.draft.value="Compare options";
  await hold(inspect,false);
  check(ids.draft.value==="Compare options"&&!(await trace()).length,"cancel leaves the draft unsent");
  await hold(inspect);
  const chats=requests.filter(q=>q.op==="chat");
  check(chats.length===3&&chats.slice(0,2).every(q=>q.workerMode==="fast"&&q.approvedWorker.count===2&&
    q.approvedWorker.settings.outputLimit===2048)&&!chats.at(-1).approvedWorker&&!chats.at(-1).workerMode&&
    (await trace()).length===3,"two approved reviews and unchanged synthesis");
  const result=api.scope().state.messages.at(-1);
  check(!result.failure&&!JSON.stringify(await run("read",{record:"thread-current"})).includes("thinking.type"),
    "worker settings stay out of transcripts");
  await api.turn(result,1).querySelector(".research-button").click();
  check(panel.textContent.includes(t("workerFast"))&&panel.textContent.includes("thinking.type = disabled"),
    "session details show the approved settings");
  api.closePanel();
  await editor(dialog=>{
    check(setting(dialog).value==="standard","next turn begins in compatibility mode");
    change(setting(dialog),"extended");
  });
  await api.chooseResearch();
  await editor(dialog=>{
    check(setting(dialog).value==="standard","leaving research discards the preset");
    change(setting(dialog),"fast");
  });
  await api.freshChat();
  await editor(dialog=>{
    check(setting(dialog).value==="standard","new chat discards the preset");
    change(setting(dialog),"extended");
  });
  ids.draft.value="Unsent draft";
  let blocked="";
  try {await hold(()=>{prefs.depth="low";});} catch(e) {blocked=e.error;}
  check(blocked==="consent"&&ids.draft.value==="Unsent draft"&&(await trace()).length===3,
    "a setting change invalidates displayed consent before any dispatch");
  check(requests.filter(q=>q.op==="effort.preview").every(q=>q.researchWorker&&!q.messages&&!q.apiKey&&!q.memories),
    "no conversation or credentials in analysis previews");
}

async function main() {
  await cacheIntegrity();
  for(const p of ["android","windows"])for(let i=0;i<3;i++) {
    await analysisModes(p,i);
    await localConnection(p,i);
    await scenario(p,i);
    await adapters(p,i);
    await upgrade(p,i);
  }
}
const watchdog=setTimeout(()=>{worker.kill();throw Error("Timed out waiting for the offline fixture.");},45000);
main().then(async()=>{
  worker.stdin.end();
  check(await done===0,"fixture exit");
  console.log(checks+" offline catalog checks passed for both platforms in English, Chinese and Japanese.");
}).catch(e=>{console.error(e);worker.kill();process.exitCode=1;}).finally(()=>{lines.close();clearTimeout(watchdog);});
