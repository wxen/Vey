#!/bin/sh
# SPDX-License-Identifier: MIT
# Synthetic, offline checks. Run with Node 20+, JDK 17 and a C++17 compiler.
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d "${TMPDIR:-/tmp}/vey-transfer.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
node transfer.mjs
node transfer-controls.cjs
javac -encoding UTF-8 --release 8 -Xlint:all -Werror -d "$work" \
  ../../android/src/app/wxen/vey/TransferFile.java TransferFileTest.java
java -cp "$work" app.wxen.vey.TransferFileTest
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror transfer-file-test.cpp -o "$work/transfer-file"
"$work/transfer-file"
