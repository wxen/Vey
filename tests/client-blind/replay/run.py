#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Offline paired Apple request projection. No prompts, prior replies or payloads are printed."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import resource
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from build import HERE, VERSIONS, compile_hosts, compile_native, environment, inputs, prepare, require

ARMS = ("current","alternate")
FAMILIES = ("sonnet","astra")
STABLE = ("promptDigest","plannedDepth","preparedTokens","projectionDigest",
          "messagesDigest","providerDigest","canonicalDigest")
RECEIPT = STABLE[:3]
BYTES = 8*1024*1024


def packed(value):
    return json.dumps(value,ensure_ascii=False,sort_keys=True,separators=(",",":")).encode("utf-8")


def unique(pairs):
    data = {}
    for key,value in pairs:
        require(key not in data,"duplicate field")
        data[key] = value
    return data


def plan(cases, optional):
    require(isinstance(optional,dict) and set(optional) <= {"replies","receipts"},"input fields")
    replies = optional.get("replies",{})
    require(isinstance(replies,dict),"replies object")
    batches = {}
    permitted = set()
    for arm in ARMS:
        batch = {}
        for family in FAMILIES:
            for case in cases:
                key = f"{family}-{arm}-{case['id']}"
                item = {"sonnet":family == "sonnet", "first":case["turns"][0]}
                batch[key+"-1"] = item
                if len(case["turns"])==2:
                    permitted.add(key)
                    if key in replies:
                        value = replies[key]
                        require(type(value) is str and value.strip() and len(value.encode()) < 1024*1024,
                                "earlier reply")
                        batch[key+"-2"] = dict(item,earlier=value,follow=case["turns"][1])
        batches[arm] = batch
    require(set(replies) <= permitted,"unexpected earlier reply")
    receipts = optional.get("receipts")
    if "receipts" in optional:
        require(isinstance(receipts,dict) and set(receipts) == {k for b in batches.values() for k in b},
                "receipts must cover exactly the replayed calls")
        for value in receipts.values():
            require(isinstance(value,dict) and set(value)==set(RECEIPT),"receipt shape")
            require(isinstance(value["promptDigest"],str) and
                    re.fullmatch("[0-9a-f]{64}",value["promptDigest"]),"receipt digest")
            require(value["plannedDepth"] in ("low","medium","high","max"),"receipt effort")
            require(type(value["preparedTokens"]) is int and 0 < value["preparedTokens"] <= 24576,
                    "receipt estimate")
    return batches, receipts


def measure(work, batches):
    result = {name:{} for name in VERSIONS}
    for version in VERSIONS:
        for arm,batch in batches.items():
            # The child receives UTF-8 JSON solely through a private pipe.
            run = subprocess.run([work/version/arm,work], input=packed(list(batch.values())),
                                 cwd=work, env=environment(work), capture_output=True, timeout=60)
            require(run.returncode == 0 and not run.stderr,"offline host failed")
            values = json.loads(run.stdout)
            require(len(values)==len(batch),"row count")
            for key,row in zip(batch,values):
                require(set(row)==set(STABLE)|{"rawDigest"},"output fields")
                require(all(re.fullmatch("[0-9a-f]{64}",row[k])
                            for k in row if k.endswith("Digest")),"output digests")
                result[version][key] = row
    return result


def compare(a,b,keys,fields):
    return {k:sum(a[id][k]==b[id][k] for id in keys) for k in fields}


def summary(outputs, receipts, observe_order):
    left,right = outputs.values()
    keys = sorted(left)
    require(keys==sorted(right),"unaligned projections")
    matched = compare(left,right,keys,STABLE)
    report = {
        "revisions":VERSIONS,
        "calls":len(keys),
        "firstTurns":sum(k.endswith("-1") for k in keys),
        "followUps":sum(k.endswith("-2") for k in keys),
        "matched":matched,
        "allStableFieldsMatch":all(n==len(keys) for n in matched.values()),
        "recordedCallsChecked":0 if receipts is None else len(receipts),
        "bodyMapSHA256":{k:{v:sha256(packed({id:values[id][k] for id in keys})).hexdigest()
                            for v,values in outputs.items()} for k in ("providerDigest","canonicalDigest")},
    }
    subsets = {family:[k for k in keys if k.startswith(family+"-")] for family in FAMILIES}
    subsets.update({arm:[k for k in keys if k.split("-")[1]==arm] for arm in ARMS})
    report["subsets"]={name:{"calls":len(k),"matched":compare(left,right,k,STABLE)}
                       for name,k in subsets.items()}
    pairs = [(k,k.replace("-current-","-alternate-")) for k in keys if "-current-" in k]
    pairs = [(k,p) for k,p in pairs if p in left]
    report["pairedPrompts"] = len(pairs)
    report["sameSystemAcrossArms"] = sum(left[k]["promptDigest"]==left[p]["promptDigest"] for k,p in pairs)
    report["sameLowSystemAcrossArms"] = sum(left[k]["plannedDepth"] == left[p]["plannedDepth"] == "low"
        and left[k]["promptDigest"]==left[p]["promptDigest"] for k,p in pairs)
    if receipts is not None:
        counts = {v:compare(data,receipts,keys,RECEIPT) for v,data in outputs.items()}
        report["matchedReceipts"] = counts
        report["allReceiptsMatch"] = all(n==len(keys) for c in counts.values() for n in c.values())
    if observe_order:
        report["unsortedBodyByteMatches"] = sum(left[k]["rawDigest"]==right[k]["rawDigest"] for k in keys)
    return report


def replay(repo, scratch, data, observe_order):
    cases, candidate = inputs(repo)
    batches, receipts = plan(cases,data)
    manifests = prepare(repo,scratch,candidate)
    require(manifests == json.loads((HERE/"sources.json").read_bytes()),"source lock mismatch")
    compile_native(scratch)
    compile_hosts(scratch)
    return summary(measure(scratch,batches),receipts,observe_order)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo",type=Path,default=Path.cwd(),help="Local Vey checkout with both source commits")
    parser.add_argument("--stdin",action="store_true",help="Read optional replies and receipts from a pipe")
    parser.add_argument("--observe-order",action="store_true",help="Include observed unsorted JSON equality count")
    args = parser.parse_args()
    resource.setrlimit(resource.RLIMIT_CORE,(0,0))
    try:
        payload = {}
        if args.stdin:
            require(not sys.stdin.isatty(),"use a private input pipe")
            buf = sys.stdin.buffer.read(BYTES+1)
            require(len(buf) <= BYTES,"input too large")
            payload = json.loads(buf,object_pairs_hook=unique)
        with tempfile.TemporaryDirectory(prefix="vey-projection-") as tmp:
            result = replay(args.repo.resolve(strict=True),Path(tmp).resolve(),payload,args.observe_order)
        print(json.dumps(result,sort_keys=True,indent=2))
        return 0 if result["allStableFieldsMatch"] and result.get("allReceiptsMatch",True) else 1
    except Exception:
        # Never print input, decoder diagnostics, request data, process arguments or error text.
        print("Projection replay failed. Verify the local source objects, inputs and macOS toolchain.",
              file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
