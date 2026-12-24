#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Use the original results only for identical requests, without contacting any provider."""
import argparse, json, os
from importlib.util import spec_from_file_location,module_from_spec
from pathlib import Path

HERE=Path(__file__).resolve().parent
spec=spec_from_file_location("fixture",HERE/"capture.py")
cap=module_from_spec(spec)
spec.loader.exec_module(cap)


def compare(exe):
    original={(q["id"],q["arm"]):q for q in json.loads((HERE/"projections.json").read_bytes())}
    obs=[json.loads(t)for t in (HERE/"observed.ndjson").read_bytes().splitlines()]
    old={(r["id"],a):r for r in obs for a in r["arms"]}
    sample=cap.run(exe,"IVA")
    responses={}
    for entry in sample:
        if entry["arm"]!="A":
            continue
        uid=entry["id"]
        cap.check(entry["clean"] and not entry["reviews"],"expected an initial capture")
        match=next((s for s in "AF" if original[uid,s]["body"]==entry["body"]),None)
        if match:
            reply=old[uid,match]
            responses[uid+"-A"]={"choices":[dict(message=reply["message"],finish_reason=reply["finish"])]}
    cap.check(len(responses)==16,"unexpected number of matching inputs")
    result=cap.run(exe,"IVA",responses)
    cap.check(result==json.loads((HERE/"adopted.json").read_bytes()),"recorded adoption mismatch")


if __name__=="__main__":
    os.umask(0o077)
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("executable",type=Path)
    compare(p.parse_args().executable)
    print("Sixteen exact matches and two separate first-round checks verified.")
