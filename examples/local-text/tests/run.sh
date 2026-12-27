#!/bin/bash
# SPDX-License-Identifier: MIT
# Supply only the local text adapter's key through standard input.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../../.."
case "${1:-}" in
    smoke) test_file=VeyMac ;;
    prepare|notes|long) test_file=Notebook ;;
    *) echo 'Choose prepare, smoke, notes or long.' >&2; exit 2 ;;
esac
if test "$1" != prepare && test -t 0; then echo 'Pipe the dedicated local test token into the script.' >&2; exit 2; fi
scratch="$(mktemp -d "${TMPDIR:-/tmp}/vey-local-test-XXXXXXXX")"
cleanup() { rm -rf -- "$scratch"; }
trap cleanup EXIT
flags=(-Ivendor -Icore/include -Ivendor/agents-sdk/include -Ivendor/ai-providers-sdk/include
       -Ivendor/mcp-tools-sdk/include -Ivendor/im-gateway-sdk/include)
objects=()
for f in core/src/Store.cpp core/src/Catalog.cpp vendor/agents-sdk/src/agents.cpp vendor/ai-providers-sdk/src/ai_providers.cpp vendor/mcp-tools-sdk/src/tools.cpp; do
    obj="$scratch/$(basename "$f").o"
    xcrun clang++ -O0 -g0 -std=c++17 -mmacosx-version-min=14.0 "${flags[@]}" -c "$f" -o "$obj" </dev/null
    objects+=("$obj")
done
files=(vendor/app-ui-sdk/Sources/AppUI/Theme.swift platforms/apple/{Agent,Network,Localization}/*.swift
       platforms/apple/Storage/{Models,Store}.swift platforms/apple/Integrations/Connectors.swift
       platforms/apple/Settings/Services.swift platforms/apple/Media/{MediaEngine,MediaBytes}.swift)
xcrun swiftc -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
    -import-objc-header platforms/apple/VeyBridge.h "${flags[@]}" "${files[@]}" \
    "examples/local-text/tests/$test_file.swift" "${objects[@]}" -lc++ -lsqlite3 -o "$scratch/test" </dev/null
export HOME="$scratch" CFFIXED_USER_HOME="$scratch"
case "$test_file" in
    VeyMac) "$scratch/test" 19648 "$scratch" ;;
    Notebook)
        source=examples/local-text/tests/holdout/cases.json
        if test "$1" = long; then
            python3 -IB examples/local-text/tests/table_cases.py </dev/null >"$scratch/input.json"
            source="$scratch/input.json"
        fi
        if test "$1" = prepare; then
            "$scratch/test" 19648 "$scratch" "$source" prepare </dev/null
        else
            "$scratch/test" 19648 "$scratch" "$source" "${2:-auto}"
        fi
        ;;
esac
