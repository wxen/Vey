# Offline native and renderer checks

The CMake test project builds the C++17 chat coordinator with the pinned agents, provider and tool SDKs. The tests are independent of any packaging credentials or model services. Run from a checkout with CMake 3.20+, a C++17 compiler, and Node.js 22 or newer.

```sh
cmake -S platforms/shared/tests -B .build/client-checks -DCMAKE_BUILD_TYPE=Release
cmake --build .build/client-checks --config Release --parallel 2
ctest --test-dir .build/client-checks --build-config Release --output-on-failure --no-tests=error
```

Keep assertions enabled in release mode. The renderer drivers run with two host profiles in a JavaScript VM and call the compiled helper programs. They exercise model parameters, history, tool selection, long-context requests, cancellation, stale consent and revocation. All model transports are fixtures. The existing [sanitizer build](build.sh) remains available on Unix hosts.

## Additional Windows check

Use a Visual Studio x64 generator and the Windows SDK. For MSVC 19.28 or later, the shared C++17 engine target uses [the conforming lambda processor](https://learn.microsoft.com/en-us/cpp/build/reference/zc-lambda?view=msvc-170). The [Win32 program](../../windows/tests/offline.cpp) makes a uniquely named temporary directory and exercises the application record store there. CMake replaces the normal application directory resolver with the test directory in a generated test copy. The storage read, write and erase routines are unchanged. The tool checks Unicode conversion, protection of a synthetic note with the Windows account's Data Protection API, replacement with a value containing a zero byte and cleanup. The image test copies the repository's own PNG to a multilingual path, prepares it through Windows Imaging Component and consumes the resulting one-time attachment.

The program has no network implementation, never invokes a picker and never accesses the normal Vey application profile. The test leaves the clipboard, proxy and interactive desktop alone. It does not cover WebView2 rendering, OS file dialogs, installer behavior, app-store approval, ARM64 hardware or a user's physical PC.

## Paused streams and output limits

The reply delivery checks exercise a host with an explicitly controlled callback. They cover short bursts followed by a pause, UTF-8 boundaries, the normal flush threshold, a staged content check, cancellation and late callbacks. The Windows timer model runs on a C++17 host. For the Android queue use the following command at the repository root with a host JDK 17 and a C++17 compiler.

    python3 -IB platforms/android/tests/bridge-queue.py

The test compiles the application bridge unchanged. Its test handler, native entry points and latches control the order of work. It checks command capacity, simultaneous checks, cleanup and an older timer that becomes runnable ahead of an earlier text delivery. It needs no emulator, network or device.

The engine and context renderer tests also exercise a terminal reply that exhausted its output budget. They cover late usage, a truncated tool call, omitted evidence, changed settings and editing the original question. The shared renderer runs under both host profiles in English, Chinese and Japanese.
