// SPDX-License-Identifier: MIT
// Run the actual UI against local DOM and message-port doubles. No browser or network.
"use strict";
const assert=require("node:assert/strict");
const {setup}=require("../../shared/tests/context.cjs");
const tick=()=>new Promise(resolve=>setImmediate(resolve));

async function check(host,lang,thread) {
  const user={role:"user",text:"PrivateQuestion",photo:{width:42,height:37}};
  const reply={role:"assistant",text:"PrivateAnswer https://private.invalid",model:"PrivateModel",
    info:{usage:{inputTokens:7}},id:"PrivateId"};
  const {api,bridge,requests,button,t,confirm,panel,decide,ids}=setup(host,lang,
    {thread:{...thread,messages:[user,reply]},prefs:{instructions:"PrivateInstructions"}});
  const hasReport=root=>root.walk().some(e=>e.kind==="button"&&
    (e.attrs["aria-label"]===t("reportAI")||e.textContent===t("reportAI")));
  const row=api.turn(reply,1);
  assert(!hasReport(api.turn(user,0))&&!hasReport(api.turn({role:"assistant",text:""},1)));
  api.settings();
  assert.equal(hasReport(row),host==="android");
  assert.equal(hasReport(panel),host==="android");
  assert(!requests.some(r=>r.op==="reportAI"));
  if(host!=="android")return;
  const start=requests.length;
  const inspect=dialog=>{
    assert.equal(dialog.attrs["aria-label"],t("reportAI"));
    for(const key of ["reportRecipient","reportPrivacy","reportNetwork"])
      assert(dialog.textContent.includes(t(key))&&t(key)!==key);
    assert(!dialog.textContent.includes("Private"));
    assert.equal(requests.length,start);
  };
  const cancel=button("reportAI").click();
  await decide("cancel",inspect);await cancel;
  assert(panel.open&&!confirm.open);
  const back=button("reportAI").click();
  await tick();inspect(confirm);api.back();await back;
  assert(panel.open&&!confirm.open&&requests.length===start);
  bridge.reportAI=(_q,done)=>done(true);
  const open=button("reportAI").click();
  await decide("openReport",inspect);await open;
  assert(panel.open&&!confirm.open);
  api.closePanel();
  bridge.reportAI=(_q,done)=>done(null,"reportUnavailable");
  const failure=button("reportAI",row).click();
  await decide("openReport");await tick();
  const inspectFailure=()=>{
    assert.equal(confirm.attrs["aria-label"],t("reportUnavailable"));
    for(const key of ["reportConnection","reportDelivery","reportNetwork","reportMailNote"])
      assert(confirm.textContent.includes(t(key))&&t(key)!==key);
    assert(!confirm.textContent.includes("Private"));
    assert(confirm.textContent.includes("wxshyys@gmail.com"));
  };
  inspectFailure();
  assert.equal(requests.length,start+2);
  await button("copySupport",confirm).click();
  assert.deepEqual(Object.keys(requests.at(-1)).sort(),["id","op","text"]);
  assert.equal(requests.at(-1).op,"copy");
  assert.equal(requests.at(-1).text,"wxshyys@gmail.com");
  assert.equal(ids.toast.textContent,t("copied"));
  await decide("close",inspectFailure);await failure;
  assert.equal(requests.length,start+3);
  const restart=button("reportAI",row).click();
  await decide("openReport");await tick();inspectFailure();
  assert.equal(requests.length,start+4);
  bridge.reportAI=(_q,done)=>done(true);
  await decide("newReport");await restart;
  assert(!confirm.open);
  const sent=requests.slice(start).filter(r=>r.op!=="copy");
  assert.equal(sent.length,4);
  for(const request of sent) {
    assert.deepEqual(Object.keys(request).sort(),["id","locale","op"]);
    assert.equal(request.op,"reportAI");
    assert.equal(request.locale,["en","zh","ja"][lang]);
    assert(!JSON.stringify(request).includes("Private"));
  }
}

(async()=>{
  for(const platform of ["android","windows"])for(let lang=0;lang<3;lang++)
    for(const thread of [{},{temporary:true},{localOnly:true}])await check(platform,lang,thread);
  console.log("Report controls passed across 2 hosts, 3 languages and 3 chat modes.");
})().catch(e=>{console.error(e);process.exitCode=1;});
