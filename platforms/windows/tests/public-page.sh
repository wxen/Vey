#!/bin/sh
# SPDX-License-Identifier: MIT
# The fake transfer calls the real HTTP callbacks using in-memory records.
set -eu
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/vey-win-reader.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Wpedantic -Werror -Ivendor -Iplatforms/shared/native \
  ${CXXFLAGS:-} platforms/windows/tests/public-page.cpp -lcurl -o "$work/reader"
"$work/reader"
