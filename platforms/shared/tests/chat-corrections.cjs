// SPDX-License-Identifier: MIT
// Renderer + native protected records + the in-memory model host in grants.cjs.
"use strict";
const assert=require("node:assert/strict");
const query="Which library reading room is available?";
const source={id:"book",title:"Notebook label",text:"Library reading room near the fountain.",updated:13,
  enabled:true,pinned:true,tags:["venue"]};
const change="Library reading room by the stairs.";
module.exports=async function chatCorrections(launch,platform,lang) {
  const host=await launch(platform,{"data-prefs":{notes:true,confirmEvery:false},"data-memory":[source]},true,lang);
  const {api,ids,t,button,requests,panel,ctx,decide}=host.app;
  const present=key=>panel.walk().some(n=>n.kind==="button"&&n.textContent===t(key));
  const active=()=>api.scope().state;
  const calls=()=>requests.filter(q=>q.op==="chat");
  const revision=async()=>(await host.run("read",{record:"memory",withRevision:true})).revision;
  const form=async text=>{
    panel.querySelector("textarea").value=text;
    await panel.querySelector("form").events.submit({preventDefault(){}});
  };
  const changeHere=async message=>{
    await api.contextButton(message).click();
    assert(!panel.textContent.includes(source.text));
    await button("correctNoteHere").click();
    assert.equal(panel.querySelector("textarea").value,source.text);
    assert(panel.textContent.includes(t("chatCorrectionEffect")));
  };
  const review=async()=>{
    api.memories();
    assert(!present("allowNoteHere"),"linked original cannot be re-enabled separately");
    await button("reviewChatCorrection").click();
  };
  const previewOriginal=()=>{
    const details=panel.querySelector("details");
    assert(details?.textContent.includes(t("previewChatOriginal"))&&!panel.textContent.includes(source.text));
    details.open=true;details.events.toggle();
    assert(details.textContent.includes(source.text)&&details.textContent.includes(source.title));
    details.open=false;details.events.toggle();
    assert(!panel.textContent.includes(source.text));
  };
  const confirm=async(key,yes=true)=>{
    const pending=button(key).click();
    await decide(yes?key:"cancel");await pending;
  };
  const allow=async(key,value)=>{
    const toggle=panel.walk().find(el=>el.kind==="label"&&el.textContent.startsWith(t(key))).querySelector("input");
    toggle.checked=value;await toggle.events.change({});
  };
  const noCopy=()=>{
    const thread=active(),payload=ctx.VeyTransferUI.projection({thread,notes:api.scope().notes,
      prefs:api.scope().preferences,labels:api.lexicon.attachment});
    assert(!JSON.stringify([payload,api.markdown(thread)]).includes(change));
    assert(!JSON.stringify(payload).includes("~vey.here."));
    assert(!JSON.stringify(requests.filter(q=>q.op==="write"||q.op==="export")).includes(change));
    assert(!JSON.stringify([requests,api.scope()]).includes("_veyEpoch"));
  };
  try {
    await host.choose();
    assert.equal(await host.turn(query),1);
    const parent=active(),first=parent.messages.at(-1);
    assert.equal(first.initialContext.notes[0].updated,source.updated);
    await changeHere(first);
    const before=await revision();
    await host.run("fixture.fail");await form(change);
    assert.equal((await revision()),before,"failed correction has no effect");
    assert.equal(api.eligibleNotes()[0].text,source.text);
    assert(panel.querySelector("textarea"));
    await form(change);
    assert.equal(await revision(),before+1);
    assert.equal(api.eligibleNotes().length,1);
    const local=api.eligibleNotes()[0];
    assert.equal(local.scope,parent.id);
    assert.equal(local.text,change);
    assert(!local.pinned&&!local.tags&&!local.title);
    assert.deepEqual(await host.run("read",{record:"memory"}),[source]);
    assert(!JSON.stringify(await host.run("read",{record:"thread-"+parent.id})).includes(change));
    assert(!present("allowNoteHere")&&present("reviewChatCorrection"));
    assert.equal(calls().length,1,"saving never reruns the model");
    api.closePanel();
    assert.equal(await host.turn(query),1,"editing cannot grant a recipient");
    assert.equal(active().messages.at(-1).initialContext.notes[0].id,local.id);
    await api.contextButton(active().messages.at(-1)).click();
    assert(panel.textContent.includes(t("chatCorrectionUsed"))&&!panel.textContent.includes(change));
    await button("reviewChatCorrection").click();
    assert(panel.textContent.includes(change));
    previewOriginal();
    api.closePanel();noCopy();
    api.memories();await allow("autoNotes",true);api.closePanel();
    assert.equal(await host.turn(query),0,"an existing eligible recipient grant still applies");
    assert(calls().at(-1).automaticNotes&&!calls().at(-1).publicReads);
    assert.equal(await host.turn("Use only this message. What is the capital of France?"),0);
    assert(!calls().at(-1).memories.length&&!calls().at(-1).noteOwner);
    await api.branch(parent.messages.length-1);
    assert(!api.eligibleNotes().length&&active().excludedNoteIds.includes(source.id));
    assert(!JSON.stringify(active()).includes(local.id)&&!JSON.stringify(active()).includes(change));
    api.memories();assert(!present("reviewChatCorrection"));await button("allowNoteHere").click();api.closePanel();
    assert.equal(api.eligibleNotes()[0].id,source.id);
    await api.freshChat(true);assert(!api.eligibleNotes().length);
    api.memories();assert(!present("reviewChatCorrection"));api.closePanel();
    await api.freshChat();assert.equal(api.eligibleNotes()[0].id,source.id);
    await api.openChat(parent.id);
    assert.equal(api.eligibleNotes()[0].id,local.id);
    noCopy();
    await review();
    await button("editChatCorrection").click();
    await form("Library reading room access code: OTP 664322");
    api.closePanel();
    const sent=calls().length;
    assert.equal(await host.turn(query,false),1,"a sensitive local passage still needs confirmation");
    assert.equal(calls().length,sent);
    const last=active().messages.findLast(m=>m.initialContext?.notes?.some(n=>n.id===local.id));
    await api.contextButton(last).click();await button("reviewChatCorrection").click();
    previewOriginal();
    await confirm("restoreChatOriginal",false);
    assert.equal(api.eligibleNotes()[0].id,local.id);
    await confirm("restoreChatOriginal");api.closePanel();
    assert.equal(api.eligibleNotes()[0].id,source.id);
    await changeHere(active().messages[1]);await form(change);api.closePanel();
    await review();await confirm("removeChatCorrection");api.closePanel();
    assert(!api.eligibleNotes().length&&active().excludedNoteIds.includes(source.id));
    api.memories();await button("allowNoteHere").click();api.closePanel();
    await changeHere(active().messages[1]);await form(change);api.closePanel();
    await host.turn(query);
    const latest=active().messages.at(-1);
    assert.equal(latest.initialContext.notes[0].id,api.eligibleNotes()[0].id);
    await api.saveNotes([{...source,text:"Library reading room near the arch.",updated:14}]);
    assert.equal(api.eligibleNotes().length,0);
    await api.contextButton(latest).click();await button("reviewChatCorrection").click();
    assert(panel.textContent.includes(t("chatCorrectionStale"))&&!panel.textContent.includes(change)&&
      !present("restoreChatOriginal")&&!present("editChatCorrection")&&!panel.querySelector("details")&&
      !panel.textContent.includes(source.text)&&!present("removeChatCorrection"));
    await confirm("unlinkChatCorrection");
    assert(!api.eligibleNotes().length,"removal of a stale binding keeps its original excluded");
    api.closePanel();noCopy();
    console.log(platform,lang,"chat correction, isolated branch, permission, removal and restore passed");
  } finally {await host.close();}
};
