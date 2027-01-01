// SPDX-License-Identifier: MIT
// Send one reviewed correction with a text template. Exercise the real
// protected native records through the existing offline approval fixture.
"use strict";
const assert=require("node:assert/strict"),vm=require("node:vm");
module.exports=async function reviewFile(launch,platform,lang) {
  const source={id:"venue",text:"Market venue near the fountain.",updated:13,enabled:true,pinned:true};
  const label="FY2026",sample="Ref: "+label+". Catchy title and a short line.";
  const competitor={id:"schedule",text:label+" rehearsal schedule.",enabled:true,updated:31};
  const plain="Market venue by the stairs. <b>Important</b>";
  const question="Which market venue? 🚉";
  const records=async mode=>{
    const original=mode==="expiry"?{...source,expiresAt:Date.now()+120000}:source;
    const notebook=mode==="compete"?[original,competitor]:[original];
    const change=mode==="budget"?plain+" Longer instructions.".repeat(130):plain;
    const host=await launch(platform,{"data-prefs":{notes:true,confirmEvery:mode==="strict",
      olderEvidence:false,budget:mode==="budget"?1024:24576},"data-memory":notebook},true,lang);
    try {
      await host.choose();
      await host.turn(question);
      const {api,ids,button,bridge,confirm,panel,t,requests,ctx}=host.app;
      const thread=api.scope().state;
      assert.equal(thread.messages.at(-1).initialContext.notes[0].id,source.id);
      await api.contextButton(thread.messages.at(-1)).click();
      await button("correctNoteHere").click();
      panel.querySelector("textarea").value=change;
      await panel.querySelector("form").events.submit({preventDefault(){}});
      api.closePanel();
      const current=api.eligibleNotes().find(n=>n.text===change);
      assert(current&&!current.pinned&&current.scope===thread.id);
      const file=async()=>{
        ids.draft.value=question;
        bridge.open=(_q,reply)=>reply(sample);
        await button("more",ids.actions).click();await button("attach").click();
        assert(!ids.attachment.hidden);
      };
      const start=async()=>{
        const previous=confirm.showModal;
        let indicate;
        const shown=new Promise(resolve=>{indicate=resolve;});
        confirm.showModal=function(){previous.call(this);indicate(true);};
        const task=api.sendMessage().then(()=>null,error=>error.error||"error");
        assert(await Promise.race([shown,task.then(()=>false)]));
        confirm.showModal=previous;
        const card=confirm.querySelector(".file-correction"),toggle=card?.querySelector("input");
        assert(card&&toggle&&!toggle.checked&&card.textContent.includes(t("includeFileCorrection")));
        assert(confirm.textContent.includes(t("lookupDisclosure"))&&card.textContent.includes(t("lookupCorrectionOff")));
        const view=card.querySelector("details");
        assert(!view.open&&!view.textContent.includes(change));
        view.open=true;view.events.toggle();
        assert(view.textContent.includes(change)&&!view.textContent.includes(original.text)&&!view.querySelector("b"));
        assert.equal(view.textContent.includes(competitor.text),mode==="compete");
        return {task,view,select:()=>{
          toggle.checked=true;toggle.events.change();
          assert(!card.textContent.includes(t("lookupCorrectionOff"))&&card.textContent.includes(t("includeFileCorrectionNote")));
        }};
      };
      const calls=async()=>(await host.run("fixture.trace")).length;
      const handoffs=()=>requests.filter(x=>x.op==="chat");
      await file();
      if(mode==="ordinary") {
        const cancel=await start();cancel.select();
        await button("cancel",confirm).click();assert.equal(await cancel.task,null);
        assert.equal(await calls(),1);assert.equal(ids.draft.value,question);assert(!ids.attachment.hidden);
        assert(!cancel.view.textContent.includes(change));
      }
      const step=await start();
      if(mode!=="withdraw-off")step.select();
      if(mode==="withdraw-off"||mode==="withdraw-on")
        await host.run("write",{record:"prefs",value:{...api.scope().preferences,notes:false}});
      if(mode==="failure") {
        const preview=bridge["context.preview"];
        bridge["context.preview"]=(q,reply)=>q.replyCorrection?reply(null,"vault"):preview(q,reply);
      }
      if(mode==="disable")await api.saveNotes([{...source,enabled:false,updated:14}]);
      if(mode==="expire-source")await host.run("write",{record:"memory",value:[{...source,expiresAt:1}]});
      if(mode==="recipient")api.scope().config.revision++;
      if(mode==="private")thread.privateMode=true;
      if(mode==="expiry")vm.runInContext("Date.now=()=>9100000000000",ctx);
      if(mode==="background"){host.app.document.hidden=true;host.app.events.visibilitychange();}
      else await button("send",confirm).click();
      const problem=await step.task;
      assert(!step.view.textContent.includes(change)&&!confirm.open);
      if(!["ordinary","strict","compete"].includes(mode)) {
        if(mode==="budget")assert.equal(problem,"correction_fit");
        else if(mode.startsWith("withdraw-"))assert.equal(problem,"memory_revoked");
        else if(mode!=="background")assert(problem,mode);
        assert.equal(await calls(),1,mode);
        assert.equal(handoffs().length,1);
        assert.equal(ids.draft.value,question);assert(!ids.attachment.hidden);
        if(["failure","budget"].includes(mode)){
          const retry=await start();
          await button("send",confirm).click();assert.equal(await retry.task,null);
          assert(!handoffs().at(-1).replyCorrection);
          assert.equal(thread.messages.at(-1).info.memoryCount,0);
        }
        return;
      }
      assert.equal(problem,null);
      const request=handoffs().at(-1);
      assert(request.replyCorrection&&request.approvedContext.correctionIncluded&&!request.automaticNotes);
      assert(request.noteLookup&&request.lookupConsent==="reviewed");
      assert(!requests.some(q=>q.op==="context.preview"&&q.lookupConsent));
      assert(!request.publicReads&&!request.memories.find(n=>n.id===current.id).pinned);
      assert.equal(await calls(),2);
      const last=thread.messages.at(-1),refs=last.initialContext.notes;
      assert.equal(refs.length,mode==="compete"?2:1);
      assert(refs.some(n=>n.id===current.id));
      if(mode==="compete")assert(refs.some(n=>n.id===competitor.id));
      assert.deepEqual(await host.run("read",{record:"memory"}),notebook);
      const saved=await host.run("read",{record:"thread-"+thread.id});
      const selection=ctx.VeyTransferUI.projection({thread,notes:api.scope().notes,
        prefs:api.scope().preferences,labels:api.lexicon.attachment});
      const normal=JSON.stringify([thread,saved,selection,api.markdown(thread),request.messages,api.scope().preferences]);
      for(const field of [change,"replyCorrection","correctionIncluded","noteSlots"])assert(!normal.includes(field));
      if(mode!=="compete") {
        await file();
        const another=await start(); // prior reference now names the local correction
        await button("send",confirm).click();assert.equal(await another.task,null);
        assert.equal(thread.messages.at(-1).info.memoryCount,0);
        assert(!handoffs().at(-1).replyCorrection&&await calls()===3);
      }
    } finally {await host.close();}
  };
  for(const mode of ["ordinary","strict","compete","budget","failure","disable","expire-source","recipient","private","expiry","background",
                      "withdraw-off","withdraw-on"])
    await records(mode);
};
