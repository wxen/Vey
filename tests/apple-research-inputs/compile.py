# SPDX-License-Identifier: MIT
"""Serial build helpers for a local macOS research preflight."""
from hashlib import sha256
import os
from pathlib import Path
import platform
import shutil
import signal
import subprocess
import time

HERE=Path(__file__).resolve().parent
FLAGS=["-Ivendor","-Icore/include","-Ivendor/agents-sdk/include","-Ivendor/ai-providers-sdk/include",
       "-Ivendor/mcp-tools-sdk/include","-Ivendor/im-gateway-sdk/include"]
UNITS=["core/src/Store.cpp","core/src/Catalog.cpp","vendor/agents-sdk/src/agents.cpp",
       "vendor/mcp-tools-sdk/src/tools.cpp","vendor/ai-providers-sdk/src/ai_providers.cpp"]


def room(work):
    return shutil.disk_usage(work).free//(1024*1024)


def serial(work, tree, command):
    if room(work)<610:
        raise RuntimeError("Low scratch space. No compiler was started.")
    env={"PATH":"/usr/bin:/usr/sbin:/bin:/sbin","LC_ALL":"C","HOME":str(work),"TMPDIR":str(work),
         "CFFIXED_USER_HOME":str(work),"CLANG_MODULE_CACHE_PATH":str(work/"cache")}
    p=subprocess.Popen(command,cwd=tree,env=env,stdin=subprocess.DEVNULL,start_new_session=True)
    try:
        while p.poll() is None:
            if room(work)<550:
                raise RuntimeError("Stopped for low scratch space")
            time.sleep(.1)
        if p.returncode:
            raise RuntimeError("Local compiler failed")
    finally:
        if p.poll() is None:
            os.killpg(p.pid,signal.SIGTERM)
            try:p.wait(timeout=3)
            except subprocess.TimeoutExpired:
                os.killpg(p.pid,signal.SIGKILL)
                p.wait()


def native(work,tree):
    for file in UNITS:
        serial(work,tree,["xcrun","clang++","-O1","-g0","-mmacosx-version-min=14.0",
                          "-std=c++17",*FLAGS,"-c",file,"-o",work/(Path(file).name+".o")])


def sources(tree):
    return ["vendor/app-ui-sdk/Sources/AppUI/Theme.swift","platforms/apple/Integrations/Connectors.swift",
            "platforms/apple/Settings/Services.swift","platforms/apple/Media/MediaEngine.swift",
            "platforms/apple/Media/MediaBytes.swift",*[str(f.relative_to(tree))
            for sub in ["Agent","Storage","Network","Localization"]
            for f in sorted((tree/"platforms/apple"/sub).glob("*.swift"))]]


def snapshot(tree):
    files=set([*sources(tree),*UNITS,"platforms/apple/VeyBridge.h"])
    for folder in ["vendor","core/include","platforms/shared/native"]:
        files.update(str(f.relative_to(tree)) for f in (tree/folder).rglob("*")
                     if f.suffix in (".hpp",".h") and (folder!="platforms/shared/native" or f.name.startswith("catalog")))
    return {p:sha256((tree/p).read_bytes()).hexdigest() for p in sorted(files)}


def swift(work,tree,main,path,overrides=None):
    files = [(overrides or {}).get(p,p) for p in sources(tree)]
    command=["xcrun","swiftc","-j","1","-num-threads","1","-whole-module-optimization",
        "-module-cache-path",work/"cache","-swift-version","5","-parse-as-library",
        "-target",platform.machine()+"-apple-macosx14.0","-import-objc-header","platforms/apple/VeyBridge.h",
        *FLAGS,*files,main,*sorted(work.glob("*.o")),"-lc++","-lsqlite3","-o",path]
    serial(work,tree,command)
