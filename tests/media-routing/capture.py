#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run the released selector and an isolated two-tool alternative with every permission denied."""
import argparse,hashlib,json,os,subprocess,tempfile
from pathlib import Path

HERE=Path(__file__).resolve().parent
DESIGN=HERE/"design/cases.json"


def check(ok,reason):
    if not ok:
        raise ValueError(reason)


def run(host,arms,answers=None):
    with tempfile.TemporaryDirectory() as tmp:
        env={"HOME":tmp,"CFFIXED_USER_HOME":tmp,"TMPDIR":tmp,"LC_ALL":"en_US.UTF-8"}
        file="-"
        if answers is not None:
            file=Path(tmp)/"answers.json"
            file.write_text(json.dumps(answers,ensure_ascii=False))
        subprocess.run(["/usr/bin/sandbox-exec","-p","(version 1) (allow default) (deny network*)",
                        host.resolve(),DESIGN,tmp,arms,file],check=True,env=env,cwd=tmp,timeout=40)
        return json.loads((Path(tmp)/"requests.json").read_bytes())


def capture(folder,responses=None):
    check(hashlib.sha256(DESIGN.read_bytes()).hexdigest()=="4d97f54766e93d5511db17942bb8524610f9bd04b9fad4a001bb6038835e6dc6","input design")
    cases=json.loads(DESIGN.read_bytes())["cases"]
    q={x["id"]:x["question"] for x in cases}
    answers={}
    if responses is not None:
        for record in responses:
            if record["status"]!=200:
                continue
            for a in record["arms"]:
                name=record["id"]+"-"+a
                answers[name]={"choices":[{"finish_reason":record["finish"],"message":record["message"]}]}
    result=run(folder/"host-A","IVA",answers)+run(folder/"host-F","F",answers)
    index={(x["id"],x["arm"]):x for x in result}
    check(len(result)==len(index)==72,"inventory")
    for row in result:
        uid=row["id"]
        body=row["body"]
        check(row["mediaOutputCount"]==0,"media event")
        if not responses:
            check(row["clean"] and not row["reviews"] and row["captured"]==1,"projection events")
        check(body["messages"][-1]=={"role":"user","content":q[uid]},"question")
        check(body["model"]=="deepseek-flash" and body["thinking"]["type"]=="enabled" and
              body["reasoning_effort"]=="low" and body["max_tokens"]==1024 and not body["stream"],"settings")
        names=[t["function"]["name"] for t in body.get("tools",[])]
        check(set(names)<={"calculate","calendar_list","image_generate","video_generate"},"extra tool")
        if row["arm"]=="I":check("video_generate" not in names,"unexpected video")
        if row["arm"]=="V":check("image_generate" not in names,"unexpected image")
        if row["arm"]=="F":check({"video_generate","image_generate"}<=set(names),"unmodified experimental host")
        for dec in row["reviews"]:
            if dec["tool"]in ("video_generate","image_generate"):
                check(dec["target"]=={"image_generate":"Still provider","video_generate":"Clip provider"}[dec["tool"]],"recipient")
    return result


if __name__=="__main__":
    os.umask(0o077)
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("folder",type=Path)
    p.add_argument("output",type=Path)
    p.add_argument("--replay",type=Path)
    a=p.parse_args()
    replies=[json.loads(line)for line in a.replay.read_bytes().splitlines()] if a.replay else None
    result=capture(a.folder,replies)
    with a.output.open("x")as f:
        json.dump(result,f,ensure_ascii=False,sort_keys=True,separators=(",",":"))
        f.write("\n")
