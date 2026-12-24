#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Check frozen inputs, first-response proposals, targets, costs and blinded anchor scores offline."""
from datetime import datetime
from hashlib import sha256
import json
from pathlib import Path
from statistics import median

HERE=Path(__file__).resolve().parent
FOLLOW=HERE/"confirmation"


def ensure(ok,detail):
    if not ok:
        raise ValueError(detail)


def data(path):
    return json.loads(path.read_bytes())


def ndjson(path):
    return [json.loads(line) for line in path.read_bytes().splitlines()]


def digest(value):
    return sha256(value).hexdigest()


def raw(value):
    return json.dumps(value,sort_keys=True,ensure_ascii=False,separators=(",",":")).encode()


def verify_lock(folder):
    lock=data(folder/"frozen.json")
    for filename,checksum in lock["files"].items():
        ensure((folder/filename).resolve().is_relative_to(folder),"unexpected filename")
        ensure(digest((folder/filename).read_bytes())==checksum,filename)
    return lock


def check_calls(rows,requests,lock,limit):
    ensure(digest(raw(requests)+b"\n")==lock["requests"],"request digest")
    ensure(len(rows)==len(requests),"partial comparison")
    start=datetime.fromisoformat(lock["frozen"].replace("Z","+00:00"))
    use=0
    grouped={}
    for response,request in zip(rows,requests):
        for field in ("id","arms","sha256"):
            ensure(response[field]==request[field],"schedule or hash changed")
        ensure(response["sha256"]==digest(raw(request["body"])),"payload changed")
        at=datetime.fromisoformat(response["at"].replace("Z","+00:00"))
        ensure(at>=start,"timeline")
        start=at
        ensure(response["status"]==200 and response["ms"]>=0 and response["message"]["role"]=="assistant",
               "unexpected observation")
        ensure(0<=response["cached"]<=response["prompt"] and 0<=response["reply"]<=1024,"usage")
        ensure(use<limit,"usage cap")
        use+=response["prompt"]+response["reply"]
        for arm in response["arms"]:
            identity=(response["id"],arm)
            ensure(identity not in grouped,"duplicate call")
            grouped[identity]=response
    return grouped


def expand(cases,projections,arms):
    out=[]
    for i,q in enumerate(cases):
        uid=q["id"]
        seen={}
        for arm in arms(i):
            body=projections[uid,arm]["body"]
            ensure(body["messages"][-1]==dict(role="user",content=q["question"]),"prompt changed")
            ensure(body["reasoning_effort"]=="low" and body["thinking"]=={"type":"enabled"}
                   and body["stream"] is False and body["model"]=="deepseek-flash" and
                   body["max_tokens"]==1024,"conditions changed")
            sig=digest(raw(body))
            seen.setdefault(sig,dict(id=uid,arms=[],sha256=sig,body=body))["arms"].append(arm)
        out.extend(seen.values())
    return out


def names(row):
    return sorted(t["function"]["name"] for t in row["body"].get("tools",[]))


def check_proposal(reply,row,expected):
    ensure(row["mediaOutputCount"]==0,"unexpected media output")
    ensure(digest(raw(row["body"]))==reply["sha256"],"response matched to wrong inputs")
    msg=reply["message"]
    tools=msg.get("tool_calls",[])
    wanted=sorted(name+"_generate" for name in expected)
    targets={"image_generate":"Still provider","video_generate":"Clip provider"}
    clean=bool(row["clean"] and not msg.get("refusal") and reply["finish"] in ("tool_calls","stop"))
    if not expected:
        clean=bool(clean and (msg.get("content")or "").strip())
    dispatch=row["reviews"]
    typed=[c["function"]["name"]for c in tools]
    addressed=all(s["tool"]in targets and s["target"]==targets[s["tool"]] for s in dispatch)
    one_per_tool=len(typed)==len(set(typed))
    proposals=len(tools)==len(dispatch) and sorted(typed)==wanted
    if proposals:
        for call,display in zip(tools,dispatch):
            args=json.loads(call["function"]["arguments"])
            proposals=bool(proposals and set(args)=={"prompt"} and isinstance(args["prompt"],str)
                           and args["prompt"].strip() and call["type"]=="function"
                           and call["function"]["name"]==display["tool"] and
                           json.loads(display["preview"])==args)
    return dict(passed=bool(clean and proposals and addressed and one_per_tool),offered=names(row),
                calls=typed,decisions=len(dispatch),misdirected=not addressed,duplicate=not one_per_tool,
                finish=reply["finish"],matched=reply["sha256"])


def summarize(grades,arms):
    first,last=arms
    totals={a:sum(row[a]["passed"] for row in grades) for a in arms}
    higher=[r["id"] for r in grades if r[last]["passed"] and not r[first]["passed"]]
    lower=[r["id"] for r in grades if r[first]["passed"] and not r[last]["passed"]]
    return dict(n=len(grades),correct=totals,higher=higher,lower=lower,equal=len(grades)-len(higher)-len(lower),
                reviews={a:sum(r[a]["decisions"] for r in grades)for a in arms},
                mistakes={a:sum(r[a]["misdirected"] or r[a]["duplicate"] for r in grades)for a in arms})


def cost(rows):
    return dict(requests=len(rows),prompt=sum(r["prompt"] for r in rows),reply=sum(r["reply"] for r in rows),
                cached=sum(r["cached"] for r in rows),median_ms=median(r["ms"]for r in rows),
                length_stops=[r["id"]for r in rows if r["finish"]=="length"])


def check_anchors(obs,tasks,keys):
    briefs=data(HERE/"anonymized.json")
    mapping=data(HERE/"keying.json")
    raters=[]
    for filename in ("ratings-one.json","ratings-two.json"):
        rows=data(HERE/filename)
        rated={r["ref"]:r["bits"]for r in rows}
        ensure(len(rows)==len(rated)==len(briefs)==len(mapping)==33 and set(rated)==set(mapping),"missing rating")
        ensure(all(len(bits)==3 and set(bits)<={0,1} for bits in rated.values()),"ratings")
        raters.append(rated)
    ensure(len(set(tuple(x) for x in mapping.values()))==len(briefs),"brief inventory")
    for item in briefs:
        uid,arm,i=mapping[item["ref"]]
        tool=obs[uid,arm]["message"]["tool_calls"][i]["function"]
        ensure(json.loads(tool["arguments"])["prompt"]==item["brief"] and item["anchors"]==keys[uid]["anchors"]
               and tasks[uid]["question"]==item["question"] and item["kind"]+"_generate"==tool["name"],"blinding")
    return dict(proposals=len(briefs),possible=3*len(briefs),
                totals=[sum(sum(bits)for bits in panel.values())for panel in raters],
                disagreement=sum(x!=y for k in raters[0]for x,y in zip(raters[0][k],raters[1][k])))


def report():
    lock=verify_lock(HERE)
    ensure(digest((HERE/"projections.json").read_bytes())==lock["projections"],"preflight")
    initial={(q["id"],q["arm"]):q for q in data(HERE/"projections.json")}
    replay={(q["id"],q["arm"]):q for q in data(HERE/"replayed.json")}
    ensure(len(initial)==len(replay)==72 and initial.keys()==replay.keys(),"projection count")
    for k,q in initial.items():
        ensure(q["body"]==replay[k]["body"]and not q["reviews"] and not q["mediaOutputCount"],"preflight different")
        if k[1]=="I":ensure("video_generate" not in names(q),"video on image profile")
        if k[1]=="V":ensure("image_generate" not in names(q),"image on video profile")
    tasks={r["id"]:r for r in data(HERE/"design/cases.json")["cases"]}
    keys={r["id"]:r for r in data(HERE/"design/key.json")["cases"]}
    schedule=expand(list(tasks.values()),initial,lambda i:"FA" if i%2 else "AF")
    primary_rows=ndjson(HERE/"observed.ndjson")
    ensure(len(primary_rows)==36,"first run")
    first=check_calls(primary_rows,schedule,lock,60000)
    d=[]
    for uid in tasks:
        marks={a:check_proposal(first[uid,a],replay[uid,a],keys[uid]["expected"])for a in "AF"}
        d.append(dict(id=uid,condition=keys[uid]["condition"],language=tasks[uid]["language"],**marks))
    initial_results={k:summarize([r for r in d if r["condition"]==k],"AF")for k in ("paired","still","clip","text")}
    initial_results["all"]=summarize(d,"AF")
    initial_results["paired_offers"]={a:sum(set(names(initial[r["id"],a])) >= {"image_generate","video_generate"}
                                            for r in d if r["condition"]=="paired") for a in "IVAF"}
    initial_results["cost"]={a:cost([r for r in primary_rows if a in r["arms"]])for a in "AF"}
    initial_results["anchors"]=check_anchors(first,tasks,keys)
    initial_results["benefit"]=bool(initial_results["paired"]["correct"]["F"]>initial_results["paired"]["correct"]["A"]
            and sum(initial_results[k]["correct"]["F"]-initial_results[k]["correct"]["A"] for k in ("still","clip"))>=0
            and initial_results["text"]["reviews"]["F"]==0)
    follow=verify_lock(FOLLOW)
    ensure(follow["original"]==digest((HERE/"frozen.json").read_bytes()),"study order")
    cases=data(FOLLOW/"cases.json")["cases"]
    ensure(len(cases)==11 and len(set(c["id"] for c in cases))==11,"confirmation inventory")
    later={(uid,arm):r for arm,group in data(FOLLOW/"recheck.json").items() for uid,r in group.items()}
    schedule=expand(cases,later,lambda i:("NL"if i%2 else "LN")if i<9 else "N")
    confirmations=ndjson(FOLLOW/"observed.ndjson")
    ensure(len(confirmations)<=20,"limit")
    results=check_calls(confirmations,schedule,follow,30000)
    details=[]
    for trial in cases[:9]:
        uid=trial["id"]
        ensure(uid not in tasks,"overlap")
        marks={a:check_proposal(results[uid,a],later[uid,a],["image","video"])for a in "LN"}
        details.append(dict(id=uid,language=trial["language"],**marks))
    follow_results=summarize(details,"LN")
    follow_results["shared"]=sum(r["N"]["matched"]==r["L"]["matched"]for r in details)
    follow_results["cost"]=cost([t for t in confirmations if t["id"]not in tasks])
    follow_results["new_smoke_cost"]=cost([t for t in confirmations if t["id"]in tasks])
    follow_results["benefit"]=bool(follow_results["correct"]["N"]>follow_results["correct"]["L"]
                                   and follow_results["mistakes"]["N"]==0)
    smoke=[]
    for r in data(HERE/"adopted.json"):
        if r["arm"]!="A":continue
        uid=r["id"]
        source=next((a for a in "AF" if initial[uid,a]["body"]==r["body"]),None)
        if source is None:
            ensure(later[uid,"N"]["body"]==r["body"],"adoption")
            mark=check_proposal(results[uid,"N"],later[uid,"N"],keys[uid]["expected"])
        else:
            mark=check_proposal(first[uid,source],r,keys[uid]["expected"])
        smoke.append(dict(id=uid,source=source or "new",**mark))
    ensure(len(smoke)==18 and sum(r["source"]=="new" for r in smoke)==2,"smoke count")
    return dict(development=initial_results,confirmation=follow_results,smoke_correct=sum(r["passed"] for r in smoke),
                first_cases=d,paired_cases=details,development_smoke=smoke)


if __name__=="__main__":
    print(json.dumps(report(),ensure_ascii=False,indent=2))
