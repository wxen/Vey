// SPDX-License-Identifier: MIT
// The bundled documents and in-process UI doubles are the only inputs.
"use strict";
const assert=require("node:assert/strict"),fs=require("node:fs"),path=require("node:path");
const {setup}=require("../../shared/tests/context.cjs");
const files={en:"PRIVACY.md",zh:"PRIVACY.zh-CN.md",ja:"PRIVACY.ja.md"};
const policy=code=>fs.readFileSync(path.resolve(__dirname,"../../..",files[code]),"utf8");

async function check(lang,confirmEvery) {
  const windows=setup("windows",lang);
  windows.api.settings();
  assert(!windows.panel.textContent.includes(windows.t("privacyPolicy")));
  const {api,panel,bridge,requests,button,t}=setup("android",lang,{prefs:{confirmEvery}});
  // A reader must be able to find the real review switch in each locale.
  const own=policy(Object.keys(files)[lang]);
  for(const key of ["sendPrivacy","confirmEvery","reportAI"])assert(own.includes(t(key)),key);
  assert(own.includes("DeepSeek"));
  if(lang===0)assert(own.includes("## Android AI reports and deletion"));
  const before=JSON.stringify(api.scope().preferences);
  api.settings();
  const start=requests.length;
  bridge.privacyPolicy=(q,done)=>done(policy(q.locale));
  await button("privacyPolicy").click();
  const select=panel.querySelector("select");
  assert.equal(select.value,Object.keys(files)[lang]);
  const show=code=>{select.value=code;return select.events.change({});};
  for(const code of Object.keys(files)) {
    await show(code);
    const article=panel.querySelector(".prose"),source=policy(code);
    assert.equal(article.lang,code);
    for(const m of source.matchAll(/^#{1,3} (.+)$/gm))assert(article.textContent.includes(m[1].trim()));
    for(const m of source.matchAll(/\]\((https?:\/\/[^)]+|mailto:[^)]+)\)/g))assert(article.textContent.includes(m[1].replace(/^mailto:/,"")));
    assert(article.querySelector("table")&&!article.querySelector("a")&&!article.querySelector("button"));
  }
  let delayed;
  bridge.privacyPolicy=({locale},done)=>{
    if(locale==="en")delayed=done;
    else done("# Test\n\n[Mail](mailto:sample@example.invalid) <script>example</script>");
  };
  const stale=show("en");await show("zh");delayed("STALE");await stale;
  assert(panel.textContent.includes("sample@example.invalid")&&!panel.querySelector("script")&&!panel.textContent.includes("STALE"));
  bridge.privacyPolicy=(_,done)=>done(null,"file");
  await show("ja");
  assert(panel.textContent.includes(t("policyUnavailable"))&&!panel.querySelector(".prose"));
  for(const q of requests.slice(start)) {
    assert.deepEqual(Object.keys(q).sort(),["id","locale","op"]);
    assert.equal(q.op,"privacyPolicy");
  }
  assert.equal(JSON.stringify(api.scope().preferences),before);
  api.back();
  assert.equal(panel.attrs["aria-label"],t("settings"));
}
(async()=>{
  for(let lang=0;lang<3;lang++)for(const strict of [false,true])await check(lang,strict);
  console.log("Offline Android policy, language switching and Windows isolation passed.");
})().catch(e=>{console.error(e);process.exitCode=1;});
