#!/bin/sh
# Offline replay only. No provider credentials, remote downloads or app data.
set -eu
cd "$(dirname "$0")/../.."
base="$PWD/tests/long-context"
mode="${1:-verify}"
case "$mode" in
    verify|profile) ;;
    *) echo "Usage: replay.sh [verify|profile]" >&2; exit 2 ;;
esac
checkout="${VEY_AGENT_SDK:-$PWD/vendor/agents-sdk}"
json="${VEY_JSON_INCLUDE_DIR:-$PWD/vendor}"
core="${VEY_CORE_ROOT:-$PWD/core}"
tmp="$(mktemp -d "$base/.replay.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
lab="$tmp/tests/long-context"
mkdir -p "$lab" "$tmp/vendor/agents-sdk/src" "$tmp/vendor/agents-sdk/include/vey" \
         "$tmp/vendor/nlohmann" "$tmp/core/src" "$tmp/core/include"
cp "$base"/*.mjs "$base"/*.json "$base"/*.cpp "$base/protocol.md" "$lab/"
cp "$checkout/src/agents.cpp" "$tmp/vendor/agents-sdk/src/"
cp "$checkout/include/vey/agents.h" "$tmp/vendor/agents-sdk/include/vey/"
cp "$json/nlohmann/json.hpp" "$tmp/vendor/nlohmann/"
cp "$core/src/Store.cpp" "$tmp/core/src/"
cp "$core/include/vey_store.h" "$tmp/core/include/"
cd "$tmp"
python3 - "$mode" <<'PY'
from pathlib import Path
from hashlib import sha256
import json, sys
base = Path('tests/long-context')
files = json.loads((base/'results.json').read_text())['hashes']
if sys.argv[1] == 'profile':
    files.update(json.loads((base/'store-results.json').read_text())['hashes'])
    files['../../core/include/vey_store.h'] = '53377e77ab548e02b79aeef6d6fbaee1dadad611c0927b6eceadf4f2add53577'
for name, expected in files.items():
    current = sha256((base / name).read_bytes()).hexdigest()
    if current != expected:
        raise SystemExit(f'{name} has changed. See tests/long-context/README.md for pinned source inputs.')
PY
cxx="${CXX:-c++}"
"$cxx" -std=c++17 -O2 -DNDEBUG -Ivendor -Ivendor/agents-sdk/include \
    "$lab/probe.cpp" vendor/agents-sdk/src/agents.cpp -o "$tmp/probe"
node "$lab/study.mjs" verify "$tmp/probe" "$lab/results.json"
node "$lab/summary.mjs" > "$tmp/recalculated.json"
cmp "$lab/summary.json" "$tmp/recalculated.json"
echo "Checked the frozen context projections and recomputed the published statistics."
if [ "$mode" = profile ]; then
    "$cxx" -std=c++17 -O2 -DNDEBUG -Ivendor -Icore/include -Ivendor/agents-sdk/include \
        "$lab/store-probe.cpp" vendor/agents-sdk/src/agents.cpp core/src/Store.cpp -lsqlite3 \
        -o "$tmp/store-probe"
    node "$lab/offline.mjs" "$tmp/probe" "$tmp/matrix.json" "$tmp/profile.json"
    cmp "$lab/offline-results.json" "$tmp/matrix.json"
    node "$lab/store.mjs" "$tmp/store-probe" "$tmp/store-trial.json"
    python3 - <<'PY'
from pathlib import Path
import json
measured = json.loads(Path('store-trial.json').read_text())
published = json.loads(Path('tests/long-context/store-results.json').read_text())
stats = {'p50us', 'p95us', 'averageCpuUs', 'peakRSS'}
def skip_timings(records):
    return [{k:v for k,v in row.items() if k not in stats} for row in records['rows']]
assert skip_timings(measured) == skip_timings(published)
print('All deterministic matrix and SQLite fields match.')
for kind, rows in [('SDK',json.loads(Path('profile.json').read_text())), ('Store + SDK',measured['rows'])]:
    print(kind)
    for r in rows:
        print(r.get('id','freight'), r['pairs'], r.get('mode',r.get('method')), 'p95 ms', round(r['p95us']/1000,2),
              'peak MiB', round(r['peakRSS']/1048576,2))
PY
fi
