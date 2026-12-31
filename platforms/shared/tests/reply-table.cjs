// SPDX-License-Identifier: MIT
// Inspect a completed reply through the shared renderer. All rows and
// clipboard, share and speech receipts are local test doubles.
"use strict";
const {setup}=require("./context.cjs");
module.exports=async function replyTable(platform,lang,check) {
  const {api,panel,t,document,events,requests,button,bridge,ctx}=setup(platform,lang);
  const {state,preferences}=api.scope();
  const match=(actual,expected)=>JSON.stringify(actual)===JSON.stringify(expected);
  const inspect=(values,kind,ascending,descending)=>{
    const data=api.tableIndex(values.map(v=>[v]));
    check(data.kinds[0]===kind,"type of "+values[0]);
    check(match(data.order(0,false,""),ascending)&&match(data.order(0,true,""),descending),"both orders for "+values[0]);
    check(match(data.order(-1,true,""),values.map((_,i)=>i)),"original indices");
  };
  const huge="9".repeat(39);
  inspect([huge+"9",huge+"8","-"+huge+"9","-"+huge+"8",""],"number",[2,3,1,0,4],[0,1,3,2,4]);
  inspect(["-0","-0.0","0.00","","-0.00001","-0.01","1.1000","1.1","1.1000000000000000001",""],
    "number",[5,4,0,1,2,6,7,8,3,9],[8,6,7,0,1,2,4,5,3,9]);
  inspect(["0001-01-01","9999-12-31","","2000-02-29","0004-02-29","2000-02-29"],
    "date",[0,4,3,5,1,2],[1,3,5,4,0,2]);
  inspect(["😀","\ue000","a","A","é","e\u0301","","😀"],"text",[3,2,5,4,1,0,7,6],[0,7,1,4,5,2,3,6]);
  for(const bad of ["+2","01",".5","2.","1e3","10 kg","12%","1,000","2020-01-01","０"]) {
    const data=api.tableIndex([["2"],["10"],[bad]]);
    check(data.kinds[0]==="text","no numeric coercion of "+bad);
  }
  for(const bad of ["2026-02-29","1900-02-29","0000-01-01","2022-00-01","0001-13-01","2020-04-31",
    "2024-02-00","2022-02-30","02/11/2026","2024-1-01","2026-01-01Z","42"]) {
    check(api.tableIndex([["2024-02-29"],[bad]]).kinds[0]==="text","no date coercion of "+bad);
  }
  const source=["| Name | **Cost** | Date | Code | Name | |","| --- | ---: | --- | --- | --- | --- |",
    "| [Tea](https://example.invalid/hidden) | 11 | 2024-02-29 | 4 | A \\| B | 茶 |",
    "| Coffee | 2.0 | 2026-09-05 | 12 | \x60x|y\x60 | 珈琲 |",
    "| Iced tea | 2 | 2022-10-03 | 01 | **bold** | 茶 |",
    "| Plain | | | | <img> | 水 |"].join("\r\n");
  const answer={role:"assistant",text:source};
  state.messages.push({role:"user",text:"Compare"},answer);
  const transfers=()=>ctx.VeyTransferUI.projection({thread:state,prefs:preferences,labels:api.lexicon.attachment,notes:[]});
  const snapshot=()=>JSON.stringify([state,api.markdown(state),api.visibleTurns(state.messages),transfers()]);
  const before=snapshot();
  const turn=api.turn(answer,1),original=turn.querySelector("table");
  const labels=root=>root.querySelector("tbody").children.map(row=>row.children[0].textContent).join(",");
  const open=button("viewTable",turn);
  check(original&&open.attrs["aria-haspopup"]==="dialog","explicit table activation");
  check(!panel.open&&!requests.length,"rendering a table has no side effects");
  await open.click();
  check(panel.open&&!panel.textContent.includes("example.invalid")&&!panel.querySelector(".link")&&!panel.querySelector("img"),
    "no hidden address, action or active markup in the local view");
  check(panel.textContent.includes("x|y")&&panel.textContent.includes("A | B")&&panel.textContent.includes("<img>"),
    "visible text of escapes, code and literal markup");
  const input=panel.querySelector("input"),[column,direction]=panel.walk().filter(node=>node.kind==="select");
  const change=(control,value,event="change")=>{control.value=value;return control.dispatchEvent({type:event});};
  const filter=value=>change(input,value,"input");
  const reset=button("tableReset");
  check(input.attrs["aria-label"]===t("tableFilter")&&column.attrs["aria-label"]===t("tableSortBy")&&
    direction.disabled&&reset.hidden,"localized default controls");
  check(column.children[1].textContent!==column.children[5].textContent&&
    column.children[6].textContent.includes(t("tableColumn").replace("{n}","6")),"duplicate and empty headers");
  await change(column,"1");
  check(labels(panel)==="Coffee,Iced tea,Tea,Plain"&&panel.textContent.includes(t("tableNumbers")),
    "numeric order is stable");
  await change(direction,"down");
  check(labels(panel)==="Tea,Coffee,Iced tea,Plain"&&!reset.hidden,"descending leaves blanks last");
  await filter("TEA");check(labels(panel)==="Tea,Iced tea","case-insensitive visible label");
  await change(column,"2");
  check(labels(panel)==="Iced tea,Tea"&&panel.textContent.includes(t("tableDates")),"dates ordered after filtering");
  await reset.click();
  check(labels(panel)==="Tea,Iced tea"&&input.value==="TEA"&&direction.disabled,"reset keeps the filter");
  await filter("hidden");check(!labels(panel)&&!panel.querySelector(".muted").hidden,"hidden URL cannot match");
  await filter("珈琲");check(labels(panel)==="Coffee","non-Latin visible text");
  await filter("");await change(column,"3");
  check(labels(panel)==="Iced tea,Coffee,Tea,Plain"&&panel.textContent.includes(t("tableText")),
    "mixed identifiers use text order");
  check(labels(original)==="Tea,Coffee,Iced tea,Plain"&&snapshot()===before&&!requests.length,
    "the viewport never mutates or publishes a reply");
  api.closePanel();await open.click();
  check(labels(panel)===labels(original)&&!panel.querySelector("input").value,"reopening starts fresh");
  document.hidden=true;events.visibilitychange();
  check(!panel.open&&!panel.children.length,"backgrounding releases the table and query");
  document.hidden=false;
  const controls=turn.querySelector(".turn-actions");
  bridge.speak=(_q,reply)=>reply(true);
  await button("speak",controls).click();
  const spoken=requests.find(q=>q.op==="speak").text;
  check(spoken.startsWith("Name\tCost\tDate")&&spoken.indexOf("Tea")<spoken.indexOf("Coffee")&&
    !spoken.includes(t("viewTable"))&&!spoken.includes("hidden"),"speech retains original table order and omits controls");
  for(const op of platform==="android"?["copy","share"]:["copy"]) {
    await button(op,controls).click();
    check(requests.at(-1).op===op&&requests.at(-1).text===source,"original reply "+op);
  }
  check(snapshot()===before,"original Markdown, model history and transfer projection stay exact");
  for(const patch of [{role:"user"},{partial:true},{failure:{error:"network"}},{incomplete:true},{pending:true},
    {text:"|A|\n|---|\n|x|"},{text:"~~~md\n"+source+"\n~~~"},{text:"a|b\n---|---\n"+"x|y\n".repeat(128)}]) {
    check(!api.turn({...answer,...patch},1).querySelector(".table-open"),"only completed multi-row tables are inspectable");
  }
  await api.freshChat();await open.click();
  check(!panel.open,"a stale reply cannot reopen a table");
};
