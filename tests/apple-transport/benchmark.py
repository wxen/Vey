#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Compare identical synthetic local POSTs, with and without a controlled per-connection delay."""
import json,statistics,subprocess,sys
from loopback import serving

def run(exe, penalty):
    with serving(penalty/1000) as server:
        result=json.loads(subprocess.check_output([exe,str(server.server_port)],timeout=18,text=True))
        assert server.total==16 and len(set(result['connectionIDs']))==server.connections
        elapsed=result['elapsedMS']
        result.update(newSocketPenaltyMS=penalty,requests=server.total,connections=server.connections,
                      firstMS=round(elapsed[0],3),subsequentMedianMS=round(statistics.median(elapsed[1:]),3),
                      afterReleaseMedianMS=round(statistics.median(result['afterReleaseMS']),3))
        return result
results={}
for penalty in (0,40):
    for name,exe in zip(('baseline','pooled','pooledAndQueue'),sys.argv[1:]):
        sample=run(exe,penalty)
        results.setdefault(name,[]).append(sample)
print(json.dumps(results,indent=2))
