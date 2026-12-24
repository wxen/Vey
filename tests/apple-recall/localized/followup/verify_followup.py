# SPDX-License-Identifier: MIT
"""Recheck the second frozen case bank and published indices without compiling."""
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path

ROOT=Path(__file__).resolve().parent
FINGERPRINT="ddca181762a7e38f29e6a953713012d12d344aa4d1a627232a16e1f029c2c5c8"


def verify(ok,name):
    if not ok:
        raise SystemExit("Validation failed at "+name)


def load(name):
    return json.loads((ROOT/name).read_bytes())


def main():
    raw=(ROOT/"fresh.json").read_bytes()
    verify(sha256(raw).hexdigest()==FINGERPRINT,"input digest")
    cases=json.loads(raw)["cases"]
    rows=load("results/indices.json")
    report=load("results/summary.json")
    ids={f"Q{n:02}-{language}" for n in range(1,11) for language in ("en","ja","zh")}
    verify(len(cases)==len(rows)==len(ids) and {c["id"] for c in cases}==ids,"inventory")
    totals={k:Counter() for k in ("original","japanese","combined")}
    for c,item in zip(cases,rows):
        key=c["id"]
        verify(key==item["id"] and key.endswith(c["language"]) and c["question"].strip(),key)
        all_ids=set(range(len(c["notes"])))
        denied={i for i,n in enumerate(c["notes"]) if n.get("expired",False) or
                not n.get("enabled",True) or n.get("scope","") not in ("","current")}
        verify(denied==set(c["blocked"]),key)
        authorized=all_ids-denied
        gold=set(c["want"])
        verify(len(gold)==int(c["kind"] not in ("access","empty")) and gold<=authorized,key)
        for arm,counts in totals.items():
            for stage in ("first","balanced","precise","broad","used"):
                verify(set(item[arm][stage])<=authorized,key)
            visible=set(item[arm]["used"])
            counts.update(cases=1,gold=len(gold),first=len(gold & set(item[arm]["first"])),
                          included=len(gold & visible),extra=len(visible-gold),exact=int(visible==gold))
    for arm,counts in totals.items():
        recorded=report["groups"]["fresh"][arm]["all"]
        verify(all(recorded[k]==v for k,v in counts.items()),arm)
    verify(sum(v["checks"] for v in report["prior"].values())==402,"prior probes")
    verify(all(not v["changed"] for v in report["prior"].values()),"regressions")
    print("Verified 30 fresh cases, recorded indices, three scores and the 402-check regression summary.")


if __name__=="__main__":
    main()
