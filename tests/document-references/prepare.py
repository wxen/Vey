#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Build fixed post-search inputs without reading the grading key."""
import hashlib
import json
from pathlib import Path
import sys

HERE=Path(__file__).resolve().parent


def check(ok, name):
    if not ok:
        raise ValueError(name)


def json_bytes(value):
    return json.dumps(value,ensure_ascii=False,separators=(",",":"),sort_keys=True).encode("utf-8")


def read(name):
    return json.loads((HERE/name).read_bytes())


def digest(data):
    return hashlib.sha256(data).hexdigest()


def render(question, contract, compact):
    docs={d["id"]:d for d in question["documents"]}
    messages=[contract["instruction"],{"role":"user","content":question["question"]}]
    next_id=0
    sent=0
    replacements=0
    for batch in question["batches"]:
        # A new dictionary for each batch. Identities are independent of text.
        seen, referenced, calls, results = {}, {}, [], []
        for operation in batch:
            next_id+=1
            cid="c"+str(next_id)
            calls.append({"type":"function","id":cid,"function":{
                "name":"document_find","arguments":json_bytes({"query":operation["query"]}).decode()}})
            output,original,expansion = [],[],[]
            for rank, doc_id in enumerate(operation["ids"],1):
                d=docs[doc_id]
                passage=("["+d["title"]+"]\n"+d["body"]).encode()
                original.append(passage)
                key=(doc_id,d["title"].encode(),d["body"].encode())
                if compact and key in seen:
                    location=seen[key]
                    output.append(("[same as "+location+"]").encode())
                    expansion.append(referenced[location])
                    replacements+=1
                else:
                    location=cid+"."+str(rank)
                    seen[key]=location
                    referenced[location]=passage
                    output.append(passage)
                    expansion.append(output[-1])
            check(original==expansion, "reference expansion")
            text=b"\n".join(output)
            sent+=len(text)
            results.append({"role":"tool","tool_call_id":cid,"content":text.decode()})
        messages.append({"role":"assistant","content":"","tool_calls":calls})
        messages.extend(results)
    return messages,sent,replacements


def generate():
    check(digest((HERE/"design/cases.json").read_bytes())=="77f33cb238335d197a667689b7cab80428a459e09f66bd63f7186ec7b3e52347", "case digest")
    groups={True:0,False:0}
    output=[]
    contract=read("contract.json")
    for q in read("design/cases.json")["cases"]:
        versions={arm:render(q,contract,arm=="B") for arm in "AB"}
        changed=versions["A"][0]!=versions["B"][0]
        check(changed==(versions["B"][2]>0), "replacement identity")
        seq="BA" if groups[changed]%2 else "AB"
        groups[changed]+=1
        for arm in seq:
            messages,sent,replacements=versions[arm]
            common=dict(messages=messages,tools=contract["tools"],tool_choice="none",stream=False,
                        temperature=0,max_tokens=128)
            for model in ("local","hosted"):
                if model=="hosted" and not changed and arm=="B":
                    continue
                body=dict(common,model="vey-local") if model=="local" else dict(
                    common,model="deepseek-flash",thinking={"type":"disabled"})
                wire=json_bytes(body)
                check(len(wire)<12000 and not any(v in wire for v in
                      (b"expected",b"explanation",b"http://",b"https://",b"Bearer ",b"@")),"unexpected payload")
                output.append(dict(id=q["id"],arm=arm,model=model,changed=changed,result_bytes=sent,
                              references=replacements,bytes=len(wire),sha256=digest(wire),body=body))
    check(groups=={True:6,False:6} and len(output)==42,"sample count")
    return output


if __name__=="__main__":
    rows=generate()
    if len(sys.argv)>1:
        with Path(sys.argv[1]).open("xb") as file:
            file.write(json_bytes(rows)+b"\n")
    for engine in ("local","hosted"):
        for arm in "AB":
            group=[x for x in rows if x["model"]==engine and x["arm"]==arm and x["changed"]]
            print(engine,arm,"changed pairs",len(group),"document bytes",sum(x["result_bytes"] for x in group),
                  "request bytes",sum(x["bytes"] for x in group))
