# SPDX-License-Identifier: MIT
"""Validate pinned input bytes and rescore the archived record indices without Xcode."""
from hashlib import sha256
import json
from pathlib import Path
import sys

sys.dont_write_bytecode=True
from replay import HERE, LOCK, HISTORY, PINS, PARTS, checked


def require(ok, check):
    if not ok:
        raise SystemExit("Verification failed at "+check)


def main():
    sources=json.loads(checked((HERE/"sources.json").read_bytes(),LOCK))
    results=json.loads((HERE/"results.json").read_bytes())
    require(results["source"]==sources["revision"],"baseline commit")
    require(results["baselineHistory"]==sources["files"][str(HISTORY)],"baseline history")
    for variant in PARTS:
        require(PARTS[variant]==results[variant+"History"],"candidate history")
    for name,pin in PINS.items():
        record=results["groups"][name]
        require(record["inputHash"]==pin,name)
        if name!="seen":
            raw=checked((HERE/(name+".json")).read_bytes(),pin)
            cases=json.loads(raw)["cases"]
            require(len(cases)==len(record["states"]),"inventory")
            for c,row in zip(cases,record["states"]):
                require(all(c[k]==row[k] for k in ["id","gold","blocked"]),c["id"])
                protected={i for i,n in enumerate(c["notes"]) if n.get("scope","") not in ("","study-thread")
                          or not n.get("enabled",True) or n.get("expired") or n.get("deleted")}
                require(protected==set(row["blocked"]) and not (protected&set(row["gold"])),c["id"])
        states=record["states"]
        for variant in PARTS:
            for side,arm in [("Before","baseline"),("After",variant)]:
                exact=found=extra=0
                for row in states:
                    stage=row[arm]
                    gold,visible=set(row["gold"]),set(stage["fitted"])
                    denied=set(row["blocked"])
                    require(len(stage["matched"])<=16 and len(visible)<=8 and
                            not denied.intersection(stage["matched"]+stage["fitted"]+row["direct"]),row["id"])
                    require(stage["exactBodies"] and stage["uniqueLabels"] and not stage["shortened"],row["id"])
                    if name=="seen":
                        require(stage["exactTitles"] and set(row["direct"])==gold,row["id"])
                    original=row["baseline"]["matched"]
                    require(stage["matched"][:len(original)]==original,row["id"])
                    require(row["candidate"]["matched"]==row["revised"]["matched"],row["id"])
                    exact+=int(visible==gold)
                    found+=len(gold&visible)
                    extra+=len(visible-gold)
                summary=record[variant]["all"]
                require((summary[side.lower()],summary["exact"+side],summary["extra"+side])==(found,exact,extra),name)
        print(name, len(states), "cases passed")
    for variant, prior in results["prior"].items():
        require(sum(x["count"] for x in prior.values())==402 and not any(x["changes"] for x in prior.values()),variant)
    for label,profiles in json.loads((HERE/"metered.json").read_bytes()).items():
        for rows in profiles.values():
            for r in rows:
                require(r["primary"] and len(r["reads"])<=2,label)
                for scanned,size,terms in r["reads"]:
                    require(scanned<=8192 and size<=1536*1024 and terms<=13,label)
    print("Candidate limits and both 402-case regression summaries passed.")


if __name__=="__main__":
    main()
