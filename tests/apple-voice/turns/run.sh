#!/bin/bash
# Standalone noninteractive fixtures. No microphone, network, playback or Keychain access.
set -euo pipefail
cd "$(dirname "$0")/../../.."
scratch=$(mktemp -d "${TMPDIR:-/tmp}/vey-turns.XXXXXXXX")
cleanup() {
    local generated
    for generated in "$scratch"/*.o "$scratch"/checks; do
        if [[ -f "$generated" ]]; then unlink "$generated"; fi
    done
    rmdir "$scratch"
}
trap cleanup EXIT
incs=(-Icore/include -Ivendor/agents-sdk/include -Ivendor/mcp-tools-sdk/include -Ivendor/ai-providers-sdk/include -Ivendor/im-gateway-sdk/include)
for source in vendor/ai-providers-sdk/src/ai_providers.cpp vendor/agents-sdk/src/agents.cpp vendor/mcp-tools-sdk/src/tools.cpp; do
    xcrun clang++ -mmacosx-version-min=14.0 -std=c++17 -Ivendor "${incs[@]}" -c "$source" -o "$scratch/$(basename "$source").o"
done
xcrun swiftc -target "$(uname -m)-apple-macosx14.0" -parse-as-library -swift-version 5 -strict-concurrency=complete -warnings-as-errors \
    "${incs[@]}" -import-objc-header platforms/apple/VeyBridge.h \
    platforms/apple/Network/Wire.swift platforms/apple/Agent/{Native,ChatTransport}.swift \
    platforms/apple/Settings/Services.swift vendor/app-ui-sdk/Sources/AppUI/Theme.swift \
    platforms/apple/Media/*.swift platforms/apple/Voice/{AppleSpeech,Dictation,DictationTake,RecordingLibrary,FluxSpeech,NovaSpeech,VoiceTurns,TurnReader}.swift \
    platforms/apple/Localization/Language.swift tests/apple-voice/turns/*.swift "$scratch"/*.o -lc++ -o "$scratch/checks"
passes=${1:-1}
if [[ ! $passes =~ ^[1-9][0-9]*$ ]]; then echo 'Expected a positive number of runs.' >&2; exit 2; fi
for ((n = 0; n < passes; n++)); do "$scratch/checks"; done
