// SPDX-License-Identifier: MIT
// In-process DOM double. No browser, app profile or remote page is used.
"use strict";
const fs=require("node:fs"),path=require("node:path"),vm=require("node:vm"),assert=require("node:assert/strict");
const root=path.resolve(__dirname,"../../..");
class Element {
  constructor(kind="div") {
    this.kind=kind;this.parentNode=null;this.children=[];this.style={setProperty:(key,v)=>this.style[key]=v};
    this.attrs={};this.events={};this.dataset={};this.className="";this.classList={
      contains:x=>this.className.split(/\s+/).includes(x),
      toggle:(n,yes)=>{const s=new Set(this.className.split(/\s+/));if(yes)s.add(n);else s.delete(n);this.className=[...s].join(" ");}
    };this.open=false;
  }
  append(...items){for(const item of items){this.children.push(item);if(item&&typeof item==="object")item.parentNode=this;}}
  replaceChildren(...items){this.children=[];this.append(...items);}
  addEventListener(type,fn){this.events[type]=fn;}
  setAttribute(key,value){this.attrs[key]=String(value);}
  get textContent(){return this.children.map(x=>x?.textContent??String(x??"")).join("");}
  set textContent(x){this.replaceChildren(x);}
  querySelector(q){return this.walk().find(e=>q.startsWith(".")?e.classList.contains(q.slice(1)):e.kind===q);}
  walk(){return [this,...this.children.flatMap(x=>x instanceof Element?x.walk():[])];}
  showModal(){this.open=true;}close(){this.open=false;}
  focus(){}scrollIntoView(){}
}
function create(src) {
  const ids={};const doc={body:new Element(),documentElement:new Element(),createElement:k=>new Element(k),
    createElementNS:(_,k)=>new Element(k),getElementById:key=>ids[key]??(ids[key]=new Element()),
    addEventListener:()=>{},querySelector:()=>new Element()};
  const ctx=vm.createContext({console,window:{addEventListener:()=>{}},document:doc,
    navigator:{language:"en-US"},matchMedia:()=>({matches:false,addEventListener:()=>{}}),URL,TextEncoder,
    crypto:require("node:crypto").webcrypto,setTimeout:()=>1,clearTimeout:()=>{},queueMicrotask,
    requestAnimationFrame:x=>x(),cancelAnimationFrame:()=>{}});
  const words=fs.readFileSync(path.join(src,"words.js"),"utf8");
  const js=fs.readFileSync(path.join(src,"app.js"),"utf8");
  const hooks=[
    "globalThis.hooks={lexicon,appearance,receive,permissionKey,saveNotes,applySettings,savedPreferences,disclosure,",
    "set:(p,l)=>{platform=p;locale=l;preferences={...defaults,language:['en','zh','ja'][l]};state=newState();},",
    "scope:()=>({preferences,state,platform,notes}),",
    "route:fn=>{channel=raw=>{const data=JSON.parse(raw);const err=fn(data);queueMicrotask(()=>receive({data:{id:data.id,ok:!err,value:true,error:err}}))}},",
    "history:typeof boundedHistory==='function'?boundedHistory:null,",
    "rank:typeof boundedNotes==='function'?boundedNotes:null,",
    "research:runResearch,",
    "workerStrings:[...Object.values(workerLabels),...Object.values(workerRestrictions),...Object.values(errorMap)],",
    "};",
  ].join("");
  vm.runInContext(words,ctx);
  const tail=js.lastIndexOf("})();");
  vm.runInContext(js.slice(0,tail)+hooks+js.slice(tail),ctx);
  return {api:ctx.hooks,ids,doc,js};
}
async function audit(base){
  const {api,ids,doc,js}=create(path.join(base,"platforms/shared/ui"));
  const summary={};
  const keys=Object.keys(api.lexicon);
  assert(keys.every(key=>api.lexicon[key].length===3&&api.lexicon[key].every(s=>typeof s==="string"&&s.trim())));
  for(const key of api.workerStrings)assert(api.lexicon[key],key);
  for (const match of js.matchAll(/\b(?:t|muted|heading)\("([a-zA-Z]+)"\)/g))assert(api.lexicon[match[1]],match[1]);
  summary.translationRows=keys.length;
  const legacy={language:"system",theme:"system",accent:"violet",size:16,compact:false,glass:true};
  const migrated=api.savedPreferences({...legacy,model:"example",notes:true});
  assert.equal(migrated.accent,"black");
  assert.equal(migrated.replyEmphasis,"subtle");
  for(const value of [undefined,null,"","bogus",false,1,["plain"],{}])
    assert.equal(api.savedPreferences({replyEmphasis:value}).replyEmphasis,"subtle");
  for(const value of ["standard","subtle","plain"]) {
    const valid=api.savedPreferences({replyEmphasis:value,accent:"forest",tools:false});
    assert.equal(valid.replyEmphasis,value);
    assert.equal(valid.accent,"forest");
    assert.equal(valid.tools,false);
  }
  assert.equal(migrated.model,"example");
  assert.equal(migrated.notes,true);
  assert.equal(api.savedPreferences({...migrated,accent:"violet"}).accent,"violet");
  for(const prefs of [null,{},{accent:"unknown"}])assert.equal(api.savedPreferences(prefs).accent,"black");
  for(const change of [{language:"zh"},{theme:"dark"},{size:17},{compact:true},{glass:false}])
    assert.equal(api.savedPreferences({...legacy,...change}).accent,"violet");
  for(const accent of ["violet","ocean","forest","clay","ink"]) {
    assert.equal(api.savedPreferences({accent}).accent,accent);
    if(accent!=="violet")assert.equal(api.savedPreferences({...legacy,accent}).accent,accent);
  }
  const buttons=()=>ids.panel.walk().filter(x=>x.classList.contains("launcher"));
  const rows=[];
  for(let i=0;i<3;i++)for(const [platform,launcher] of [["windows",null],["android",null],["android","Script"],
      ["android","Fold"],["android","Bloom"],["android","Missing"],["windows","Script"]]) {
    api.set({platform,launcher,locale:"en-US"},i);
    api.applySettings();api.appearance(null);
    assert.equal(doc.documentElement.dataset.accent,"black");
    assert.equal(doc.documentElement.dataset.replyEmphasis,"subtle");
    const emphasis=ids.panel.querySelector(".emphasis-field").querySelector("select");
    assert.equal(emphasis.value,"subtle");
    assert.equal(emphasis.attrs["aria-label"],api.lexicon.replyEmphasis[i]);
    assert.deepEqual(emphasis.children.map(n=>n.value),["standard","subtle","plain"]);
    assert.equal(ids.panel.querySelector(".emphasis-preview").querySelector("strong").textContent,
      ["one key detail","最重要的内容","要点"][i]);
    assert.equal(ids.panel.querySelector(".choice-black").attrs["aria-pressed"],"true");
    assert.equal(ids.panel.querySelector(".choice-violet").attrs["aria-pressed"],"false");
    const names=buttons().map(e=>e.attrs["aria-label"]);
    rows.push({platform,launcher,locale:doc.documentElement.lang,count:names.length,labels:names});
    {
      const should=platform==="android"&&["Fold","Script","Bloom"].includes(launcher);
      assert.equal(names.length,should?3:0);
      if(should) {
        assert.equal(buttons().filter(e=>e.attrs["aria-pressed"]==="true").length,1);
        assert.deepEqual(names,[["Script","Fold","Bloom"],["手写","双片","花形"],["手書き","折り","花"]][i]);
      }
    }
  }
  summary.rendered=rows;
  api.set({platform:"android",launcher:"Script"},1);
  api.appearance(null);
  api.route(()=>"launcher_unavailable");
  await buttons()[1].events.click({});
  summary.controlsAfterObservedFailure=buttons().length;
  {
    assert.equal(buttons().length,0);
    api.receive({data:{event:"launcher",value:"Bloom"}});
    assert.equal(buttons().length,3);
    api.receive({data:{event:"launcher",value:""}});
    assert.equal(buttons().length,0);
  }
  api.set({platform:"windows"},0);api.route(()=>null);
  const prefs=api.scope().preferences;
  const model={id:"example",baseURL:"https://demo.invalid/v1",name:"Fixture",model:"local"};
  prefs.instructions="PRIVATE-SYNTHETIC-INSTRUCTION";prefs.notes=true;
  const prior=api.permissionKey(model);
  const calls=[];
  api.route(q=>{calls.push(q);return null;});
  api.appearance(null);
  const weight=ids.panel.querySelector(".emphasis-field").querySelector("select");
  for(const value of ["plain","standard","subtle"]) {
    weight.value=value;
    await weight.events.change({});
    const receipt=calls.findLast(q=>q.op==="write"&&q.record==="prefs");
    assert.equal(receipt.value.replyEmphasis,value);
    assert.equal(api.savedPreferences(receipt.value).replyEmphasis,value);
    assert.equal(doc.documentElement.dataset.replyEmphasis,value);
    assert.equal(api.permissionKey(model),prior);
    assert.equal(doc.documentElement.dataset.accent,"black");
  }
  assert(calls.every(q=>q.op==="bars"||q.op==="write"&&q.record==="prefs"));
  api.scope().notes.push({id:"a",text:"New note"});
  await api.saveNotes();
  summary.instructionRetainedInApproval=prior.includes("PRIVATE-SYNTHETIC-INSTRUCTION");
  summary.oldApprovalStillUsableAfterNewNote=prior===api.permissionKey(model);
  {
    assert(!summary.instructionRetainedInApproval&&!summary.oldApprovalStillUsableAfterNewNote);
    const history=api.history([
       {role:"user",text:"WITHHELD_FILE"},{role:"assistant",text:"HALF-REPLY",failure:{error:"cancelled"}},
       {role:"user",text:"revisit WX771 status"},{role:"assistant",text:"STALE_RESULT",partial:true},
       {role:"user",text:"latest"}],"latest",1024,true);
    assert.deepEqual(JSON.parse(JSON.stringify(history.messages)),[{role:"user",content:"latest"}]);
    assert.equal(history.historyEvidence.length,0);
    summary.failedTurn="both question and answer excluded";
    const live=api.history([{role:"user",text:"hello"},{role:"assistant",text:"world"},{role:"user",text:"again"}],"again",8192,false);
    assert.equal(live.messages.length,3);
    assert.equal(live.historyEvidence.length,0);
    prefs.olderEvidence=true;api.scope().state.temporary=true;
    const scope=api.disclosure(model).filter(x=>x instanceof Element).map(x=>x.textContent).join(" ");
    assert(!scope.includes(api.lexicon.olderEvidence[0])&&!scope.includes(api.lexicon.sendMemory[0]));
    summary.temporaryDisclosure="no optional history or notes";
  }
  return summary;
}
(async()=>{
 const result=await audit(root);
 console.log(JSON.stringify(result,null,2));
})().catch(e=>{console.error(e);process.exitCode=1;});
