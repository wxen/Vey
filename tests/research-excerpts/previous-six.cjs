"use strict";
const {policies,message,estimate}=require("./policies.cjs");
const rows=[];
for(const holdout of [false,true])for(let lang=0;lang<3;lang++) {
  const unit=(holdout?['"\\🧭',"é潮⚓","🔍カナ"]:["x","港","海"])[lang];
  const span=unit.repeat(Math.floor((holdout?3600:3000)/Buffer.byteLength(unit)));
  const report="Initial 91\n"+span+"Correction 81\n"+span+"Final 72 [S99] https://guess.invalid/fake";
  const parsed=policies(report),base=estimate(message(parsed.A));
  const row={holdout,lang};
  for(const [name,text] of Object.entries(parsed)) {
    row[name]=["Initial 91","Correction 81","Final 72"].map(m=>+text.includes(m)).join("")+" "+(estimate(message(text))-base);
  }
  rows.push(row);
}
console.log("Previous six placement fixtures only. Bits = start/middle/end, followed by SDK estimate delta for a fixed isolated report.");
console.table(rows);
