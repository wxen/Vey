// SPDX-License-Identifier: MIT
// Drive real renderer events over the native in-memory catalog fixture. A
// restart recreates the VM and C++ process from the same synthetic records.
"use strict";
const assert=require("node:assert/strict");
const {spawn}=require("node:child_process");
const {createInterface}=require("node:readline");
const path=require("node:path");
const ui=process.env.VEY_GRANT_FIXTURES||__dirname;
const {setup}=require(path.join(ui,"context.cjs"));
const driver=require(path.join(ui,"driver-path.cjs"))("catalog");
const old=process.argv.includes("--baseline");
const tick=()=>new Promise(r=>setTimeout(r,1));
const config={id:"fixture",provider:"openai",name:"Selected",model:"sample",
  baseURL:"https://selected.invalid/v1",stream:false,apiKey:""};
async function launch(platform,records={},first=true,lang=0) {
  const child=spawn(driver,[],{stdio:["pipe","pipe","inherit"]});
  const stopped=new Promise(resolve=>child.on("exit",resolve));
  const pending=[];
  createInterface({input:child.stdout}).on("line",line=>pending.shift()(JSON.parse(line)));
  let serial=0;
  function send(request) {
    return new Promise(resolve=>{
      pending.push(resolve);child.stdin.write(JSON.stringify({id:"test-"+(++serial),...request})+"\n");
    });
  }
  async function run(op,data={}) {
    const row=await send({op,...data});
    assert(row.ok,op+" "+(row.error||""));
    return row.value;
  }
  const close=async()=>{child.stdin.end();assert.equal(await stopped,0);};
  try {
    await run("fixture.platform",{platform});
    await run("fixture.seed",{records});
    if(first)await run("service.save",{value:first===true?config:first});
    const app=setup(platform,lang);
    const {api,bridge,ids,confirm,panel,t,button}=app;
    for(const op of ["config","context.preview","service.save","read","write","erase","note.changeHere","chat","research","merge","retrieve","effort.preview","web.begin","web.end","web.withdrawFinish"])
      bridge[op]=async(q,reply)=>{const answer=await send(q);reply(answer.value,answer.error);};
    bridge.ready=(_,reply)=>reply({platform,locale:["en-US","zh-CN","ja-JP"][lang]});
    await api.reopen();
    async function choose(name=config.name) {
      api.selectModel();
      const row=panel.walk().find(e=>e.kind==="button"&&e.textContent.includes(name));
      assert(row);await row.click();
    }
    async function turn(text="Explain the seasons.",approve=true,failure="") {
      ids.draft.value=text;
      // The full notebook can take several seconds to rank under sanitizers.
      // React to actual dialogs and send completion, independent of CPU speed.
      let prompts=0,watchdog;
      const show=confirm.showModal;
      const interrupted=new Promise((_,reject)=>{
        watchdog=setTimeout(()=>reject(new Error(
          "Unfinished "+platform+" send after "+(app.requests.at(-1)?.op||"start"))),30000);
        confirm.showModal=function() {
          show.call(this);
          Promise.resolve().then(()=>{
            assert.equal(confirm.attrs["aria-label"],t("sendToModel"));
            ++prompts;
            return button(approve?"send":"cancel",confirm).click();
          }).catch(reject);
        };
      });
      try {await Promise.race([api.sendMessage(),interrupted]);}
      finally {clearTimeout(watchdog);confirm.showModal=show;}
      if(failure)assert.equal(api.scope().state.messages.at(-1)?.failure?.error,failure);
      else if(approve)assert.equal(api.scope().state.messages.at(-1)?.text,"OK");
      else { assert.equal(ids.draft.value,text);ids.draft.value=""; }
      return prompts;
    }
    async function snapshot() {
      const prefs=await run("read",{record:"prefs"});
      const index=await run("read",{record:"index"});
      const services=await run("config");
      // Only public synthetic models without keys are used for restarts.
      assert(services.services.every(s=>!s.hasKey));
      services.services.forEach(s=>{s.apiKey="";});
      const next={services,"data-prefs":prefs};
      if(index) {
        next["data-index"]=index;
        for(const item of index.items)next["data-thread-"+item.id]=await run("read",{record:"thread-"+item.id});
      }
      return next;
    }
    return {app,run,turn,snapshot,choose,close};
  } catch(e) {await close();throw e;}
}
async function series(platform,strict) {
  const records=strict===null?{}:{"data-prefs":{confirmEvery:strict}};
  let host=await launch(platform,records),calls=0;
  const counts=[];
  try {
    await host.choose();
    for(const n of [3,3,2]) {
      if(counts.length===1)await host.app.api.freshChat();
      if(counts.length===2) {
        calls+=(await host.run("fixture.trace")).length;
        const data=await host.snapshot();
        assert(!JSON.stringify(data["data-prefs"]).includes("Explain the seasons."));
        await host.close();
        host=await launch(platform,data,false);
        await host.app.api.freshChat();
      }
      let prompts=0;
      for(let i=0;i<n;i++)prompts+=await host.turn();
      counts.push(prompts);
    }
    calls+=(await host.run("fixture.trace")).length;
    assert.equal(calls,8);
    const expected=old?strict===false?[1,1,1]:[3,3,2]:strict===true?[3,3,2]:[0,0,0];
    assert.deepEqual(counts,expected);
    console.log(JSON.stringify({platform,preference:strict??"fresh",modelRequests:calls,
      sameChat:counts[0],newChat:counts[1],afterRestart:counts[2],prompts:counts.reduce((a,b)=>a+b)}));
  } finally {await host.close();}
}
async function selectedLookups(platform) {
  const host=await launch(platform);
  const {api,t,panel}=host.app;
  try {
    await host.choose();
    const endpoint="https://api.tavily.com",url="https://example.com/library";
    api.setConfig(await host.run("service.save",{value:{id:"trial",provider:"tavily",name:"Public",
      keyless:true,baseURL:endpoint}}));
    api.tools();
    for(const label of ["webSearch","pageRead"]) {
      const choice=panel.walk().find(e=>e.kind==="select"&&e.attrs["aria-label"]===t(label));
      choice.value="trial";await choice.events.change({});
    }
    api.closePanel();
    const result=(message,finish_reason)=>({raw:JSON.stringify({choices:[{message,finish_reason}]})});
    const tool=(name,args)=>result({role:"assistant",content:"",tool_calls:[{
      id:name,type:"function",function:{name,arguments:JSON.stringify(args)}}]},"tool_calls");
    const feed={
      [config.baseURL+"/chat/completions"]:[tool("web_search",{query:"library hours"}),tool("page_read",{url}),
        result({role:"assistant",content:"OK"},"stop")],
      [endpoint+"/search"]:{raw:JSON.stringify({results:[{url,content:"Opening hours"}]})},
      [endpoint+"/extract"]:{raw:JSON.stringify({results:[{url,raw_content:"Hours by day"}]})}
    };
    assert.equal(await host.turn("Explain this label."),0);
    host.app.api.scope().state.messages.at(-1).text="购买、付款、删除、送金 and @.";
    host.app.api.scope().preferences.instructions="Use brief answers.";
    await host.run("fixture.feed",{feeds:feed});
    assert.equal(await host.turn("Find the library hours."),0);
    const trace=await host.run("fixture.trace");
    assert.deepEqual(trace.slice(1).map(r=>new URL(r.url).pathname),
      ["/v1/chat/completions","/search","/v1/chat/completions","/extract","/v1/chat/completions"]);
    assert(!host.app.requests.some(r=>r.op==="answer"));
    assert(!JSON.stringify(await host.run("read",{record:"prefs"})).includes(url));
    for(const [question,query] of [
      ["港湾音乐厅周末什么时候开？","港湾音乐厅 营业时间"],
      ["星空公園はいくらですか。","星空公園料金"],
      ["When does Harbor Hall open?","site:example.com Harbor Hall hours"]
    ]) {
      await api.freshChat();
      await host.run("fixture.feed",{feeds:{...feed,[config.baseURL+"/chat/completions"]:[
        tool("web_search",{query}),tool("page_read",{url}),result({role:"assistant",content:"OK"},"stop")]}});
      assert.equal(await host.turn(question),0);
      assert.deepEqual((await host.run("fixture.trace")).slice(-5).map(r=>new URL(r.url).pathname),
        ["/v1/chat/completions","/search","/v1/chat/completions","/extract","/v1/chat/completions"]);
    }
    console.log(platform+" selected searches and result reads in three languages required no prompts.");
  } finally {await host.close();}
}
async function deepSeekLookups(platform) {
  const root="https://api.deepseek.com/v1",chat=root+"/chat/completions";
  const service={...config,baseURL:chat,provider:"deepseek",model:"deepseek-v4-flash",apiKey:"deepseek-fixture-only"};
  const url="https://example.com/library";
  const result=(message,finish_reason)=>({raw:JSON.stringify({choices:[{message,finish_reason}]})});
  const tool=(name,args)=>result({role:"assistant",content:"",tool_calls:[{
    id:name,type:"function",function:{name,arguments:JSON.stringify(args)}}]},"tool_calls");
  const done=result({role:"assistant",content:"OK"},"stop");
  const feeds={
    [chat]:[tool("web_search",{query:"library hours"}),tool("page_read",{ref:"p1"}),done],
    [root+"/tools/search"]:{raw:JSON.stringify({type:"text",results:[{url,snippet:"Opening hours"}]})},
    [root+"/tools/fetch"]:{raw:JSON.stringify({content:"Hours by day"})}
  };
  let host=await launch(platform,{},service);
  try {
    await host.choose();
    await host.run("fixture.feed",{feeds});
    assert.equal(await host.turn("Find the library hours."),0);
    const trace=await host.run("fixture.trace");
    assert.deepEqual(trace.map(e=>e.url),
      [chat,root+"/tools/search",chat,root+"/tools/fetch",chat]);
    for(const row of trace.filter(e=>e.url===chat))assert.deepEqual(row.readerSchema,{
      type:"object",additionalProperties:false,required:["ref"],properties:{ref:{type:"string",
        minLength:2,maxLength:3,description:"Reference from a delivered result, for example p1."}}
    });
    const {requests,ids,button,api}=host.app;
    const budget=()=>requests.filter(q=>q.op==="web.begin"||q.op==="web.end");
    assert.deepEqual(budget().map(e=>e.op),["web.begin","web.end"]);
    assert.equal(budget()[1].webTurn,requests.find(q=>q.op==="chat").webTurn);
    assert(!JSON.stringify(requests).includes(service.apiKey));
    await host.run("fixture.feed",{feeds:{[chat]:done}});
    assert.equal(await host.turn("Explain seasons without tools."),0);
    assert.equal(budget().length,2);
    for(const question of ["图书馆".repeat(2000)+"。不要联网。",
      "x".repeat(20480)+"。请不要搜索。","x".repeat(16380)+"不要联网。"+"y".repeat(8192)]) {
      await api.freshChat();
      assert.equal(await host.turn(question),0,"ordinary typed question "+question.length);
      const request=requests.filter(e=>e.op==="chat").at(-1);
      assert(!request.searchId&&!request.readId&&!request.webTurn);
      assert.equal(request.toolQuery??request.messages.at(-1).content,question);
      assert.equal(request.toolQuery===undefined,question.length>16384);
    }
    assert.equal(budget().length,2,"a late no-web instruction cannot open a budget");
    await api.freshChat();
    await host.run("fixture.feed",{feeds:{...feeds,[chat]:[tool("page_read",{url}),done]}});
    assert.equal(await host.turn("请读"+url+"。"),0);
    const direct=(await host.run("fixture.trace")).slice(-3);
    assert.deepEqual(direct.map(row=>row.url),[chat,root+"/tools/fetch",chat]);
    for(const row of direct.filter(e=>e.url===chat)) {
      assert.deepEqual(row.readerSchema.required,["url"]);
      assert.deepEqual(Object.keys(row.readerSchema.properties),["url"]);
    }
    // An automatic research plan can choose just the main model. Even
    // without workers, both the preflight and actual menu must stay URL-only.
    const choosePlan=async(count="auto")=>{
      await api.freshChat();
      const opening=api.chooseResearch(),dialog=host.app.confirm;
      for(let i=0;i<2000&&!dialog.open;i++)await tick();
      const picker=dialog.querySelector("select");
      assert.equal(picker.value,"auto");
      if(count!=="auto"){picker.value=count;picker.events.change({});}
      await button("yes",dialog).click();await opening;
    };
    const local=api.scope().preferences;
    local.notes=true;
    local.olderEvidence=true;
    await api.saveNotes([{id:"unrelated",updated:1,text:"QUARTZ_RED"}]);
    await choosePlan();
    await host.run("fixture.feed",{feeds:{...feeds,
      [chat]:[tool("web_search",{query:"library hours"}),tool("page_read",{url}),done]}});
    assert.equal(await host.turn("Find the library hours."),0);
    const plan=requests.filter(q=>q.op==="context.preview").at(-1);
    const main=requests.filter(q=>q.op==="chat").at(-1);
    assert(plan.researchPlan&&!plan.research&&main.researchPlan&&!main.research&&main.publicReads);
    assert.equal(main.approvedContext.toolScope.researchPlan,true);
    assert(plan.checkNoteUse&&plan.memories.length===1&&!main.memories.length&&!("memoryRevision" in main));
    assert(!main.recoverHistory&&!main.historyEvidence.length&&!main.retrievalQuery);
    assert(!main.approvedWorker&&!main.approvedResearchSearch&&!main.approvedMainTools);
    assert.equal(requests.filter(q=>q.op==="web.begin").at(-1).workers,false);
    assert(!requests.some(q=>(q.op==="chat"&&q.researchWorker)||q.op==="merge"));
    const research=(await host.run("fixture.trace")).slice(-5);
    assert.deepEqual(research.map(e=>e.url),[chat,root+"/tools/search",chat,root+"/tools/fetch",chat]);
    for(const row of research.filter(e=>e.url===chat))assert.deepEqual(row.readerSchema.required,["url"]);
    const count=requests.filter(q=>q.op==="chat").length;
    const budgets=budget().length;
    await host.run("fixture.feed",{feeds:{[chat]:done}});
    for(const [kind,text] of [["strict","Hello."],["sensitive","OTP 123456"],["workers","Three independent reviews"],
      ["manual","Hello."],["suppressed-manual","Use only this message."],["pinned","Hello."]]) {
      local.confirmEvery=kind==="strict";
      if(kind==="pinned")await api.saveNotes([{id:"pinned",updated:2,pinned:true,text:"PINE_MARKER"}]);
      await choosePlan(kind.endsWith("manual")?"1":"auto");
      assert.equal(await host.turn(text,false),1,kind+" must retain review");
      const checked=requests.filter(q=>q.op==="context.preview").at(-1);
      assert.equal(checked.research,kind==="workers"||kind==="manual");
    }
    assert.equal(requests.filter(q=>q.op==="chat").length,count);
    assert.equal(budget().length,budgets);
    local.notes=false;
    local.olderEvidence=false;
    await api.freshChat();
    console.log(platform+" automatic main-only plan, 0 extra confirmations, URL-only reader, no note replay or worker grant. Strict, sensitive, manual and worker checks passed.");
    const before=JSON.stringify(local), prior=requests.length;
    await ids.modes.querySelector(".source-summary").click();
    assert.equal(JSON.stringify(local),before);
    assert.equal(requests.length,prior,"ordinary web availability is a read-only entry point");
    await button("manageTools").click();
    for(const name of ["webSearch","pageRead"]) {
      const choice=host.app.panel.walk().find(e=>e.kind==="select"&&e.attrs["aria-label"]===host.app.t(name));
      assert.equal(choice.value,"+deepseek");
      choice.value="";
      await choice.events.change({});
    }
    api.closePanel();
    assert(!ids.modes.textContent.includes(host.app.t("webSearch"))&&!ids.modes.textContent.includes(host.app.t("sourceReader")));
    const prefs=await host.run("read",{record:"prefs"});
    assert.equal(prefs.searchVersion,0);
    assert.equal(prefs.readVersion,0);
    assert(!JSON.stringify(api.scope().state).includes("webTurn"));
    await host.close();
    host=await launch(platform,{"data-prefs":prefs},service);
    assert.equal(await host.turn("Find the library hours."),0);
    assert(!host.app.requests.some(q=>q.op==="web.begin"||(q.op==="chat"&&(q.searchId||q.readId))));
    console.log(platform+" automatic DeepSeek search + result read, no-tools override and durable Off passed.");
  } finally {await host.close();}
}
async function restartWithExclusion(platform) {
  const notes=[{id:"local-marker",enabled:true,pinned:true,text:"DO_NOT_RESEND"}];
  let host=await launch(platform,{"data-prefs":{notes:true},"data-memory":notes});
  try {
    await host.choose();
    assert.equal(await host.turn("Check the note."),1);
    const {api,button}=host.app,thread=api.scope().state,record="thread-"+thread.id;
    const before=await host.run("read",{record});
    await api.contextButton(thread.messages.at(-1)).click();
    await host.run("fixture.fail");
    await button("excludeNoteHere").click();
    assert.deepEqual(await host.run("read",{record}),before);
    assert.equal(api.eligibleNotes().length,1);
    await button("excludeNoteHere").click();
    assert.deepEqual(await host.run("read",{record}),{...before,excludedNoteIds:[notes[0].id]});
    const data=await host.snapshot();
    data["data-memory"]=await host.run("read",{record:"memory"});
    assert.deepEqual(data["data-memory"],notes);
    await host.close();
    host=await launch(platform,data,false);
    const next=host.app;
    assert.equal(next.api.scope().state.id,thread.id);
    assert.equal(next.api.eligibleNotes().length,0);
    assert.equal(await host.turn("Continue."),1,"previously shared notes still require review of the visible history");
    const sent=next.requests.filter(q=>q.op==="chat"||q.op==="context.preview");
    assert.equal(sent.length,2);
    assert(!/local-marker|DO_NOT_RESEND|excludedNoteIds/.test(JSON.stringify(sent)));
    next.api.memories();
    await next.button("allowNoteHere").click();
    assert(!("excludedNoteIds" in await host.run("read",{record})));
    next.api.closePanel();
    assert.equal(await host.turn("Use the note again."),1);
    assert.equal(next.requests.filter(q=>q.op==="chat").at(-1).memories[0].id,notes[0].id);
  } finally {await host.close();}
}
async function noteDestination(platform,lang) {
  const source={id:"opaque-note",text:"QuietOrchid grows by the river.",updated:5,pinned:true};
  const other={id:"second-note",text:"OTP 664322",updated:6};
  let host=await launch(platform,{"data-memory":[source,other]},true,lang);
  const row=key=>host.app.panel.walk().find(e=>e.kind==="label"&&e.textContent.startsWith(host.app.t(key)));
  const box=key=>row(key)?.querySelector("input");
  const toggle=async(key,enabled)=>{
    const node=box(key);assert(node&&!node.disabled,key);
    node.checked=enabled;await node.events.change({});
  };
  const stored=()=>host.run("read",{record:"prefs"});
  const request=()=>host.app.requests.filter(q=>q.op==="chat").at(-1);
  const grant=async()=>{
    host.app.api.memories();
    await toggle("autoNotes",true);
    assert(box("autoNotes").checked);
    host.app.api.closePanel();
  };
  try {
    await host.choose();
    const {api,panel,t}=host.app;
    api.memories();
    assert(!box("autoNotes"));
    await toggle("notes",true);
    assert(!box("autoNotes").checked);
    assert(row("autoNotes").textContent.includes("selected.invalid")&&row("autoNotes").textContent.includes("sample"));
    assert(t("autoNotes")!=="autoNotes"&&panel.textContent.includes(t("autoNotesNote")));
    api.closePanel();
    assert.equal(await host.turn("Where is the plant?"),1);
    assert.equal(await host.turn("And now?",false),1,"a one-time transfer cannot grant the route");
    api.memories();
    await host.run("fixture.fail");
    await toggle("autoNotes",true);
    assert(!box("autoNotes").checked&&!(await stored()).noteRoute,"failed write grants nothing");
    await toggle("autoNotes",true);
    const after=await stored();
    assert.deepEqual(after.noteRoute,{id:config.id,version:after.modelVersion});
    api.closePanel();
    assert.equal(await host.turn("What about the river?"),0);
    assert(request().automaticNotes&&!request().publicReads);
    const answer=api.scope().state.messages.at(-1);
    assert.equal(answer.info.memoryCount,1);
    assert.equal(answer.initialContext.notes[0].id,source.id);
    await api.freshChat();
    assert.equal(await host.turn("An ordinary question."),0,"explicit route extends across new chats");
    const data=await host.snapshot();
    data["data-memory"]=await host.run("read",{record:"memory"});
    const portable=host.app.ctx.VeyTransferUI.projection({thread:api.scope().state,notes:[],prefs:after,
      labels:api.lexicon.attachment});
    assert(!/noteRoute|automaticNotes|opaque-note|second-note/.test(JSON.stringify([
      portable.profile,api.markdown(api.scope().state),answer.info,data["data-index"]])));
    await host.close();host=await launch(platform,data,false,lang);
    assert.equal(await host.turn("After restart."),0);
    const app=host.app;
    assert.equal(await host.turn("My PIN 4321.",false),1,"sensitive text");
    const original=app.api.scope().state.messages[0];
    original.hasAttachment=true;
    assert.equal(await host.turn("Read it again.",false),1,"attachment in history");
    delete original.hasAttachment;
    const earlier=app.api.scope().state.messages[1];
    earlier.info.recovered=1;
    assert.equal(await host.turn("Review the summary.",false),1,"recovered evidence in history");
    delete earlier.info.recovered;
    const receipt=earlier.info.memoryCount;
    earlier.info.memoryCount=7;
    assert.equal(await host.turn("Mismatched receipt.",false),1);
    earlier.info.memoryCount=receipt;
    await app.api.saveNotes([other]);
    assert.equal(await host.turn("Explain the seasons."),0,"same chat visible replies may quote older notes");
    assert(request().automaticNotes&&!request().publicReads);
    assert.deepEqual(request().memories,[],"a negative preview never reopens the notebook");
    await app.api.saveNotes([{...other,pinned:true}]);
    assert.equal(await host.turn("Check again.",false),1,"a sensitive match is reviewed");
    await app.api.saveNotes([source]);
    await app.api.freshChat();
    app.bridge.open=(_,reply)=>reply("Attachment marker");
    await app.button("attach",app.ids.footnote).click();
    assert.equal(await host.turn("Open this document.",false),1);
    await app.button("removeAttachment",app.ids.attachment).click();
    assert(!app.ids.attachment.querySelector(".text-attachment"),"the file was removed before checking another route");
    const connected=await host.run("service.save",{value:{id:"mcp",provider:"mcp",name:"Tools",
      baseURL:"https://tools.invalid"}});
    app.api.setConfig(connected);
    app.api.scope().preferences.mcpId="mcp";
    assert.equal(await host.turn("Use these tools.",false),1,"no discovery implied by saved notes");
    app.api.scope().preferences.mcpId="";
    await app.api.freshChat(true);
    assert.equal(await host.turn("A temporary chat.",false),1);
    app.api.memories();assert(!box("autoNotes"));app.api.closePanel();
    await app.api.freshChat();
    assert.equal(await host.turn("Where is the plant?"),0);
    app.api.memories();
    await toggle("notes",false);
    assert(!box("autoNotes")&&!(await stored()).noteRoute);
    await toggle("notes",true);
    assert(!box("autoNotes").checked);
    app.api.closePanel();
    assert.equal(await host.turn("Check again.",false),1);
    await grant();
    app.api.settings();await app.button("sendPrivacy").click();
    await app.button("forgetApprovals").click();
    assert((await stored()).confirmEvery&&!(await stored()).noteRoute);
    await toggle("confirmEvery",false);
    app.api.closePanel();
    assert.equal(await host.turn("Another message.",false),1);
    await grant();
    const second={...config,id:"unrelated",name:"Other",baseURL:"https://other.invalid/v1"};
    app.api.setConfig(await host.run("service.save",{value:second}));
    await host.choose(second.name);
    assert(!(await stored()).noteRoute);
    await host.choose();
    assert.equal(await host.turn("Back to the same model.",false),1,"changing back does not restore the grant");
    await grant();
    app.api.serviceEditor(app.api.service(),app.api.closePanel);
    const model=app.panel.walk().find(e=>e.attrs["aria-label"]===app.t("modelId"));
    model.value="changed";model.events.input();
    await app.panel.querySelector("form").events.submit({preventDefault(){},submitter:app.button("saveAndUse")});
    assert(!(await stored()).noteRoute,"an edited revision does not inherit the grant");
    await app.api.freshChat();
    assert.equal(await host.turn("Try the new model.",false),1);
    await grant();
    assert.equal(await host.turn("Something else."),0);
    app.api.memories();await host.run("fixture.fail");await toggle("autoNotes",false);app.api.closePanel();
    assert((await stored()).notes&&!(await stored()).noteRoute);
    assert.equal(await host.turn("Continue.",false),1,"direct revocation protects old visible quotes");
    console.log(platform+" "+["en","zh","ja"][lang]+" note destination, history, one-time consent, rollback and restart passed.");
  } finally {await host.close();}
}

async function longNoteContext(platform) {
  const records={"data-prefs":{notes:true},"data-memory":[{id:"fern",text:"Quiet Fern",pinned:true}]};
  const host=await launch(platform,records);
  try {
    const {api,panel,t}=host.app;
    await host.choose();api.memories();
    const choice=panel.walk().find(e=>e.kind==="label"&&e.textContent.startsWith(t("autoNotes"))).querySelector("input");
    choice.checked=true;await choice.events.change({});api.closePanel();
    assert.equal(await host.turn("Our orchid exhibit."),0);
    const {state,preferences}=api.scope();
    for(let i=0;i<40;i++) {
      state.messages.push({role:"user",text:"Section "+i+" "+("red maple ".repeat(215))},
        {role:"assistant",text:"Reply "+i+" "+("green willow ".repeat(160))});
    }
    const question="What about the orchid exhibit?";
    assert.equal(await host.turn(question),0);
    const q=host.app.requests.filter(row=>row.op==="chat").at(-1);
    assert(q.historyOffset>0&&q.approvedContext.needs_compaction&&q.automaticNotes&&!q.publicReads);
    preferences.olderEvidence=true;
    assert.equal(await host.turn(question,false),1,"recovering earlier excerpts needs independent review");
    preferences.olderEvidence=false;
    state.messages[0].hasAttachment=true;
    assert.equal(await host.turn("Continue.",false),1,"omitted attachment still needs review");
    delete state.messages[0].hasAttachment;
    state.historyRoute.version++;
    assert.equal(await host.turn("Keep going.",false),1,"earlier recipient changed");
    assert.equal(await host.turn("Keep going."),1);
    assert(!state.historyRoute,"one compacted approval cannot bind omitted rows");
    assert.equal(await host.turn("More.",false),1);
  } finally {await host.close();}
}
async function largeNoteGrant(platform) {
  const records={"data-prefs":{notes:true}};
  const host=await launch(platform,records);
  try {
    const {api,panel,t,requests}=host.app;
    await host.choose();api.memories();
    const choice=panel.walk().find(e=>e.kind==="label"&&e.textContent.startsWith(t("autoNotes"))).querySelector("input");
    choice.checked=true;await choice.events.change({});api.closePanel();
    const selected={id:"expected",text:"Quiet yellow fern.",pinned:true,updated:3};
    const omitted={id:"excluded",text:"Unwanted fern.",pinned:true,updated:4};
    await api.saveNotes([omitted,...Array.from({length:400},(_,i)=>({id:"note-"+i,text:"x".repeat(8190)})),selected]);
    api.scope().state.excludedNoteIds=[omitted.id];
    const start=requests.length;
    assert.equal(await host.turn("Please check the fern."),0);
    const calls=requests.slice(start).filter(e=>["context.preview","retrieve","chat"].includes(e.op));
    assert.deepEqual(calls.map(e=>e.op),["context.preview","retrieve","retrieve","context.preview","chat"]);
    assert.deepEqual(calls.at(-2).memories,calls.at(-1).memories);
    assert(calls.every(e=>!e.memories?.some(n=>n.id===omitted.id)));
    const receipt=api.scope().state.messages.at(-1).initialContext;
    assert.equal(receipt.notes.length,1);assert.equal(receipt.notes[0].id,selected.id);
    assert.equal((await host.run("fixture.trace")).length,1);
  } finally {await host.close();}
}
async function interruptedNoteGrant(platform) {
  const note={id:"entry",text:"A quiet detour.",pinned:true};
  const host=await launch(platform,{"data-prefs":{notes:true},"data-memory":[note]});
  try {
    const {api,panel,t,bridge}=host.app;
    await host.choose();
    const enable=async()=>{
      api.memories();
      const node=panel.walk().find(e=>e.kind==="label"&&e.textContent.startsWith(t("autoNotes"))).querySelector("input");
      node.checked=true;await node.events.change({});
    };
    const write=bridge.write;
    let finish;
    bridge.write=(q,reply)=>write(q,(value,error)=>{
      if(q.record==="prefs"&&q.value.noteRoute)finish=()=>reply(value,error);
      else reply(value,error);
    });
    const delayed=enable();
    for(let i=0;i<2000&&!finish;i++)await tick();
    assert(finish&&!api.scope().preferences.noteRoute);
    api.closePanel();api.tools();const previous=panel.textContent;
    finish();await delayed;
    assert.equal(panel.textContent,previous);
    assert(!api.scope().preferences.noteRoute&&!(await host.run("read",{record:"prefs"})).noteRoute);
    api.closePanel();bridge.write=write;
    assert.equal(await host.turn("Continue?",false),1,"dismissal cannot enable the new grant");
    await enable();api.closePanel();
    const inspect=bridge["context.preview"];
    bridge["context.preview"]=(q,reply)=>inspect(q,async(value,error)=>{
      await api.saveNotes([{...note,text:"A new location.",updated:27}]);
      reply(value,error);
    });
    await assert.rejects(host.turn("Check the location."),e=>e.error==="consent");
    assert.equal((await host.run("fixture.trace")).length,0,"an edit invalidates a positive preflight");
  } finally {await host.close();}
}
async function completeDeepSeek(platform,lang) {
  const service={...config,provider:"deepseek",baseURL:"https://api.deepseek.com/v1",model:"deepseek-flash"};
  const host=await launch(platform,{},service,lang);
  try {
    const {app,run,turn,choose}=host,{api,panel,t,button,ids}=app;
    await choose();
    const before=api.service().routeVersion;
    assert(!api.service().hasKey&&!ids.modes.textContent.includes(t("webSearch")));
    const edit=async(key,value)=>{
      api.serviceEditor(api.service(),api.closePanel);
      const box=panel.walk().find(e=>e.attrs["aria-label"]===t(key));
      box.value=value;box.events.input();
      await panel.querySelector("form").events.submit({preventDefault(){},submitter:button("saveAndUse")});
      assert(!panel.open);
    };
    await edit("api","deepseek-fixture-only");
    assert(api.service().hasKey&&api.service().routeVersion>before);
    assert.equal((await run("read",{record:"prefs"})).modelVersion,api.service().routeVersion);
    assert(ids.modes.textContent.includes(t("webSearch"))&&ids.modes.textContent.includes(t("sourceReader")));
    assert.equal((await run("fixture.trace")).length,0);
    const chat=service.baseURL+"/chat/completions";
    const done={raw:JSON.stringify({choices:[{message:{role:"assistant",content:"OK"},finish_reason:"stop"}]})};
    await run("fixture.feed",{feeds:{[chat]:done}});
    assert.equal(await turn("When is the spring equinox?"),0);
    const budget=()=>app.requests.filter(q=>q.op==="web.begin").at(-1);
    assert(budget().search&&budget().read);
    assert.deepEqual((await run("fixture.trace")).at(-1).readerSchema.required,["ref"]);
    api.tools();
    const reader=panel.walk().find(e=>e.attrs["aria-label"]===t("pageRead"));
    reader.value="";await reader.events.change({});api.closePanel();
    await edit("modelId","deepseek-v4-flash");
    assert.equal((await run("read",{record:"prefs"})).readVersion,0);
    assert.equal(await turn("What changes in autumn?"),1,"a different model needs history review");
    assert.equal(await turn("What about spring?"),0);
    assert(budget().search&&!budget().read);
    assert(!(await run("fixture.trace")).at(-1).readerSchema);
    // The paid search can stay selected when device reading is explicit.
    // Its search output must reach the model before a URL can be read.
    await api.freshChat();
    api.tools();
    const direct=panel.walk().find(e=>e.attrs["aria-label"]===t("pageRead"));
    direct.value="+direct";await direct.events.change({});api.closePanel();
    const search=service.baseURL+"/tools/search",url="https://example.com/public/report";
    const tool=(name,value)=>({raw:JSON.stringify({choices:[{finish_reason:"tool_calls",message:{
      role:"assistant",content:"",tool_calls:[{id:name,type:"function",function:{name,arguments:JSON.stringify(value)}}]
    }}]})});
    await run("fixture.feed",{feeds:{
      [chat]:[tool("web_search",{query:"library hours"}),tool("page_read",{url}),done],
      [search]:{raw:JSON.stringify({type:"text",results:[{url,snippet:"Opening hours"}]})},
      [url]:{raw:"<article>Weekend hours differ.</article>"}
    }});
    assert.equal(await turn("Find the library hours."),0);
    const trail=(await run("fixture.trace")).slice(-5);
    assert.deepEqual(trail.map(v=>v.url),[chat,search,chat,url,chat]);
    assert.deepEqual(trail[0].readerSchema.required,["url"]);
    assert.equal(trail[3].method,"GET");
    assert(budget().search&&!budget().read);
  } finally {await host.close();}
}
function finishSetting(app) {
  const {api,panel,t}=app;
  api.tools();
  const row=panel.walk().find(v=>v.kind==="label"&&v.textContent.startsWith(t("finishFromSearch")));
  assert(row&&row.textContent.includes(t("finishFromSearchNote")));
  assert.notEqual(t("finishFromSearchNote"),"finishFromSearchNote");
  return row.querySelector("input");
}
const selectFinish=(box,on)=>{assert(!box.disabled);box.checked=on;return box.events.change({});};
async function finishPreference(platform,lang) {
  let host=await launch(platform,{},true,lang);
  try {
    await host.choose();
    host.app.ids.draft.value="Keep this draft";
    let box=finishSetting(host.app);
    assert(box.checked);
    await selectFinish(box,false);
    assert(!box.checked);
    assert.equal(host.app.ids.draft.value,"Keep this draft");
    assert.deepEqual(await host.run("fixture.trace"),[]);
    const saved=await host.snapshot();
    assert.equal(saved["data-prefs"].finishFromSearch,false);
    await host.close();host=await launch(platform,saved,false,lang);
    box=finishSetting(host.app);
    assert(!box.checked);
    await host.run("fixture.fail");
    await selectFinish(box,true);
    assert(!box.checked&&!host.app.api.scope().preferences.finishFromSearch);
    assert.equal(host.app.ids.toast.textContent,host.app.t("finishFromSearchSaveFailed"));
    await selectFinish(box,true);
    assert((await host.run("read",{record:"prefs"})).finishFromSearch);
    // A one-time protected write failure can retry only the restrictive save.
    let writes=host.app.requests.filter(r=>r.op==="write").length;
    await host.run("fixture.fail");
    await selectFinish(box,false);
    const updated=host.app.requests.filter(r=>r.op==="write").slice(writes);
    assert.equal(updated.length,2);assert(updated.every(r=>r.record==="prefs"&&r.value.finishFromSearch===false));
    assert.equal((await host.run("read",{record:"prefs"})).finishFromSearch,false);
    assert.deepEqual(await host.run("fixture.trace"),[]);
    const snapshot=await host.snapshot();
    snapshot["data-prefs"].finishFromSearch="true";
    await host.close();host=await launch(platform,snapshot,false,lang);
    assert(!finishSetting(host.app).checked,"malformed persisted opt-in stays off");
  } finally {await host.close();}
}

async function hostedClosure(platform,lang,scenario,pair=false,alter) {
  const root="https://api.deepseek.com/v1",chat=root+"/chat/completions";
  const service={...config,baseURL:chat,provider:"deepseek",model:"deepseek-v4-flash",apiKey:"deepseek-fixture-only"};
  const result=(message,finish_reason)=>({raw:JSON.stringify({choices:[{message,finish_reason}]})});
  const tool=(name,...args)=>result({role:"assistant",content:"",tool_calls:args.map((value,i)=>({
    id:name+i,type:"function",function:{name,arguments:JSON.stringify(value)}}))},"tool_calls");
  const missing=scenario.startsWith("fetch404");
  const success=scenario==="page",eligible=["automatic","dns","fetch404","fetch404-live"].includes(scenario);
  const closing=success||eligible;
  const queries=[{query:"library hours"}],hits=[{url:"https://example.com/library",snippet:"Hours by day"}];
  if(pair) {
    queries.push({query:"library schedule"});
    hits.push({url:"https://example.com/schedule",snippet:"Daily schedule"});
  }
  const modelReplies=[tool("web_search",...queries),tool("page_read",{ref:pair?"p2":"p1"})];
  if(closing)modelReplies.push(result({role:"assistant",content:"OK"},"stop"));
  const host=await launch(platform,{},service,lang);
  try {
    const {app,run,turn,choose}=host;
    const {api,ids,requests,bridge,button,panel,t}=app;
    await choose();
    const feeds={
      [chat]:modelReplies,
      [root+"/tools/search"]:hits.map(hit=>({raw:JSON.stringify({type:"text",results:[hit]})})),
      [root+"/tools/fetch"]:missing?{status:404}:success?{raw:JSON.stringify({content:"Article text."})}:
        {error:scenario==="dns"?"dns":"timeout"}
    };
    await run("fixture.feed",{feeds});
    if(missing) {
      const line=t("hostedReadFetch404");
      assert(line.includes("DeepSeek Fetch")&&line.includes("HTTP 404"));
      assert(t("finishFromSearchNote").includes("DeepSeek Fetch")&&t("finishFromSearchNote").includes("404"));
      // The native fixture does not forward status events. Reproduce the
      // optional live status separately from the final delivery receipt.
      if(scenario==="fetch404-live") {
        const original=bridge.chat;
        bridge.chat=(q,done,emit)=>{
          bridge.chat=original;
          return original(q,(result,error)=>{
            assert(!error&&result.hostedReadIssue==="reader_deepseek_404");
            emit("webStatus",{stage:"pageSkipped",reason:result.hostedReadIssue});
            emit("step","continue");
            assert.equal(ids.progress.textContent,line+" · "+t("requesting"));
            emit("delta","OK");
            assert.equal(ids.progress.textContent,line);
            assert(ids.progress.classList.contains("excerpt"));
            if(alter)alter(result);
            done(result,error);
          });
        };
      }
    }
    if(scenario==="off"||scenario==="fetch404-off"||success) {
      await selectFinish(finishSetting(app),false);api.closePanel();
    }
    const delayed=scenario==="before-bind"||scenario==="before-toggle";
    let resume,saveStarted,failures=0;
    const onWrite=new Promise(resolve=>saveStarted=resolve);
    if(delayed) {
      const original=bridge.write;
      bridge.write=(q,done)=>{
        if(!resume&&q.record.startsWith("thread-")) {
          resume=()=>original(q,done);saveStarted();
        } else if(q.record==="prefs"&&scenario==="before-bind"){
          ++failures;done(null,"vault");
        } else return original(q,done);
      };
    }
    const spoken=[];
    api.scope().platform.speech=true;
    api.scope().preferences.readAloud=true;
    bridge.speak=(q,reply)=>{spoken.push(q);reply(true);};
    const pending=turn("Find the library hours.",true,closing?"":missing?"http":"timeout");
    if(delayed) {
      await onWrite;
      const box=finishSetting(app);
      const off=selectFinish(box,false);
      assert(!api.scope().preferences.finishFromSearch);
      assert(requests.some(q=>q.op==="web.withdrawFinish"));
      resume();await off;
      if(scenario==="before-toggle")await selectFinish(box,true);
      api.closePanel();
    }
    assert.equal(await pending,0);
    const actual=requests.find(q=>q.op==="chat");
    assert(actual?.publicReads&&actual.readId===actual.serviceId&&actual.searchId===actual.serviceId);
    assert.equal(actual.finishFromSearch===false,!eligible);
    assert(!("searchFinishRevision" in actual.approvedContext));
    if(eligible)assert(Number.isSafeInteger(actual.searchFinishRevision));
    if(scenario==="before-bind")assert.equal(failures,2);
    const trace=await run("fixture.trace");
    const expected=[chat,...queries.map(()=>root+"/tools/search"),chat,root+"/tools/fetch"];
    if(closing)expected.push(chat);
    assert.deepEqual(trace.map(p=>p.url),expected);
    if(eligible)assert(!trace.at(-1).readerSchema);
    const state=api.scope().state,reply=state.messages.at(-1);
    if(alter) {
      // Even genuine live progress cannot repair a mismatched final receipt.
      const row=api.turn(reply,1),disk=await run("read",{record:"thread-"+state.id});
      assert(!row.textContent.includes(t("hostedReadFetch404")));
      assert(!JSON.stringify(disk).includes("searchExcerptsOnly"));
      assert.equal(spoken[0].text,"OK");
      await button("diagnostics",row).click();
      assert(!panel.textContent.includes(t("hostedReadFetch404")));
      return;
    }
    if(closing) {
      const row=api.turn(reply,1);
      await button("diagnostics",row).click();
      assert(panel.textContent.includes(t("searchesWithResults")+queries.length));
      assert(panel.textContent.includes(t("readsWithText")+(success?"1":"0")));
      assert.equal(panel.textContent.includes(t("hostedReadFetch404")),missing);
      api.closePanel();
    }
    // The native fixture drops progress events. The final receipt must stand on its own.
    const disk=await run("read",{record:"thread-"+state.id});
    const line=t("searchExcerptsOnly");
    assert.equal(disk.messages.at(-1).searchExcerptsOnly,eligible?true:undefined);
    assert.equal(disk.messages[0].searchExcerptsOnly,undefined);
    assert.doesNotMatch(JSON.stringify(disk),
      /searchFinishRevision|finishFromSearch|reader_timeout|reader_dns|reader_deepseek_404|hostedReadIssue|webDelivery|Hours by day|Daily schedule|example.com\/(library|schedule)/);
    assert(!JSON.stringify(disk).includes(line));
    if(!closing) {assert.equal(spoken.length,0);return;}
    const narration=(eligible?line+"\n\n":"")+"OK";
    assert.equal(reply.text,"OK");
    assert.equal(spoken.length,1);
    assert.equal(spoken[0].text,narration);
    assert(spoken[0].automatic);
    const row=api.turn(reply,1);
    const reason=t(missing?"hostedReadFetch404":scenario==="dns"?"hostedReadDNS":"hostedReadTimeout");
    assert.equal(row.textContent.includes(reason),eligible);
    if(eligible)assert(row.textContent.indexOf(reason)<row.textContent.indexOf("OK"));
    assert.equal(api.markdown(state).includes(line),eligible);
    await button("copy",row).click();
    assert.equal(requests.findLast(q=>q.op==="copy").text,"OK");
    if(platform==="android") {
      await button("share",row).click();
      assert.equal(requests.findLast(q=>q.op==="share").text,narration);
    }
    // A branch keeps the visible qualification, never the live error or counters.
    await api.branch(1);
    const fork=api.scope().state;
    const item=api.turn(fork.messages[1],1);
    assert.equal(item.textContent.includes(line),eligible);
    assert(!item.textContent.includes(reason));
    await button("diagnostics",item).click();
    assert(!panel.textContent.includes(t("toolsInFirstRequest")));
    api.closePanel();
    // Cold start with a fresh renderer and no saved credentials.
    const other=await launch(platform,{"data-index":{items:[{id:state.id,title:state.title}],last:state.id},
      ["data-thread-"+state.id]:disk,"data-prefs":{reopen:true}},false,(lang+1)%3);
    try {
      const fresh=other.app,active=fresh.api.scope().state,after=fresh.t("searchExcerptsOnly");
      assert.equal(active.id,state.id);
      assert.equal(active.messages[1].text,"OK");
      const reopened=fresh.api.turn(active.messages[1],1);
      assert.equal(reopened.textContent.includes(after),eligible);
      assert(!reopened.textContent.includes(fresh.t("hostedReadDNS")));
      assert(!reopened.textContent.includes(fresh.t("hostedReadTimeout")));
      assert(!reopened.textContent.includes(fresh.t("hostedReadFetch404")));
      assert(!reopened.textContent.includes(line));
      assert.equal(fresh.api.markdown(active).includes(after),eligible);
      assert(!fresh.api.markdown(active).includes(line));
      assert.equal((await other.run("fixture.trace")).length,0);
    } finally {await other.close();}
    const transfer=app.ctx.VeyTransferUI.visibleChat(fork,api.lexicon.attachment);
    assert.equal(transfer.messages[1].text,"OK");
    assert(!JSON.stringify(transfer).includes("searchExcerptsOnly"));
    await run("fixture.feed",{feeds:{[chat]:[result({role:"assistant",content:"OK"},"stop")]}});
    assert.equal(await turn("What should I ask next?"),0);
    const sent=requests.filter(q=>q.op==="chat");
    assert.equal(sent.length,2);
    assert.deepEqual(sent[1].messages[1],{role:"assistant",content:"OK"});
    assert.equal(fork.messages[3].searchExcerptsOnly,undefined);
    assert.equal(spoken.at(-1).text,"OK");
    for(const q of requests.filter(r=>["chat","context.preview"].includes(r.op))) {
      assert(!JSON.stringify(q).includes("searchExcerptsOnly"));
      assert(!JSON.stringify(q).includes(line));
      assert(!JSON.stringify(q).includes(reason));
    }
  } finally {await host.close();}
}

async function directTrialPair(platform,lang) {
  const host=await launch(platform,{},false,lang);
  let reopened;
  try {
    const {app,run}=host;
    const {api,panel,button,t,ids}=app;
    api.serviceEditor({...config,id:""},api.closePanel);
    await panel.querySelector("form").events.submit({preventDefault(){}});
    ids.draft.value="Check after setup";
    api.tools();
    const before=await run("fixture.trace");
    assert.equal(before.length,0);
    await button("startSearchTrial").click();
    assert.equal(ids.draft.value,"Check after setup");
    assert.equal((await run("fixture.trace")).length,0);
    const prefs=await run("read",{record:"prefs"}),saved=await run("config");
    assert.equal(saved.services.length,2);
    const trial=saved.services.find(s=>s.id===prefs.searchId);
    assert(trial&&trial.name==="Tavily"&&trial.provider==="tavily"&&trial.keyless&&!trial.hasKey&&!trial.proxyId);
    assert.equal(prefs.model,saved.services[0].id);
    assert.equal(prefs.searchVersion,trial.routeVersion);
    assert.equal(prefs.devicePage,"direct");
    assert.equal(prefs.readVersion,0);
    assert(!panel.textContent.includes(t("startSearchTrial")));
    api.closePanel();
    const snapshot=await host.snapshot();
    reopened=await launch(platform,snapshot,false,lang);
    const endpoint=config.baseURL+"/chat/completions", search=trial.baseURL+"/search";
    const url="https://example.com/public/report";
    const result=(message,finish_reason)=>({raw:JSON.stringify({choices:[{message,finish_reason}]})});
    const tool=(name,args)=>result({role:"assistant",content:"",tool_calls:[{id:name,type:"function",
      function:{name,arguments:JSON.stringify(args)}}]},"tool_calls");
    const done=result({role:"assistant",content:"OK"},"stop");
    const feeds={
      [endpoint]:[tool("web_search",{query:"library hours"}),tool("page_read",{url}),done],
      [search]:{raw:JSON.stringify({results:[{url,content:"Opening hours"}]})},
      [url]:{raw:"<p>Public report.</p>"}
    };
    await reopened.run("fixture.feed",{feeds});
    assert.equal(await reopened.turn("Find the library hours."),0);
    const trace=await reopened.run("fixture.trace");
    assert.deepEqual(trace.map(q=>q.url),[endpoint,search,endpoint,url,endpoint]);
    assert.equal(trace[3].method,"GET");
    assert.equal(reopened.app.requests.filter(q=>q.op==="answer").length,0);
    const view=reopened.app;
    view.api.tools();
    const off=view.panel.walk().find(e=>e.attrs["aria-label"]===view.t("webSearch"));
    off.value="";await off.events.change({});
    view.api.closePanel();
    const after=await reopened.run("read",{record:"prefs"});
    assert.equal(after.searchId,"");assert.equal(after.searchVersion,0);
    assert.equal(after.devicePage,"direct");
    await reopened.run("fixture.feed",{feeds:{[endpoint]:done}});
    await reopened.turn("Can you summarize?");
    const q=view.requests.filter(q=>q.op==="chat").at(-1);
    assert.equal(q.searchId,"");assert.equal(q.readId,"+direct");
    assert.equal((await reopened.run("fixture.trace")).length,6);
    console.log(platform,lang,"explicit keyless search, direct reading and durable independent Off passed.");
  } finally { await host.close();if(reopened)await reopened.close(); }
}

async function deviceReaderRoute(platform,lang) {
  const first=await launch(platform,{},false,lang);
  let host=first;
  const url="https://example.com/public/report",address=config.baseURL+"/chat/completions";
  const modelReply=(message,finish_reason)=>({raw:JSON.stringify({choices:[{message,finish_reason}]})});
  const read=modelReply({role:"assistant",content:"",tool_calls:[{id:"read-on-device",type:"function",
    function:{name:"page_read",arguments:JSON.stringify({url})}}]},"tool_calls");
  const done=modelReply({role:"assistant",content:"OK"},"stop");
  const picker=async value=>{
    const {api,panel,t}=host.app;
    api.tools();
    const reader=panel.walk().find(e=>e.attrs["aria-label"]===t("pageRead"));
    assert(reader.children.some(e=>e.value===value));
    reader.value=value;await reader.events.change({});
    api.closePanel();
  };
  const request=()=>host.app.requests.filter(q=>q.op==="chat").at(-1);
  try {
    const {api,panel}=first.app;
    assert.equal(api.scope().preferences.devicePage,"auto");
    assert.equal(await first.run("read",{record:"prefs"}),null);
    api.serviceEditor({...config,id:""},api.closePanel);
    await panel.querySelector("form").events.submit({preventDefault(){}});
    const saved=await first.run("read",{record:"prefs"});
    assert.equal(saved.devicePage,"auto");assert.equal(saved.readId,"");
    assert(!("readVersion"in saved)&&!panel.open);
    assert.equal((await first.run("config")).services.length,1);
    const feeds={[address]:[read,done],[url]:{raw:"<main><p>Public fixture text.</p></main>"}};
    await first.run("fixture.feed",{feeds});
    assert.equal(await first.turn("Read "+url),0);
    assert.equal(request().readId,"+direct");
    assert.equal(request().approvedContext.toolScope.readId,"+direct");
    assert(request().publicReads&&!request().searchId&&!request().webTurn);
    assert.deepEqual((await first.run("fixture.trace")).map(row=>[row.method,row.url]),
      [["POST",address],["GET",url],["POST",address]]);
    assert(!first.app.requests.some(q=>q.op==="answer"));
    await picker("");
    await first.run("fixture.feed",{feeds:{[address]:done}});
    assert.equal(await first.turn("Read "+url+" again."),0);
    assert.equal(request().readId,"");assert(!request().publicReads);
    assert.equal((await first.run("fixture.trace")).length,4);
    await picker("+direct");
    const snapshot=await first.snapshot();
    assert.equal(snapshot["data-prefs"].devicePage,"direct");
    assert.equal(snapshot["data-prefs"].readVersion,0);
    assert(!JSON.stringify(snapshot["data-prefs"]).includes(url));
    await first.close();
    host=await launch(platform,snapshot,false,lang);
    await host.app.api.freshChat();
    const strict=host.app.api.scope().preferences;
    strict.confirmEvery=true;
    await host.run("write",{record:"prefs",value:strict});
    assert.equal(await host.turn("Read "+url,false),1);
    assert.equal((await host.run("fixture.trace")).length,0);
    assert(!host.app.requests.some(q=>q.op==="chat"));
  } finally {await host.close();}
}
async function editModelRoute(platform,lang) {
  let host=await launch(platform,{},true,lang);
  try {
    const {app,run,turn,choose}=host,{api,panel,t,button,ids}=app;
    await choose();
    assert.equal(await turn("Old history stays on this route."),0);
    const prior=api.scope().state.historyRoute;
    const save=async(model,use,changes={})=>{
      api.serviceEditor(model,api.closePanel);
      for(const [key,value] of Object.entries(changes)) {
        const box=panel.walk().find(e=>e.attrs["aria-label"]===t(key));
        box.value=value;
        box.events.input?.();
      }
      await panel.querySelector("form").events.submit({preventDefault(){},submitter:button(use?"saveAndUse":"save")});
      assert(!panel.open,"save completed");
    };
    const prefs=()=>run("read",{record:"prefs"});
    const selected=(await prefs()).modelVersion;
    await save(api.service(),false,{modelId:"renamed-model"});
    assert.equal((await prefs()).modelVersion,selected);
    assert.equal(await turn("Just this message."),1);
    assert.equal(await turn("Still unselected.",false),1,"one send doesn't grant future requests");
    await save(api.service(),true,{url:"https://updated.invalid/v1"});
    const saved=api.service();
    assert.notEqual(saved.routeVersion,prior.version);
    assert.equal((await prefs()).modelVersion,saved.routeVersion);
    assert.notEqual(api.scope().state.historyRoute.version,saved.routeVersion);
    const calls=(await run("fixture.trace")).length;
    assert.equal(await turn("Keep the old history here.",false),1);
    assert.equal((await run("fixture.trace")).length,calls);
    assert.equal(await turn("Use this history."),1,"review history at the new destination");
    assert.equal(await turn("Continue."),0);
    await api.freshChat();
    assert.equal(await turn("Hello again."),0);
    const data=await host.snapshot();
    await host.close();
    host=await launch(platform,data,false,lang);
    assert.equal(await host.turn("After restart."),0);
    assert.equal(host.app.api.service().model,"renamed-model");
    assert.equal(host.app.api.service().baseURL,"https://updated.invalid/v1");
    assert.equal(await host.turn("Verify my OTP 987654.",false),1);
    await host.app.api.freshChat(true);
    assert.equal(await host.turn("Private text.",false),1);
  } finally {await host.close();}
}
async function boundaries(platform) {
  const host=await launch(platform);
  try {
    const {app,run,turn,choose}=host,{api,bridge,ids,panel,button,t}=app;
    assert.equal(await turn("Check the selection.",false),1,"fallback model not selected");
    await choose();
    assert.equal(await turn(),0);
    const prefs=api.scope().preferences;
    for(const text of ["Explain the word purchase.","解释删除线的用法。","送金という言葉の意味は？","What does @ mean?",
      "2026-12-24 winter holidays","请读https://example.com/news。","How do I pin a shortcut?"])
      assert.equal(await turn(text),0);
    prefs.instructions="Use concise replies in metric units.";
    assert.equal(await turn("Test style."),0);
    prefs.instructions="";
    prefs.olderEvidence=true;
    assert.equal(await turn("Hello again."),0);
    prefs.olderEvidence=false;
    prefs.notes=true;
    await api.saveNotes([{id:"synthetic",enabled:true,text:"UniqueSaturnMarker"}]);
    assert.equal(await turn("What is a croissant?"),0);
    assert.deepEqual(app.requests.filter(q=>q.op==="chat").at(-1).memories,[]);
    const before=(await run("fixture.trace")).length;
    for(const text of ["Review my password settings.","API key: synthetic","解释如何保护银行卡。","test@example.invalid",
      "OTP 123456","PIN 4321","verification code 123456","refresh_token=SampleOnly"])
      assert.equal(await turn(text,false),1);
    prefs.instructions="Bearer synthetic";
    assert.equal(await turn("Test instructions.",false),1);prefs.instructions="";
    await api.saveNotes([{id:"synthetic",enabled:true,pinned:true,text:"Marker"}]);
    assert.equal(await turn("Test saved notes.",false),1);prefs.notes=false;
    await api.freshChat();
    bridge.open=(_,done)=>done("Attachment marker");
    await button("attach",ids.footnote).click();
    assert.equal(await turn("Check my attachment.",false),1);
    await button("removeAttachment",ids.attachment).click();
    assert(!ids.attachment.querySelector(".text-attachment"),"the file was removed before checking another route");
    assert.equal((await run("fixture.trace")).length,before);
    const update=async value=>api.setConfig(await run("service.save",{value}));
    await update({...config,id:"mcp",provider:"mcp",baseURL:"https://tools.invalid"});
    assert.equal(await turn(),0,"unrelated service preserved the model route");
    prefs.mcpId="mcp";
    assert.equal(await turn("Use the connector.",false),1);prefs.mcpId="";
    await update({...config,baseURL:"https://changed.invalid/v1"});
    assert.equal(await turn("Changed endpoint."),1);
    assert.equal(await turn("No inherited allowance.",false),1);
    await choose();assert.equal(await turn(),0);
    await update({...config,baseURL:"https://changed.invalid/v1",apiKey:"fixture-only"});
    assert.equal(await turn("Changed key.",false),1);
    const transfer=app.ctx.VeyTransferUI.projection({thread:api.scope().state,notes:[],prefs,labels:api.lexicon.attachment});
    assert(!/Version|confirmEvery|publicReads|fixture-only/.test(JSON.stringify(transfer.profile)));
    await update({...config,clearKey:true});await choose();
    // The native fixture records local settings only. It cannot use a proxy.
    const proxy=async name=>api.setConfig(await run("proxy.save",{value:{id:"test",name:"Test",
      url:"https://"+name+":fixture@proxy.example:443"}}));
    const route=async fallback=>api.setConfig(await run("routes",{value:{id:"batch",ids:[config.id],proxyId:"test",fallback}}));
    await proxy("test1");await route(false);
    assert.equal(await turn("Review this route.",false),1);
    await choose();await proxy("test2");
    assert.equal(await turn("Review this proxy.",false),1);
    await choose();await route(true);
    assert.equal(await turn("Review fallback.",false),1);
    await update(config);await choose();
    await api.freshChat(true);assert.equal(await turn(),1);assert.equal(await turn(),1);
    assert(api.scope().state.temporary);
    await ids.footnote.querySelector(".destination").click();
    await button("forgetApprovals",panel).click();
    assert(prefs.confirmEvery&&panel.textContent.includes(t("confirmEvery")));
    assert.equal((await run("read",{record:"prefs"})).confirmEvery,true);
  } finally {await host.close();}
}

async function replay(platform) {
  let host=await launch(platform);
  try {
    await host.choose();
    const rows=host.app.api.scope().state.messages;
    rows.push({role:"user",text:"Explain this article."},
              {role:"assistant",text:"Delete and purchase / 删除与付款 / 購入と削除 / @"},
              {role:"user",text:"Picture.",photo:{width:10,height:10,bytes:42}},
              {role:"assistant",text:"OK",info:{image:true}});
    assert.equal(await host.turn(),1,"unknown legacy history needs one recipient review");
    assert.equal(await host.turn(),0,"legacy history now has a reviewed recipient");
    const data=await host.snapshot();
    await host.close();host=await launch(platform,data,false);
    assert.equal(await host.turn(),0,"restored metadata is not an upload");
    const state=host.app.api.scope().state;
    state.messages.push({role:"user",text:"API key: synthetic",pending:true});
    assert.equal(await host.turn(),0,"abandoned message is not replayed");
    state.messages.push({role:"user",text:"Attached text\n\nLegacy file text"},{role:"assistant",text:"OK"});
    assert.equal(await host.turn("Check the history.",false),1,"legacy file text still requires review");
    state.messages.push({role:"user",text:"Text file contents",hasAttachment:true},{role:"assistant",text:"OK"});
    assert.equal(await host.turn(),1,"review replayed attachment bytes");
    assert.equal(await host.turn("Again.",false),1,"one-time approval must not persist");
    await host.app.api.freshChat();
    const active=host.app.api.scope();
    active.preferences.notes=true;
    await host.app.api.saveNotes([{id:"earlier",enabled:true,text:"UniqueSaturnMarker"}]);
    const prior=host.app.bridge["context.preview"];
    host.app.bridge["context.preview"]=async(q,reply)=>prior(q,async(value,error)=>{
      await host.app.api.saveNotes([{id:"new",text:"New material",enabled:true,pinned:true}]);
      reply(value,error);
    });
    const attempts=host.app.requests.filter(q=>q.op==="chat").length;
    await assert.rejects(host.turn("Describe the seasons."),e=>e?.error==="consent");
    assert.equal(host.app.requests.filter(q=>q.op==="chat").length,attempts,"stale preflight stopped");
    host.app.bridge["context.preview"]=prior;
    assert.equal(await host.turn("Describe the seasons.",false),1,"newly pinned material is protected");
  }finally{await host.close();}
}
async function compactHistoryRoutes(platform) {
  let host=await launch(platform);
  try {
    await host.choose();
    assert.equal(await host.turn("Our spring trip."),0);
    const state=host.app.api.scope().state;
    const route=JSON.stringify(state.historyRoute);
    assert(route);
    for(let i=0;i<40;i++) {
      state.messages.push({role:"user",text:"Section "+i+" "+("red maple ".repeat(215))},
        {role:"assistant",text:"Note "+i+" "+("green willow ".repeat(160))});
    }
    for(let i=0;i<3;i++) {
      assert.equal(await host.turn("How many sections?"),0,"same destination during compaction");
      const q=host.app.requests.filter(x=>x.op==="chat").at(-1);
      assert(q.historyOffset>0 && q.approvedContext.needs_compaction);
      assert(!JSON.stringify(q).includes("historyRoute"));
      assert.equal(JSON.stringify(host.app.api.scope().state.historyRoute),route);
    }
    const data=await host.snapshot();
    await host.close();host=await launch(platform,data,false);
    assert.equal(await host.turn("Use the same outline."),0,"receipt survives restart");
    const active=host.app.api.scope();
    active.preferences.confirmEvery=true;
    assert.equal(await host.turn("Check the outline.",false),1,"strict mode wins");
    active.preferences.confirmEvery=false;
    const early=active.state.messages[0];
    early.hasAttachment=true;
    assert.equal(await host.turn("Check attachments.",false),1,"check the whole replay");
    delete early.hasAttachment;
    active.state.historyRoute.version+=1;
    assert.equal(await host.turn("A different route.",false),1,"changed account still asks");
    delete active.state.historyRoute;
    assert.equal(await host.turn("Legacy transcript.",false),1,"no implicit grant for unbound history");
    assert.equal(await host.turn("Legacy transcript.",true),1);
    assert(!active.state.historyRoute,"a shortened one-off grant does not cover excluded records");
  } finally {await host.close();}
  console.log(platform+" compacted ordinary history, changed recipient and omitted sensitive evidence passed.");
}

async function historyRoutes(platform) {
  const title="Original conversation.";
  const second={...config,id:"second",name:"Second model",baseURL:"https://second.invalid/v1"};
  for(const change of ["service","host","model","key","proxy","proxyKey","branch","label"]) {
    let host=await launch(platform);
    try {
      const {app,run,turn,choose}=host,{api,ids}=app;
      const save=async(op,value)=>api.setConfig(await run(op,{value}));
      const proxy=async user=>save("proxy.save",{id:"fixtureProxy",name:"Proxy",
        url:"https://"+user+":fixture@proxy.invalid:443"});
      const route=async()=>save("routes",{id:"route",ids:[config.id],proxyId:"fixtureProxy",fallback:false});
      if(change==="proxyKey"){await proxy("before");await route();}
      await choose();
      assert.equal(await turn(title),0);
      const initial=JSON.stringify(api.scope().state.historyRoute);
      assert(initial);
      await api.freshChat();
      if(change==="service"||change==="branch") {
        await save("service.save",second);await choose(second.name);
        assert.equal(await turn("Fresh text to the new service."),0);
      } else {
        if(change==="host")await save("service.save",{...config,baseURL:"https://changed.invalid/v1"});
        if(change==="model")await save("service.save",{...config,model:"different"});
        if(change==="key")await save("service.save",{...config,apiKey:"only-a-fixture"});
        if(change==="proxy"){await proxy("before");await route();}
        if(change==="proxyKey")await proxy("after");
        if(change==="label")await save("service.save",{...config,name:"Renamed"});
        await choose(change==="label"?"Renamed":config.name);
      }
      await ids.history.walk().find(e=>e.kind==="button"&&e.textContent===title).click();
      if(change==="label") {
        assert.equal(await turn("Same destination."),0);
        continue;
      }
      if(change==="branch")await api.branch(1);
      const before=(await run("fixture.trace")).length;
      assert.equal(await turn("Resume.",false),1,change);
      assert.equal(await turn("Still undecided.",false),1);
      assert.equal((await run("fixture.trace")).length,before,"declined route must not dispatch");
      assert.equal(JSON.stringify(api.scope().state.historyRoute),initial,"decline preserves local proof");
      if(change!=="service")continue;
      await run("fixture.feed",{feeds:{[second.baseURL+"/chat/completions"]:{status:503}}});
      assert.equal(await turn("Approve the switch.",true,"http"),1);
      assert.equal(api.scope().state.historyRoute.id,second.id);
      await run("fixture.feed",{feeds:{}});
      assert.equal(await turn("Continue after network failure."),0);
      assert(!app.requests.some(q=>["chat","context.preview"].includes(q.op)&&JSON.stringify(q).includes("historyRoute")));
      const projection=app.ctx.VeyTransferUI.projection({thread:api.scope().state,notes:[],
        prefs:api.scope().preferences,labels:api.lexicon.attachment});
      assert(!JSON.stringify(projection.profile).includes("historyRoute"));
      const records=await host.snapshot();
      await host.close();
      host=await launch(platform,records,false);
      assert.equal(await host.turn("Same receiver after restart."),0);
    } finally {await host.close();}
  }
  console.log(platform+" closed-chat route changes, declines, failed handoff, branch and restart passed.");
}
async function composerSettings(platform,lang) {
  const host=await launch(platform,{},true,lang);
  try {
    const {api,panel,t,requests,button,ids}=host.app;
    const tools=()=>ids.actions.querySelector(".chat-tools");
    const depth=()=>ids.actions.querySelector(".depth");
    const input=key=>panel.walk().find(e=>e.attrs["aria-label"]===t(key));
    const submit=()=>panel.querySelector("form").events.submit({preventDefault(){}});
    const draft="A private draft with a second line\nKeep this in the composer.";
    ids.draft.value=draft;
    await depth().click();
    assert(!panel.querySelector(".sustained-control"),"a displayed fallback is not a selected route");
    api.closePanel();
    await host.choose();
    assert.equal(tools().attrs["aria-haspopup"],"dialog");
    assert.equal(tools().attrs["aria-label"],t("chatTools"));
    const start=requests.length;
    await tools().click();
    assert(panel.classList.contains("chat-tools-overview")&&panel.textContent.includes(t("chatToolsNote")));
    assert.deepEqual(panel.walk().map(e=>e.attrs["data-tool"]).filter(Boolean),["calculate","local_time"]);
    assert(!panel.querySelector("input")&&!panel.querySelector("select")&&!panel.querySelector(".chat-connector"));
    assert.equal(requests.length,start,"a local inventory never probes a service or writes a preference");
    await button("manageTools").click();
    const flip=async(key,on)=>{
      const box=panel.walk().find(e=>e.kind==="label"&&e.textContent.startsWith(t(key))).querySelector("input");
      box.checked=on;await box.events.change({});
    };
    await flip("chatCalculate",false);
    api.back();
    assert(!panel.textContent.includes(t("chatCalculate"))&&panel.textContent.includes(t("chatClock")));
    await button("manageTools").click();
    await flip("chatClock",false);
    api.back();
    assert(!panel.open&&!tools()&&!ids.modes.textContent,"an empty tool menu disappears");
    await button("more",ids.actions).click();
    assert(!panel.textContent.includes(t("chatTools"))&&!panel.textContent.includes(t("attachImage")));
    await button("settings").click();
    await button("tools").click();
    await flip("chatClock",true);
    api.closePanel();
    assert(tools()&&!depth().classList.contains("sustained-active"));
    await depth().click();
    assert(panel.querySelector(".sustained-control").textContent.includes(t("offline")));
    const slider=panel.walk().find(e=>e.type==="range");
    slider.value="3";slider.events.input();
    const budget=()=>panel.querySelector(".sustained-control").click();
    const total=async n=>{
      const box=input("sustainedTokens");
      box.value=String(n);await box.events.change({});
    };
    await budget();
    assert(panel.classList.contains("sustained-settings")&&input("sustainedMinutes").disabled);
    await total(32768);
    api.back();
    assert.equal(Number(panel.walk().find(e=>e.type==="range").value),3,"keep an unsaved slider position");
    assert.equal(api.scope().preferences.sustainedTokens,0);
    await budget();
    await total(32768);
    input("sustainedMinutes").value="15";input("sustainedRounds").value="1";
    await host.run("fixture.fail");
    await submit();
    assert(panel.classList.contains("sustained-settings")&&!panel.querySelector(".error").hidden);
    assert.equal(api.scope().preferences.sustainedTokens,0,"a failed write cannot activate a paid option");
    assert(!depth().classList.contains("sustained-active"));
    await submit();
    assert(depth().classList.contains("sustained-active")&&depth().attrs["aria-label"].includes(t("sustained")));
    assert(panel.querySelector(".sustained-control").textContent.includes("32,768"));
    assert.equal(api.scope().preferences.depth,"auto","budget changes leave effort untouched");
    assert.equal(ids.draft.value,draft);
    assert(!requests.some(q=>JSON.stringify(q).includes("A private draft")));
    assert.equal((await host.run("fixture.trace")).length,0);
    api.closePanel();
    assert.equal(await host.turn(draft),0,"a normal chat needs no tool picker");
    const call=requests.find(q=>q.op==="chat");
    assert.equal(call.sustainedTokens,32768);
    assert.equal(call.sustainedMinutes,15);
    assert.equal(call.sustainedRounds,1);
    assert.deepEqual((await host.run("fixture.trace")).at(-1).toolNames,["local_time"]);
    assert(tools(),"access remains in an existing chat");
    await depth().click();
    await budget();await total(0);await submit();
    assert(!depth().classList.contains("sustained-active")&&!depth().querySelector(".token-limit"));
    assert.equal((await host.run("read",{record:"prefs"})).sustainedTokens,0);
    api.closePanel();
    assert.equal(await host.turn("Hello again."),0);
    assert(!requests.filter(q=>q.op==="chat").at(-1).sustainedTokens);
  } finally {await host.close();}
}
async function capabilitySettings(platform,lang) {
  let host=await launch(platform,{"data-prefs":{tools:false}},true,lang);
  try {
    const {api,panel,t,requests,button,confirm}=host.app;
    await host.choose();
    const input=key=>panel.walk().find(e=>e.attrs["aria-label"]===t(key));
    const toggle=key=>panel.walk().find(e=>e.kind==="label"&&e.textContent.startsWith(t(key))).querySelector("input");
    const change=async(box,value)=>{box[typeof value==="boolean"?"checked":"value"]=value;await box.events.change({});};
    const submit=()=>panel.querySelector("form").events.submit({preventDefault(){}});
    const switches=()=>api.scope().preferences;
    const receipt=()=>api.permissionKey(api.service());
    const first=receipt();
    api.tools();
    assert(!toggle("chatCalculate").checked&&!toggle("chatClock").checked&&toggle("chatMcp").checked);
    await change(toggle("chatCalculate"),true);
    assert.notEqual(receipt(),first);
    await change(toggle("chatMcp"),false);
    assert(input("mcp").disabled);
    assert.deepEqual((await host.run("read",{record:"prefs"})).disabledChatTools,["local_time","mcp"]);
    api.serviceEditor({provider:"mcp"},api.closePanel);
    assert(!input("excludedMethods").parentNode.hidden);
    input("url").value="https://methods.invalid/bridge";
    input("name").value="Methods";
    input("excludedMethods").value="CODE\nimage.render\nterminal";
    await submit();
    assert.equal(api.scope().config.services.find(s=>s.provider==="mcp").excludedMethods,"CODE\nimage.render\nterminal");
    const before=receipt();
    api.advanced(api.closePanel);
    assert.equal(input("sustainedTokens").value,"0");
    assert(input("sustainedMinutes").disabled&&input("sustainedRounds").disabled);
    assert.deepEqual(input("sustainedTokens").children.map(e=>e.value),["0","32768","65536","131072","262144"]);
    assert.deepEqual(input("sustainedMinutes").children.map(e=>e.value),["15","30","60","120"]);
    assert(panel.textContent.includes(t("sustainedNote"))&&t("sustainedNote")!=="sustainedNote");
    await change(input("sustainedTokens"),"65536");
    assert(!input("sustainedMinutes").disabled&&!input("sustainedRounds").disabled);
    input("sustainedMinutes").value="30";input("sustainedRounds").value="65";
    await submit();assert.equal(switches().sustainedTokens,0);
    input("sustainedRounds").value="9";await submit();
    assert.notEqual(receipt(),before);
    assert.equal(await host.turn("Hello."),0);
    let calls=requests.filter(q=>q.op==="chat");
    assert.equal(calls.length,1);
    const direct=calls[0];
    assert(direct.sustainedTokens===65536&&direct.sustainedMinutes===30&&direct.sustainedRounds===9);
    assert.equal(direct.approvedContext.toolScope.sustained.total,65536);
    const trace=await host.run("fixture.trace");
    assert.deepEqual(trace.at(-1).toolNames,["calculate"]);
    assert(trace.at(-1).timeoutMillis>300000&&trace.at(-1).timeoutMillis<=1800000);
    const opening=api.chooseResearch();
    for(let i=0;i<2000&&!confirm.open;i++)await tick();
    await button("yes",confirm).click();await opening;
    assert.equal(await host.turn("Three independent reviews of this design."),1);
    calls=requests.filter(q=>q.op==="chat").slice(1);
    assert.equal(calls.length,4);
    assert(calls.slice(0,3).every(q=>q.researchWorker&&!q.sustainedTokens&&!q.sustainedMinutes&&!q.sustainedRounds));
    assert(calls[3].approvedMainTools.sustained.total===65536&&calls[3].sustainedRounds===9);
    const research=(await host.run("fixture.trace")).slice(-4);
    assert(research.slice(0,3).every(v=>!("timeoutMillis" in v))&&research[3].timeoutMillis>300000);
    const data=await host.snapshot();
    await host.close();host=await launch(platform,data,false,lang);
    const settings=host.app.api.scope().preferences;
    assert(settings.sustainedTokens===65536&&settings.sustainedMinutes===30&&settings.sustainedRounds===9);
    assert.equal(settings.disabledChatTools.join(","),"local_time,mcp");
    assert.equal(await host.turn("Time and calculator, please."),0);
    assert.deepEqual((await host.run("fixture.trace")).at(-1).toolNames,["calculate"]);
    console.log(platform+" "+["en","zh","ja"][lang]+" configured switches, sustained activation, isolated workers and restart passed.");
  } finally {await host.close();}
}
(async()=>{
  for(const platform of ["android","windows"]) {
    for(const policy of [null,false,true])await series(platform,policy);
    if(!old){
      await restartWithExclusion(platform);await longNoteContext(platform);
      await largeNoteGrant(platform);await interruptedNoteGrant(platform);
    }
    if(!old){await boundaries(platform);await selectedLookups(platform);await deepSeekLookups(platform);await replay(platform);await historyRoutes(platform);await compactHistoryRoutes(platform);}
    if(!old)for(let lang=0;lang<3;lang++) {
      await require("./chat-corrections.cjs")(launch,platform,lang);
      await require("./review-file.cjs")(launch,platform,lang);
      await require("./note-lookup.cjs")(launch,platform,lang);
      await noteDestination(platform,lang);
      await completeDeepSeek(platform,lang);
      await finishPreference(platform,lang);
      for(const mode of ["automatic","dns","off","page","before-bind","before-toggle",
                          "fetch404","fetch404-live","fetch404-off"])
        await hostedClosure(platform,lang,mode);
      for(const mode of ["fetch404","fetch404-live","fetch404-off"])
        await hostedClosure(platform,lang,mode,true);
      if(!lang)for(const alter of [r=>delete r.finalToolResults,r=>delete r.hostedReadIssue,
        r=>r.toolActivity.started=2,r=>r.webDelivery.pages=1,r=>r.info.rounds=4,r=>r.info.calls=2])
        await hostedClosure(platform,lang,"fetch404-live",true,alter);
      await deviceReaderRoute(platform,lang);
      await directTrialPair(platform,lang);
      await editModelRoute(platform,lang);
      await composerSettings(platform,lang);
      await capabilitySettings(platform,lang);
    }
  }
  console.log("Native round-trip prompt checks passed.");
})().catch(e=>{console.error(e);process.exitCode=1;});
