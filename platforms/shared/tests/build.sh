#!/bin/sh
# Build and run the native integration checks and leave a UI test helper.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
sdk="${VEY_SDK_ROOT:-$root/vendor}"
out="${VEY_TEST_DIR:-$root/.build/client-tests}"
mkdir -p "$out"
flags="-std=c++17 -Wall -Wextra -Wpedantic -pthread"
if [ "${SANITIZE:-1}" = "1" ]; then flags="$flags -g -fsanitize=address,undefined"; fi
compile() {
    "${CXX:-c++}" $flags -I"$root/vendor" -I"$sdk/agents-sdk/include" -I"$sdk/mcp-tools-sdk/include" \
        -I"$sdk/ai-providers-sdk/include" -c "$1" -o "$out/$2.o"
}
compile "$sdk/agents-sdk/src/agents.cpp" agents
compile "$sdk/mcp-tools-sdk/src/tools.cpp" tools
compile "$sdk/ai-providers-sdk/src/ai_providers.cpp" providers
compile "$here/../native/engine.cpp" engine
for test in engine fixture outbound catalog memory-revocation chat-corrections sustained reply-release demo-driver; do
    source="$here/$test.cpp"
    if [ "$test" = demo-driver ]; then source="$root/platforms/android/tests/demo-driver.cpp"; fi
    compile "$source" "test-$test"
    "${CXX:-c++}" $flags "$out/agents.o" "$out/tools.o" "$out/providers.o" "$out/engine.o" \
        "$out/test-$test.o" -o "$out/$test"
done
"$out/engine"
"$out/catalog" </dev/null
"$out/memory-revocation"
"$out/chat-corrections"
"$out/sustained"
"$out/reply-release"
