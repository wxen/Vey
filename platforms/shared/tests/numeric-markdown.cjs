// SPDX-License-Identifier: MIT
// Use the real renderer and a silent in-memory host. Raw copy and share never use the rendered projection.
"use strict";
const assert=require("node:assert/strict");
const {setup}=require("./context.cjs");
let checks=0;
async function verify(host,locale) {
  const {api,requests,button}=setup(host,locale);
  const render=text=>api.turn({role:"assistant",text},1).querySelector(".prose");
  const inspect=(text,visible,strong=[])=>{
    const row=render(text);
    assert.equal(row.textContent,visible);
    assert.deepEqual(row.walk().filter(n=>n.kind==="strong").map(n=>n.textContent),strong);
    checks++;
  };
  for(const text of ["10~20 / 2*3","10～20 and 30~40","2*3*4","2 * 3 = 6","**2*3","**"+"a".repeat(4097)+"**"])
    inspect(text,text);
  for(const text of ["10~20","2*3","10~20 / 2*3","2 * 3","A*B","4.5*10","普通の範囲 8~12"])
    inspect("**"+text+"**",text,[text]);
  for(const text of [">",">2",">= 7","> 0.02","> -15","> ¥300","> 10 kg","> 2024 年","> > nested","    > literal"]) {
    inspect(text,text);
    assert(!render(text).querySelector("blockquote"));
  }
  const quoting=render("> Read **the report**.\n> 2027 年の予定です。");
  assert.deepEqual(quoting.walk().filter(n=>n.kind==="blockquote").map(n=>n.textContent),
    ["Read the report.","2027 年の予定です。"]);
  inspect("**2*3** and **4*5**","2*3 and 4*5",["2*3","4*5"]);
  inspect("`**2*3**`","**2*3**");
  inspect("**literal <script>2*3</script>**","literal <script>2*3</script>",["literal <script>2*3</script>"]);
  for(const text of ["2**3 and 3**2","２**３、３**２","** unfinished**","**trailing space **",
      "**same line only\nends here**","**","******"])
    inspect(text,text);
  for(const text of ["Total = 8\n* 3\n+ 2","- $12.50\n+ $5.00","- .5","+   ¥ 1,250.00\n- 3.5%",
      "x**2 + y**2","(x + 1)**2 + n**-2","2**3 和 3**2"])inspect(text,text);
  for(const text of ["width**2 + height**2","长**2 + 宽**2","2*x + 3*y","n**.5 + m**.5",
      "price*qty + tax*rate","长*宽*高","2**n + 2**m","2**n+2**m"])inspect(text,text);
  inspect("长**2+宽**2，**结果**保留两位","长**2+宽**2，结果保留两位",["结果"]);
  inspect("这叫**「机会成本」**，也叫**“取舍”**。","这叫「机会成本」，也叫“取舍”。",["「机会成本」","“取舍”"]);
  inspect("涨了**+20%**，降了**-10%**。","涨了+20%，降了-10%。",["+20%","-10%"]);
  inspect("**Total**2 and **Rate**20%","Total2 and Rate20%",["Total","Rate"]);
  inspect("作为总数**3**、**4**两组","作为总数3、4两组",["3","4"]);
  inspect("房租**3000元/月**，水电**150元**。","房租3000元/月，水电150元。",["3000元/月","150元"]);
  inspect("v**2** and **12**hours","v2 and 12hours",["2","12"]);
  inspect("**名称**","名称",["名称"]);
  inspect("今年**2026**年","今年2026年",["2026"]);
  inspect("**面积：**x**2 + y**2","面积：x**2 + y**2",["面积："]);
  const mixed=render("- 35 件待确认\n* Next\n- $12.50\n+ $5.00\n+ Last");
  assert.deepEqual(mixed.children.map(n=>n.kind),["ul","p","ul"]);
  assert.deepEqual(mixed.walk().filter(n=>n.kind==="li").map(n=>n.textContent),["35 件待确认","Next","Last"]);
  assert.equal(mixed.children[1].textContent,"- $12.50\n+ $5.00");
  inspect("**open and **closed**","**open and closed",["closed"]);
  inspect("**first\r\n**second**","**first\nsecond",["second"]);
  inspect("前**范围：**正文、**「要点！」**続き","前范围：正文、「要点！」続き",["范围：","「要点！」"]);
  inspect("**Scope:**Public **10%**增长","Scope:Public 10%增长",["Scope:","10%"]);
  inspect("**2**3** and 2**3 with **marks**","2**3 and 2**3 with marks",["2**3","marks"]);
  inspect("\\*\\*字面：\\*\\*说明 \\| \\~ `**代码：**10~20 2*3`","**字面：**说明 | ~ **代码：**10~20 2*3");
  inspect("\\**literal\\** and **real**","**literal** and real",["real"]);
  inspect("**unclosed `**literal**`","**unclosed **literal**");
  inspect("**code `**` and text**","code ** and text",["code ** and text"]);
  inspect("``x`**y**`z``","x`**y**`z");
  inspect("**"+"x".repeat(4096)+"**","x".repeat(4096),["x".repeat(4096)]);
  const blocks=render(["### **标题**","- **范围：**仅此一项","- 2*3 和 2**3","1. Numbered",
    "### 次の項目","普通の本文","Another line."].join("\r\n"));
  assert.deepEqual(blocks.children.map(node=>node.kind),["h3","ul","ol","h3","p"]);
  assert.equal(blocks.children.at(-1).textContent,"普通の本文\nAnother line.");
  assert.deepEqual(blocks.walk().filter(n=>n.kind==="strong").map(n=>n.textContent),["标题","范围："]);
  assert.equal(render("### One\rPlain").querySelector("h3").textContent,"One");
  const steps=render("### 対象 ###\n3. Third\n7. Seventh\n2026. Year\n\n## C#");
  assert.equal(steps.querySelector("h3").textContent,"対象");
  assert.equal(steps.querySelector("h2").textContent,"C#");
  assert.deepEqual(steps.walk().filter(n=>n.kind==="li").map(n=>n.value),[3,7,2026]);
  assert.equal(steps.querySelector("ol").className,"wide-markers");
  assert.equal(render("123456789. Entry").querySelector("ol").className,"long-markers");
  for(const code of ["0003. Label","1234567890. Identifier"])inspect(code,code);
  const nested=["3. Parent","  - A","     7. Detail","       9. Beyond the depth limit",
    "     2026. Year","  - B","  8. Alternate","12. Next","","    + C","        0. Last"].join("\r\n");
  const tree=render(nested),top=tree.children[0];
  assert.equal(tree.children.length,1);
  assert.equal(top.kind,"ol");
  assert.deepEqual(top.children.map(n=>n.value),[3,12]);
  const [parent,second]=top.children;
  assert.deepEqual(parent.children.map(n=>n.kind),["span","ul","ol"]);
  assert.deepEqual(parent.children[1].children.map(n=>n.children[0].textContent),["A","B"]);
  assert.deepEqual(parent.children[1].children[0].children[1].children.map(n=>n.value),[7,2026]);
  assert.equal(parent.children[1].children[0].children[1].className,"wide-markers");
  assert.equal(parent.children[2].children[0].value,8);
  assert.equal(second.children[1].children[0].children[1].children[0].value,0);
  assert.equal(tree.querySelector(".list-literal").textContent,"9. Beyond the depth limit");
  assert.equal(tree.walk().filter(n=>n.kind==="li").length,9);
  const depth=node=>+(node.kind==="ol"||node.kind==="ul")+Math.max(0,...node.children.filter(n=>n.kind).map(depth));
  assert.equal(depth(tree),3);
  const ordinary=render("- One\n  - 35 件待确认\n  - 2**3 和 3**2\n- Two\n    - Four");
  assert.equal(ordinary.children[0].children.length,2);
  assert.equal(ordinary.children[0].children[0].children[1].children.length,2);
  assert.equal(ordinary.children[0].children[1].children[1].children.length,1);
  const costs=render("- Cost\n  - $12.50\n  + $5.00\n  * 3\n  - .5\n  ~~~txt\n  - Keep\n    3. Literal\n  ~~~");
  assert.equal(costs.walk().filter(n=>n.kind==="li").length,1);
  assert.equal(costs.querySelector("p").textContent,"  - $12.50\n  + $5.00\n  * 3\n  - .5");
  assert.equal(costs.querySelector("code").textContent,"  - Keep\n    3. Literal");
  inspect("    - Standalone indented sample","    - Standalone indented sample");
  const tooMany="- A\n  - **B**\n".repeat(4200);
  inspect(tooMany,tooMany);
  const source=["**结论：**见下表","Name | Code | Link","---|:---:|---:",
    "A \\| B | `x|y` | **[site](https://example.invalid/10~20?q=2**3)**",
    "C | ``a|b`` | \\*\\*Value\\*\\*","### 後記","本文"].join("\r\n");
  const answer={role:"assistant",text:source};
  api.scope().state.messages.push({role:"user",text:"Show a table"},answer);
  const reply=api.turn(answer,1),table=reply.querySelector("table");
  assert(table);
  const cells=table.walk().filter(n=>n.kind==="td");
  assert.deepEqual(cells.map(n=>n.textContent),["A | B","x|y","site","C","a|b","**Value**"]);
  assert.equal(cells[1].className,"center");assert.equal(cells[2].className,"end");
  assert.equal(cells[1].querySelector("code").textContent,"x|y");
  assert.equal(cells[2].querySelector("strong").textContent,"site");
  await cells[2].querySelector(".link").click();
  assert.equal(requests.at(-1).op,"copy");
  assert.equal(requests.at(-1).text,"https://example.invalid/10~20?q=2**3");
  const actions=reply.querySelector(".turn-actions");
  for(const key of host==="android"?["copy","share"]:["copy"]) {
    await button(key,actions).click();
    assert.equal(requests.at(-1).op,key);
    assert.equal(requests.at(-1).text,source);
  }
  assert.equal(reply.querySelector("h3").textContent,"後記");
  assert(!render("[message](http://example.invalid)").querySelector(".link"));
  assert(!render("<script>**safe**</script>").querySelector("script"));
  const raw="**literal**\n### untouched\nA|B\n---|---\n1|2\n```";
  const code=render("  ````md\n"+raw+"\n````\nAfter");
  assert.equal(code.querySelector("code").textContent,raw);
  assert(!code.querySelector("table")&&!code.querySelector("strong"));
  assert.equal(code.querySelector("p").textContent,"After");
  for(const text of ["a|b\n---|---","a|b\n---|---|---\n1|2","a|b\n---|---\n1|2|3",
    "a|b\n---|---\n`unterminated|2","a|b\n---|---\n"+"item|value\n".repeat(400),
    "A|B\n---|---\n"+"|".repeat(150000)])assert(!render(text).querySelector("table"));
  assert(render("| A |\n| --- |\n| 2 |").querySelector("table"));
  assert(!render("A \\| B\n| --- |\n| 2 |").querySelector("table"));
  const long="**Large**\n"+"文".repeat(180000);
  inspect(long,long);
}
(async()=>{
  for(const host of ["android","windows"])for(let locale=0;locale<3;locale++)await verify(host,locale);
  console.log(checks+" inline cases plus headings, tables, code, links, copy and share passed on both hosts in three languages.");
})().catch(error=>{console.error(error);process.exitCode=1;});
