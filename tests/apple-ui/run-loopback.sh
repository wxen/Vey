#!/bin/bash
# Run only on an existing, booted iOS Simulator with a disposable Vey profile.
set -euo pipefail
cd "$(dirname "$0")/../.."
device=${1:?Specify the UDID of an existing, booted test simulator}
scenario=${2:-testZStreaming}
case "$scenario" in
    testZStreaming|testIncludedNotes|testResearchChoice|testResearchReviewOnly|testWebToolsSettings|testContextSettings|testVoiceEntryPoints|testInlineCanvas|testModelChange|testLocalThreadProtection|testOfficialProviders) ;;
    *) echo "Choose testZStreaming, testIncludedNotes, testResearchChoice, testResearchReviewOnly, testWebToolsSettings, testContextSettings, testVoiceEntryPoints, testInlineCanvas, testLocalThreadProtection, testOfficialProviders or testModelChange"; exit 2 ;;
esac
if [[ ! "$device" =~ ^[a-fA-F0-9-]{36}$ ]] || ! xcrun simctl list devices booted | grep -Fq "($device)"; then
    echo "Select a booted simulator. This test does not create or reset devices."
    exit 2
fi
if xcrun simctl get_app_container "$device" app.wxen.vey data >/dev/null 2>&1; then
    echo "This simulator already has a Vey profile. Use an empty test profile."
    exit 2
fi
mkdir -p .build
log="$(mktemp .build/loopback-XXXXXX)"
python3 -u tests/apple-ui/loopback.py > "$log" 2>&1 &
server=$!
finish(){ kill "$server" 2>/dev/null || true; }
trap finish EXIT
for i in {1..100}; do
    if [[ -s "$log" ]]; then break; fi
    sleep 0.05
done
port="$(head -1 "$log")"
[[ "$port" =~ ^[0-9]+$ ]] && ((port > 1024 && port <= 65535)) || exit 1
TEST_RUNNER_VEY_UI_PORT="$port" xcodebuild test -project Vey.xcodeproj -scheme Vey \
  -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO \
  -maximum-parallel-testing-workers 1 -collect-test-diagnostics never -only-testing:VeyUITests/Smoke/"$scenario" \
  -derivedDataPath "$PWD/.build/apple" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-
if [[ "$scenario" = testResearchReviewOnly || "$scenario" = testWebToolsSettings || "$scenario" = testContextSettings || "$scenario" = testVoiceEntryPoints ]]; then
    if grep -q '^POST attempt$' "$log"; then exit 1; fi
    echo "Review-only scenario. No localhost model calls."
    exit 0
fi
if [[ "$scenario" = testInlineCanvas ]]; then
    [[ "$(grep -c '^POST attempt$' "$log")" = 2 ]]
    [[ "$(grep -c '^received inline example$' "$log")" = 1 ]]
    [[ "$(grep -c '^received multiple examples$' "$log")" = 1 ]]
    echo "Two chat replies. Opening Canvas did not send another request."
    exit 0
fi
if [[ "$scenario" = testOfficialProviders ]]; then
    [[ "$(grep -c '^POST attempt$' "$log")" = 1 ]]
    [[ "$(grep -c '^received isolated local turn$' "$log")" = 1 ]]
    [[ "$(grep -c '^received local model check$' "$log")" = 1 ]]
    echo "Both connectors installed. The independent local fixture received one check and one chat."
    exit 0
fi
if [[ "$scenario" = testModelChange ]]; then
    [[ "$(grep -c '^POST attempt$' "$log")" = 1 ]]
    [[ "$(grep -c '^received stopped turn$' "$log")" = 1 ]]
    echo "One stopped request. The local chat stayed pinned. No automatic second request."
    exit 0
fi
if [[ "$scenario" = testResearchChoice ]]; then
    [[ "$(grep -c '^POST attempt$' "$log")" = 3 ]]
    for step in "door check" "countercheck" "checked synthesis"; do
        [[ "$(grep -c "^received $step$" "$log")" = 1 ]]
    done
    [[ "$(grep -c '^received ' "$log")" = 3 ]]
    echo "Two approved local analyses and one synthesis. No tools. Partial report excluded."
    exit 0
fi
if [[ "$scenario" = testIncludedNotes ]]; then
    [[ "$(grep -c '^POST attempt$' "$log")" = 1 ]]
    [[ "$(grep -c '^received verified initial note$' "$log")" = 1 ]]
    [[ "$(grep -c '^received ' "$log")" = 1 ]]
    echo "One verified note entered the model request. Editing, disabling and deletion stayed local."
    exit 0
fi
[[ "$(grep -c '^POST attempt$' "$log")" = 2 ]]
[[ "$(grep -c '^received first request$' "$log")" = 1 ]]
[[ "$(grep -c '^received checked tool result$' "$log")" = 1 ]]
echo "One accepted turn, two model requests, one calculator dispatch. The cancelled prompt did not reach the service."
