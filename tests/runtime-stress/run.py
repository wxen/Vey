#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Run isolated macOS client pressure checks and summarize each process."""
from pathlib import Path
from collections import Counter
import argparse, hashlib, json, math, os, platform, resource, statistics, subprocess, sys, tempfile, threading

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from fixture import Server, make
ROOT = HERE.parents[1]
MIB = 1 << 20
MEDIAN = statistics.median
P95 = lambda xs: sorted(xs)[math.ceil(.95 * len(xs)) - 1]
SUITES = ("history", "wire", "limits", "sustained", "shared", "store")


def write(path, value):
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")


class Probe:
    def __init__(self, source, scratch, results, name, sections):
        self.src = source
        self.bin = scratch / name
        self.out = results / name
        self.name = name
        for folder in (self.out, self.bin, self.bin/"home", self.bin/"cache", self.bin/"tmp"):
            folder.mkdir()
        self.env = {"PATH": os.defpath,
                    "HOME": str(self.bin/"home"), "CFFIXED_USER_HOME": str(self.bin/"home"),
                    "TMPDIR": str(self.bin/"tmp") + "/", "CLANG_MODULE_CACHE_PATH": str(self.bin/"cache")}
        self.inc = ["-I"+str(p) for p in ("vendor", "core/include", "platforms/shared/native",
                    "vendor/agents-sdk/include", "vendor/ai-providers-sdk/include", "vendor/mcp-tools-sdk/include",
                    "vendor/im-gateway-sdk/include", self.bin, HERE)]
        self.cpp = ["xcrun", "clang++", "-std=c++17", "-O2", "-g0", "-fno-omit-frame-pointer",
                    "-mmacosx-version-min=14.0", *self.inc]
        self.inputs = {}
        self.build(sections)

    def invoke(self, *args, timeout=540, stdout=None):
        subprocess.run(args, cwd=self.src, env=self.env, stdin=subprocess.DEVNULL,
                       check=True, timeout=timeout, stdout=stdout)

    def source(self, relative):
        p = self.src / relative
        self.inputs[relative] = hashlib.sha256(p.read_bytes()).hexdigest()
        return p

    def object(self, p):
        if isinstance(p, str):
            p = self.source(p)
        out = self.bin / (p.stem + ".o")
        self.invoke(*self.cpp, "-c", p, "-o", out)
        return out

    def swift(self, name, imports, files, objects):
        self.invoke("xcrun", "swiftc", "-swift-version", "5", "-parse-as-library", "-j", "1",
                    "-O", "-whole-module-optimization", "-target", platform.machine()+"-apple-macosx14.0",
                    "-module-cache-path", self.bin/"cache", "-import-objc-header", imports, *self.inc,
                    *files, HERE/"Metrics.swift", HERE/("AgentProbe.swift" if name == "agent" else "WireProbe.swift"),
                    *objects, "-lc++", "-lsqlite3", "-o", self.bin/name)

    def build(self, sections):
        print("Building", self.name, sorted(sections), flush=True)
        agent = bool(sections.intersection({"history", "limits", "sustained"}))
        if (self.src/"core/include/vey_history_match.hpp").is_file():
            self.source("core/include/vey_history_match.hpp")
        stat = self.object(HERE/"Stats.cpp")
        if agent or "store" in sections:
            store = self.object("core/src/Store.cpp")
        if agent or "shared" in sections or "wire" in sections:
            sdk = [self.object("vendor/"+p) for p in ("agents-sdk/src/agents.cpp",
                   "ai-providers-sdk/src/ai_providers.cpp", "mcp-tools-sdk/src/tools.cpp")]
        if "shared" in sections:
            if (self.src/"platforms/shared/native/saved-messages.h").is_file():
                self.source("platforms/shared/native/saved-messages.h")
            engine = self.object("platforms/shared/native/engine.cpp")
            recipe = self.source("platforms/shared/tests/sustained.cpp").read_text().split("int main(){")
            assert len(recipe) == 2, "Update shared fixture boundary"
            (self.bin/"SustainedFixture.hpp").write_text(recipe[0])
            self.invoke(*self.cpp, HERE/"Client.cpp", stat, engine, *sdk, "-o", self.bin/"shared")
        if "store" in sections:
            self.invoke(*self.cpp, HERE/"Storage.cpp", stat, store, "-lsqlite3", "-o", self.bin/"store")
        if "wire" in sections:
            header = self.bin/"WireBridge.h"
            header.write_text(self.source("tests/apple-transport/Bridge.h").read_text() +
                              '\n#include "Stats.h"\n')
            files = [self.source(p) for p in ("platforms/apple/Agent/Native.swift",
                     "tests/apple-transport/Defaults.swift", "platforms/apple/Network/Wire.swift",
                     "platforms/apple/Agent/ChatTransport.swift", "platforms/apple/Agent/Activity.swift",
                     "platforms/apple/Localization/Language.swift", "tests/apple-transport/Host.swift")]
            self.swift("wire", header, files, [stat, *sdk])
        if agent:
            header = self.bin/"CoreBridge.h"
            # Resolve relative includes from the real bridge, not the temporary
            # wrapper. Record the nested header in the source manifest as well.
            bridge = self.source("platforms/apple/VeyBridge.h")
            self.inc.append("-I" + str(bridge.parent))
            if "../shared/native/reply-links.h" in bridge.read_text():
                self.source("platforms/shared/native/reply-links.h")
            header.write_text('#include "VeyBridge.h"\n#include "Stats.h"\n')
            catalog = self.object("core/src/Catalog.cpp")
            recipe = self.source("tests/apple-research-modes/Sustained.swift").read_text().split("extension Integration")
            assert len(recipe) == 2, "Update Apple fixture boundary"
            long = self.bin/"LongFixture.swift"
            long.write_text(recipe[0])
            files = [self.source("vendor/app-ui-sdk/Sources/AppUI/Theme.swift")]
            for family in ("Agent", "Network", "Localization"):
                files += [self.source(str(f.relative_to(self.src))) for f in sorted(
                          (self.src/"platforms/apple"/family).glob("*.swift"))]
            files += [self.source("platforms/apple/"+p) for p in ("Storage/Store.swift", "Storage/Models.swift",
                      "Integrations/Connectors.swift", "Settings/Services.swift", "Media/MediaEngine.swift",
                      "Media/MediaBytes.swift", "Files/TransferMarker.swift", "Transfer/PortablePacket.swift")]
            files += [self.source("tests/apple-transport/Defaults.swift"), long]
            self.swift("agent", header, files, [stat, catalog, store, *sdk])
        write(self.out/"inputs.json", self.inputs)

    def launch(self, target, label, *args):
        print(self.name, label, flush=True)
        with tempfile.TemporaryDirectory(dir=self.bin/"tmp") as work, (self.out/(label+".jsonl")).open("w") as stream:
            db = [Path(work)/"records.sqlite"] if target in ("agent", "store") else []
            self.invoke(self.bin/target, *db, *map(str, args), timeout=500, stdout=stream)

    def wire(self, mode, steps):
        with Server() as listener:
            t = threading.Thread(target=listener.serve_forever, daemon=True)
            t.start()
            try:
                self.launch("wire", "wire-"+mode, listener.server_port, mode, steps)
            finally:
                listener.shutdown()
                t.join()
            assert listener.invalid == 0
            write(self.out/("wire-"+mode+"-server.json"),
                  dict(total=listener.total, connections=listener.sockets, burstBytes=len(make("rapid"))))


def summary(directory):
    output = {}
    for folder in (directory/"before", directory/"after"):
        if not folder.is_dir():
            continue
        metrics,series = {},{}
        for file in sorted(folder.glob("*.jsonl")):
            rows = [json.loads(s) for s in file.read_text().splitlines()]
            assert rows and rows[-1]["label"] in ("settled","drained","end"), file
            stats = {key+"MiB": round(rows[-1][key]/MIB, 3) for key in
                     ("peakRSS","peakPhysical","peakLive","rss","footprint","live")}
            groups = {}
            for r in rows:
                key = r["label"]
                if key in {"boot", "stop", "settled", "drained", "end", "seed", "afterSeed", "consistency"}:
                    continue
                for extra in ("stream", "stall", "width"):
                    if extra in r:
                        key += f"-{extra}={r[extra]}"
                groups.setdefault(key, []).append(r)
            stats["groups"] = {k: describe(v) for k,v in groups.items()}
            metrics[file.stem] = stats
            if file.stem.startswith("block-"):
                _, block, count, mode = file.stem.split("-")
                data = series.setdefault(count+"-"+mode, ([],[],[]))
                data[0].extend([r for r in rows if r["label"] in ("history","read")])
                data[1].append(rows[-1]["peakPhysical"]/MIB)
                data[2].append(rows[-1]["peakRSS"]/MIB)
        output[folder.name] = {
            "processes":metrics,
            "history":{key: dict(**describe(rows),medianPeakPhysicalMiB=round(MEDIAN(phys),2),
                       medianPeakRSSMiB=round(MEDIAN(rss),2)) for key,(rows,phys,rss) in series.items()}}
    output["afterFailures"] = validate(directory / "after")
    write(directory/"summary.json", output)
    return output


def describe(rows):
    times = [r["ms"] for r in rows]
    result = dict(count=len(times),p50ms=round(MEDIAN(times),3),p95ms=round(P95(times),3))
    for key in ("run","error","stored","late","afterCancel","cancelled","wire","rows","bytes"):
        if any(key in r for r in rows):
            result[key] = dict(Counter(str(r.get(key, "missing")) for r in rows))
    return result


def validate(folder):
    failures = []
    for p in sorted(folder.glob("*.jsonl")):
        rows = [json.loads(line) for line in p.read_text().splitlines()]
        for row in rows:
            label = row["label"]
            expected = True
            if p.name.startswith("wire-"):
                if label in {"recover", "warm", "whole", "small", "tiny", "one", "utf8", "tools", "rapid"}:
                    expected = row["error"] == "ok"
                    if label == "tools":
                        expected &= row["calls"] == row["incCalls"] == 1 and row["usage"] == 32
                    if label == "rapid":
                        expected &= row["bytes"] == 1024 and row["usage"] == 17
                if label == "queue":
                    expected = row["cancelled"]
                if label in {"pair", "cancel", "quiet"}:
                    expected = row["error"] == "cancelled" and not row["afterCancel"]
                if label in {"cut", "reset", "truncated", "quota", "fail", "ok-zero"}:
                    expected = row["error"] != "ok"
            if p.name == "limits.jsonl" and "visible" in row:
                expected = row["visible"] <= MIB and row["stored"] in {"ok", "no-text"}
                if label == "binary":
                    expected &= row["visible"] == 0 and row["run"] != "ok"
                if label == "exact":
                    expected &= row["visible"] == MIB and row["run"] == "ok"
                if label in {"single", "multi", "boundary", "utf8multi"}:
                    expected &= row["run"] != "ok"
            if label == "history":
                expected = row.get("run") == "ok" and row.get("requests") == 1
            if not expected:
                failures.append([p.name, label, row["round"]])
    return failures


def main():
    if not __debug__:
        raise SystemExit("Keep assertions enabled.")
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="A new results directory")
    parser.add_argument("--before", type=Path, help="Optional earlier source directory")
    parser.add_argument("--after", type=Path, default=ROOT, help="Source tree under test")
    parser.add_argument("--suite", choices=(*SUITES, "all"), default="history")
    parser.add_argument("--full", action="store_true", help="Run four blocks and long histories")
    parser.add_argument("--summarize", action="store_true", help="Read existing JSONL and regenerate the summary only")
    args=parser.parse_args()
    os.umask(0o077)
    resource.setrlimit(resource.RLIMIT_CORE,(0,0))
    target=args.out.resolve()
    if args.summarize:
        assert (target / "after").is_dir(), "No after results"
        if summary(target)["afterFailures"]:
            raise SystemExit("Check afterFailures in summary.json")
        return
    if platform.system()!="Darwin":
        raise SystemExit("Use macOS with Xcode command line tools.")
    target.mkdir(parents=True)
    sections=set(SUITES) if args.suite=="all" else {args.suite}
    with tempfile.TemporaryDirectory(prefix="vey-check-") as work:
        scratch=Path(work)
        jobs=[]
        if args.before:
            jobs.append(Probe(args.before.resolve(),scratch,target,"before",sections))
        jobs.append(Probe(args.after.resolve(),scratch,target,"after",sections))
        if "history" in sections:
            for block in (range(1,5) if args.full else [1]):
                order = jobs if block in (1,4) else list(reversed(jobs))
                for mode in ("withPause","noPause","readOnly"):
                    for count,width,budget,steps in [(1000,2400,1000000,6),(12000,158,1000000,4),(1200,320,24576,28)]:
                        if not args.full and count==12000: continue
                        for job in order:
                            job.launch("agent",f"block-{block}-{count}-{mode}",mode,
                                       steps if args.full else min(steps,3),count,width,budget)
        for job in jobs:
            if "wire" in sections:
                for mode,steps in [("pressure",10),("recover",28),("queue",100),("fragment",28),
                                   ("ordinary",1200),("huge",9),("cancelBuffer",30)]:
                    job.wire(mode,steps if args.full else min(steps,2))
            if "limits" in sections:
                job.launch("agent","limits","limits",6 if args.full else 1)
            if "sustained" in sections:
                job.launch("agent","sustained","sustained",14 if args.full else 2)
            if "shared" in sections:
                job.launch("shared","shared",120 if args.full else 4)
            if "store" in sections:
                for mode in ("shared","separate"):
                    job.launch("store","store-"+mode,mode,480 if args.full else 20,8,0)
                job.launch("store","store-history","history",45 if args.full else 3,12700 if args.full else 1200,271)
    if summary(target)["afterFailures"]:
        raise SystemExit("Check afterFailures in summary.json")
    print("Review",target/"summary.json")


if __name__=="__main__":
    main()
