// SPDX-License-Identifier: MIT
// Synthetic fixtures only. Never print keys, payloads or generated envelopes.
import { createCipheriv, createDecipheriv, randomBytes, webcrypto } from "node:crypto";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
if(!globalThis.crypto)Object.defineProperty(globalThis,"crypto",{value:webcrypto});
await import("../ui/transfer.js");
await import("../ui/transfer-ui.js");
const codec=globalThis.VeyTransfer;
const ui=globalThis.VeyTransferUI;
const fixed='{"alg":"dir","enc":"A256GCM","typ":"vey-transfer+jwe"}';
const ascii=Buffer.from(fixed).toString("base64url");
let checks=0;
function check(pass,label) {
  checks++;
  if(!pass)throw Error("Transfer check failed: "+label);
}
const equal=(a,b)=>JSON.stringify(a)===JSON.stringify(b);
async function reject(fn,label) {
  try {await fn();}catch{checks++;return;}
  throw Error("Unexpected transfer acceptance: "+label);
}
const sample={version:1,notes:[{title:"航线",text:"North pier"}],
  chat:{title:"Trip",messages:[{role:"user",text:"どこ？"},{role:"assistant",text:"北港"}]},
  appearance:{theme:"light",glass:true,size:17}};
function note(text) {return {version:1,notes:[{title:"",text}]};}
const message=(text,role="user")=>({version:1,notes:[],chat:{title:"",messages:[{role,text}]}});

// Interoperability reference using the platform's established AES-GCM implementation.
function fixture(plain) {
  const key=randomBytes(32),iv=randomBytes(12),cipher=createCipheriv("aes-256-gcm",key,iv);
  cipher.setAAD(Buffer.from(ascii));
  const content=Buffer.concat([cipher.update(plain),cipher.final()]);
  const tag=cipher.getAuthTag();
  const compact=[ascii,"",iv.toString("base64url"),content.toString("base64url"),tag.toString("base64url")].join(".");
  return {compact,key:key.toString("base64url")};
}
function reference({compact,key}) {
  const [h,k,v,c,t]=compact.split(".");
  check(h===ascii && k==="","direct-mode header");
  const reader=createDecipheriv("aes-256-gcm",Buffer.from(key,"base64url"),Buffer.from(v,"base64url"));
  reader.setAuthTag(Buffer.from(t,"base64url"));
  reader.setAAD(Buffer.from(h,"ascii"));
  return JSON.parse(Buffer.concat([reader.update(Buffer.from(c,"base64url")),reader.final()]).toString("utf8"));
}
const sealed=await codec.seal(sample);
const other=await codec.seal(sample);
check(codec.protectedPart===ascii,"header bytes");
check(sealed.key.length===43 && sealed.key!==other.key,"per-export key");
check(sealed.compact!==other.compact&&!sealed.compact.includes(sealed.key),"separation");
check(sealed.compact.split(".")[2]!==other.compact.split(".")[2],"per-export IV");
check(equal(reference(sealed),sample),"independent reader");
const external=fixture(Buffer.from(JSON.stringify(sample)));
check(equal(await codec.open(external.compact,external.key),sample),"independent writer");
check(equal(await codec.open(sealed.compact," \n"+sealed.key+"\r\n "),sample),"outer key whitespace");
const parts=sealed.compact.split(".");
function replacePart(i,value){const next=[...parts];next[i]=value;return next.join(".");}
for(const wire of [
    " "+sealed.compact,sealed.compact+"\n","\ufeff"+sealed.compact,sealed.compact+".",
    replacePart(0,ascii+"="),replacePart(0,Buffer.from(fixed+" ").toString("base64url")),
    replacePart(1,"AQ"),replacePart(2,parts[2].slice(1)),replacePart(3,parts[3]+"="),
    replacePart(3,""),replacePart(4,parts[4].slice(1)),replacePart(4,parts[4].slice(0,-1)+"_"),
    replacePart(3,(parts[3][0]==="A"?"B":"A")+parts[3].slice(1)),"a".repeat(codec.fileLimit+1),
    "plain text",JSON.stringify(sample)
  ])await reject(()=>codec.open(wire,sealed.key),"invalid compact");
for(const key of [other.key,sealed.key+"=",sealed.key.slice(1),sealed.key.slice(0,-1)+"_",null,""]) {
  await reject(()=>codec.open(sealed.compact,key),"invalid key");
}
for(const invalid of [
    {},null,{version:1,notes:[]},{version:2,notes:[{title:"",text:"note"}]},
    {...sample,url:"https://example.invalid"},{...sample,notes:null},{...sample,appearance:null},
    {...sample,chat:{...sample.chat,privateMode:false}},{...sample,chat:{title:"x",messages:[]}},
    {...sample,chat:{title:"",messages:[{role:"user",text:"x",id:"abc"}]}},
    message("system","system"),message("only assistant","assistant"),message("tool","tool"),message("\n "),
    {...sample,notes:[{title:"",text:"normal",enabled:true}]},
    {...sample,notes:Array.from({length:65},()=>({title:"",text:"note"}))},
    {...sample,chat:{title:"",messages:Array.from({length:501},()=>({role:"user",text:"note"}))}},
    {...sample,appearance:{...sample.appearance,theme:"custom"}},
    {...sample,appearance:{...sample.appearance,size:24.1}},
    {...sample,appearance:{...sample.appearance,size:13}},
    {...sample,appearance:{...sample.appearance,glass:1}},
    {...sample,appearance:{...sample.appearance,provider:"example"}},
    {...sample,chat:{...sample.chat,title:"X".repeat(1025)}},
    note(""),note("a\0b"),note("🔭".repeat(2049)),note("\ud800"),message("b".repeat(131073)),
    message("https://example:fixture@example.invalid"),note("authorization: synthetic"),
    note("password=synthetic"),note(["-----BEGIN","EC","PRIVATE","KEY-----"].join(" ")),
    message("Bearer "+"S".repeat(12)),message("sk-"+"S".repeat(20)),note("密钥：示例")
  ]) {
    await reject(()=>codec.seal(invalid),"export schema");
    const file=fixture(Buffer.from(JSON.stringify(invalid)));
    await reject(()=>codec.open(file.compact,file.key),"import schema");
  }
for(const bytes of [
  Buffer.from([0xff,0x80]),Buffer.from("\ufeff"+JSON.stringify(sample)),
  Buffer.from('{"version":1,"version":1,"notes":[{"title":"","text":"a"}]}'),
  Buffer.from('{"version":1,"notes":[{"title":"","text":"a","te\\u0078t":"b"}]}'),
  Buffer.from('{"version":1,"notes":[{"title":"","text":"a","__proto__":{}}]}'),
  Buffer.from("[".repeat(1000)+"]".repeat(1000))
]) {
  const file=fixture(bytes);
  await reject(()=>codec.open(file.compact,file.key),"invalid JSON bytes");
}
for(const payload of [
    note("🔭".repeat(2048)),message("汉".repeat(43690)+"ab"),
    {version:1,notes:[],appearance:{theme:"dark",glass:false,size:24}},
    {version:1,notes:[],chat:{title:"Y".repeat(1024),messages:[
      {role:"assistant",text:"First"},{role:"user",text:"Second"},{role:"user",text:"Third"}]}},
    {version:1,notes:Array.from({length:64},()=>({title:"",text:"visible"})),
      chat:{title:"",messages:Array.from({length:500},()=>({role:"user",text:"text"}))},
      appearance:{theme:"system",glass:true,size:14}}
  ]) {
    const file=await codec.seal(payload);
    check(equal(await codec.open(file.compact,file.key),payload),"valid item limits");
}
const max={version:1,notes:[],chat:{title:"",messages:Array.from({length:8},()=>({role:"user",text:""}))}};
for(let i=0;i<7;i++)max.chat.messages[i].text="x".repeat(131072);
max.chat.messages[7].text="x".repeat(codec.plainLimit-Buffer.byteLength(JSON.stringify(max)));
const limit=await codec.seal(max);
check(limit.compact.length===1398216,"maximum envelope size");
check(equal(await codec.open(limit.compact,limit.key),max),"maximum exact byte count");
max.chat.messages[7].text+="x";
await reject(()=>codec.seal(max),"plaintext overflow");
const fake=fixture(Buffer.alloc(codec.plainLimit+1,32));
await reject(()=>codec.open(fake.compact,fake.key),"ciphertext overflow");
const cli=fileURLToPath(new URL("./transfer-interop.mjs",import.meta.url));
function invoke(mode,input) {
  const result=spawnSync(process.execPath,[cli,mode],{input:JSON.stringify(input),encoding:"utf8",maxBuffer:2*1024*1024});
  check(result.status===0&&!result.stderr,"anonymous pipe CLI");
  return JSON.parse(result.stdout);
}
check(equal(invoke("open",invoke("seal",sample)),sample),"pipe-only round trip");

// Legacy notes without a flag retain their behavior. Restricted records never enter the transfer.
check(ui.allowedNote({text:"Legacy"}),"legacy note");
for(const fields of [{enabled:false},{scope:"another"},{expiresAt:1},{private:true},{restricted:true},{expired:true}])
  check(!ui.allowedNote({text:"Note",...fields}),"note excluded");
const labels=["Attached text","已附加文本","添付テキスト"];
const thread={title:"Public",messages:[
  {role:"user",text:"Keep"},{role:"assistant",text:"Response",info:{tokens:1},model:"private model name"},
  {role:"user",text:"Hidden file",photo:{}},{role:"assistant",text:"Hidden response"},
  {role:"user",text:"Question\n\n已附加文本\n\nHidden"},{role:"assistant",text:"File quote"},
  {role:"user",text:"Cancelled"},{role:"assistant",text:"Partial",failure:{error:"cancelled"}},
  {role:"tool",text:"Tool metadata"},{role:"user",text:"Another"},{role:"assistant",text:"Done"}]};
check(ui.visibleChat({...thread,temporary:true},labels)===null,"temporary blocked");
for(const flags of [{private:true},{privateMode:true}])
  check(ui.visibleChat({...thread,...flags},labels)===null,"private blocked");
for(const flags of [{hasAttachment:true},{partial:true},{pending:true},{incomplete:true},{private:true}]) {
  const redacted=ui.visibleChat({title:"Omitted title",messages:[
    {role:"user",text:"Omitted turn",...flags},{role:"assistant",text:"Omitted reply"},
    {role:"user",text:"Visible question"}]},labels);
  check(redacted.title===""&&!JSON.stringify(redacted).includes("Omitted"),"derived title omitted with hidden first turn");
}
const view=ui.visibleChat(thread,labels);
check(view.messages.map(x=>x.text).join("|")==="Keep|Response|Another|Done","safe transcript projection");
check(!JSON.stringify(view).includes("model"),"metadata stripped");
const exported=ui.projection({thread,labels,notes:[{text:"secret",enabled:false},{text:"Legacy"}],
  prefs:{...sample.appearance,instructions:"Hidden",services:[{name:"Private"}]}});
check(exported.profile.notes.length===1 && !JSON.stringify(exported.profile).includes("Hidden"),"allowlisted projection");

const existing={index:{items:[{id:"old",title:"Original"}],last:"old"},
  "thread-old":{id:"old",messages:[{text:"Existing"}]},
  memory:[{id:"m",text:"Existing"}],prefs:{theme:"dark",notes:true,model:"original",instructions:"Keep"}};
function vault(failure) {
  const store=structuredClone(existing);
  let sequence=0,fault=false;
  return {store,uuid:()=>"test-"+(++sequence),title:x=>x,
    rpc:async(op,{record,value})=>{
      if(op==="read")return structuredClone(store[record]??null);
      if(op==="write") {
        if(record===failure&&!fault){fault=true;throw {error:"vault"};}
        store[record]=structuredClone(value);return true;
      }
      if(op==="erase"){delete store[record];return true;}
      throw Error("Unexpected operation");
    }};
}
for(const failure of ["memory","prefs","index"]) {
  const host=vault(failure);
  await reject(()=>ui.writeCopies(sample,host),"storage failure");
  check(equal(existing,host.store),"rollback restores prior data");
}
const host=vault();
const first=await ui.writeCopies(sample,host);
const second=await ui.writeCopies(sample,host);
const transferredHistory=host.store["thread-"+first.index.items[0].id];
check(transferredHistory.messages.length>0&&transferredHistory.messages.every(m=>m.importedHistory===true),
  "imported lines cannot act as fresh user controls");
check(first.index.items[0].id!==second.index.items[0].id,"fresh chat IDs");
check(host.store.index.last==="old"&&host.store.index.items.length===3,"current chat unchanged");
check(host.store.memory.length===3 && !host.store.memory[0].enabled && !host.store.memory[1].enabled,"imported notes disabled");
check(host.store.prefs.notes===true && host.store.prefs.model==="original" && host.store.prefs.instructions==="Keep","network preferences untouched");
check(equal(existing["thread-old"],host.store["thread-old"]),"original chat preserved");
const overflow=vault();
overflow.store.memory=Array.from({length:512},(_,i)=>({id:String(i),text:"saved"}));
await reject(()=>ui.writeCopies(sample,overflow),"note capacity");
check(equal(existing.index,overflow.store.index),"no partial change on limit");
const collision=vault();
collision.uuid=()=>"old";
await reject(()=>ui.writeCopies(sample,collision),"ID collision");
check(equal(existing,collision.store),"no overwrite on collision");
const unicode=vault();
const result=await ui.writeCopies(message("x".repeat(249)+"🔭"),unicode);
check(result.index.items[0].preview.endsWith("🔭"),"scalar-safe index preview");
const orphan=vault();
orphan.store["thread-test-2"]={id:"test-2"};
await reject(()=>ui.writeCopies(message("Visible question"),orphan),"orphan ID collision");
check(orphan.store["thread-test-2"].id==="test-2"&&Object.keys(orphan.store["thread-test-2"]).length===1,
  "unindexed record retained");
const recover=vault("index"),send=recover.rpc;
recover.rpc=async(op,args)=>{
  if(op==="erase")throw {error:"vault"};
  return send(op,args);
};
try {await ui.writeCopies(sample,recover);check(false,"reported rollback failure");}
catch(e){check(e.error==="transferRecovery","explicit recovery notice");}
const missing=vault("index");
delete missing.store.memory;
delete missing.store.prefs;
const pristine=structuredClone(missing.store);
await reject(()=>ui.writeCopies(sample,missing),"rollback fresh records");
check(equal(missing.store,pristine),"rollback removes newly created records");
console.log(checks+" synthetic Web Crypto, schema, projection and storage checks passed.");
