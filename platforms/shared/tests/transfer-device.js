// SPDX-License-Identifier: MIT
// Test-only driver. Runs inside the isolated staging renderer, never in a
// production bundle. Only fixed status labels leave this closure.
(async()=>{
  "use strict";
  const el=s=>document.querySelector(s);
  const all=s=>Array.from(document.querySelectorAll(s));
  const check=ok=>{if(!ok)throw new Error("check");};
  const wait=async predicate=>{
    const end=performance.now()+8500;
    while(performance.now()<end) {
      if(predicate())return;
      await new Promise(resolve=>setTimeout(resolve,55));
    }
    throw new Error("timeout");
  };
  let stage="startup", secret="";
  const mark=name=>{stage=name;globalThis.veyTransferQA=name;};
  const hidden=field=>{
    field.hidden=true;
    field.tabIndex=-1;
    field.setAttribute("aria-hidden","true");
    field.setAttribute("inert","");
    check(field.getClientRects().length===0 && getComputedStyle(field).display==="none");
  };
  const press=s=>{const b=el(s);check(b && !b.disabled);b.click();};
  const dismiss=()=>press("#panel header button:last-child");
  const side=selector=>{
    if(getComputedStyle(el("#sidebar")).display==="none")press("#bar .expand");
    press("#sidebar .side-bottom "+selector);
  };
  const settings=()=>{
    side("button:last-child");
    press("#panel .rows:nth-child(2) button:nth-child(3)");
    check(el("#panel.transfer"));
  };
  const choices=()=>all("#panel .transfer-choice input[type=checkbox]");
  const submit=async yes=>{
    press("#panel .panel-body > button.primary");
    await wait(()=>el("#confirm[open] .button-row"));
    press(yes?"#confirm .primary":"#confirm .secondary");
    await wait(()=>!el("#confirm").open);
  };
  const openTransfer=async()=>{
    settings();
    press("#panel .rows button:nth-child(2)");
    await wait(()=>el("#panel .transfer-key"));
    const field=el("#panel .transfer-key");
    check(!field.value && !field.readOnly && field.type==="password");
    hidden(field);
    field.value=secret;
    press("#panel .panel-body > button.primary");
    await wait(()=>choices().length===3);
    check(!field.value&&field.getClientRects().length===0&&!field.isConnected);
    check(choices().every(x=>!x.checked)&&el("#panel .panel-body > button.primary").disabled);
  };
  try {
    mark("crypto");
    check(globalThis.VeyTransfer?.supported());
    await wait(()=>el("#messages .assistant .prose")&&el("#partial").hidden);
    const original=el("#messages").textContent;
    const initialChats=all("#history .side-row").length;
    const draft=el("#draft");
    draft.value="Keep this unsent";
    draft.dispatchEvent(new Event("input",{bubbles:true}));
    mark("note");
    side("button:first-child");
    check(!el("#panel .card"));
    press("#panel .panel-body > button.primary");
    el("#panel form textarea").value="Harbor 21";
    el("#panel form").requestSubmit();
    await wait(()=>el("#panel .card .note"));
    dismiss();
    mark("preview");
    settings();
    press("#panel .rows button:first-child");
    await wait(()=>choices().length===3);
    check(choices().every(x=>!x.checked));
    for(const box of choices())box.click();
    await submit(false);
    await wait(()=>!el("#panel .panel-body > button.primary").disabled);
    mark("export");
    await submit(true);
    await wait(()=>el("#panel .transfer-key"));
    const field=el("#panel .transfer-key");
    check(field.readOnly && !field.value && field.type==="password");
    // The input is detached from layout before the in-memory test reads it.
    // No clipboard, platform message or screenshot contains a recovery key.
    hidden(field);
    press("#panel .panel-body > button.secondary");
    check(field.getClientRects().length===0 && field.value.length===43);
    secret=field.value;
    window.dispatchEvent(new Event("pagehide"));
    await wait(()=>!el("#panel").open);
    check(!field.isConnected&&!field.value);
    mark("picker");
    press("#actions button:first-child");
    press("#panel .rows button:nth-child(2)");
    const locale=["en","zh","ja"].indexOf(document.documentElement.lang.slice(0,2));
    await wait(()=>el("#toast").textContent===lexicon.transferWrongPicker[locale]);
    check(draft.value==="Keep this unsent"&&el("#attachment").hidden);
    mark("decrypt");
    await openTransfer();
    choices()[0].click();
    await submit(false);
    check(all("#history .side-row").length===initialChats);
    window.dispatchEvent(new Event("pagehide"));
    check(!el("#panel").open&&!el("#panel .transfer-preview"));
    mark("import");
    await openTransfer();
    secret="";
    choices()[0].click();
    choices()[2].click();
    await submit(true);
    await wait(()=>!el("#panel").open);
    check(all("#history .side-row").length===initialChats+1);
    check(draft.value==="Keep this unsent"&&el("#messages").textContent===original);
    mark("notes");
    side("button:first-child");
    const cards=all("#panel .card");
    check(cards.length===2&&cards.every(n=>n.querySelector(".note").textContent==="Harbor 21"));
    check(cards[0].textContent.includes(lexicon.transferNoteOff[locale]));
    check(!cards[1].textContent.includes(lexicon.transferNoteOff[locale]));
    dismiss();
    check(!el(".transfer-key")&&!el(".transfer-preview")&&!el("#confirm").open);
    mark("passed");
  } catch {
    const field=el("#panel .transfer-key");
    if(field)field.value="";
    window.dispatchEvent(new Event("pagehide"));
    mark(stage+"-failed");
  } finally {secret="";}
})();
