# SPDX-License-Identifier: MIT
"""Compile the pinned macOS host and provider SDKs from two local Git objects."""
from hashlib import sha256
from pathlib import Path, PurePosixPath
import io
import json
import os
import platform
import subprocess
import tarfile

HERE = Path(__file__).resolve().parent
VERSIONS = {
    "trial": "f968177316fa3ebdfea1af9f0fac7daaa598f567",
    "release": "fa171aef27452592b51b5e57b9eb3eba658f531d",
}
INPUTS = {
    "design/cases.json": "de675bd346ae483ae2d2f0f72323f7c6fc1c25846774da32a10db962d1eaef4f",
    "conditions.md": "717127e9ecfa758866293eb8e711a373f944df6e1bce931a5ed3e376fd0b00c4",
    "candidate.txt": "2e9bbfcec5b11d9cc010357c5591a36c7b3886ac85af547e2279eba7db1f529a",
}
AGENT = "vendor/agents-sdk/src/agents.cpp"
CXX = ["core/src/Store.cpp", "vendor/ai-providers-sdk/src/ai_providers.cpp",
       "vendor/mcp-tools-sdk/src/tools.cpp", AGENT]
GENERIC = ["vendor/app-ui-sdk/Sources/AppUI/Theme.swift", "platforms/apple/Integrations/Connectors.swift",
           "platforms/apple/Settings/Services.swift", "platforms/apple/Media/MediaEngine.swift",
           "platforms/apple/Media/MediaBytes.swift"]
ALLOWED = [*CXX, *GENERIC, "vendor/nlohmann/json.hpp", "core/include/vey_store.h",
           "vendor/im-gateway-sdk/include/im_gateway.h", "platforms/apple/VeyBridge.h",
           ":(glob)vendor/agents-sdk/include/vey/*.h*", ":(glob)vendor/mcp-tools-sdk/include/vey/*.h*",
           ":(glob)vendor/ai-providers-sdk/include/*.h", ":(glob)vendor/ai-providers-sdk/src/*.hpp",
           *[f":(glob)platforms/apple/{d}/*.swift" for d in ("Agent","Storage","Network","Localization")]]
FLAGS = ["-Ivendor", "-Icore/include", "-Ivendor/agents-sdk/include", "-Ivendor/ai-providers-sdk/include",
         "-Ivendor/mcp-tools-sdk/include", "-Ivendor/im-gateway-sdk/include"]
ORIGINAL = '''    S s =
        "You are Vey. Match the user's language and format. Address the goal using available context. "
        "State consequential assumptions. When key inputs are missing, give a usable formula or "
        "decision "
        "rule where possible and ask one focused question.";'''


def require(condition, label):
    if not condition:
        raise RuntimeError(label)


def inputs(repo):
    data = {}
    for name, expected in INPUTS.items():
        path = repo/"tests/client-blind"/name
        require(path.is_file() and not path.is_symlink(), "missing public input")
        content = path.read_bytes()
        require(sha256(content).hexdigest() == expected, "public input digest mismatch")
        data[name] = content
    cases = json.loads(data["design/cases.json"])["cases"]
    require([c["id"] for c in cases] == [f"R{n:02}" for n in range(1,13)], "case inventory")
    require([c["id"] for c in cases if len(c["turns"]) == 2] == ["R02","R04","R09"], "turn inventory")
    return cases, data["candidate.txt"].decode("utf-8").strip()


def environment(work):
    return {"PATH":"/usr/bin:/bin:/usr/sbin:/sbin", "HOME":str(work), "CFFIXED_USER_HOME":str(work),
            "TMPDIR":str(work), "LC_ALL":"C", "CLANG_MODULE_CACHE_PATH":str(work/"cache"),
            "GIT_ALLOW_PROTOCOL":"", "GIT_NO_LAZY_FETCH":"1", "GIT_OPTIONAL_LOCKS":"0",
            "GIT_TERMINAL_PROMPT":"0", "GIT_CONFIG_NOSYSTEM":"1", "GIT_CONFIG_GLOBAL":os.devnull}


def checkout(repo, target, revision, env):
    cmd = ["git","--no-pager","--no-replace-objects","-c","protocol.allow=never","archive",
           "--format=tar",revision,"--",*ALLOWED]
    result = subprocess.run(cmd,cwd=repo,env=env,stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
    require(result.returncode == 0, "missing local source object or required blob")
    records = {}
    with tarfile.open(fileobj=io.BytesIO(result.stdout), mode="r:") as contents:
        for item in contents:
            if item.isdir():
                continue
            path = PurePosixPath(item.name)
            require(item.isfile() and not path.is_absolute() and ".." not in path.parts
                    and path.suffix in (".h",".hpp",".cpp",".swift"), "source member")
            file = target/path
            file.parent.mkdir(parents=True,exist_ok=True)
            data = contents.extractfile(item).read()
            with file.open("xb") as dest:
                dest.write(data)
            records[item.name] = sha256(data).hexdigest()
    return records


def offline_request(tree):
    # Reuse exactly the production parameter and URLRequest construction lines.
    # The generated function ends before creation of a decoder or a transport call.
    callsite = (tree/"platforms/apple/Agent/Agent.swift").read_text(encoding="utf-8")
    require('budget: ["high", "max"].contains(prep.string("depth")) ? 16384 : 8192,' in callsite,
            "output cap changed")
    src = (tree/"platforms/apple/Agent/ChatTransport.swift").read_text(encoding="utf-8")
    begin = src.index("        var params: Object = [", src.index("    static func receive("))
    end = src.index("        var answer = Answer()",begin)
    part = src[begin:end]
    require("let packet = try exchange.run(params)" in part and
            "let request = try Native.request(packet, for: route)" in part and
            not any(x in part for x in ("Wire.", "await ", "Connectors.", "Vault.")), "unexpected transport path")
    return """import Foundation
extension ChatTransport {
    static func offline(_ exchange: Exchange, route: ServiceRoute, service: Service,
        system: String, messages: [Object], tools: [Object], effort: String, stream: Bool,
        budget: Int, comparison: Bool = false) throws -> (Object, Object, URLRequest) {
""" + part + """        return (params, packet, request)
    }
}
"""


def prepare(repo, work, candidate):
    env = environment(work)
    manifests = {}
    for label, revision in VERSIONS.items():
        tree = work/label
        tree.mkdir()
        manifests[label] = checkout(repo,tree,revision,env)
        agent = (tree/AGENT).read_text(encoding="utf-8")
        require(agent.count(ORIGINAL) == 1 and agent.index(ORIGINAL) > agent.index("S prompt("),
                "unexpected prompt construction")
        alternate = agent.replace(ORIGINAL,"    S s = " + json.dumps(candidate,ensure_ascii=False) + ";",1)
        (tree/"alternate.cpp").write_text(alternate,encoding="utf-8")
        (tree/"Offline.swift").write_text(offline_request(tree),encoding="utf-8")
    return manifests


def compile_native(work):
    env = environment(work)
    opts = ["xcrun","clang++","-std=c++17","-O1","-g0","-mmacosx-version-min=14.0",*FLAGS]
    for name in VERSIONS:
        tree = work/name
        for source in [*CXX,"alternate.cpp"]:
            subprocess.run([*opts,"-c",source,"-o",tree/(Path(source).stem+".o")],
                           cwd=tree,env=env,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,
                           stderr=subprocess.PIPE,check=True)


def compile_hosts(work):
    env = environment(work)
    flags = ["xcrun","swiftc","-parse-as-library","-swift-version","5","-target",
             platform.machine()+"-apple-macosx14.0","-module-cache-path",work/"cache",
             "-whole-module-optimization","-import-objc-header","platforms/apple/VeyBridge.h",*FLAGS]
    for name in VERSIONS:
        tree = work/name
        swift = sorted(p.relative_to(tree) for p in tree.rglob("*.swift"))
        for arm, obj in [("current","agents.o"),("alternate","alternate.o")]:
            subprocess.run([*flags,*swift,HERE/"Projection.swift","Store.o","ai_providers.o","tools.o",obj,
                            "-lc++","-lsqlite3","-o",arm],cwd=tree,env=env,
                            stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,check=True)
