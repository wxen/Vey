#!/bin/sh
# SPDX-License-Identifier: MIT
# Check the Play-facing UI and Java policies without credentials, Android or network access.
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d "${TMPDIR:-/tmp}/vey-play.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
fixtures="${VEY_TEST_DIR:-../../../.build/client-tests}"
[ -x "$fixtures/outbound" ] && [ -x "$fixtures/catalog" ] && [ -x "$fixtures/demo-driver" ] || {
    echo 'Run platforms/shared/tests/build.sh first to compile the native fixtures.' >&2
    exit 1
}
node offline-demo.cjs
node calculator.cjs
node privacy.cjs
node reporting.cjs
node content.cjs
javac -encoding UTF-8 --release 8 -Xlint:all -Werror -d "$work" \
    ../src/app/wxen/vey/ReportRoutes.java ReportRoutesTest.java \
    ../src/app/wxen/vey/RendererRecovery.java RendererRecoveryTest.java \
    ../src/app/wxen/vey/ContentCheck.java ContentCheckTest.java
java -cp "$work" app.wxen.vey.ReportRoutesTest
java -cp "$work" app.wxen.vey.ContentCheckTest
java -cp "$work" app.wxen.vey.RendererRecoveryTest
python3 -IB reader.py
