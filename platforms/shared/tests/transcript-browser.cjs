// SPDX-License-Identifier: MIT
// Browser-only layout checks. The outer harness supplies an isolated local
// origin. A deterministic in-memory host controls exactly when a stream ends.
"use strict";
const assert=require("node:assert/strict");
module.exports=({page,locale,mode,emit,layout,shot,showSettings,close})=>{
  const model={id:"model",provider:"deepseek",name:"Flash",baseURL:"https://api.deepseek.com",
    model:"deepseek-flash",hasKey:true,routeVersion:7};
  const history=Array.from({length:144},(_,i)=>({role:i%2?"assistant":"user",
    text:"Turn "+i+" · A reader can return to this paragraph. あいう 海辺 👩‍🚀",model:"Fixture"}));
  history[139].text="Name | Cost | Mon | Tue | Wed | Thu | Fri | Sat\n"+"--- | ".repeat(8)+
    "\nVenus | 11 | A | B | C | D | E | F\nMars | 2 | G | H | I | J | K | L";
  history.at(-1).text=["### **Operators** ###","- **乘方：**2**3 和 3**2","Plain text follows.",
    "3. Third","  - Child","      7. Seventh","2026. Year",
    "| **Formula** | Text | 日 | 月 | 火 | 水 |","| --- | ---: | --- | --- | --- | --- |",
    "| `x|y` | `**literal**` | 3 | 5 | 8 | [13](https://example.invalid/private) |"].join("\r\n");
  const records={prefs:{model:"model",modelVersion:7},
    index:{items:[{id:"book",title:"Book",updated:1}],last:"book"},
    "thread-book":{id:"book",title:"Book",historyRoute:{id:"model",version:7},messages:history}};
  const calls=[],reads=[],stops=[];
  let current=null,fileText="";
  async function receive(q) {
    assert(!JSON.stringify(q).includes("Unsent-"),"draft text must stay in the renderer");
    assert(!JSON.stringify(q).includes("OmittedFile50"),"unselected text cannot leave the renderer");
    calls.push(q.op);
    const answer=value=>emit(JSON.stringify({id:q.id,ok:true,value}));
    switch(q.op) {
      case "ready":return answer({platform:mode,locale,dictation:true,speech:true});
      case "config":return answer({services:[model],proxies:[],revision:17});
      case "open":return answer(fileText);
      case "read":return answer(records[q.record]??null);
      case "write":records[q.record]=q.value;return answer(true);
      case "copy":
        assert.equal(q.text,records["thread-journal"].messages[1].text);
        return answer(true);
      case "context.preview":return answer({id:model.id,source:model.id,switched:false,estimated:2000,
        input_budget:16384,offset:0,toolScope:{tools:q.tools,mcpId:"",searchId:q.searchId,readId:q.readId}});
      case "web.begin":return answer(7);
      // These silent receipts only exercise the DOM and request lifecycle.
      case "speak":reads.push({id:q.id,automatic:q.automatic,text:q.text});return;
      case "stopSpeaking":stops.push(q.target);return answer(true);
      case "web.end":case "bars":case "cancel":return answer(true);
      case "chat":
        current=q;
        return;
      default:throw Error("Unexpected operation in transcript check: "+q.op);
    }
  }
  const afterPaint=()=>page.evaluate(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(()=>r(true)))));
  const tick=async event=>{
    assert(current,"no active chat");
    await emit(JSON.stringify({id:current.id,...event}));
    await afterPaint();
  };
  async function begin(text) {
    current=null;
    await page.locator("#draft").fill(text);
    await page.locator("#send").click();
    await page.locator("#partial").waitFor({state:"visible"});
    for(let k=0;k<50&&!current;k++)await afterPaint();
    assert(current);
    assert.equal(current.searchId,"model");
    assert.equal(current.readId,"model");
    assert.equal(current.research,false);
    assert.equal(current.tools,true);
    assert.equal(await page.locator("#confirm").isVisible(),false);
  }
  const offset=async()=>page.evaluate(()=>{
    const area=document.getElementById("stream");
    return {tail:Math.abs(area.scrollHeight-area.clientHeight-area.scrollTop),top:area.scrollTop};
  });
  // Pick an actual history row, preserve a user text selection in it and
  // measure the same DOM node after prepending or finalizing.
  const bookmark=()=>page.evaluate(()=>{
    const area=document.getElementById("stream");
    const row=document.querySelectorAll("#messages .turn")[3];
    area.scrollTop+=row.getBoundingClientRect().top-area.getBoundingClientRect().top-18;
    const text=row.querySelector(".prose"),selection=window.getSelection();
    selection.removeAllRanges();
    selection.selectAllChildren(text);
    window.readingAnchor={row,y:row.getBoundingClientRect().top,text:selection.toString()};
    return {top:area.scrollTop,nonempty:!!window.readingAnchor.text};
  });
  const preserved=async label=>{
    await afterPaint();
    const result=await page.evaluate(()=>{
      const {row,y,text}=window.readingAnchor;
      return {same:row.isConnected,delta:Math.abs(y-row.getBoundingClientRect().top),
        selection:window.getSelection().toString()===text};
    });
    assert(result.same&&result.delta<=2&&result.selection,label+" "+JSON.stringify(result));
  };
  const latest=page.locator("#latest");
  // Remember actual elements. Equal text after a teardown would miss the
  // loss of horizontal scroll, attached controls and native text selection.
  async function rememberRows() {
    await page.evaluate(()=>{
      const rows=document.querySelectorAll("#messages .turn");
      const table=document.querySelector('#messages [data-position="139"] .table');
      table.scrollLeft=table.scrollWidth;
      window.existingRows={first:rows[0],middle:rows[12],last:rows[rows.length-1],table,
        x:table.scrollLeft,button:table.querySelector(".table-open")};
    });
  }
  async function rowsAfterSend({retained=true,previous=true}={}) {
    const observed=await page.evaluate(()=>{
      const {first,middle,last,table,x,button}=window.existingRows;
      const rows=[...document.querySelectorAll("#messages .turn")];
      const start=Number(rows[0].dataset.position);
      return {first:first.isConnected,middle:middle.isConnected,last:last.isConnected,
        table:table.isConnected&&button.isConnected&&Math.abs(table.scrollLeft-x)<=1,
        ordered:rows.every((row,i)=>Number(row.dataset.position)===start+i),
        latest:rows.at(-1).classList.contains("user")};
    });
    assert.deepEqual(observed,{first:false,middle:retained,last:previous,table:retained,ordered:true,latest:true});
    assert((await offset()).tail<=2);
  }
  async function temporarySends() {
    const before=JSON.stringify(records);
    const name={"en-US":"Temporary chat","zh-CN":"临时对话","ja-JP":"一時チャット"}[locale];
    await page.locator("#actions .outline").click();
    await page.locator("#panel").getByRole("button",{name,exact:true}).click();
    assert.equal(await page.locator("#messages .turn").count(),0);
    for(let i=0;i<2;i++) {
      current=null;
      await page.locator("#draft").fill("Private "+i);
      await page.locator("#send").click();
      await page.locator("#confirm .primary").click();
      for(let k=0;k<50&&!current;k++)await afterPaint();
      assert(current?.temporary);
      if(i)assert(await page.evaluate(()=>window.privateRow.isConnected));
      await tick({event:"delta",value:"Private answer"});
      await tick({ok:true,value:{text:"Private answer"}});
      if(!i)await page.evaluate(()=>{window.privateRow=document.querySelector("#messages .turn");});
    }
    assert.equal(await page.locator("#messages .turn").count(),4);
    assert.equal(JSON.stringify(records),before,"a temporary append never enters local records");
  }
  const output="A line of text with a wide character. 👩‍🚀\n".repeat(100);
  async function liveParagraphs() {
    const live=page.locator("#output"),delta=value=>tick({event:"delta",value});
    const reset=()=>tick({event:"reset",value:null});
    const first="### First\n",second="\n**Price** 10~20\n\n[Map](https://example.invalid/";
    await delta(first);
    assert.equal(await live.textContent(),first,"one newline is not a settled paragraph");
    await delta(second);
    assert.equal(await live.locator("h3").textContent(),"First");
    assert.equal(await live.locator("strong").textContent(),"Price");
    const third="map)\n\n\x60**literal**\x60\n\n**Next**\n\nPending";
    await delta(third);
    assert.deepEqual(await live.locator("strong").allTextContents(),["Price","Next"]);
    assert.equal(await live.locator("button,a,code").count(),0,"no live actions or code controls");
    await live.evaluate(node=>{
      const selection=getSelection(),range=document.createRange();
      range.selectNodeContents(node.lastChild);
      selection.removeAllRanges();selection.addRange(range);
      window.chosenTail={node:node.lastChild,text:selection.toString()};
    });
    const held=" **word**\n\n";
    await delta(held);
    const kept=await live.evaluate(node=>{
      const selection=getSelection(),saved=window.chosenTail;
      const ok=saved.node.isConnected&&selection.toString()===saved.text;
      selection.removeAllRanges();delete window.chosenTail;
      node.textContent="x".repeat(node.textContent.length);
      return ok;
    });
    assert(kept,"a selected live tail remains attached and selected");
    await delta("more");
    assert.equal(await live.textContent(),first+second+third+held+"more","raw snapshot after detachment");
    await reset();
    for(const fence of ["~~~","\x60\x60\x60"]) {
      await delta("x".repeat(1023)+"\n"+fence.slice(0,2));
      await delta(fence.slice(2)+"md\n\n### Code\n\n**literal**\n\n");
      assert.equal(await live.locator("*").count(),0,"a fence can cross text runs");
      await reset();
    }
    await delta("## Order\r\n\r");
    assert.equal(await live.textContent(),"## Order\r\n\r");
    await delta("\n**Two** entries\r\n\r\nNext");
    assert.equal(await live.locator("h2").textContent(),"Order");
    assert.equal(await live.locator("strong").textContent(),"Two");
    assert.equal(await live.textContent(),"Order\r\n\r\nTwo entries\r\n\r\nNext");
    await reset();
    // Ten full batches leave room for four more rich blocks in the next frame.
    const line="**part**\n\n";
    for(let i=0;i<11;i++)await delta(line.repeat(6));
    assert.equal(await live.locator("strong").count(),64);
    assert.equal(await live.evaluate(node=>node.childNodes.length),129);
    assert((await live.textContent()).endsWith(line.repeat(2)));
    await reset();
    assert.equal(await live.textContent(),"");
  }
  async function composerResize() {
    const draft=page.locator("#draft"),stream=page.locator("#stream");
    const height=()=>stream.evaluate(el=>el.clientHeight);
    const initial=await height();
    await draft.press("Shift+Enter");
    assert(await height()<initial,"the second line reduces the transcript viewport");
    await tick({event:"delta",value:"Still following.\n"});
    assert((await offset()).tail<=2,"typing a second line keeps the live tail visible");
    await draft.fill("");
    await stream.evaluate(el=>el.scrollTop-=84);
    const manual=await offset();
    await draft.press("Shift+Enter");
    await tick({event:"delta",value:"Keep reading.\n"});
    assert(Math.abs((await offset()).top-manual.top)<=2,"typing does not undo manual scrolling");
    await draft.fill("");
    await latest.click();
    // Simulate a composer input while the selection belongs to the answer.
    // Focusing the editor itself would first collapse the browser selection.
    const selected=await page.evaluate(()=>{
      const draft=document.getElementById("draft"),area=document.getElementById("stream");
      draft.blur();
      const node=document.getElementById("output").lastChild;
      const selection=getSelection(),range=document.createRange();
      range.setStart(node,node.length-9);range.setEnd(node,node.length-1);
      selection.removeAllRanges();selection.addRange(range);
      const before={top:area.scrollTop,text:selection.toString()};
      draft.value="\n";draft.dispatchEvent(new Event("input",{bubbles:true}));
      return before;
    });
    await tick({event:"delta",value:"More text.\n"});
    assert(selected.text&&Math.abs((await offset()).top-selected.top)<=2);
    assert.equal(await page.evaluate(()=>getSelection().toString()),selected.text);
    await page.evaluate(()=>getSelection().removeAllRanges());
    await draft.fill("");await latest.click();
    assert((await offset()).tail<=2);
  }
  async function settledReading() {
    // Keep the same words in three places. Both the selection and its
    // position must belong to the middle occurrence in the actual reply.
    const needle="Station 👩‍🚀 駅",line=needle+" · A second reading.";
    const group="### Agenda\r\n\r\n- First\r\n- Second\r\n\r\n";
    const table="Name | Seats\r\n--- | ---\r\nEast | 10\r\nWest | 21\r\n\r\n";
    const prefix=line+"\r\n\r\n"+(group+table).repeat(8);
    const suffix="\r\n\r\n"+group.repeat(12)+line;
    const fields=Object.keys(records["thread-book"].messages.at(-1)).sort();
    for(const kind of ["draft","backward","literal","revised"]) {
      await begin("Reading "+kind);
      const body=["backward","literal"].includes(kind)?"**"+needle+"** · A second reading.":line;
      if(kind==="literal")await tick({event:"delta",value:prefix+body+suffix});
      else {
        await tick({event:"delta",value:prefix});
        await tick({event:"delta",value:body+suffix});
      }
      const draft=page.locator("#draft");
      if(kind==="draft")await draft.fill("Keep typing");
      const measure=live=>page.evaluate(({live,kind,needle})=>{
        const area=document.getElementById("stream"),draft=document.getElementById("draft");
        const root=document.querySelector(live?"#output":"#messages .turn:last-child .prose");
        const walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT),matches=[];
        for(let n=walker.nextNode();n;n=walker.nextNode()) {
          for(let i=n.data.indexOf(needle);i!==-1;i=n.data.indexOf(needle,i+needle.length)) {
            const range=document.createRange();
            range.setStart(n,i);range.setEnd(n,i+needle.length);matches.push(range);
          }
        }
        const r=matches[1],selection=getSelection(),top=()=>area.getBoundingClientRect().top;
        const y=()=>r.getBoundingClientRect().top-top();
        if(live) {
          if(kind==="draft")draft.setSelectionRange(4,4);
          else {
            draft.blur();
            selection.setBaseAndExtent(r.endContainer,r.endOffset,r.startContainer,r.startOffset);
          }
          area.scrollTop+=y()-area.clientHeight/3;
        }
        return {matches:matches.length,y:y(),baseline:root.getBoundingClientRect().top-top(),
          emphasized:r.startContainer.parentNode.localName==="strong",
          backward:selection.anchorNode===r.endContainer&&selection.anchorOffset===r.endOffset&&
            selection.focusNode===r.startContainer&&selection.focusOffset===r.startOffset&&selection.toString()===needle,
          collapsed:selection.isCollapsed,typing:document.activeElement===draft&&draft.selectionStart===4&&
            draft.selectionEnd===4&&draft.value==="Keep typing"};
      },{live,kind,needle});
      const before=await measure(true);
      assert.equal(before.matches,3);
      assert.equal(before.emphasized,kind==="backward");
      assert(kind==="draft"?before.typing:before.backward);
      await tick({event:"delta",value:"\r\n\r\nMore text."});
      const text=(kind==="revised"?"Revised\r\n\r\n":"")+prefix+body+suffix+"\r\n\r\nMore text.\r\n\r\nDone.";
      await tick({ok:true,value:{text}});
      const after=await measure(false);
      assert.equal(after.matches,3);
      assert.equal(after.emphasized,["backward","literal"].includes(kind));
      if(kind==="revised") {
        assert(after.collapsed,"a changed source cannot inherit an old selection");
        assert(Math.abs(after.baseline-before.baseline)<=2,"keep the container fallback after a revision");
      } else {
        assert(Math.abs(after.y-before.y)<=2,"the visible sentence moved on "+kind+" "+JSON.stringify({before,after}));
        assert(kind==="draft"?after.typing&&after.collapsed:after.backward,"preserve selection direction and input focus");
      }
      const stored=records["thread-book"].messages.at(-1);
      assert.equal(stored.text,text);
      assert.deepEqual(Object.keys(stored).sort(),fields,"a reading position adds no stored fields");
      await page.evaluate(()=>getSelection().removeAllRanges());
      await latest.click();assert((await offset()).tail<=2);
    }
  }
  async function inspectFile() {
    const tap=control=>mode==="android"?control.tap():control.click();
    const labels={"en-US":["Review attachment","Use selection","Restore full text","Attachment excerpt","Remove attachment"],
      "zh-CN":["查看附件","仅附上选中内容","恢复全部文字","附件节选","移除附件"],
      "ja-JP":["添付を確認","選択した部分だけ添付","全文に戻す","添付の抜粋","添付を削除"]}[locale];
    const [view,use,restore,excerpt,remove]=labels;
    const click=name=>tap(page.getByRole("button",{name,exact:true}));
    const panel=page.locator("#panel"),file=panel.locator("textarea"),draft=page.locator("#draft");
    const chip=page.locator("#attachment"),selected=()=>file.evaluate(el=>el.value.slice(el.selectionStart,el.selectionEnd));
    const open=async()=>{
      await tap(page.locator("#actions .outline"));await tap(panel.locator(".row").first());
      await chip.waitFor();await click(view);await file.waitFor();
    };
    const before=calls.length,text="First 👩‍🔬 é\n資料 50",typed="Unsent-file-question";
    fileText="OmittedFile50 <img src=x>\r\n"+text.replace("\n","\r\n")+"\r\nOmittedFile50 end";
    await draft.fill(typed);await open();
    assert(await file.evaluate(el=>el.readOnly));
    assert(!(await panel.innerHTML()).includes("OmittedFile50"));
    await file.evaluate((el,text)=>{
      const at=el.value.indexOf(text);el.focus();el.setSelectionRange(at,at+text.length);
    },text);
    await afterPaint();assert.equal(await selected(),text);
    await click(use);await panel.waitFor({state:"hidden"});
    assert((await chip.innerText()).includes(excerpt));
    await layout();await click(view);await afterPaint();
    assert.equal(await selected(),text);
    await layout();await shot("attachment-excerpt");
    await click(restore);await panel.waitFor({state:"hidden"});
    assert(!(await chip.innerText()).includes(excerpt));
    await click(remove);assert(!await chip.isVisible());
    const old="OmittedFile50",end="Needle [*]";
    fileText=old+"\r\n"+"Entry 01\r\n".repeat(24000)+end;
    await open();
    await panel.locator("input").fill("needle [*]");
    await tap(panel.locator(".file-find .ico").last());await afterPaint();
    const bottom=()=>file.evaluate(el=>el.scrollHeight-el.clientHeight-el.scrollTop);
    assert.equal(await selected(),end);assert(await bottom()<90,"show the actual match in a large file");
    await click(use);await click(view);await afterPaint();
    assert.equal(await selected(),end);assert(await bottom()<90,"show the saved range on return");
    await close();await click(remove);
    assert.equal(await draft.inputValue(),typed);
    assert.deepEqual(calls.slice(before),["open","open"]);
    const matchLabel={"en-US":"Find from question","zh-CN":"用问题定位","ja-JP":"質問から探す"}[locale];
    const textByLocale={"en-US":["Opening hours for the Garden","Saturday entry requires a booking."],
      "zh-CN":["花园开放时间","周六需提前预约。"],"ja-JP":["庭園の開園時間","土曜日は予約が必要です。"]}[locale];
    const [topic,revision]=textByLocale;
    const original="📄 "+topic+"\r\n"+"…\r\n".repeat(1100)+"Earlier note · G-307\r\n"+
      "Page 2\r\n".repeat(850)+"G-307   "+revision+"\r\n";
    fileText=original;
    await draft.fill("G-307");await open();await click(matchLabel);
    await panel.locator(".file-suggestion").waitFor();
    await afterPaint();
    assert((await selected()).includes("Earlier note"));
    await tap(panel.locator(".file-find .ico").last());
    await afterPaint();
    assert((await selected()).includes(revision),"a different suggestion can include a later change");
    assert.equal(await draft.inputValue(),"G-307");
    assert(await bottom()<100,"reveal a late match inside a tall passage");
    await layout();await shot("find-by-question");
    await close();await click(view);
    assert.equal(await selected(),"","closing does not attach a suggestion");
    await click(matchLabel);await panel.locator(".file-suggestion").waitFor();
    await tap(panel.locator(".file-find .ico").last());await afterPaint();
    const passage=await selected();
    await click(use);await click(view);await afterPaint();
    assert.equal(await selected(),passage);
    assert(await bottom()<100,"return to the matched sentence when the chosen passage is reopened");
    await close();await click(remove);
    assert.deepEqual(calls.slice(before),["open","open","open"]);
    await draft.fill("");
  }
  async function inspectTable() {
    const tap=control=>mode==="android"?control.tap():control.click();
    const panel=page.locator("#panel"),open=page.locator("#messages .table-open");
    const original=page.locator("#messages .table table");
    await afterPaint();
    const prior=calls.length,markup=await original.innerHTML();
    const box=await open.boundingBox();
    assert(box.width>=44&&box.height>=(mode==="android"&&page.viewportSize().width<=600?44:32));
    await tap(open);await panel.waitFor();
    const selects=panel.locator("select"),filter=panel.locator("input");
    const viewport=panel.locator(".table-scroll"),body=viewport.locator("tbody");
    const ids=()=>body.locator("tr td:first-child").allTextContents();
    assert.equal((await ids()).length,31);
    assert(!(await panel.innerHTML()).includes("example.invalid"));
    for(const root of [original,viewport]) {
      const sizes=await root.evaluate(node=>{
        const measure=cell=>{
          const range=document.createRange();
          range.selectNodeContents(document.createTreeWalker(cell,NodeFilter.SHOW_TEXT).nextNode());
          return {lines:range.getClientRects().length,width:cell.getBoundingClientRect().width};
        };
        const cells=node.querySelector("tbody tr").children;
        return {short:measure(cells[1]),date:measure(cells[2]),exact:measure(cells[3]),
          long:measure(cells[4]),overflow:node.closest("#panel,#stream").scrollWidth-node.closest("#panel,#stream").clientWidth};
      });
      assert.equal(sizes.overflow,0);
      assert.equal(sizes.exact.lines,1,"a precise 16-digit integer fits on one line");
      assert.equal(sizes.date.lines,1,"an ISO date stays together");
      assert(sizes.short.width<sizes.exact.width,"short numeric columns retain a compact width");
      assert(sizes.long.lines>1&&sizes.long.width<page.viewportSize().width&&sizes.long.width<320,
        "a much longer value wraps inside a bounded column");
    }
    await selects.first().selectOption("1");
    assert.equal((await ids())[0],"Plan 31");
    await afterPaint();await layout();await shot("table");
    const date=await body.locator("td[data-kind=date]").first().boundingBox();
    assert(date.height<55,"dates fit on one line");
    const pinned=await viewport.evaluate(view=>{
      const corner=view.querySelector("th"),label=view.querySelector("tbody td");
      const before=corner.getBoundingClientRect(),left=label.getBoundingClientRect().left;
      view.scrollLeft=view.scrollWidth;
      view.scrollTop=220;
      const after=corner.getBoundingClientRect();
      return {x:view.scrollLeft,y:view.scrollTop,dy:after.top-before.top,
        dx:label.getBoundingClientRect().left-left,header:after.left-before.left};
    });
    assert(pinned.y>0&&Math.abs(pinned.dy)<=1);
    if(page.viewportSize().width<=600)assert(pinned.x>0&&Math.abs(pinned.dx)<=1&&Math.abs(pinned.header)<=1);
    await viewport.evaluate(view=>view.scrollLeft=0);
    await selects.first().selectOption("7");
    const right=await viewport.locator("th").last().boundingBox(),frame=await viewport.boundingBox();
    assert(right.x+right.width<=frame.x+frame.width+1,"a selected far column becomes visible");
    await selects.first().selectOption("1");
    assert(await viewport.evaluate(view=>view.scrollLeft<=1),"returning to the second column clears the sticky edge");
    await selects.last().selectOption("down");
    assert.equal((await ids())[0],"Plan 1");
    await filter.fill("pLaN 3");
    assert.deepEqual(await ids(),["Plan 3","Plan 30","Plan 31"]);
    await selects.first().selectOption("2");
    assert.deepEqual(await ids(),["Plan 31","Plan 30","Plan 3"]);
    await tap(panel.locator(".table-reset"));
    assert.deepEqual(await ids(),["Plan 3","Plan 30","Plan 31"]);
    await filter.fill("private");
    assert.deepEqual(await ids(),[]);
    await close();
    assert.equal(await original.innerHTML(),markup);
    await tap(open);assert.equal(await filter.inputValue(),"");
    assert.equal((await ids())[0],"Plan 1");
    await page.keyboard.press("Escape");await panel.waitFor({state:"hidden"});
    assert.equal(await panel.locator("table,input").count(),0);
    assert.equal(calls.length,prior,"inspection stays entirely in the local renderer");
  }
  async function switchDrafts() {
    const draft=page.locator("#draft"),history=page.locator("#history");
    const open=async title=>{
      if(!await history.isVisible())await page.locator("#bar .expand").click();
      const row=history.locator(".side-row > button:first-child").filter({hasText:title});
      await (mode==="android"?row.tap():row.click());
      await page.locator("#bar .heading").filter({hasText:title}).waitFor();
      assert(!await page.locator("#confirm").isVisible());
    };
    const first="Unsent-A 👩‍🚀\n海辺の話  ",other="Unsent-B 试写";
    await draft.fill(first);await open("Journal");
    assert.equal(await draft.inputValue(),"");
    const marker={"en-US":"Draft","zh-CN":"草稿","ja-JP":"下書き"}[locale];
    assert((await history.textContent()).includes(marker+" · Book"));
    assert(!(await history.textContent()).includes("Unsent-"));
    await draft.fill(other);await inspectTable();
    assert.equal(await draft.inputValue(),other);
    const copy=page.locator("#messages .assistant .turn-actions button").first();
    await (mode==="android"?copy.tap():copy.click());
    await page.locator("#toast").waitFor();
    await open("Book");
    assert(!await page.locator("#toast").isVisible(),"copy feedback cannot cover the restored composer");
    assert.equal(await draft.inputValue(),first);
    await open("Journal");assert.equal(await draft.inputValue(),other);
    await open("Book");await afterPaint();await layout();
    await page.reload();await page.locator("#bar .heading").filter({hasText:"Book"}).waitFor();
    assert.equal(await draft.inputValue(),"");
    assert(!(await history.textContent()).includes(marker+" · "));
    await open("Journal");assert.equal(await draft.inputValue(),"");
    await open("Book");await afterPaint();
  }
  async function check() {
    const panel=page.locator("#panel"),summary=page.locator("#modes .source-summary");
    records.index.items.push({id:"journal",title:"Journal",updated:1});
    const rows=Array.from({length:31},(_,i)=>"| Plan "+(i+1)+" | "+(31-i)+" | 2026-01-"+
      String(31-i).padStart(2,"0")+" | "+(i===0?"9007199254740992":"1")+" | "+
      (i===0?"9".repeat(40):"2")+" | C | D | [Details](https://example.invalid/private) |");
    records["thread-journal"]={id:"journal",title:"Journal",messages:[history[0],{role:"assistant",model:"Fixture",
      text:["| Plan | Cost | Date | East | West | North | South | More |","| "+"--- | ".repeat(8),...rows].join("\n")}]};
    await page.reload();
    await summary.waitFor();
    await switchDrafts();
    await inspectFile();
    assert(await summary.locator(".ellipsis").evaluate(e=>e.scrollWidth<=e.clientWidth+1),
      "available search and page labels fit at this width");
    assert.equal(await page.locator("#messages .turn").count(),60);
    const markup=await page.locator("#messages .turn:last-child .prose").evaluate(node=>{
      const style=selector=>getComputedStyle(node.querySelector(selector));
      const stream=document.getElementById("stream"),table=node.querySelector(".table");
      return {heading:node.querySelector("h3").textContent,strong:[...node.querySelectorAll("strong")].map(n=>n.textContent),
        ordinals:[...node.querySelectorAll("ol > li")].map(n=>n.value),
        values:[...node.querySelectorAll("td")].map(n=>n.textContent),
        headerWeight:Number(style("h3").fontWeight),bodyWeight:Number(style("li").fontWeight),
        paragraphWeight:Number(style("p").fontWeight),headingSize:parseFloat(style("h3").fontSize),
        bodySize:parseFloat(style("li").fontSize),tableScroll:table.scrollWidth-table.clientWidth,
        overflow:stream.scrollWidth-stream.clientWidth};
    });
    assert.equal(markup.heading,"Operators");
    assert.deepEqual(markup.ordinals,[3,7,2026]);
    assert.deepEqual(markup.strong,["Operators","乘方：","Formula"]);
    const reply=page.locator("#messages .turn:last-child .prose");
    assert.equal(await reply.locator("ol > li > ul > li > ol > li").innerText(),"Seventh");
    const weights=()=>reply.evaluate(root=>["h3 strong","li strong","th strong"].map(
      selector=>getComputedStyle(root.querySelector(selector)).fontWeight));
    assert.deepEqual(await weights(),["600","500","600"]);
    const appearance=async()=>{
      await showSettings();
      const name={"en-US":"Appearance","zh-CN":"外观","ja-JP":"外観"}[locale];
      await panel.getByRole("button",{name,exact:true}).click();
      return panel.locator(".emphasis-field select");
    };
    const box=await appearance();
    assert.equal(await box.inputValue(),"subtle");
    const accent=await page.locator("html").getAttribute("data-accent");
    for(const [choice,weight] of [["standard","600"],["plain","400"]]) {
      await box.selectOption(choice);await afterPaint();
      assert.equal(records.prefs.replyEmphasis,choice);
      assert.deepEqual(await weights(),["600",weight,"600"]);
      assert.equal(await panel.locator(".emphasis-preview strong").evaluate(n=>getComputedStyle(n).fontWeight),weight);
      await layout();
    }
    await close();
    await page.reload();await summary.waitFor();
    assert.deepEqual(await weights(),["600","400","600"]);
    assert.equal(await page.locator("html").getAttribute("data-accent"),accent);
    assert.equal(await (await appearance()).inputValue(),"plain");
    await box.selectOption("subtle");await close();
    assert.deepEqual(markup.values,["x|y","**literal**","3","5","8","13"]);
    assert(markup.headerWeight>markup.bodyWeight&&markup.headerWeight<=600);
    assert.equal(markup.bodyWeight,markup.paragraphWeight);
    assert(markup.headingSize>markup.bodySize&&markup.headingSize<markup.bodySize*1.25);
    assert.equal(markup.overflow,0,"a wide table stays inside the transcript");
    if(page.viewportSize().width<=360)assert(markup.tableScroll>0,"wide cells scroll within the table");
    assert((await offset()).tail<=2);
    assert.equal(await latest.isVisible(),false);
    await page.locator("#draft").fill("Keep this draft");
    const prior=calls.length;
    await summary.click();
    await panel.locator("[data-tool=page_read]").waitFor();
    assert.equal(await panel.locator("[data-tool=web_search]").count(),1);
    assert.equal(await panel.locator("[data-tool]").count(),4);
    const readLabel=await panel.locator("[data-tool=page_read] div").evaluate(e=>e.firstChild.textContent);
    await panel.locator(".manage-tools").click();
    const reader=panel.getByLabel(readLabel,{exact:true});
    assert.equal(await reader.inputValue(),"+deepseek");
    assert.equal(calls.length,prior,"an inspection must never save, discover or invoke a model");
    await page.keyboard.press("Escape");
    if(await panel.isVisible())await page.keyboard.press("Escape");
    await panel.waitFor({state:"hidden"});
    assert.equal(await page.locator("#draft").inputValue(),"Keep this draft");
    await layout();
    await shot("available-sources");
    await rememberRows();
    await begin("Tell me something");
    await rowsAfterSend();
    await liveParagraphs();
    await tick({event:"delta",value:output});
    assert((await offset()).tail<=2,"new text follows at the end");
    const pos=await bookmark();
    assert(pos.top>0&&pos.nonempty);
    await latest.waitFor();
    await tick({event:"delta",value:output});
    await preserved("stream delta");
    await tick({ok:true,value:{text:output.repeat(2),toolActivity:{offered:2,proposed:1,started:1},
      webDelivery:{searches:1,pages:0},publicWebResults:[["https://example.com/venues","search"]]}});
    assert.equal(await page.locator("#messages .reply-links").count(),1);
    await preserved("stream completed");
    await latest.waitFor();
    const count=await page.locator("#messages .turn").count();
    // Call the button without Playwright scrolling it into view on our behalf.
    await page.locator("#messages .load-older").evaluate(button=>button.click());
    assert.equal(await page.locator("#messages .turn").count(),count+60);
    await preserved("first history prepend");
    await page.locator("#messages .load-older").evaluate(button=>button.click());
    await preserved("last history prepend");
    assert.equal(await page.locator("#messages .load-older").count(),0);
    await shot("reading-history");
    await latest.click();
    assert((await offset()).tail<=2);
    assert.equal(await latest.isVisible(),false);
    await rememberRows();
    await begin("Another topic");
    await rowsAfterSend({previous:false});
    assert.equal(await page.locator("#messages .reply-links").count(),0,"expired sources are retired on send");
    await page.evaluate(()=>window.existingRows.button.click());
    await panel.locator("select").first().selectOption("1");
    assert.equal(await panel.locator("tbody td").first().innerText(),"Mars");
    await close();
    await tick({event:"delta",value:output});
    await bookmark();
    await page.locator("#messages .load-older").evaluate(button=>button.click());
    await preserved("history page fetched during an active reply");
    await tick({ok:false,error:"network"});
    await preserved("stream failed");
    await latest.click();
    await rememberRows();
    await begin("This reply will stop");
    await rowsAfterSend({previous:false});
    await tick({event:"delta",value:output});
    await bookmark();
    await page.locator("#send").evaluate(button=>button.click());
    await tick({ok:false,error:"cancelled"});
    await preserved("stopped stream");
    await latest.click();
    await rememberRows();
    await page.evaluate(()=>{
      const middle=window.existingRows.middle;
      middle.before(middle.nextElementSibling);
    });
    await begin("Reading a long live answer");
    await rowsAfterSend({retained:false,previous:false});
    await tick({event:"delta",value:output});
    const live=await page.evaluate(()=>{
      const area=document.getElementById("stream");
      // A small upward scroll counts as intentionally leaving the tail.
      area.scrollTop-=64;
      return document.getElementById("output").getBoundingClientRect().top;
    });
    await tick({event:"delta",value:output});
    const mid=await page.locator("#output").boundingBox();
    assert(Math.abs(mid.y-live)<=2,"a scroll of less than one paragraph prevents following");
    await tick({ok:true,value:{text:output.repeat(2)}});
    const final=await page.locator("#messages .turn:last-child .prose").boundingBox();
    assert(Math.abs(final.y-live)<=2,"transition to a formatted answer preserves the live baseline");
    await latest.click();
    await settledReading();
    await begin("I will follow this one");
    await tick({event:"step",value:"request"});
    await tick({event:"delta",value:output});
    await composerResize();
    await tick({ok:true,value:{text:"## Result\n"+output}});
    assert((await offset()).tail<=2,"followed turn remains at the end");
    assert.equal(reads.length,0,"no implicit playback by default");
    const readerButton=page.locator("#messages .assistant .read-aloud").last();
    const inactive=await readerButton.getAttribute("aria-label");
    const stop=page.locator("#bar .stop-reading"),pressed=await readerButton.boundingBox();
    assert(pressed.width>=44&&pressed.height>=44);
    assert(!await stop.isVisible());
    // A real second tap uses the original coordinates. A locator click would
    // follow a displaced button and miss a jump caused by the composer.
    const repeat=()=>{
      const x=pressed.x+pressed.width/2,y=pressed.y+pressed.height/2;
      return mode==="android"?page.touchscreen.tap(x,y):page.mouse.click(x,y);
    };
    await repeat();
    await afterPaint();
    assert.equal(reads.length,1);
    assert(!reads[0].automatic);
    assert.equal(reads[0].text,"Result\n"+output.trimEnd(),"read the full reply, including off-screen lines");
    assert.notEqual(await readerButton.getAttribute("aria-label"),inactive);
    assert.deepEqual(await readerButton.boundingBox(),pressed,"the speaker stays under the finger");
    assert.equal(await stop.getAttribute("aria-label"),await readerButton.getAttribute("aria-label"));
    const target=await stop.boundingBox();
    assert(target.width>=44&&target.height>=44);
    await layout();
    await repeat();
    await afterPaint();
    assert.deepEqual(stops,[reads[0].id]);
    assert(!await stop.isVisible());
    assert.equal(await readerButton.getAttribute("aria-label"),inactive);
    await showSettings();
    const automatic=panel.locator(".read-aloud-setting input");
    assert(!await automatic.isChecked());
    await automatic.check();
    await afterPaint();
    await layout();
    await shot("read-setting");
    await close();
    await begin("A short answer");
    const marked=history.at(-1).text+"\n~~~js\nconst n = x**2;\n~~~";
    const spoken="Operators\n乘方：2**3 和 3**2\nPlain text follows.\n3. Third\nChild\n7. Seventh\n2026. Year\nFormula\tText\t日\t月\t火\t水"+
      "\nx|y\t**literal**\t3\t5\t8\t13\nconst n = x**2;";
    await tick({ok:true,value:{text:marked}});
    for(let i=0;i<20&&reads.length<2;i++)await afterPaint();
    assert.equal(reads.length,2);
    assert(reads[1].automatic);
    assert.equal(reads[1].text,spoken,"labels and off-screen cells, without the code toolbar or URL");
    assert(await stop.isVisible());
    await emit(JSON.stringify({id:reads[0].id,ok:false,error:"speech_failed"}));
    await afterPaint();
    assert.notEqual(await readerButton.getAttribute("aria-label"),inactive);
    await layout();
    await shot("read-active");
    await emit(JSON.stringify({id:reads[1].id,ok:true,value:true}));
    await afterPaint();
    assert.equal(await readerButton.getAttribute("aria-label"),inactive);
    assert(!await stop.isVisible());
    await showSettings();
    await automatic.uncheck();
    await afterPaint();
    await close();
    await page.locator("#draft").fill("Keep this draft");
    await readerButton.click();
    await afterPaint();
    assert.equal(reads.length,3);
    assert.equal(reads[2].text,spoken,"manual and automatic speech agree");
    await page.locator("#stream").evaluate(area=>area.scrollTop=0);
    await afterPaint();
    assert((await readerButton.boundingBox()).y>page.viewportSize().height);
    const reading=await offset();
    await stop.click();
    await afterPaint();
    assert.deepEqual(stops,[reads[0].id,reads[2].id]);
    assert.deepEqual(await offset(),reading,"stopping an off-screen reply keeps the reading position");
    assert.equal(await page.locator("#draft").inputValue(),"Keep this draft");
    assert(!await stop.isVisible());
    await summary.click();
    await panel.locator(".manage-tools").click();
    await reader.selectOption("");
    await page.reload();
    await summary.waitFor();
    await summary.click();
    assert.equal(await panel.locator("[data-tool=page_read]").count(),0);
    assert.equal(await panel.locator("[data-tool=web_search]").count(),1);
    assert.equal(records.prefs.readVersion,0);
    assert.equal(calls.filter(x=>x==="chat").length,10);
    assert.equal(reads.length,3,"reopening never replays a reply");
    await close();
    await temporarySends();
  }
  return {check,receive};
};
