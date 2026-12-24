// SPDX-License-Identifier: MIT
"use strict";
const assert=require("node:assert/strict");
const {setup}=require("../../shared/tests/context.cjs");

async function checks(lang) {
  for(const host of ["android","windows"]) {
    const {ids,panel,t}=setup(host,lang);
    await ids.footnote.querySelector(".destination").click();
    assert.equal(panel.textContent.includes(t("contentCheck")),host==="android");
  }
  const app=setup("android",lang);
  app.ids.draft.value="Draft preserved";
  app.bridge["context.preview"]=(_,reply)=>reply(null,"restricted_request");
  await assert.rejects(app.api.sendMessage(),e=>app.api.reason(e)===app.t("restrictedRequest"));
  assert.equal(app.ids.draft.value,"Draft preserved");
  assert(!app.requests.some(q=>q.op==="chat"||q.op==="write"));
  for(const code of ["restricted_reply","model_refused","output_limit"]) {
    const {api,ids,t,store,bridge,decide}=setup("android",lang);
    bridge.chat=(_,reply,emit)=>{
      emit("delta","PARTIAL-MARKER");
      reply(null,code);
    };
    ids.draft.value="Local fixture";
    const turn=api.sendMessage();
    await decide();
    await turn;
    const state=api.scope().state,answer=state.messages.at(-1);
    assert.equal(answer.failure.error,code);
    assert.equal(answer.text,code==="output_limit"?"PARTIAL-MARKER":"");
    assert.equal(ids.output.textContent,"");
    assert.equal(api.visibleTurns(state.messages).length,0);
    if(code==="restricted_reply")assert(api.turn(answer,1).textContent.includes(t("restrictedReply")));
    if(code!=="output_limit")assert(!(JSON.stringify(store)+api.markdown(state)).includes("PARTIAL-MARKER"));
  }
}
(async()=>{
  for(let lang=0;lang<3;lang++)await checks(lang);
  console.log("Local safety notice, draft, refusal, partial text, export and history checks passed.");
})().catch(e=>{console.error(e);process.exitCode=1;});
