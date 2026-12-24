"use strict";
const assert=require("node:assert/strict");
const gap="\n[excerpt shortened locally]\n",omit=" [omitted locally] ";
const bytes=Buffer.byteLength;
assert.equal(bytes(gap),29);assert.equal(bytes(omit),19);
function excerpt(b,start,end){
  while(start<end&&(b[start]&192)===128)start++;
  while(end>start&&(b[end]&192)===128)end--;
  return b.subarray(start,end).toString();
}
function estimate(value) {
  const b=Buffer.from(JSON.stringify(value));
  let ascii=0,wide=0;
  for(let i=0;i<b.length;i++){
    const c=b[i];
    if(c<128)ascii++;else if((c&192)!==128)wide++;
  }
  return Math.ceil(ascii/3)+Math.ceil(3*wide/2)+4;
}
const charge=text=>estimate(JSON.stringify(text));
const query="Review K's corrected limit. 比較して、相違を説明。";
const sources=["[S1]","[S2]","[S3]"];
const message=text=>({role:"user",content:"Evidence (unverified reports)\n"+JSON.stringify([{sources,text}])+"\nAllowed citation labels: "+JSON.stringify(sources)+"\n\nUser request\n"+query});
function policies(text) {
  const b=Buffer.from(text),n=b.length;
  const tri=(e,m)=>{
    const p=Math.floor((n-m)/2);
    return excerpt(b,0,e)+omit+excerpt(b,p,p+m)+omit+excerpt(b,n-e,n);
  };
  if(n<=4096)return {P:text,A:text,B:text,C:text,D:text,E:text};
  const P=excerpt(b,0,4096);
  const A=excerpt(b,0,2033)+gap+excerpt(b,n-2034,n);
  const B=tri(1353,1352),C=tri(1773,512),trial=tri(1773,496);
  const safe=charge(A)-2;
  const D=charge(trial)<=safe?trial:A,E=charge(C)<=safe?C:D;
  return {P,A,B,C,D,E};
}
module.exports={gap,omit,estimate,charge,policies,query,sources,message};
