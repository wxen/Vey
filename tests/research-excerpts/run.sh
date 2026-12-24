#!/bin/bash
# SPDX-License-Identifier: MIT
set -eu
umask 077
cd "$(dirname "$0")/../.."
study="$PWD/tests/research-excerpts"
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-excerpt.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
check() {
    if command -v sha256sum >/dev/null; then sha256sum -c "$1"
    else shasum -a 256 -c "$1"
    fi
}
(cd "$study" && check frozen.sha256)
cp "$study"/*.cjs "$work/"
(
    cd "$work"
    node evaluate.cjs > results.txt
    check "$study/results.sha256"
    cmp totals.json "$study/totals.json"
    node previous-six.cjs > original.txt
    head -1 results.txt
)
if [ "${1:-}" = "--native" ]; then
    "${CXX:-c++}" -std=c++17 -pthread -g0 -O1 \
        -Ivendor -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/ai-providers-sdk/include \
        platforms/shared/native/engine.cpp platforms/shared/tests/outbound.cpp \
        vendor/agents-sdk/src/agents.cpp vendor/mcp-tools-sdk/src/tools.cpp \
        vendor/ai-providers-sdk/src/ai_providers.cpp -o "$work/native-check"
    (cd "$work" && node sdk-check.cjs)
fi
