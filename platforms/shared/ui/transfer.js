// SPDX-License-Identifier: MIT
// Strict Vey one-time transfer profile. Neither storage nor network access belongs here.
(() => {
"use strict";
const fileLimit=1400000, plainLimit=1048576;
const encoder=new TextEncoder();
const header='{"alg":"dir","enc":"A256GCM","typ":"vey-transfer+jwe"}';
const protectedPart=encode(encoder.encode(header));
const aad=encoder.encode(protectedPart);
const names=new Set(["version","notes","title","text","chat","messages","role","appearance","theme","glass","size"]);
const secretPatterns=[
  /https?:\/\/[^/\s?#]+@/i,
  /-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----/i,
  /(?:^|[^a-z0-9])(?:sk[-_]|gh[pours]_|github_pat_|xox[baprs]-|hf_|rk_live_|AKIA|AIza|glpat-|xapp-|sk_live_|eyJ)[A-Za-z0-9_.-]{10,}/i,
  /(?:^|[^a-z0-9])(?:api[-_ ]?key|password|passphrase|secret|authorization|private[-_ ]?key|(?:access|refresh|auth|bot)[-_ ]?token|token)["']?\s*[:=]\s*["']?\S+/i,
  /(?:^|[^a-z0-9])(?:bearer|basic)\s+[A-Za-z0-9_+/=.-]{6,}/i,
  /(?:密码|密钥|令牌|口令|金钥|パスワード|秘密鍵)\s*[=:：]\s*\S+/u
];
function fail(error="transferInvalid") {throw {error};}
const valid=condition=>{if(!condition) fail();};
const bounded=condition=>{if(!condition) fail("transferLarge");};
function supported() {
  return globalThis.isSecureContext!==false && typeof globalThis.crypto?.getRandomValues==="function"
    && typeof globalThis.crypto?.subtle?.importKey==="function";
}
function encode(bytes) {
  const pieces=[];
  for(let i=0;i<bytes.length;i+=16384)
    pieces.push(String.fromCharCode(...bytes.subarray(i,i+16384)));
  return btoa(pieces.join("")).replace(/\+/g,"-").replace(/\//g,"_").replace(/=+$/,"");
}
function decode(token,bytes) {
  valid(typeof token==="string" && token.length>0 && token.length%4!==1 && !/[^A-Za-z0-9_-]/.test(token));
  if(bytes!==undefined) valid(token.length===Math.ceil(bytes*4/3));
  const normalized=token.replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-token.length%4)%4);
  let binary;
  try {binary=atob(normalized);} catch {fail();}
  const out=new Uint8Array(binary.length);
  for(let i=0;i<out.length;i++)out[i]=binary.charCodeAt(i);
  valid((bytes===undefined || out.length===bytes) && encode(out)===token);
  return out;
}
function shape(value,required,optional=[]) {
  valid(value && typeof value==="object" && !Array.isArray(value)
    && (Object.getPrototypeOf(value)===Object.prototype || Object.getPrototypeOf(value)===null));
  const keys=Object.keys(value);
  valid(required.every(k=>keys.includes(k)) && keys.every(k=>required.includes(k)||optional.includes(k)));
}
function text(value,limit,blank=false) {
  valid(typeof value==="string" && (blank || value.trim().length>0) && !value.includes("\0"));
  bounded(value.length<=limit && encoder.encode(value).length<=limit);
  for(let i=0;i<value.length;i++) {
    const c=value.charCodeAt(i);
    if(c>=0xd800 && c<=0xdbff) {
      const low=value.charCodeAt(++i);
      valid(low>=0xdc00 && low<=0xdfff);
    } else valid(c<0xdc00 || c>0xdfff);
  }
  if(secretPatterns.some(pattern=>pattern.test(value)))fail("transferSecret");
  return value;
}
function validate(payload) {
  shape(payload,["version","notes"],["chat","appearance"]);
  valid(payload.version===1 && Array.isArray(payload.notes));
  bounded(payload.notes.length<=64);
  let total=0;
  function checked(...args) {
    const value=text(...args);
    total+=encoder.encode(JSON.stringify(value)).length;
    bounded(total<=plainLimit);
    return value;
  }
  const out={version:1,notes:Array.from(payload.notes,n=>{
    shape(n,["title","text"]);
    return {title:checked(n.title,1024,true),text:checked(n.text,8192)};
  })};
  if(Object.prototype.hasOwnProperty.call(payload,"chat")) {
    const c=payload.chat;
    shape(c,["title","messages"]);
    valid(Array.isArray(c.messages)&&c.messages.length>0);
    bounded(c.messages.length<=500);
    const messages=Array.from(c.messages,m=>{
      shape(m,["role","text"]);
      valid(m.role==="user"||m.role==="assistant");
      return {role:m.role,text:checked(m.text,131072)};
    });
    valid(messages.some(m=>m.role==="user"));
    out.chat={title:checked(c.title,1024,true),messages};
  }
  if(Object.prototype.hasOwnProperty.call(payload,"appearance")) {
    const a=payload.appearance;
    shape(a,["theme","glass","size"]);
    valid(["system","dark","light"].includes(a.theme) && typeof a.glass==="boolean" &&
      Number.isInteger(a.size) && a.size>=14 && a.size<=24);
    out.appearance={theme:a.theme,glass:a.glass,size:a.size};
  }
  valid(out.chat || out.notes.length || out.appearance);
  return out;
}

// Check shape depth and duplicate keys before JSON.parse can collapse them.
// Quotes inside text are skipped. JSON.parse still enforces the JSON grammar.
function scanJSON(raw) {
  const stack=[];
  let containers=0,punctuation=0;
  for(let i=0;i<raw.length;i++) {
    const c=raw[i];
    if(c==='"') {
      const start=i;
      for(++i;i<raw.length;i++) {
        if(raw[i]==="\\") {i++;continue;}
        if(raw[i]==='"')break;
      }
      valid(i<raw.length);
      let next=i+1;
      while(next<raw.length && " \t\r\n".includes(raw[next]))next++;
      if(raw[next]===":") {
        const keys=stack[stack.length-1];
        valid(keys && i-start<=80);
        const name=JSON.parse(raw.slice(start,i+1));
        valid(names.has(name) && !keys.has(name));
        keys.add(name);
      }
    } else if(c==="{"||c==="[") {
      valid(++containers<=570 && stack.length<4);
      stack.push(c==="{"?new Set():null);
    } else if(c==="}"||c==="]") {
      valid(stack.length>0 && (c==="}" ? stack.pop() instanceof Set : stack.pop()===null));
    } else if(c===":"||c===",") {
      valid(++punctuation<=3000);
    } else if(c==="-" || (c>="0"&&c<="9")) {
      const start=i;
      while(i+1<raw.length && /[0-9eE+.-]/.test(raw[i+1]))i++;
      valid(/^(?:1|1[4-9]|2[0-4])$/.test(raw.slice(start,i+1)));
    }
  }
  valid(!stack.length);
}
function parse(bytes) {
  bounded(bytes.byteLength<=plainLimit);
  let parsed;
  try {
    const raw=new TextDecoder("utf-8",{fatal:true,ignoreBOM:true}).decode(bytes);
    scanJSON(raw);
    parsed=JSON.parse(raw);
  } catch { fail(); }
  return validate(parsed);
}
function inspect(compact) {
  valid(typeof compact==="string");
  bounded(compact.length<=fileLimit);
  valid(compact.startsWith(protectedPart+"..") && !/[^A-Za-z0-9_.-]/.test(compact));
  let dots=0;
  for(let i=0;i<compact.length;i++)if(compact[i]===".")valid(++dots<=4);
  valid(dots===4);
  const [a,b,c,d,e]=compact.split(".");
  valid(a===protectedPart && b==="" && c.length===16 && d.length>0 && e.length===22);
  bounded(d.length<=Math.ceil(plainLimit*4/3));
  return {iv:decode(c,12),cipher:decode(d),tag:decode(e,16)};
}
async function seal(value) {
  if(!supported())fail("transferUnavailable");
  const profile=validate(value);
  const data=encoder.encode(JSON.stringify(profile));
  const secret=new Uint8Array(32);
  try {
    bounded(data.length<=plainLimit);
    crypto.getRandomValues(secret);
    const iv=crypto.getRandomValues(new Uint8Array(12));
    const aes=await crypto.subtle.importKey("raw",secret,"AES-GCM",false,["encrypt"]);
    const result=new Uint8Array(await crypto.subtle.encrypt({name:"AES-GCM",iv,additionalData:aad,tagLength:128},aes,data));
    const compact=[protectedPart,"",encode(iv),encode(result.subarray(0,-16)),encode(result.subarray(-16))].join(".");
    bounded(compact.length<=fileLimit);
    return {compact,key:encode(secret)};
  } finally {data.fill(0);secret.fill(0);}
}
async function open(compact,key) {
  if(!supported())fail("transferUnavailable");
  const {iv,cipher,tag}=inspect(compact);
  valid(typeof key==="string" && key.length<=256);
  const normalized=key.replace(/^[ \r\n]+|[ \r\n]+$/g,"");
  let clear;
  try {
    const raw=decode(normalized,32);
    const combined=new Uint8Array(cipher.length+tag.length);
    combined.set(cipher);combined.set(tag,cipher.length);
    try {
      const aes=await crypto.subtle.importKey("raw",raw,"AES-GCM",false,["decrypt"]);
      clear=new Uint8Array(await crypto.subtle.decrypt({name:"AES-GCM",iv,additionalData:aad,tagLength:128},aes,combined));
    } finally {raw.fill(0);}
  } catch {fail("transferAuth");}
  try {return parse(clear);} finally {clear.fill(0);}
}
Object.defineProperty(globalThis,"VeyTransfer",{value:Object.freeze({
  supported,validate,parse,seal,open,inspect,protectedPart,fileLimit,plainLimit
})});
})();
