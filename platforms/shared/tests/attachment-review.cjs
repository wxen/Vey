// SPDX-License-Identifier: MIT
// Synthetic picker and real in-memory provider encoder. No file access.
"use strict";
const {setup}=require("./context.cjs");
const tick=()=>new Promise(done=>setImmediate(done));
module.exports=async function attachmentReview(platform,lang,check,research) {
  const chosen="  KEEP50 👩‍🔬 cafe\u0301\r\n二行\r続き\t ";
  const before="OMIT50_HEAD\r\n<img src='https://example.invalid/hidden'>\r\n[old*] OMIT50_OLD\r\n";
  const source=before+chosen+"\r\n[OLD*] OMIT50_TAIL";
  const normalized=value=>value.replace(/\r\n?/g,"\n");
  const question="Review only the attached passage.";
  const make=(thread={})=>{
    const app=setup(platform,lang,{thread,prefs:{notes:false,confirmEvery:false,tools:true,
      disabledChatTools:["calculate"]}});
    const {api,ids,t,button,bridge,panel,requests,transport,store,ctx}=app;
    ids.draft.value=question;
    const pick=async()=>{
      await button("more",ids.actions).click();
      return button("attach").click();
    };
    const attach=async(text=source,error)=>{
      bridge.open=(_q,done)=>done(text,error);
      await pick();
    };
    const review=async()=>{
      await button("reviewAttachment",ids.attachment).click();
      check(panel.open&&panel.attrs["aria-label"]===t("reviewAttachment"),"attachment review opened");
      return panel.querySelector("textarea");
    };
    const range=(area,start,end)=>{
      area.setSelectionRange(start,end);
      area.dispatchEvent({type:"select"});
    };
    const read=area=>area.value.slice(area.selectionStart,area.selectionEnd);
    const use=async(area,text)=>{
      const value=normalized(text),start=area.value.indexOf(value);
      check(start>=0,"selection exists");
      range(area,start,start+value.length);
      await button("useSelection").click();
      check(!panel.open&&area.value===""&&!panel.children.length,"preview released after acceptance");
    };
    const remove=()=>button("removeAttachment",ids.attachment).click();
    const clean=()=>{
      const {state,index,preferences}=api.scope();
      const transfer=ctx.VeyTransferUI.projection({thread:state,prefs:preferences,labels:api.lexicon.attachment,notes:[]});
      check(!JSON.stringify([requests,transport,store,state,index,api.markdown(state),
        api.visibleTurns(state.messages),transfer]).includes("OMIT50_"),"no excluded text in a host call, packet or record");
    };
    return {...app,pick,attach,review,read,range,use,remove,clean};
  };
  {
    const app=make(),{api,panel,ids,t,button,requests,transport,store,attach,review,read,use,decide}=app;
    const body="👩‍💼 夏季记录\r\n"+"行程记录\r\n".repeat(310)+"A-037\r\n修订后仅预约团体。\r\n"+
      "Other\n".repeat(460)+"A-037\r\n停止开放。";
    ids.draft.value="A-037";
    await attach(before+body+"\r\nOMIT50_END");
    await use(await review(),body);
    const area=await review(),initial=read(area);
    check(panel.textContent.includes(t("fileSuggestionScope")),"the suggestion is scoped to the current excerpt");
    await button("findFromQuestion").click();
    const hits=requests.filter(x=>x.op==="attachment.locate");
    check(hits.length===1&&hits[0].query==="A-037"&&hits[0].text===normalized(body)&&
      !JSON.stringify(hits).includes("OMIT50"),"local range search only uses what is attached");
    const first=read(area);
    check(first.includes("修订后")&&first!==initial&&panel.textContent.includes(t("suggestedPassage")),
      "the first suggested range is correctly based in the original");
    await button("fileNext").click();
    check(read(area).includes("停止开放")&&area.selectionEnd<=normalized(before+body).length,"second suggestion is in bounds");
    await button("filePrevious").click();
    check(read(area)===first&&!transport.length&&!Object.keys(store).length,"cycling makes no request or write");
    api.closePanel();
    check(read(await review())===initial,"closing without explicit confirmation never edits an attachment");
    await button("findFromQuestion").click();
    await button("useSelection").click();
    check(ids.draft.value==="A-037"&&!transport.length,"the user still controls sending");
    const send=api.sendMessage();await decide();await send;
    const sent=transport[0].sent.messages.at(-1).content;
    check(sent.includes("A-037\r\n修订后")&&!sent.includes("停止开放")&&!sent.includes("OMIT50"),
      "only the accepted range crosses the model boundary with original line endings");
  }
  {
    const {api,panel,ids,t,button,bridge,requests,attach,review,read,range}=make();
    await attach("👩‍🔬A\r\nNext e\u0301.");
    ids.draft.value="  ";
    await review();
    check(!panel.querySelector(".file-locate"),"no extra control in a file-only draft");
    api.closePanel();
    ids.draft.value="田".repeat(342);
    await review();await button("findFromQuestion").click();
    check(!requests.some(q=>q.op==="attachment.locate")&&panel.textContent.includes(t("fileShorterQuery")),
      "a long multi-byte question cannot be silently clipped");
    api.closePanel();
    ids.draft.value="Next";
    bridge["context.preview"]=(_q,finish)=>finish(null,"context");
    const error=await api.sendMessage().then(()=>null,e=>e);
    check(error?.error==="context"&&error.reviewDraftFile&&!panel.open&&ids.draft.value==="Next"&&
      !ids.attachment.hidden,"an over-budget file offers manual recovery without automatic lookup");
    delete bridge["context.preview"];
    const area=await review(),locate=button("findFromQuestion");
    let done;
    bridge["attachment.locate"]=(_q,finish)=>{done=finish;};
    const start=async()=>{
      const op=locate.click();await tick();
      check(locate.disabled&&done,"local lookup has a bounded in-flight action");
      return {op};
    };
    let {op}=await start();
    range(area,6,10);done([{start:0,end:5}]);await op;
    check(read(area)==="\nNex","manual selection wins a late response");
    ({op}=await start());ids.draft.value="Changed";done([{start:0,end:5}]);await op;
    check(read(area)==="\nNex","changed draft ignores late locations");
    ids.draft.value="Next";
    ({op}=await start());done([{start:1,end:14,matchStart:7,matchEnd:11}]);await op;
    check(read(area)==="A\nNext e\u0301","graphemes stay intact after trimming");
    const kept=read(area);
    const search=panel.querySelector("input");
    search.value="Next";search.dispatchEvent({type:"input"});await button("fileNext").click();
    check(read(area)==="Next"&&kept!==read(area),"exact search still works after suggestions");
    for(const bad of [null,[],[{start:0,end:11,matchStart:5,matchEnd:12}],
                      [{start:0,end:11,matchStart:7,matchEnd:6}],[{start:-1,end:3}],[{start:1,end:99}],[{start:0,end:10},{start:7,end:9}],
                      [{start:2,end:4}],[{start:1.5,end:10}],[{start:0,end:2},{start:2,end:3},{start:3,end:4},{start:4,end:5}]]) {
      ({op}=await start());done(bad);await op;
      check(read(area)==="Next"&&panel.textContent.includes(t("noSuggestedPassage")),"invalid or unusable suggestions keep the range");
    }
    ({op}=await start());api.closePanel();const next=await review();
    done([{start:0,end:5}]);await op;
    check(!read(next)&&!area.value,"closed sheet cannot take selection from a newer one");
    api.closePanel();
  }
  {
    const app=make(),{api,ids,t,attach,review,panel,button,decide,range,read,use,clean,requests,store,transport}=app;
    await attach();
    check(!ids.attachment.hidden&&ids.draft.value===question&&!ids.attachment.textContent.includes("OMIT50_"),
      "adding text keeps the draft and reveals no file contents in the tag");
    const first=await review(),find=panel.querySelector("input");
    check(first.readOnly&&first.value===normalized(source)&&!panel.querySelector("img")&&
      !panel.textContent.includes("OMIT50_")&&find.attrs["aria-label"]===t("findAttachment"),"read-only plain text");
    await api.sendMessage();
    check(!requests.some(q=>q.op==="context.preview"),"preview cannot send");
    check(button("useSelection").disabled,"empty selection");
    find.value="[old*]";find.dispatchEvent({type:"input"});
    await button("fileNext").click();check(read(first)==="[old*]","literal query");
    await button("fileNext").click();check(read(first)==="[OLD*]","case-insensitive forward");
    await button("filePrevious").click();check(read(first)==="[old*]","backward");
    find.value="not-in-file";find.dispatchEvent({type:"input"});
    await button("filePrevious").click();check(panel.textContent.includes(t("none"))&&button("useSelection").disabled,
      "no match clears stale selection");
    const start=first.value.indexOf("👩"),accent=first.value.indexOf("e\u0301");
    for(const [from,to] of [[start,start+1],[start,start+2],[accent,accent+1],[accent+1,accent+2]]) {
      range(first,from,to);await button("useSelection").click();
      check(panel.open&&panel.textContent.includes(t("fileWholeCharacter")),"never split a grapheme");
    }
    await use(first,"OMIT50_OLD");
    const second=await review();
    check(read(second)==="OMIT50_OLD"&&second.value===normalized(source),"reopen the current range inside the original");
    await button("restoreFullText").click();
    check(ids.attachment.textContent.includes(t("attachment"))&&!ids.attachment.textContent.includes(t("attachmentExcerpt")),
      "restore the entire unsent attachment");
    await use(await review(),"OMIT50_OLD");
    await use(await review(),chosen);
    check(ids.attachment.textContent.includes(t("attachmentExcerpt"))&&ids.draft.value===question,
      "a second range replaces the first in the same file");
    await button("chatTools",ids.actions).click();api.closePanel();
    check(read(await review())===normalized(chosen),"tool settings cannot restore full text");
    api.closePanel();
    const decline=api.sendMessage();await decide("cancel",dialog=>{
      check(dialog.textContent.includes(t("attachmentExcerpt"))&&!dialog.textContent.includes("KEEP50"),"scope discloses excerpt");
    });await decline;
    check(!transport.length&&!store["thread-current"]&&ids.draft.value===question&&read(await review())===normalized(chosen),
      "declined send keeps the exact excerpt without dispatch");
    api.closePanel();clean();
    const send=api.sendMessage();await decide();await send;
    const q=requests.find(x=>x.op==="chat"),user=store["thread-current"].messages[0];
    check(q.serviceId==="local"&&q.toolQuery===question&&q.disabledChatTools.includes("calculate")&&
      !transport[0].sent.tools?.some(tool=>tool.function.name==="calculate")&&
      q.messages.at(-1).content.endsWith(chosen),"file text stays out of tool controls and preserves original line endings");
    check(transport.length===1&&JSON.stringify(transport[0].sent).includes("KEEP50")&&
      user.hasAttachment&&user.text.slice(user.fileAt)===chosen&&user.text.slice(0,user.typedEnd)===question&&
      ids.attachment.hidden,"provider serialization and typed boundary");
    await api.shareVisible(api.scope().state,"export");
    check(requests.some(q=>q.op==="export"&&q.text.includes(chosen)),"export receives only sent text");
    clean();
    await api.branch(0,true);
    const edited=await review();
    check(edited.value===normalized(chosen)&&!panel.textContent.includes(t("restoreFullText"))&&ids.draft.value===question,
      "edit sees only the submitted excerpt");
    api.closePanel();
    const resend=api.sendMessage();await decide();await resend;
    const retry=api.branch(0,true,true);await decide();await retry;
    check(transport.length===3&&transport.every(x=>JSON.stringify(x.sent).includes("KEEP50")),"explicit retry keeps excerpt");
    clean();await api.freshChat();
    check(ids.attachment.hidden&&!ids.draft.value,"no carry into a new chat");
    clean();
  }
  {
    const app=make(),{api,panel,ids,t,button,bridge,ctx,attach,pick,review,read,use,remove,clean,requests}=app;
    await attach();await use(await review(),chosen);
    const old=await review(),staleRestore=button("restoreFullText"),staleUse=button("useSelection");
    app.confirm.showModal();
    app.events.pagehide();
    check(!panel.open&&!old.value&&app.confirm.open,"background releases the preview without deciding a tool prompt");
    app.confirm.close();
    for(const [text,error] of [[null],[null,"file"],[ctx.VeyTransfer.protectedPart+"..blocked"],["x".repeat(262145)]]) {
      await attach(text,error);
      const kept=await review();
      check(kept.value===normalized(source)&&read(kept)===normalized(chosen),"failed or cancelled picker keeps only approved range");
      api.closePanel();
    }
    const pending=[];
    bridge.open=(_q,done)=>pending.push(done);
    const prior=pick();await tick();const later=pick();await tick();
    await api.sendMessage();
    check(!requests.some(q=>q.op==="context.preview"),"cannot send mid-replacement");
    pending[1](null);await later;pending[0]("OMIT50_STALE");await prior;
    check(read(await review())===normalized(chosen),"cancelled latest picker retires a late earlier result");
    api.closePanel();
    const delayed=pick();await tick();await remove();pending[2](source);await delayed;
    await staleRestore.click();await staleUse.click();
    check(ids.attachment.hidden&&ids.draft.value===question,"neither a stale panel nor a delayed picker undoes removal");
    await attach();await use(await review(),chosen);
    await attach("Replacement");
    const replacement=await review();
    await staleRestore.click();
    check(replacement.value==="Replacement"&&!panel.textContent.includes(t("restoreFullText")),"new file cannot recover an old source");
    api.closePanel();await remove();
    ids.draft.value="";
    bridge.open=(_q,done)=>pending.push(done);
    const late=pick();await tick();await api.freshChat();pending[3](source);await late;
    check(ids.attachment.hidden&&api.scope().state.id!=="current","a picker is scoped to one chat");
    clean();
  }
  if(lang!==0)return;
  {
    const {api,bridge,ids,button,attach,use,review,remove,requests,clean}=make();
    api.service().images=true;
    bridge.image=(_q,done)=>done({token:"image",width:2,height:2,bytes:20,preview:""});
    bridge["image.clear"]=(_q,done)=>done(true);
    await api.attachImage();
    await attach();await use(await review(),chosen);
    await remove();
    check(ids.attachment.querySelector(".photo-receipt")&&!requests.some(q=>q.op==="image.clear"),
      "removing text leaves the photo alone");
    await attach();await use(await review(),chosen);
    await button("discardImage",ids.attachment).click();
    check(ids.attachment.querySelector(".text-attachment")&&requests.filter(q=>q.op==="image.clear").length===1,
      "removing a photo leaves the excerpt alone");
    clean();
  }
  {
    const {api,ctx,ids,t}=make();
    const owner=api.scope().state,mark=ctx.VeyTransfer.protectedPart+"..";
    const prefix=t("attachment")+"\n\n";
    owner.messages.push({role:"user",text:prefix+"Plain\n"+mark+"protected",
      hasAttachment:true,fileAt:prefix.length,typedEnd:0});
    await api.branch(0,true);
    check(api.scope().state===owner&&ids.toast.textContent===t("transferWrongPicker")&&
      ids.draft.value===question&&ids.attachment.hidden,"an old transfer cannot be opened as ordinary text");
  }
  {
    const {ctx,attach,use,review,button,range,panel,read}=make();
    require("node:vm").runInContext("Intl.Segmenter=undefined",ctx);
    const flag="🇯🇵";
    await attach("Other "+flag+" end");
    const area=await review();
    range(area,6,8);await button("useSelection").click();
    check(panel.open,"a legacy WebView cannot split a flag");
    await use(area,flag);
    check(read(await review())===flag,"a legacy WebView can still select the full flag");
  }
  {
    const app=make(),{api,ids,attach,review,use,decide,clean,requests,transport}=app;
    const huge="x".repeat(262144-Buffer.byteLength(source))+source;
    await attach(huge);const area=await review();
    check(area.value===normalized(huge),"entire 256 KiB fixture available");
    await use(area,chosen);ids.draft.value="";
    const send=api.sendMessage();await decide();await send;
    check(requests.find(q=>q.op==="chat").toolQuery===app.t("attachment")&&JSON.stringify(transport[0].sent).length<16384,
      "attachment-only send keeps large unselected source off the bridge");
    clean();
  }
  {
    const app=make({temporary:true});
    await app.attach();await app.use(await app.review(),chosen);
    const send=app.api.sendMessage();await app.decide();await send;
    check(!app.requests.some(q=>q.op==="write")&&app.requests.find(q=>q.op==="chat").temporary,"temporary remains unsaved");
    app.clean();
  }
  if(research) {
    const app=make();
    research.wirePlanner(app);await research.choose(app);
    await app.attach();await app.use(await app.review(),chosen);
    const send=app.api.sendMessage();await research.decision(app);await send;
    check(app.transport.length===4&&app.requests.some(q=>q.op==="research"),"research preflight, workers and synthesis");
    app.clean();
  }
  if(platform==="android") {
    const app=make({offlineDemo:true,localOnly:true}),summary={kind:"file",characters:25};
    app.bridge["demo.preview"]=(_q,done)=>done(summary);
    app.bridge["demo.chat"]=(_q,done)=>done({text:"Local reply",summary});
    await app.attach();await app.use(await app.review(),chosen);
    const send=app.api.sendMessage();await app.decide("demoRun");await send;
    const demo=app.requests.filter(q=>q.op.startsWith("demo."));
    check(demo.length===2&&demo.every(q=>q.file===chosen)&&!app.transport.length&&
      !app.requests.some(q=>q.op==="context.preview"||q.op==="chat"),"demo stays local");
    app.clean();
  }
};
