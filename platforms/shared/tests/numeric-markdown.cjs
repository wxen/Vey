// SPDX-License-Identifier: MIT
// The text split for strong spans must leave a literal multiplication sign intact.
"use strict";
const assert=require("node:assert/strict");
const {setup}=require("./context.cjs");
let checks=0;
for(const host of ["android","windows"])for(let locale=0;locale<3;locale++){
  const {api}=setup(host,locale);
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
  inspect("**2*3** and **4*5**","2*3 and 4*5",["2*3","4*5"]);
  inspect("`**2*3**`","**2*3**");
  inspect("**literal <script>2*3</script>**","literal <script>2*3</script>",["literal <script>2*3</script>"]);
}
console.log(checks+" numeric/Markdown cases passed across both hosts and three languages.");
