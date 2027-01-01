// SPDX-License-Identifier: MIT
// Import and export are explicit, independent operations. No model or connector is called.
(() => {
"use strict";
const codec=globalThis.VeyTransfer;
const bytes=value=>new TextEncoder().encode(JSON.stringify(value)).length;
const reject=error=>{throw {error};};
function allowedNote(n,now=Date.now()) {
  if(!n || typeof n.text!=="string" || !n.text.trim() || n.restricted || n.private || n.temporary ||
     n.privateMode || n.scope || n.deleted || n.disabled || n.expired ||
     (n.enabled!==undefined && n.enabled!==true))return false;
  if(n.expiresAt!=null) {
    const end=typeof n.expiresAt==="number"?n.expiresAt:Date.parse(n.expiresAt);
    if(!Number.isFinite(end)||end<=now)return false;
  }
  return true;
}
function attachment(m,labels) {
  if(m.hasAttachment||m.attachment||m.filename||m.file||m.photo||m.media||m.imageLocal||
     m.attachmentExcerpt||m.contentType||m.image||m.attachments?.length)return true;
  if(typeof m.text!=="string")return false;
  // Older clients appended the selected file to the user text under a localized label.
  const text=m.text.replace(/\r\n/g,"\n");
  return labels.some(label=>text.startsWith(label+"\n\n")||text.includes("\n\n"+label+"\n\n"));
}
function visibleChat(thread,labels) {
  if(!thread || thread.localOnly || thread.offlineDemo || thread.temporary || thread.privateMode || thread.private || !Array.isArray(thread.messages))
    return null;
  const messages=[];
  const hidden=m=>!m || m.failure || m.partial || m.incomplete || m.pending || m.streaming ||
    m.exclude_from_recall || m.complete===false ||
    m.privateMode || m.temporary || m.private || m.deleted || m.calls || m.tool_calls || m.tool_call_id;
  let omitReply=false,firstUser=true,keepTitle=true;
  for(const [i,m] of thread.messages.entries()) {
    if(!m)continue;
    if(m.role==="user") {
      const next=thread.messages[i+1];
      omitReply=!!(hidden(m)||attachment(m,labels)||
        (next?.role==="assistant"&&hidden(next)));
      // Automatic titles can contain an excerpt from an excluded first turn.
      if(firstUser&&(omitReply||typeof m.text!=="string"||!m.text.trim()))keepTitle=false;
      firstUser=false;
    }
    if(omitReply||hidden(m)||attachment(m,labels)||!["user","assistant"].includes(m.role)||
       typeof m.text!=="string"||!m.text.trim())continue;
    messages.push({role:m.role,text:m.text});
  }
  if(!messages.some(m=>m.role==="user"))return null;
  return {title:keepTitle&&typeof thread.title==="string"?thread.title:"",messages};
}

function projection(local) {
  const result={version:1,notes:[]},excluded=new Set();
  const {thread,notes,prefs,labels}=local;
  const chat=visibleChat(thread,labels);
  if(chat) {
    try {
      result.chat=codec.validate({version:1,notes:[],chat}).chat;
      if(thread.messages.length!==chat.messages.length)excluded.add("transferOmitted");
      if(thread.messages.some(m=>m?.initialContext?.notes?.length||m?.info?.memories?.length||m?.info?.lookupNotes||m?.lookupContext||m?.info?.recovered))
        excluded.add("visibleQuotes");
    } catch(e) {excluded.add(e.error||"transferInvalid");}
  } else excluded.add(thread?.localOnly||thread?.offlineDemo?"localTransfer":thread?.temporary||thread?.privateMode?"transferPrivate":"transferNoChat");
  for(const n of notes) {
    if(!allowedNote(n)) {excluded.add("transferSkippedNotes");continue;}
    try {
      const record={title:n.title??"",text:n.text};
      result.notes.push(codec.validate({version:1,notes:[record]}).notes[0]);
    } catch(e) {excluded.add(e.error||"transferInvalid");}
  }
  const {theme,glass,size}=prefs;
  try {result.appearance=codec.validate({version:1,notes:[],appearance:{theme,glass,size}}).appearance;}
  catch {excluded.add("transferInvalid");}
  return {profile:result,excluded:[...excluded]};
}

// Execute inside the app's existing serialized write queue. The native hosts
// atomically replace each protected record. Restore previously written records
// on a reported failure, and publish the index only after everything else.
async function writeCopies(selected,host) {
  const value=codec.validate(selected);
  if(bytes(value)>codec.plainLimit)reject("transferLarge");
  const {rpc,uuid,title}=host;
  const load=record=>rpc("read",{record});
  const write=(record,value)=>rpc("write",{record,value});
  const backup=[],changes=[],ids=new Set();
  const now=Date.now();
  const fresh=()=>{
    for(let i=0;i<8;i++) {
      const id=uuid();
      if(!ids.has(id)){ids.add(id);return id;}
    }
    reject("transferConflict");
  };
  let nextIndex, nextNotes, nextPrefs;
  const originalIndex=value.chat ? await load("index"):null;
  const originalMemory=value.notes.length ? await load("memory"):null;
  const originalPrefs=value.appearance ? await load("prefs"):null;
  if(originalIndex!=null && (!Array.isArray(originalIndex.items)||
      originalIndex.items.some(n=>!n||typeof n.id!=="string")))reject("vault");
  if(originalMemory!=null && (!Array.isArray(originalMemory)||
      originalMemory.some(n=>!n||typeof n.id!=="string")))reject("vault");
  if(originalPrefs!=null && (typeof originalPrefs!=="object"||Array.isArray(originalPrefs)))reject("vault");
  for(const n of (originalIndex?.items||[]))ids.add(n.id);
  for(const n of (originalMemory||[]))ids.add(n.id);
  if(value.notes.length) {
    if(value.notes.length+(originalMemory?.length||0)>512)reject("transferNoteLimit");
    const imported=value.notes.map((n,offset)=>({id:fresh(),title:n.title,text:n.text,enabled:false,updated:now+offset}));
    nextNotes=[...imported,...(originalMemory||[])];
  }
  if(value.chat) {
    const messageList=value.chat.messages.map((m,offset)=>({
      id:fresh(),role:m.role,text:m.text,time:now+offset,importedHistory:true
    }));
    const chatID=fresh();
    const record="thread-"+chatID;
    if((await load(record))!=null)reject("transferConflict");
    const caption=value.chat.title.trim() || title(messageList.find(m=>m.role==="user").text);
    const newThread={id:chatID,title:caption,created:now,temporary:false,messages:messageList};
    const preview=messageList.slice(-4).map(m=>[...m.text.slice(0,500)].slice(0,250).join("")).join(" ");
    const entry={id:chatID,title:caption,updated:now,pinned:false,preview:[...preview].slice(0,800).join("")};
    nextIndex={last:"",...(originalIndex||{}),items:[entry,...(originalIndex?.items||[])]};
    changes.push([record,newThread,null]);
  }
  if(nextNotes)changes.push(["memory",nextNotes,originalMemory]);
  if(value.appearance) {
    const {theme,glass,size}=value.appearance;
    nextPrefs={...(originalPrefs||{}),theme,glass,size};
    changes.push(["prefs",nextPrefs,originalPrefs]);
  }
  if(nextIndex)changes.push(["index",nextIndex,originalIndex]);
  if(changes.some(([,data])=>bytes(data)>10*1024*1024))reject("transferRecordLimit");
  try {
    for(const [name,updated,old] of changes) {
      await write(name,updated);
      backup.push([name,old]);
    }
  } catch(e) {
    let failed=false;
    for(const [name,old] of backup.reverse()) {
      try {if(old==null)await rpc("erase",{record:name});else await write(name,old);}
      catch {failed=true;}
    }
    if(failed)reject("transferRecovery");
    throw e;
  }
  // Return only the records that changed. Never switch chats or send an imported draft.
  return {index:nextIndex,notes:nextNotes,appearance:value.appearance};
}

function create(host) {
  const {dom,t,page,group,item,action,input,field,muted,heading,ask,rpc,closePanel,notify}=host;
  let epoch=0,onExit=null,secretVisible=false,secure=false,writing=false,confirming=false;
  function leave(nextKind="") {
    epoch++;
    if(onExit)onExit();
    onExit=null;secretVisible=false;
    const next=nextKind==="transfer"||nextKind==="note-context"||nextKind==="research-context";
    if(secure!==next && host.platform()==="android")
      void rpc("transfer.guard",{privateView:next}).catch(()=>{});
    secure=next;
  }
  function hide() {
    if(secretVisible&&!writing) {
      if(confirming)host.cancelConfirmation();
      closePanel();
    }
  }
  function current(ticket) {return epoch===ticket && host.active();}
  function card(title,body) {return dom("details",{class:"card transfer-preview"},
    dom("summary",{},title),dom("pre",{class:"note",dir:"auto"},body));}
  function home() {
    if(writing||host.busy())reject("busy");
    page(t("transfer"),codec?.supported() ? [
      muted("transferAbout"),
      group(item("download",t("transferExport"),outgoing),item("attach",t("transferImport"),chooseFile)),
      muted("transferLocalFile"),muted("transferKeyNote")
    ]:[muted("transferUnavailable")],host.settings,"transfer");
  }
  function showKey(key) {
    const box=input("","",{readOnly:true,type:"password",class:"transfer-key",autocomplete:"off",
      autocapitalize:"off",dir:"ltr"});
    const button=action(t("transferReveal"),()=>{
      const visible=box.type==="text";
      box.type=visible?"password":"text";
      box.value=visible?"":key;
      button.textContent=t(visible?"transferReveal":"transferConceal");
      if(!visible){box.focus();box.select();}
    },"secondary stretch");
    page(t("transferSaved"),[
      muted("transferKeyOnly"),field(t("transferKey"),box),button,
      muted("transferKeyTimeout"),action(t("done"),closePanel,"primary stretch")
    ],home,"transfer");
    secretVisible=true;
    const timer=setTimeout(hide,120000);
    onExit=()=>{clearTimeout(timer);box.value="";key="";};
  }
  function review(profile,importing,excluded=[]) {
    const choices=[];
    const rows=[muted(importing?"transferImportNote":"transferExportNote")];
    for(const key of excluded)rows.push(muted(key));
    function unchanged() {
      // A note can expire while the preview or confirmation is open.
      const next=projection(host.local());
      if(JSON.stringify(next.profile)===JSON.stringify(profile))return true;
      review(next.profile,false,next.excluded);
      notify(t("transferChanged"));
      return false;
    }
    const submit=action(t(importing?"transferCommit":"transferSave"),async()=>{
      if(writing||host.busy()||submit.disabled)return;
      submit.disabled=true;
      const ticket=epoch;
      const selected={version:1,notes:[]};
      for(const x of choices)if(x.check.checked){
        if(x.kind==="note")selected.notes.push(x.value);
        else selected[x.kind]=x.value;
      }
      try {
        codec.validate(selected);
        const summary=dom("p",{class:"muted"},[
          selected.chat?t("transferChat")+" · "+selected.chat.messages.length:"",
          selected.notes.length?t("transferNotes")+" · "+selected.notes.length:"",
          selected.appearance?t("appearance"):""
        ].filter(Boolean).join(" / "));
        confirming=true;
        let yes=false;
        try {
          yes=await ask(t(importing?"transferAccept":"transferSend"),[summary,
            muted(importing?"transferNoOverwrite":"transferKeepSeparate")],t(importing?"transferCommit":"transferSave"));
        } finally {confirming=false;}
        if(!yes||!current(ticket)||host.busy())return;
        if(importing) {
          writing=true;
          try {await host.commit(selected);} finally {writing=false;}
          if(current(ticket)) {closePanel();notify(t("transferDone"));}
        } else {
          if(!unchanged())return;
          const sealed=await codec.seal(selected);
          try {
            if(!current(ticket)||host.busy()||!unchanged())return;
            await rpc("transfer.save",{text:sealed.compact});
            if(current(ticket))showKey(sealed.key);
          } finally {sealed.key="";sealed.compact="";}
        }
      } finally {if(current(ticket))refresh();}
    },"primary stretch");
    function refresh() {
      submit.disabled=!choices.some(x=>x.check.checked);
      const count=choices.filter(x=>x.kind==="note"&&x.check.checked).length;
      for(const x of choices)if(x.kind==="note")x.check.disabled=!x.check.checked && count>=64;
    }
    function select(kind,value,name,preview) {
      const check=input("","",{type:"checkbox",checked:false,"aria-label":name});
      check.addEventListener("change",refresh);
      choices.push({kind,value,check});
      rows.push(dom("div",{class:"transfer-choice"},
        dom("label",{class:"toggle"},dom("span",{},name),check),preview));
    }
    if(profile.chat) {
      const c=profile.chat;
      select("chat",c,t("transferChat")+" · "+c.messages.length,
        card(c.title||t("newChat"),c.messages.map(m=>(m.role==="user"?t("you"):"Vey")+"\n"+m.text).join("\n\n")));
    }
    if(profile.appearance) {
      const a=profile.appearance;
      select("appearance",a,t("appearance"),dom("p",{class:"muted"},
        [t(a.theme),t("typeSize")+" "+a.size,t("glass")+" "+(a.glass?"✓":"—")].join(" · ")));
    }
    if(profile.notes.length) {
      rows.push(heading("transferNotes"),muted(importing?"transferDisabled":"transferLimit"));
      for(const [i,n] of profile.notes.entries()) {
        const title=n.title||Array.from(n.text).slice(0,54).join("");
        select("note",n,t("note")+" "+(i+1),card(title,n.text));
      }
    }
    refresh();
    page(t(importing?"transferReview":"transferExport"),[...rows,submit],home,"transfer");
    secretVisible=importing;
    onExit=()=>{choices.length=0;profile=null;};
  }
  function outgoing() {
    if(host.busy())reject("busy");
    const {profile,excluded}=projection(host.local());
    review(profile,false,excluded);
  }
  async function chooseFile() {
    if(writing||host.busy())reject("busy");
    const ticket=epoch;
    const compact=await rpc("transfer.open");
    if(!current(ticket))return;
    codec.inspect(compact);
    unlock(compact);
  }
  function unlock(compact) {
    const box=input("","",{type:"password",autocomplete:"off",autocapitalize:"off",dir:"ltr",
      class:"transfer-key",maxLength:256});
    const button=action(t("transferUnlock"),async()=>{
      if(button.disabled||host.busy())return;
      button.disabled=true;
      const ticket=epoch;
      try {
        const pending=codec.open(compact,box.value);
        box.value="";
        const profile=await pending;
        if(current(ticket))review(profile,true);
      } finally {box.value="";button.disabled=false;}
    },"primary stretch");
    box.addEventListener("keydown",e=>{if(e.key==="Enter"&&!e.isComposing){e.preventDefault();button.click();}});
    page(t("transferImport"),[muted("transferPaste"),field(t("transferKey"),box),button],home,"transfer");
    secretVisible=true;
    onExit=()=>{box.value="";compact="";};
    box.focus();
  }
  return Object.freeze({home,leave,hide,get writing(){return writing;}});
}

Object.defineProperty(globalThis,"VeyTransferUI",{value:Object.freeze({create,allowedNote,visibleChat,projection,writeCopies})});
})();
