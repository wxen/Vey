#!/bin/bash
# The only inputs are generated inside a dedicated temporary directory.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
python3 - <<'PY'
import os, platform, subprocess, tempfile
from pathlib import Path
with tempfile.TemporaryDirectory(prefix="vey-share-") as tmp:
    work=Path(tmp)
    (work/'bin').mkdir()
    subprocess.run(['python3','tests/apple-files/fixtures.py',str(work/'fixtures')],check=True)
    subprocess.run(['xcrun','clang++','-std=c++17','-mmacosx-version-min=14.0','-Ivendor','-Ivendor/mcp-tools-sdk/include',
                    '-c','vendor/mcp-tools-sdk/src/tools.cpp','-o',str(work/'tools.o')],check=True)
    includes=['-I'+d for d in ('core/include','vendor','vendor/agents-sdk/include','vendor/ai-providers-sdk/include',
                              'vendor/mcp-tools-sdk/include','vendor/im-gateway-sdk/include')]
    swift=sorted(Path('platforms/apple/Files').glob('*.swift'))+sorted(Path('platforms/apple/Integrations').glob('Draft*.swift'))
    swift += [Path('platforms/apple/Media/MediaBytes.swift'), *sorted(Path('tests/apple-share').glob('*.swift'))]
    exe=work/'bin/checks'
    subprocess.run(['xcrun','swiftc','-swift-version','5','-target',platform.machine()+'-apple-macosx14.0',
                    '-parse-as-library','-strict-concurrency=complete','-warnings-as-errors',*includes,
                    '-import-objc-header','platforms/apple/VeyBridge.h',*map(str,swift),str(work/'tools.o'),
                    '-lc++','-o',str(exe)],check=True)
    subprocess.run([str(exe),str(work/'fixtures')],check=True,timeout=40)
PY
