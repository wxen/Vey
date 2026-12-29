#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run the offline Apple memory lifecycle suite in a fresh, disposable private directory."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import resource
import subprocess
import sys
import tempfile


HERE=Path(__file__).resolve().parent
FIXTURE=HERE/"fixtures.json"
FIXTURE_HASH="860a3f1f269273f745812a7653ff01f73efb6e508072921d926f236ecfea4eb4"
LOCKED_DOUBLE={
    "Transport.swift":"35835d90eefc56fbed4b7fbc45ac0faeed1e1b59b07f4da9c662e2946961f742",
    "Dispatch.swift":"d82730c7c6d604406f3c072a8c250a94f739f33673ffdc6e54b11743b9b6febe",
}
FLAGS=["-Ivendor","-Icore/include","-Ivendor/agents-sdk/include","-Ivendor/ai-providers-sdk/include",
       "-Ivendor/mcp-tools-sdk/include","-Ivendor/im-gateway-sdk/include"]


def require(ok, name):
    if not ok:
        raise RuntimeError(name)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def isolate(source, work):
    # Keep the actual route types and URL checks. Exclude all session and queue code.
    original=(source/"platforms/apple/Network/Wire.swift").read_text(encoding="utf-8")
    routes=original[:original.index("struct TrafficCount:")]
    url_checks=original[original.index("enum Wire {"):original.index("    private static func configuration(")]
    wire=routes+url_checks+"}\n"
    require("URLSession" not in wire and "task.resume()" not in wire, "unexpected live transport")
    (work/"FixtureWire.swift").write_text(wire,encoding="utf-8")
    # Reuse the pinned provider request builder for direct pre-network probes.
    source_text=(source/"platforms/apple/Agent/ChatTransport.swift").read_text(encoding="utf-8")
    begin=source_text.index("        var params: Object = [",source_text.index("    static func receive("))
    # The main receiver now creates Answer before request construction so
    # terminal usage survives a disconnect. End the offline projection just
    # before marking the request ready. Older snapshots used Answer here.
    ends=[source_text.find(mark,begin) for mark in
          ("        timing.requestReadyMS = timing.now()", "        var answer = Answer()")]
    require(any(n>=0 for n in ends),"missing end of request builder")
    end=min(n for n in ends if n>=0)
    body=source_text[begin:end]
    # Pin each allowed tail after construction. The receipt inspects the
    # finished packet, with no changes to the URLRequest or the handoff.
    legacy="let request = try Native.request(packet, for: route)"
    mutable="var request = try Native.request(packet, for: route)"
    timeout="        if let seconds = sustainedSeconds { request.timeoutInterval = seconds }"
    receipt="""        if finishOnly, params.flag("answerFromResults"), !tools.isEmpty,
           !researchWorker, !comparison, directDeepSeekRequest(route.provider, url: request.url),
           messages.last?.string("role") == "tool" {
            let wire = packet.object("body")
            answer.closedWithResults = wire["tools"] == nil && wire["tool_choice"] == nil
                && wire.objects("messages").last?.string("role") == "user"
        }"""
    current="\n".join((mutable,timeout))
    observed="\n".join((mutable,receipt,timeout))
    require(body.rstrip().endswith((legacy,current,observed)) and body.count("Native.request(")==1 and
            not any(token in body for token in ("await ","Wire.","Vault.","Connectors.","URLSession")),
            "unexpected request builder")
    if body.rstrip().endswith(observed):
        # The production receiver creates this local before building params.
        body="        var answer = Answer()\n"+body
    (work/"Offline.swift").write_text("""import Foundation
extension ChatTransport {
    static func preflight(_ exchange: Exchange, route: ServiceRoute, service: Service,
        system: String, messages: [Object], tools: [Object], effort: String, stream: Bool,
        incremental: Bool = false, budget: Int, comparison: Bool = false, finishOnly: Bool = false,
        sustainedSeconds: Double? = nil, resume: Bool = false, researchWorker: Bool = false,
        messageCache: String? = nil) throws -> URLRequest {
"""+body+"""        return request
    }
}
""",encoding="utf-8")
    return "var beforeResume:" in routes


def build(source, work, env, cost):
    check_handoff=isolate(source,work)
    native=["core/src/Store.cpp","vendor/agents-sdk/src/agents.cpp",
            "vendor/ai-providers-sdk/src/ai_providers.cpp","vendor/mcp-tools-sdk/src/tools.cpp"]
    if (source/"core/src/Catalog.cpp").is_file():
        native.append("core/src/Catalog.cpp")
    swift=["vendor/app-ui-sdk/Sources/AppUI/Theme.swift","platforms/apple/Storage/Models.swift",
           "platforms/apple/Storage/Store.swift","platforms/apple/Settings/Services.swift",
           "platforms/apple/Integrations/Connectors.swift","platforms/apple/Media/MediaBytes.swift",
           "platforms/apple/Media/MediaEngine.swift"]
    for path in ("platforms/apple/Files/TransferMarker.swift", "platforms/apple/Transfer/PortablePacket.swift"):
        if (source/path).is_file(): swift.append(path)
    for folder in ("Agent","Localization"):
        swift.extend(str(file.relative_to(source)) for file in sorted((source/"platforms/apple"/folder).glob("*.swift")))
    objects=[]
    def command(parts):
        subprocess.run(parts,cwd=source,env=env,stdin=subprocess.DEVNULL,check=True)
    for unit in native:
        out=work/(Path(unit).name+".o")
        command(["xcrun","clang++","-O1","-std=c++17","-mmacosx-version-min=14.0",
                 "-g0",*FLAGS,"-c",unit,"-o",out])
        objects.append(out)
    flags=["-D","EVIDENCE_COST"] if cost else []
    if check_handoff:
        flags+=["-D","CHECK_HANDOFF"]
    command(["xcrun","swiftc","-swift-version","5","-parse-as-library",
             "-target",platform.machine()+"-apple-macosx14.0","-whole-module-optimization",
             "-module-cache-path",work/"cache","-import-objc-header","platforms/apple/VeyBridge.h",
             *FLAGS,*flags,*swift,*objects,*sorted(HERE.glob("*.swift")),work/"FixtureWire.swift",
             work/"Offline.swift","-lc++","-lsqlite3","-o",work/"check"])
    backing=set(native+swift+["platforms/apple/Network/Wire.swift","platforms/apple/VeyBridge.h"])
    if "core/src/Catalog.cpp" in native:
        backing.update(str(p.relative_to(source)) for p in (source/"platforms/shared/native").glob("catalog*.h"))
    for area in ("core/include","vendor"):
        backing.update(str(path.relative_to(source)) for path in (source/area).rglob("*") if path.suffix in {".h",".hpp"})
    return {path:digest(source/path) for path in sorted(backing)}


def execute(work, env, cost):
    def invoke(directory, *args):
        raw=subprocess.check_output([work/"check",FIXTURE,directory,*args],cwd=work,env=env,timeout=90)
        return json.loads(raw)
    stable=[]
    with tempfile.TemporaryDirectory(dir=work) as database:
        stable+=invoke(database,"ordinary")
        states=json.loads(FIXTURE.read_bytes())["states"]
        for step in range(len(states)):
            for phase in ("connected","restarted"):
                stable+=invoke(database,"stable",str(step),phase)
    with tempfile.TemporaryDirectory(dir=work) as database:
        preparation=invoke(database,"interleave")
    with tempfile.TemporaryDirectory(dir=work) as database:
        dispatch=invoke(database,"dispatch")
    require(len(stable)==63 and len(preparation)==18 and len(dispatch)==216,"incomplete matrix")
    summary={"stableProjections":sum(x["projections"] for x in stable),
             "stableBodies":sum(x["bodies"] for x in stable),
             "laterIndependentFailures":sum(not x["newTurnMatches"] for x in preparation),
             "preparationFailures":sum(not x["inFlightMatches"] for x in preparation),
             "preparationStops":sum(x["cancelled"] for x in preparation),
             "dispatchFailures":sum(not x["matches"] for x in dispatch),
             "dispatchStops":sum(x["cancelled"] for x in dispatch)}
    report={"summary":summary,"stable":stable,"preparation":preparation,"dispatch":dispatch}
    if cost:
        with tempfile.TemporaryDirectory(dir=work) as database:
            report["validation"]=invoke(database,"validation")[0]
    return report


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("tree",type=Path,help="Local Vey source directory")
    p.add_argument("report",type=Path,help="New JSON file")
    p.add_argument("--cost",action="store_true",help="Also test the candidate's validation callback and expiry")
    args=p.parse_args()
    resource.setrlimit(resource.RLIMIT_CORE,(0,0))
    require(not args.report.exists() and not args.report.is_symlink(),"output must be new")
    require(digest(FIXTURE)==FIXTURE_HASH,"unexpected synthetic data")
    for name,expected in LOCKED_DOUBLE.items():
        require(digest(HERE/name)==expected,"unexpected transport fixture")
    with tempfile.TemporaryDirectory(prefix="vey-lifecycle-") as temp:
        work=Path(temp).resolve()
        env={"HOME":str(work),"CFFIXED_USER_HOME":str(work),"TMPDIR":str(work),
             "CLANG_MODULE_CACHE_PATH":str(work/"cache"),"PATH":"/usr/bin:/bin:/usr/sbin:/sbin"}
        sources=build(args.tree.resolve(strict=True),work,env,args.cost)
        result=execute(work,env,args.cost)
        result["sources"]=sources
        result["fixture"]=FIXTURE_HASH
        result["transport"]=LOCKED_DOUBLE
    with args.report.open("x",encoding="utf-8") as dest:
        json.dump(result,dest,indent=2,sort_keys=True)
        dest.write("\n")
    print(json.dumps(result["summary"],sort_keys=True))
    return int(any(v for name,v in result["summary"].items() if name.endswith("Failures")))


if __name__=="__main__":
    sys.exit(main())
