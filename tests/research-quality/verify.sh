#!/bin/bash
# Offline only. Use a separately exported Vey 1.0.2 source tree.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
if [[ "$#" -ne 1 ]]; then echo "Usage: verify.sh SOURCE_ROOT" >&2; exit 2; fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
node "$here/analyze.mjs" | cmp - "$here/summary.json"
"$here/build.sh" "$1" "$work/build"
node "$here/runner.mjs" exercise "$work/build/host" "$work/dry"
node "$here/budgets.mjs" "$work/build/host" > "$work/budgets.json"
cmp "$work/budgets.json" "$here/budgets.json"
python3 - "$here" "$work" <<'PY'
import json, sys
from pathlib import Path
here,work=map(Path,sys.argv[1:])
published=json.loads((here/'results.json').read_text())
dry=json.loads((work/'dry'/'allocation.json').read_text())
sensitivity=json.loads((here/'sensitivity.json').read_text())
assert published['frozen']==dry['frozen']
assert len(sensitivity['arms'])==len(published['arms'])==10
matched=0
for observed,local,alt in zip(published['arms'],dry['arms'],sensitivity['arms']):
    assert observed['position']==local['position']==alt['position']
    assert alt['score']==sum(alt['bits'])
    assert all(a<=b for a,b in zip(observed['bits'],alt['bits']))
    if observed['mode']=='single':
        assert observed['calls'][0]['requestDigest']==local['calls'][0]['requestDigest']
        matched+=1
    else:
        def worker_bodies(run):
            return sorted(c['requestDigest'] for c in run['calls'] if c['role']!='parent')
        assert worker_bodies(observed)==worker_bodies(local)
        matched+=3
assert matched==18
print("Verified 18 reproducible live request digests, the offline budget probes and public statistics.")
PY
