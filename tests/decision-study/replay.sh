#!/bin/bash
# SPDX-License-Identifier: MIT
# Compare the prepared system, messages, model and planned depth to the locked record.
set -euo pipefail
cd "$(dirname "$0")/../.."
umask 077
tmp="$(mktemp -d "${TMPDIR:-/tmp}/vey-decisions.XXXXXXXX")"
trap 'rm -rf -- "$tmp"' EXIT
base=tests/decision-study
python3 -IB "$base/score.py"
python3 -IB - "$tmp" <<'PY'
from pathlib import Path
import json,runpy,sys
baseline = runpy.run_path("tests/client-blind/replay/build.py")["ORIGINAL"]
data = Path("vendor/agents-sdk/src/agents.cpp").read_text(encoding="utf-8")
if data.count(baseline) != 1:
    raise ValueError("The baseline instruction has changed")
alternate = Path("tests/decision-study/candidate.txt").read_text(encoding="utf-8").strip()
Path(sys.argv[1], "alternate.cpp").write_text(
    data.replace(baseline, "    S s = " + json.dumps(alternate, ensure_ascii=False) + ";", 1), encoding="utf-8")
PY
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/agents-sdk/src
    -Ivendor/ai-providers-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
for file in core/src/{Store,Catalog}.cpp vendor/{agents-sdk/src/agents,ai-providers-sdk/src/ai_providers,mcp-tools-sdk/src/tools}.cpp "$tmp/alternate.cpp";do
    xcrun clang++ -std=c++17 -mmacosx-version-min=14.0 -O0 -g0 "${flags[@]}" -c "$file" -o "$tmp/$(basename "$file" .cpp).o"
done
files=(vendor/app-ui-sdk/Sources/AppUI/Theme.swift platforms/apple/{Agent,Network,Localization}/*.swift
    platforms/apple/Storage/{Models,Store}.swift platforms/apple/Integrations/Connectors.swift
    platforms/apple/Settings/Services.swift platforms/apple/Media/{MediaEngine,MediaBytes}.swift)
for name in current alternate;do
    extra=("$tmp/agents.o")
    if [[ "$name" = alternate ]]; then extra=(-DALTERNATE "$tmp/alternate.o"); fi
    xcrun swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
        -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}" "${files[@]}" "$base/Project.swift" \
        "$tmp"/{Store,Catalog,tools,ai_providers}.o "${extra[@]}" -lc++ -lsqlite3 -o "$tmp/$name"
    mkdir "$tmp/home-$name"
    HOME="$tmp/home-$name" CFFIXED_USER_HOME="$tmp/home-$name" /usr/bin/sandbox-exec \
        -p '(version 1) (allow default) (deny network*)' "$tmp/$name" "$tmp/$name.sqlite"
done
