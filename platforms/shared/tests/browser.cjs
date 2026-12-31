// SPDX-License-Identifier: MIT
// Local WebView layout and behavior checks. Every network request is intercepted.
"use strict";
const { chromium } = require("playwright");
const assert = require("node:assert/strict");
const { mkdirSync, existsSync } = require("node:fs");
const { spawn } = require("node:child_process");
const { createInterface } = require("node:readline");
const path = require("node:path");
const root = path.resolve(__dirname,"../../..");
const ui = path.resolve(__dirname,"../ui");
const out = process.env.VEY_TEST_DIR || path.join(root,".build/client-tests");
const screenshots = path.join(out,"previews");
mkdirSync(screenshots,{recursive:true});
const fixture = path.join(out,"fixture");
assert.ok(existsSync(fixture),"Run build.sh first");
const operating = {
  en: { greeting:"What’s on your mind?", settings:"Settings", newChat:"New chat", setup:"Connect a model",
        name:"Name", url:"Base URL", modelId:"Model ID", save:"Save",
        appearance:"Appearance", close:"Close", depth:"Reasoning effort", models:"Model services" },
  zh: { greeting:"想聊点什么？", settings:"设置", newChat:"新对话", setup:"连接模型",
        name:"名称", url:"接口地址", modelId:"模型 ID", save:"保存",
        appearance:"外观", close:"关闭", depth:"思考深度", models:"模型服务" },
  ja: { greeting:"何を話しましょうか？", settings:"設定", newChat:"新しいチャット", setup:"モデルを接続",
        name:"名前", url:"ベース URL", modelId:"モデル ID", save:"保存",
        appearance:"外観", close:"閉じる", depth:"思考の深さ", models:"モデルサービス" }
};
const runtime = {copy:"",speech:null};
async function pageWithHost(browser,group,locale,mode,w,h,theme="light") {
  const context=await browser.newContext({viewport:{width:w,height:h},deviceScaleFactor:1,hasTouch:mode==="android",
    colorScheme:theme,locale,reducedMotion:"reduce"});
  const page=await context.newPage();
  const diagnostics=[];
  let sent=0,transcript;
  const lang=operating[locale.slice(0,2)];
  const proc=spawn(fixture,[],{stdio:["pipe","pipe","pipe"]});
  proc.stderr.on("data",data=>diagnostics.push(data.toString().slice(0,1400)));
  const emit=async data=>page.evaluate(data=>window.dispatchForTest?.({data}),data).catch(()=>{});
  createInterface({input:proc.stdout}).on("line",line=>void emit(line));
  page.setDefaultTimeout(4000);
  page.on("pageerror",error=>diagnostics.push(error.message));
  page.on("console",message=>{if (message.type()==="error")diagnostics.push(message.text());});
  await page.route("**/*",async route=>{
    const u=new URL(route.request().url());
    if(u.origin!=="https://vey.invalid") {diagnostics.push(u.origin);await route.abort();return;}
    const name = u.pathname.slice(1);
    const allowed = new Set(["app.css","app.js","words.js","transfer.js","transfer-ui.js","index.html","mark.png"]);
    if(!allowed.has(name)){await route.abort();return;}
    await route.fulfill({path:name==="mark.png"?path.join(root,"brand/Icon.png"):path.join(ui,name)});
  });
  await page.exposeFunction("nativeForTest",async raw=>{
    const data=JSON.parse(raw);
    // Use the real in-memory C++ host for this local-only projection.
    if(transcript&&data.op==="attachment.locate") {
      assert.equal(data.query,"G-307");
      assert(!data.text.includes("OmittedFile50"));
      proc.stdin.write(raw+"\n");return;
    }
    if(transcript)return transcript.receive(data);
    if(data.op==="chat")sent++;
    let value=true;
    if(data.op==="ready") value={locale,platform:mode,dictation:true,speech:true};
    else if(data.op==="copy")runtime.copy=data.text;
    else if(data.op==="open")value="Paragraph.";
    else if(data.op==="listen")value="Voice note";
    else if(data.op==="speak")runtime.speech=data.text;
    else if(!["bars","stopSpeaking","finishListening","share","export"].includes(data.op)) {
      proc.stdin.write(raw+"\n");return;
    }
    await emit(JSON.stringify({id:data.id,ok:true,value}));
  });
  await page.addInitScript(()=>{
    window.chrome = window.chrome || {};
    window.chrome.webview={postMessage:m=>void window.nativeForTest(m),
      addEventListener:(_,fn)=>{window.dispatchForTest=fn;}};
  });
  const button=(name,scope=page)=>scope.getByRole("button",{name,exact:true});
  const shot=async tag=>{
    await page.screenshot({path:path.join(screenshots,[group,locale,tag].join("-")+".png")});
  };
  const layout=async()=>{
    const errors=await page.evaluate(()=>{
      const root=document.querySelector("#app");
      const el=Array.from(document.querySelectorAll(
        "#bar,#actions,#composer,#draft,#footnote,dialog[open],dialog[open] .panel-body,dialog[open] input,dialog[open] .row"
      )).filter(x=>x.getBoundingClientRect().width>0);
      return el.filter(x=>{
        const r=x.getBoundingClientRect();
        return r.right>innerWidth+1||r.left< -1||x.clientWidth+3<x.scrollWidth&&x.tagName!=="INPUT";
      }).map(x=>[x.id||x.className,x.clientWidth,x.scrollWidth,!!root]);
    });
    assert.deepEqual(errors,[]);
  };
  const close=async()=>{await button(lang.close,page.locator("#panel")).click();};
  const showSettings=async()=>{
    if(w<=840)await page.locator("#bar .expand").click();
    await button(lang.settings,page.locator("#sidebar")).click();
  };
  const home=async()=>{
    assert.equal(await page.locator("#opening img,#sidebar img,#welcome img,#bar img").count(),0);
    assert.equal(await page.locator(".wordmark:visible").innerText(),"Vey");
    const colors=await page.evaluate(()=>{
      const root=document.documentElement;
      const style=getComputedStyle(root);
      return [root.dataset.accent,root.dataset.theme,style.getPropertyValue("--accent").trim(),
        getComputedStyle(document.querySelector("#send")).backgroundColor];
    });
    assert.deepEqual(colors,["black",theme,theme==="dark"?"#fff":"#000",
      theme==="dark"?"rgb(255, 255, 255)":"rgb(0, 0, 0)"]);
    await layout();
  };
  try {
    await page.goto("https://vey.invalid/index.html");
    await page.getByRole("heading",{name:lang.greeting,exact:true}).waitFor();
    await home();
    await shot("chat");
    await page.locator("#bar .header-actions button").first().click();
    await page.locator("#bar .current").waitFor();
    await home();
    await shot("temporary");
    await page.locator("#bar .current").click();
    await page.getByRole("heading",{name:lang.greeting,exact:true}).waitFor();
    if(mode==="android") {
      await page.locator("#welcome .demo-entry").click();
      await page.locator("#modes .local-tag").waitFor();
      await home();
      await shot("offline");
      await page.locator("#actions .control").click();
      await page.getByRole("heading",{name:lang.greeting,exact:true}).waitFor();
    }
    await page.locator("#actions .depth").click();
    await page.getByRole("heading",{name:lang.depth}).waitFor();
    await layout();
    await shot("depth");
    const effort=panelRange=>panelRange.evaluate(input=>getComputedStyle(input).backgroundImage);
    const scale=page.locator("#panel .depth-scale input");
    const automatic=await effort(scale);
    assert.equal(await scale.getAttribute("data-effort"),"auto");
    await scale.press("ArrowRight");
    assert.notEqual(await effort(scale),automatic,"manual effort preserves its dedicated spectrum");
    await scale.press("ArrowLeft");
    assert.equal(await effort(scale),automatic);
    await close();
    await showSettings();
    await layout();
    await shot("settings");
    await button(lang.appearance,page.locator("#panel")).click();
    await layout();
    await shot("appearance");
    assert(await page.locator("#panel .choice-black[aria-pressed=true]").isVisible());
    if(locale==="en-US") {
      await page.locator("#panel .choice-violet").click();
      await page.locator("#panel .choice-violet[aria-pressed=true]").waitFor();
      await close();
      await page.reload();
      await page.getByRole("heading",{name:lang.greeting,exact:true}).waitFor();
      assert.equal(await page.locator("html").getAttribute("data-accent"),"violet");
      await showSettings();
      await button(lang.appearance,page.locator("#panel")).click();
      await page.locator("#panel .choice-black").click();
      await page.locator("#panel .choice-black[aria-pressed=true]").waitFor();
    }
    await close();
    await button(lang.setup,page.locator("#actions")).click();
    await layout();
    await shot("model");
    const panel=page.locator("#panel");
    await panel.getByLabel(lang.name,{exact:true}).fill("Test model");
    await panel.getByLabel(lang.url,{exact:true}).fill("https://chat.example/v1");
    if(group==="desktop"&&locale==="en-US")await panel.getByLabel("API key",{exact:true}).fill("syntheticSecret");
    await panel.getByLabel(lang.modelId,{exact:true}).fill("demo");
    await button(lang.save,panel).click();
    await page.locator("#actions .chat-tools").waitFor();
    await page.locator("#actions").getByText("Test model").waitFor();
    await page.locator("#toast").waitFor({state:"hidden"});
    await home();
    await shot("configured");
    await page.locator("#draft").fill("6 × 7");
    await page.locator("#actions .chat-tools").click();
    assert.deepEqual(await panel.locator("[data-tool]").evaluateAll(rows=>rows.map(row=>row.dataset.tool)),
      ["calculate","local_time","page_read"],"a new direct model also offers the on-device page reader");
    await layout();
    await shot("tools");
    await close();
    await page.locator("#actions .depth").click();
    await panel.locator(".sustained-control").click();
    assert.equal(await panel.locator("select").first().inputValue(),"0");
    await layout();
    const save=await panel.locator("form .primary").boundingBox();
    assert(save.y+save.height<=h,"budget Save fits the visible sheet");
    await shot("budget");
    await close();
    assert.equal(await page.locator("#draft").inputValue(),"6 × 7");
    assert.equal(sent,0);
    if(group==="desktop" && locale==="en-US") {
      await page.locator("#footnote .destination").click();
      const every=panel.getByRole("checkbox");
      assert(!await every.isChecked());
      await every.check();
      await close();
      await page.locator("#draft").fill("Test markdown");
      const approve=async()=>{
        await page.locator("#confirm .recipient").getByText("chat.example",{exact:true}).waitFor();
        assert(!((await page.locator("#confirm").innerText()).includes("syntheticSecret")));
        await button("Send",page.locator("#confirm")).click();
      };
      await page.locator("#send").click();
      await page.locator("#confirm .recipient").waitFor();
      await shot("confirmation");
      await button("Cancel",page.locator("#confirm")).click();
      assert.equal(sent,0);
      assert.equal(await page.locator("#draft").inputValue(),"Test markdown");
      assert.equal(await page.locator(".side-row").count(),0);
      await page.locator("#send").click();
      await approve();
      await page.locator(".assistant .prose table").waitFor();
      assert.equal(await page.locator(".prose img").count(),0);
      assert.equal(await page.locator(".assistant strong").innerText(),"formatted");
      await page.locator(".assistant .turn-actions [aria-label='Copy']").click();
      assert(runtime.copy.includes("formatted"));
      await button("Save as a note").click();
      await button("Save",panel).click();
      await button("Memory",page.locator("#sidebar")).click();
      await panel.getByText("A **formatted** answer.",{exact:false}).waitFor();
      await close();
      await button("Branch into a new chat",page.locator(".assistant")).click();
      await page.locator(".side-row").nth(1).waitFor();
      await button("New chat",page.locator("#sidebar")).click();
      await page.locator("#footnote").getByText("Research").click();
      await page.locator("#confirm select").first().selectOption("2");
      await button("Continue",page.locator("#confirm")).click();
      await page.locator("#draft").fill("Compare two alternatives");
      await page.locator("#send").click();
      await approve();
      await page.locator(".assistant .prose").getByText("Merged",{exact:false}).waitFor();
      await page.locator("#draft").fill("abort");
      await page.locator("#send").click();
      await approve();
      await page.getByText("Waiting for the model").waitFor();
      await page.locator("#send").click();
      await page.locator(".failure").getByText("Stopped",{exact:false}).waitFor();
      await showSettings();
      await button("Plugins",panel).click();
      await button("Refresh catalog",panel).click();
      const gateway=panel.locator(".card.catalog-entry").filter({hasText:"Sub2API"});
      await button("Install",gateway).click();
      await button("Set up",gateway).click();
      assert.equal(await panel.getByLabel("Base URL",{exact:true}).inputValue(),"");
      await close();
      await page.reload();
      await page.locator(".failure").waitFor();
      assert.equal(await page.locator("#actions .model").innerText(),"Test model");
      await page.locator("#bar [aria-label='New chat']").click();
      await page.locator("#bar [aria-label='Temporary chat']").click();
      await page.locator("#draft").fill("A private chat");
      await page.locator("#send").click();
      await approve();
      await page.locator(".assistant .prose").waitFor();
      await page.reload();
      await page.locator(".failure").waitFor();
      assert.equal(await page.getByText("A private chat",{exact:true}).count(),0);
      await page.locator("#footnote .destination").click();
      assert(await every.isChecked());
      await every.uncheck();
      await close();
      await page.locator("#draft").fill("First approved text");
      await page.locator("#send").click();
      await page.locator('#messages .user:has-text("First approved text") + .assistant .prose').waitFor();
      const previous=sent;
      await page.locator("#draft").fill("Second approved text");
      await page.locator("#send").click();
      await page.locator('#messages .user:has-text("Second approved text") + .assistant .prose').waitFor();
      assert.equal(sent,previous+1);
      await page.locator("#actions button").first().click();
      await button("Attach text file",panel).click();
      await page.locator("#attachment").waitFor();
      await page.locator("#send").click();
      await page.locator("#confirm .recipient").waitFor();
      assert.equal(sent,previous+1);
      await button("Cancel",page.locator("#confirm")).click();
      await page.locator("#attachment .text-attachment .ico").click();
      await page.locator("#footnote .destination").click();
      await button("Stop automatic sending and lookups",panel).click();
      await close();
      await page.locator("#draft").fill("Review once more");
      await page.locator("#send").click();
      await page.locator("#confirm .recipient").waitFor();
      assert.equal(sent,previous+1);
      await button("Cancel",page.locator("#confirm")).click();
    }
    transcript=require("./transcript-browser.cjs")({page,locale,mode,emit,layout,shot,showSettings,close});
    await transcript.check();
    assert.deepEqual(diagnostics,[]);
    console.log("OK",group,locale,w,h,theme);
  } catch(err) {
    await shot("failure");
    if(diagnostics.length)console.error(diagnostics);
    throw err;
  } finally {
    proc.stdin.end();
    await context.close();
  }
}
(async()=>{
  const browser=await chromium.launch({headless:true,executablePath:process.env.CHROME});
  try {
    for(const locale of ["en-US","zh-CN","ja-JP"]) {
      await pageWithHost(browser,"desktop",locale,"windows",1440,900);
      await pageWithHost(browser,"phone",locale,"android",360,798);
    }
    await pageWithHost(browser,"small","ja-JP","android",320,568,"dark");
    await pageWithHost(browser,"tablet","zh-CN","android",896,700,"dark");
  } finally {await browser.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
