#!/bin/bash
# Offline synthetic fixtures. No permissions, user files, clipboard or captures.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
python3 - "$@" <<'PY'
import platform, subprocess, tempfile, sys
from pathlib import Path
with tempfile.TemporaryDirectory(prefix='vey-ocr-') as tmp:
    work=Path(tmp)
    obj=work/'tools.o'
    subprocess.run(['xcrun','clang++','-std=c++17','-mmacosx-version-min=14.0','-Ivendor',
                    '-Ivendor/mcp-tools-sdk/include','-c','vendor/mcp-tools-sdk/src/tools.cpp','-o',str(obj)],check=True)
    includes=['-I'+d for d in ['core/include','vendor','vendor/agents-sdk/include','vendor/ai-providers-sdk/include',
                                'vendor/mcp-tools-sdk/include','vendor/im-gateway-sdk/include']]
    command=['xcrun','swiftc','-target',platform.machine()+'-apple-macosx14.0','-parse-as-library','-swift-version','5',
             '-strict-concurrency=complete','-warnings-as-errors',*includes,'-import-objc-header','platforms/apple/VeyBridge.h',
             *map(str,sorted(Path('platforms/apple/Files').glob('*.swift'))),'tests/apple-files/TestHost.swift',
             'tests/apple-ocr/Checks.swift',str(obj),'-lc++','-o',str(work/'check')]
    subprocess.run(command,check=True)
    subprocess.run([str(work/'check'),*sys.argv[1:]],check=True,timeout=180)
PY
