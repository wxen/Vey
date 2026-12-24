#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run the frozen paired comparison on the same CPU companion as the history trial."""
import argparse,asyncio,datetime as dt,hashlib,importlib.util,json,os,time
from pathlib import Path

HERE=Path(__file__).resolve().parent
engine_hash="fb93b58b89d382bb5cba142f69ffa9c216be99c132bac2e4f71239c0d1fefbd5"


def read_module(name,path):
    spec=importlib.util.spec_from_file_location(name,path)
    module=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def checksum(p):
    with p.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()


async def main(a):
    companion=read_module("companion",a.repo/"examples/local-text/server.py")
    prep=read_module("preparer",HERE/"prepare.py")
    prep.check(checksum(a.model)==companion.MODEL_DIGEST and checksum(a.engine)==engine_hash,"model or server")
    lock=prep.read("frozen.json")
    for name,value in lock["files"].items():
        prep.check(checksum(HERE/name)==value,name)
    rows=prep.generate()
    prep.check(prep.digest(prep.json_bytes(rows)+b"\n")==lock["requests"],"request bytes")
    tasks=[]
    for row in rows:
        if row["model"]!="local":
            continue
        request=companion.packet(prep.json_bytes(row["body"]))
        prep.check(request["cache_prompt"] is False and request["max_tokens"]==128 and
                   request["temperature"]==0 and request["tool_choice"]=="none", "settings")
        tasks.append((row,request))
    if not a.run:
        print("Verified",len(tasks),"local inference inputs and controls")
        return
    stop=asyncio.Event()
    with a.output.open("x") as f:
        async with companion.engine(a.engine.resolve(),a.model.resolve(),True,stop) as (proc,client):
            for item,body in tasks:
                obs={k:item[k] for k in ("id","arm","sha256")}
                obs.update(at=dt.datetime.now(dt.timezone.utc).isoformat(),completed=False)
                start=time.monotonic()
                try:
                    async with client.post("http://localhost/v1/chat/completions",json=body,allow_redirects=False) as response:
                        obs["status"]=response.status
                        if response.status==200:
                            payload=await response.json()
                            choice=payload["choices"][0]
                            usage=payload["usage"]
                            obs.update(prompt=usage["prompt_tokens"],reply=usage["completion_tokens"],finish=choice["finish_reason"])
                            text=choice["message"].get("content") or ""
                            if choice["finish_reason"]=="stop" and text.strip() and "<think>" not in text.lower() and "</think>" not in text.lower():
                                obs.update(completed=True,answer=text.strip())
                except Exception as error:
                    obs["error"]=type(error).__name__
                obs["ms"]=round(1000*(time.monotonic()-start))
                f.write(json.dumps(obs,ensure_ascii=False)+"\n")
                f.flush()
                print(item["id"],item["arm"],obs.get("status"),obs["completed"],obs.get("prompt"),flush=True)
                prep.check(proc.returncode is None, "local process exit")


if __name__=="__main__":
    os.umask(0o077)
    p=argparse.ArgumentParser(description=__doc__)
    for arg in ("repo","engine","model","output"):p.add_argument(arg,type=Path)
    p.add_argument("--run",action="store_true")
    asyncio.run(main(p.parse_args()))
