// SPDX-License-Identifier: MIT
import Foundation

@main struct LifecycleChecks {
    static func main() async throws {
        let args=CommandLine.arguments
        let bank=try JSONDecoder().decode(Bank.self,from:Data(contentsOf:URL(fileURLWithPath:args[1])))
        let root=URL(fileURLWithPath:args[2],isDirectory:true)
        let step=args[3]
        var output=[Object]()
        if step=="stable" {
            for sample in bank.languages {
                let path=root.appendingPathComponent(sample.id+".sqlite")
                let rule=bank.states[Int(args[4])!]
                let reader=LocalStore(at:path,origin:"observer")
                _=try await reader.notebookCounts()
                if args[5]=="connected" {
                    let writer=LocalStore(at:path,origin:"writer")
                    try await transition(writer,sample,rule.name)
                }
                output.append(try await verifyState(reader,sample,rule,args[5]))
            }
        } else if step=="ordinary" {
            for sample in bank.languages {
                let path=root.appendingPathComponent("ordinary-"+sample.id+".sqlite")
                try await ordinaryNote(LocalStore(at:path,origin:"ordinary"),sample)
                output.append(["language":sample.id,"projections":4,"bodies":24])
            }
        } else if step=="interleave" {
            for sample in bank.languages {
                let url=root.appendingPathComponent("pressure-"+sample.id+".sqlite")
                output+=try await interleave(LocalStore(at:url,origin:"boundary"),sample:sample,actions:bank.barriers)
            }
        } else if step=="dispatch" {
            for sample in bank.languages {
                for stage in Stage.allCases {
                    for action in bank.barriers {
                        let folder=root.appendingPathComponent(uuid())
                        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
                        let path=folder.appendingPathComponent("turn.sqlite")
                        let store=LocalStore(at:path,origin:"timing")
                        output.append(try await dispatch(store,sample,stage,action))
                        try FileManager.default.removeItem(at:folder)
                    }
                }
            }
        } else if step=="validation" {
            #if EVIDENCE_COST
            output.append(try await validateLiveRevision(at:root.appendingPathComponent("validation.sqlite")))
            #else
            throw VeyFault.malformed
            #endif
        } else { throw VeyFault.malformed }
        print(try Native.json(output))
    }
}
