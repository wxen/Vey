// SPDX-License-Identifier: MIT
#if EVIDENCE_COST
import Foundation

func validateLiveRevision(at path:URL) async throws -> Object {
    let read=LocalStore(at:path,origin:"reader"), edit=LocalStore(at:path,origin:"editor")
    var measurements = [Object]()
    for (index,spec) in [(false,1,128),(false,4,2_048),(false,4,8_192),
                         (true,1,128*1024),(true,4,256*1024),(true,1,1024*1024)].enumerated() {
        let (documents,count,bytes)=spec
        var items=[Recall]()
        for k in 0..<count {
            let r=Recall(id:"note-\(index)-\(k)",text:String(repeating:"a",count:bytes),updated:1_700_000_000_000)
            try await edit.save(r,document:documents)
            items.append(r)
        }
        let snapshot=RequestEvidence(memories:documents ? []:items,documents:documents ? items:[])
        let validate=snapshot.validation(in:read,thread:"local")!
        var times=[Double]()
        for _ in 0..<10 {
            let start=ProcessInfo.processInfo.systemUptime
            try await validate()
            times.append(1000*(ProcessInfo.processInfo.systemUptime-start))
        }
        var different=items[0]
        different.text="correction"
        try await edit.save(different,document:documents)
        do { try await validate(); fatalError("same timestamp edit accepted") }
        catch VeyFault.native("memory_changed") {}
        measurements.append(["documents":documents,"count":count,"bytesPerRecord":bytes,
            "initialMS":times[0],"warmMedianMS":times.dropFirst().sorted()[4],"sameStampChangeBlocked":true])
    }
    let note=Recall(id:"short",text:"Short lived.",expiresAt:Date().addingTimeInterval(0.5))
    try await edit.save(note,document:false)
    let snapshot=try await read.referencedNote(note.id,in:"local")!
    let check=RequestEvidence(memories:[snapshot]).validation(in:read,thread:"local")!
    try await check()
    try await Task.sleep(for:.milliseconds(600))
    do { try await check(); fatalError("missed real expiry") }
    catch VeyFault.native("memory_changed") {}
    return ["records":measurements,"deadlineRechecked":true]
}
#endif
