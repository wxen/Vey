// SPDX-License-Identifier: MIT
import Foundation
enum Probe {
    static let timer = ProcessInfo.processInfo
    static func t() -> Double { timer.systemUptime }
    static func report(_ label: String, round: Int, _ elapsed: Double = 0.0, details: [String: Any] = [:]) {
        let stamp = nowMem()
        var item: [String: Any] = [
            "label": label, "round": round, "ms": elapsed * 1000, "rss": stamp.rss, "footprint": stamp.footprint,
            "live": stamp.live, "peakRSS": stamp.peakRSS, "peakPhysical": stamp.peakPhysical,
            "peakLive": stamp.peakLive, "samples": stamp.samples,
        ]
        item.merge(details, uniquingKeysWith: { _, b in b })
        let data = try! JSONSerialization.data(withJSONObject: item, options: .sortedKeys)
        FileHandle.standardOutput.write(data)
        FileHandle.standardOutput.write(Data([10]))
    }
}
