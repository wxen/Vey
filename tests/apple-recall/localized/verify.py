# SPDX-License-Identifier: MIT
"""Validate the frozen inputs, access flags and archived scores. No compiler or model is needed."""
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path

HERE=Path(__file__).resolve().parent
LOCK="717651fed8b566a0ede5fe5cb6b5f3f899db49bd67bb99a4bbe1342a14b5511f"


def check(condition, detail):
    if not condition:
        raise SystemExit("Verification failed at "+detail)


def load(name):
    return json.loads((HERE/name).read_bytes())


def main():
    check(sha256((HERE/"fresh.json").read_bytes()).hexdigest()==LOCK,"fresh SHA-256")
    cases=load("fresh.json")["cases"]
    rows=load("results/fresh.json")
    summary=load("results/summary.json")
    ids={f"P{i:02}-{l}" for i in range(1,13) for l in ("en","zh","ja")}
    check(len(cases)==len(rows)==len(ids) and {c["id"] for c in cases}==ids,"inventory")
    labels={"name","catalog","material","director","condition","quoted","entity",
            "subject-late","distinct-key","ineligible","existing-rule","unrelated"}
    scores={arm:Counter() for arm in ("baseline","candidate")}
    for lang in ("en","zh","ja"):
        check({c["kind"] for c in cases if c["language"]==lang}==labels,lang)
    for c,r in zip(cases,rows):
        key=c["id"]
        check(key==r["id"] and key.endswith(c["language"]) and r["variant"]=="original",key)
        check(len(c["notes"]) in (8,9,10,11) and c["question"].strip(),key)
        allowed=set(range(len(c["notes"])))
        blocked={i for i,n in enumerate(c["notes"]) if not n.get("enabled",True) or
                 n.get("expired",False) or n.get("scope","") not in ("","current")}
        check(all(n["text"].strip() and set(n)<={"text","enabled","pinned","scope","expired"}
                  for n in c["notes"]),key)
        gold=set(c["want"])
        check(len(gold)==len(c["want"])==int(c["kind"] not in ("ineligible","unrelated")),key)
        check(blocked==set(c["blocked"]) and gold<=allowed-blocked,key)
        for arm,counts in scores.items():
            stage=r[arm]
            for name in ("first","balanced","precise","broad","used"):
                check(set(stage[name])<=allowed-blocked,key)
            visible=set(stage["used"])
            counts.update(cases=1,gold=len(gold),first=len(gold & set(stage["first"])),
                          included=len(gold & visible),extra=len(visible-gold),exact=int(gold==visible))
    for arm,counts in scores.items():
        check(all(summary["fresh"][arm]["all"][k]==v for k,v in counts.items()),arm)
    check(sum(x["checks"] for x in summary["prior"].values())==402,"prior count")
    check(all(not x["changed"] for x in summary["prior"].values()),"prior equality")
    prior=load("results/seen.json")
    check(len(prior)==39 and sum(x["variant"]=="original" for x in prior)==18,"seen controls")
    print("Verified 36 fresh cases, evidence indices, 39 seen inputs and controls, and the archived 402-check summary.")


if __name__=="__main__":
    main()
