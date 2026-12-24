#!/bin/sh
# SPDX-License-Identifier: MIT
# Run tests/build.sh first with the same VEY_TEST_DIR and SANITIZE settings.
# This host-side check uses system libcurl and ephemeral loopback listeners.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
out="${VEY_TEST_DIR:-$root/.build/client-tests}"
flags="-std=c++17 -Wall -Wextra -Wpedantic -pthread"
if [ "${SANITIZE:-1}" = 1 ];then flags="$flags -fsanitize=address,undefined";fi
for file in agents tools providers engine; do
    if [ ! -f "$out/$file.o" ];then echo "Run tests/build.sh first." >&2;exit 1;fi
done
"${CXX:-c++}" $flags -I"$root/vendor" -I"$here/../native" "$here/loopback.cpp" \
    "$root/platforms/windows/src/network.cpp" "$out/agents.o" "$out/tools.o" "$out/providers.o" \
    "$out/engine.o" -lcurl -o "$out/loopback"
VEY_TEST_DIR="$out" python3 "$here/loopback.py"
