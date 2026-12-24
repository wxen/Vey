# SPDX-License-Identifier: MIT
"""Observe the exact bounded recall calls of the Swift host without changing the ranking code."""
import json
from checks import execute
from compile import HERE, swift


def measured(roots, work):
    source="platforms/apple/Storage/Store.swift"
    results={}
    for label,tree in roots.items():
        store=(tree/source).read_text(encoding="utf-8")
        before="    func request(_ args: Object) throws -> Object {"
        after="        return reply"
        if store.count(before)!=1 or store.count(after)!=1:
            raise ValueError("Store instrumentation needs review")
        recorder=store.replace(before,"    var measurements = [[Int]]()\n"+before)
        recorder=recorder.replace(after,'''        if args.string("op") == "recall" {
            measurements.append([reply.integer("scanned"),reply.integer("bytes"),(args["terms"] as? [String])?.count ?? 0])
        }
'''+after)
        copy=work/"MeteredStore.swift"
        copy.write_text(recorder,encoding="utf-8")
        probe=(HERE/"Volume.swift").read_text(encoding="utf-8")
        probe=probe.replace("let current=try await db.matching(documents,query:query,",
            '''let probe=CommandLine.arguments[2]=="single" ? query.replacingOccurrences(of:"Compare",with:"compare")
            .replacingOccurrences(of:"Which",with:"which") : query
            let current=try await db.matching(documents,query:probe,''')
        probe=probe.replace('return ["size":size,','''let measures=await db.measurements
        precondition(measures.count == 6 || measures.count == 12)
        let passes=measures.count/6
        for offset in stride(from:0,to:measures.count,by:passes) {
            precondition(Array(measures[offset..<(offset+passes)])==Array(measures.prefix(passes)))
        }
        return ["reads":Array(measures.prefix(passes)),"size":size,''')
        if "let measures=" not in probe or "let probe=" not in probe:
            raise ValueError("Measurement fixture needs review")
        main=work/"MeteredVolume.swift"
        main.write_text(probe,encoding="utf-8")
        app=work/"meter"
        swift(work,tree,main,app,{source:copy})
        results[label]={profile:json.loads(execute([app,work,profile],work))
                        for profile in ("original","single")}
    return results
