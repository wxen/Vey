#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tempdir="$(mktemp -d)"
trap 'rm -rf "$tempdir"' EXIT
${CXX:-c++} -std=c++17 -Wall -Wextra -Werror -pthread -O2 ${CXXFLAGS:-} -Icore/include -Ivendor core/src/Store.cpp tests/store_test.cpp -lsqlite3 -o "$tempdir/test"
"$tempdir/test" "$tempdir/fixture.sqlite"
