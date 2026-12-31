// SPDX-License-Identifier: MIT
// Local saved-message search uses only an explicit, protected worker read.
"use strict";
const assert=require("node:assert/strict");
const {setup}=require("./context.cjs");
const tick=()=>new Promise(resolve=>setImmediate(resolve));
const thread=id=>({id,title:"Window "+id,temporary:false,
  messages:[{role:"user",text:"First question "+id},{role:"assistant",text:"Last reply "+id}]});
async function fixture(platform,lang) {
  const a=setup(platform,lang,{thread:thread("A")}),{api,ids,store,requests}=a;
  api.setupInput();await api.persist();
  const add=id=>{
    const entry={id,title:thread(id).title,preview:"Title preview"};
    api.scope().index.items.push(entry);
    store["thread-"+id]=thread(id);
    return entry;
  };
  add("B");add("C");
  await api.openChat("B");
  const input=text=>{
    const filter=ids.sidebar.querySelector("input");
    filter.value=text;
    filter.dispatchEvent({type:"input"});
    return filter;
  };
  const press=(filter,extra={})=>filter.dispatchEvent({type:"keydown",key:"Enter",preventDefault(){},...extra});
  const hits=()=>requests.filter(q=>q.op==="history.find");
  requests.length=0;
  return {...a,input,press,hits,add};
}
const matches=(term,pos=406,more=false)=>({hits:[{match:term,prefix:"Morning 🌆 ",suffix:" <img src=x> evening",
  role:"assistant",position:pos}],more});
async function run(platform,lang) {
  const term=["pLATform","新票价","開催場所"][lang];
  {
    const {api,t,bridge,requests,store,ids,panel,button,input,press,hits,add}=await fixture(platform,lang);
    const skipped=add("skip");skipped.offlineDemo=true;
    add("calculator").calculator=true;
    add("private").privateMode=true;
    add("A"); // a stale duplicate in the saved index
    const snapshot=JSON.stringify(store),draft="Draft 🗒️ 新規";
    ids.draft.value=draft;ids.draft.dispatchEvent({type:"input"});
    bridge["history.find"]=(q,reply)=>{
      assert.equal(q.query,term);
      if(q.record==="thread-A")reply(q.before?matches(term,5):matches(term,406,true));
      else if(q.record==="thread-C")reply(null,"vault");
      else reply({hits:[],more:false});
    };
    const show=input("Title");
    assert(ids.history.textContent.includes("Window C"));
    assert(!hits().length);
    input(term);
    assert(ids.history.textContent.includes(t("searchSaved"))&&!ids.history.textContent.includes("Window A"));
    await press(show,{isComposing:true});
    await press(show,{keyCode:229});
    assert(!panel.open&&!hits().length);
    await press(show);
    assert(panel.open&&panel.classList.contains("saved-search"));
    assert.deepEqual(hits().map(q=>q.record),["thread-A","thread-B","thread-C"]);
    assert(panel.textContent.includes(t("savedSearchSkipped"))&&panel.textContent.includes("Window A"));
    assert(!panel.querySelector("img")&&panel.querySelector("mark").textContent===term);
    assert(panel.textContent.includes("407")&&panel.textContent.includes("<img src=x>"));
    const detail=panel.querySelector("details");
    detail.replaceWith=next=>{
      const parent=detail.parentNode;
      parent.children[parent.children.indexOf(detail)]=next;
      next.parentNode=parent;detail.parentNode=null;
    };
    const older=button("olderHits");await older.click();
    assert.equal(hits().at(-1).before,406);
    assert(panel.querySelector("details").open&&panel.textContent.includes("6")&&!panel.textContent.includes("407"));
    await older.click();
    assert.equal(hits().length,4);
    assert.equal(JSON.stringify(store),snapshot);
    assert(requests.every(q=>q.op==="history.find")&&!JSON.stringify(requests).includes("Draft"));
    const open=button("openSavedChat");
    await open.click();
    assert.equal(api.scope().state.id,"A");
    assert.equal(ids.draft.value,"");
    assert(!panel.open);
    await open.click();await api.openChat("B");
    assert.equal(ids.draft.value,draft);
    assert(!JSON.stringify(store).includes("Draft"));
    assert(!requests.some(q=>q.op==="chat"||q.op==="context.preview"||q.op==="copy"));
    await button("searchSaved",ids.history).click();
    api.closePanel();
    await press(input("橋".repeat(86)));
    assert(!panel.open&&ids.toast.textContent===t("shorterSearch"));
    ids.draft.value="";await api.freshChat(true);
    const blocked=input(term);
    const count=hits().length;
    await press(blocked);
    assert(!panel.open&&count===hits().length&&!ids.history.textContent.includes(t("searchSaved")));
  }
  for(const event of ["close","background","changed","delete","different","replace"]) {
    const {api,ids,t,panel,document,events,requests,bridge,press,input,hits}=await fixture(platform,lang);
    let answer;
    bridge["history.find"]=(_,reply)=>{answer=reply;};
    const work=press(input(term));await tick();
    assert(panel.open&&hits().length===1);
    if(event==="close")api.closePanel();
    if(event==="background"){document.hidden=true;events.visibilitychange();}
    if(event==="changed")input(term+" changed");
    if(event==="delete")api.scope().index.items.shift();
    if(event==="different")await api.freshChat(true);
    if(event==="replace")api.settings();
    answer(matches("OLD-MARKER"));
    await work;
    assert(!panel.textContent.includes("OLD-MARKER")&&hits().length===1);
    if(event!=="delete")assert(requests.some(q=>q.op==="cancel"&&q.target===hits()[0].id));
    if(event==="replace")assert(panel.open&&panel.textContent.includes(t("settings")));
    if(event==="changed")assert.equal(ids.sidebar.querySelector("input").value,term+" changed");
  }
  {
    const {button,bridge,press,input,panel,add,hits}=await fixture(platform,lang);
    for(let i=3;i<37;i++)add("more"+i);
    bridge["history.find"]=(_,reply)=>reply({hits:[],more:false});
    await press(input(term));
    assert.equal(hits().length,24);
    assert(panel.textContent.includes("24"));
    await button("nextChats").click();
    assert.equal(hits().length,37);
    assert.equal(new Set(hits().map(q=>q.record)).size,37);
    await button("previousChats").click();assert.equal(hits().length,61);
  }
}
(async()=>{
  for(const platform of ["android","windows"])for(const lang of [0,1,2])await run(platform,lang);
  console.log("Saved chat search passed in six host and language combinations.");
})().catch(error=>{console.error(error);process.exitCode=1;});
