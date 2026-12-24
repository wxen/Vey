// SPDX-License-Identifier: MIT
import Foundation

@main struct Volume {
    static let query = "Zephyrstone has 12 archive trays and 18 seats. Compare arrival, badges, boxes, cabinets, chairs, clay, coats, displays and easels before the event. Which arrangement fits best?"
    static let subject = "Zephyrstone"

    static func measure(_ db:LocalStore, size:Int, seeds:Int, stress:Bool, documents:Bool) async throws -> Object {
        var batch=[Object]()
        for i in 0..<size {
            let id = "row-\(i)"
            var text = "The wren flew westwards."
            if i<seeds { text="\(subject) archive has 12 trays and 18 seats, rack \(i)." }
            else if i==seeds { text="\(subject) keeps spare stools offsite." }
            if stress { text += String(repeating:"x",count:i<seeds ? 735_000 : 180_000) }
            let row=Recall(id:id,title:"Background",text:text,updated:10_000-i)
            batch.append(["kind":documents ? "document":"memory","id":id,
                          "stamp":row.updated,"order":row.updated,"origin":"fixture","data":try Encode.object(row)])
            if batch.count>=256 || i+1==size {
                _=try await db.request(["op":"write","records":batch])
                batch.removeAll(keepingCapacity:true)
            }
        }
        var cold=0.0, times=[Double](), result=RecallWindow()
        for i in 0..<6 {
            let start=ProcessInfo.processInfo.systemUptime
            let current=try await db.matching(documents,query:query,thread:"study-thread")
            let ms=(ProcessInfo.processInfo.systemUptime-start)*1000
            if i==0 { cold=ms; result=current }
            else {
                precondition(result.items==current.items && result.limited==current.limited)
                times.append(ms)
            }
        }
        return ["size":size,"seeds":seeds,"byteStress":stress,"documents":documents,
                "count":result.items.count,"limited":result.limited,
                "primary":result.items.prefix(seeds).map(\.id).elementsEqual((0..<seeds).map { "row-\($0)" }),
                "initialMS":cold,"warmMS":times.sorted()[2]]
    }
    static func main() async throws {
        let base=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        var rows=[Object]()
        for (size,seeds,large,documents) in [(3,2,false,true),(512,2,false,true),(4096,2,false,true),
                (8193,2,false,true),(9,8,false,true),(3,2,true,true),(512,2,false,false)] {
            let p=base.appendingPathComponent(uuid())
            try FileManager.default.createDirectory(at:p,withIntermediateDirectories:false)
            let db=LocalStore(at:p.appendingPathComponent("cost.sqlite"),origin:"fixture")
            rows.append(try await measure(db,size:size,seeds:seeds,stress:large,documents:documents))
            try FileManager.default.removeItem(at:p)
        }
        print(try Native.json(rows))
    }
}
