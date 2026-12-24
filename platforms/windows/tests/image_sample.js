// SPDX-License-Identifier: MIT
// Exercised only in the offline integration executable, never in packaged UI.
(async()=>{
  const post=step=>window.chrome.webview.postMessage(JSON.stringify({op:"sample.check",id:"check",step}));
  const element=selector=>document.querySelector(selector);
  const wait=async test=>{
    const end=performance.now()+7000;
    while(performance.now()<end){
      if(test())return;
      await new Promise(resolve=>setTimeout(resolve,60));
    }
    throw new Error("Test condition failed");
  };
  let stage="startup";
  try {
    await wait(()=>element("#actions .model")&&!element("#actions .model.setup"));
    stage="preview";
    element("#actions button:first-child").click();
    element("#panel .row:first-child").click();
    await wait(()=>element("#attachment .photo-receipt img")?.naturalWidth);
    const input=element("#draft");
    const lang=document.documentElement.lang.slice(0,2);
    input.value={en:"Which colors are at the top and bottom?",zh:"图片上半部分和下半部分分别是什么颜色？",
      ja:"上半分と下半分は何色ですか？"}[lang];
    input.dispatchEvent(new Event("input",{bubbles:true}));
    element("#send").click();
    stage="consent";
    await wait(()=>element("#confirm .photo-receipt img")?.naturalWidth);
    if(!element("#confirm").innerText.includes("demo.invalid"))throw new Error();
    post("consent");
    await wait(()=>window.sampleContinue===1);
    stage="decline";
    element("#confirm .secondary").click();
    await wait(()=>!element("#confirm").open&&!element("#send").disabled);
    if(!element("#attachment img")||!input.value||element(".turn"))throw new Error();
    element("#send").click();
    await wait(()=>element("#confirm .primary"));
    element("#confirm .primary").click();
    stage="image";
    await wait(()=>element(".assistant .prose")&&element(".turn-image"));
    if(element("#attachment img")||element(".failure"))throw new Error();
    post("image");
    await wait(()=>window.sampleContinue===2);
    input.value="Follow up";
    input.dispatchEvent(new Event("input",{bubbles:true}));
    element("#send").click();
    stage="followup";
    await wait(()=>element("#confirm .primary"));
    if(element("#confirm .photo-receipt"))throw new Error();
    element("#confirm .primary").click();
    await wait(()=>element(".assistant:last-child .prose")?.textContent==="OK");
    post("done");
  } catch (_) {post(stage+"-failed");}
})();
