# SPDX-License-Identifier: MIT
"""Optional lexical diagnostic on all quoted Han literals and on separately written pairs."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
sys.dont_write_bytecode=True
from score import HERE,FIXTURES

def samples(repo):
    helper=repo/"tests/apple-research-inputs"
    other=[helper/"fresh.json",helper/"independent.json",repo/"tests/research-schedules/design/cases.json"]
    for name,tests in zip(("development","holdout","fresh","independent","seen"),
                          [*FIXTURES[:2],*(json.loads(p.read_bytes())["cases"] for p in other)]):
        for t in tests:
            terms=re.findall(r'[「『《“"]([\u3400-\u9fff]{2,24})[」』》”"]',t["query"])
            for s in terms:
                for i,n in enumerate(t["notes"]):
                    if i in t.get("blocked",[]) or s not in n["text"]:
                        continue
                    yield dict(id=f'{name}/{t["id"]}/{i}',subject=s,body=n["text"],useful=i in t.get("gold",range(len(t["notes"]))))
    for i,(s,positive,negative) in enumerate(json.loads((HERE/"han-pairs.json").read_bytes())):
        for j,b in enumerate((positive,negative)):
            yield dict(id=f"pairs/{i}/{j}",subject=s,body=b,useful=not j)

def run(repo,work):
    source=list(samples(repo))
    data=work/"examples.json"
    data.write_text(json.dumps(source,ensure_ascii=False),encoding="utf-8")
    exe=work/"Han"
    env={"PATH":os.defpath,"LC_ALL":"C","TMPDIR":str(work),"HOME":str(work),"CFFIXED_USER_HOME":str(work)}
    cmd=["xcrun","swiftc","-j","1","-num-threads","1","-parse-as-library","-module-cache-path",work/"cache",
         HERE/"Han.swift","-o",exe]
    subprocess.run(cmd,env=env,check=True,cwd=work)
    answers=json.loads(subprocess.check_output([exe,data],env=env,cwd=work))
    byId={e["id"]:e for e in answers}
    assert len(source)==len(answers)==len(byId)
    return [dict(**byId[e["id"]],useful=e["useful"]) for e in source]

def summary(rows):
    for name,pick in [("notebooks",False),("pairs",True)]:
        for support in (True,False):
            group=[x for x in rows if x["id"].startswith("pairs/")==pick and x["useful"]==support]
            print(name,"useful" if support else "irrelevant",len(group),
                  "byWords",sum(r["words"] for r in group),"unicode",sum(r["unicode"] for r in group))
if __name__=="__main__":
    repo=Path(sys.argv[1]).resolve(strict=True)
    dest=Path(sys.argv[2]).resolve()
    dest.mkdir(mode=0o700,parents=True,exist_ok=False)
    with tempfile.TemporaryDirectory(dir=dest) as work:
        rows=run(repo,Path(work))
    (dest/"han-results.json").write_text(json.dumps(rows,sort_keys=True)+"\n",encoding="utf-8")
    summary(rows)
