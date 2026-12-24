#!/bin/bash
# Run only on an existing, booted iOS Simulator with a disposable Vey profile.
set -euo pipefail
cd "$(dirname "$0")/../.."
device=${1:?Specify the UDID of an existing, booted test simulator}
scenario=${2:-testZStreaming}
case "$scenario" in
    testZStreaming|testIncludedNotes|testResearchChoice) ;;
    *) echo "Choose testZStreaming, testIncludedNotes or testResearchChoice"; exit 2 ;;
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
  -maximum-parallel-testing-workers 1 -only-testing:VeyUITests/Smoke/"$scenario" \
  -derivedDataPath "$PWD/.build/apple" CODE_SIGNING_ALLOWED=NO
if [[ "$scenario" = testResearchChoice ]]; then
    for step in "door check" "countercheck" "checked synthesis"; do
        [[ "$(grep -c "^received $step$" "$log")" = 1 ]]
    done
    [[ "$(grep -c '^received ' "$log")" = 3 ]]
    echo "Two approved local analyses and one synthesis. No tools. Partial report excluded."
    exit 0
fi
if [[ "$scenario" = testIncludedNotes ]]; then
    [[ "$(grep -c '^received verified initial note$' "$log")" = 1 ]]
    [[ "$(grep -c '^received ' "$log")" = 1 ]]
    echo "One verified note entered the model request. Editing, disabling and deletion stayed local."
    exit 0
fi
[[ "$(grep -c '^received first request$' "$log")" = 1 ]]
[[ "$(grep -c '^received checked tool result$' "$log")" = 1 ]]
echo "One accepted turn, two model requests, one calculator dispatch. The cancelled prompt did not reach the service."
