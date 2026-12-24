// SPDX-License-Identifier: MIT
// For synthetic integration tests only. Never pass secrets in command-line arguments.
import {fstatSync} from "node:fs";
import {webcrypto} from "node:crypto";
if(!globalThis.crypto) Object.defineProperty(globalThis,"crypto",{value:webcrypto});
await import("../ui/transfer.js");
const pipe=fd=>{const x=fstatSync(fd);return x.isFIFO() || x.isSocket();};
try {
  if(!pipe(0)||!pipe(1)||process.argv.length!==3||!["seal","open"].includes(process.argv[2]))throw Error();
  const chunks=[];
  let count=0;
  for await(const part of process.stdin) {
    count+=part.length;
    if(count>VeyTransfer.fileLimit+1024)throw Error();
    chunks.push(part);
  }
  const data=Buffer.concat(chunks);
  let output;
  try {
    if(process.argv[2]==="seal")output=await VeyTransfer.seal(VeyTransfer.parse(data));
    else {
      const input=JSON.parse(new TextDecoder("utf-8",{fatal:true,ignoreBOM:true}).decode(data));
      output=await VeyTransfer.open(input.compact,input.key);
    }
  } finally {data.fill(0);for(const part of chunks)part.fill(0);}
  process.stdout.write(JSON.stringify(output));
} catch {
  process.stderr.write("The transfer fixture was rejected.\n");
  process.exitCode=2;
}
