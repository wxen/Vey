// Vey Script artwork. Rights reserved under brand/NOTICE.md.
// Geometry shared with the original code-drawn mark in brand/DrawIcon.swift.
import SwiftUI

struct VeyScriptMark: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 776, rect.height / 598)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.midX + (x - 512) * scale, y: rect.midY + (y - 490) * scale)
        }
        var path = Path()
        path.move(to: point(182, 349))
        path.addCurve(to: point(364, 388), control1: point(230, 228), control2: point(339, 246))
        path.addCurve(to: point(470, 728), control1: point(384, 513), control2: point(341, 728))
        path.addCurve(to: point(775, 333), control1: point(598, 728), control2: point(772, 432))
        path.addCurve(to: point(605, 387), control1: point(779, 185), control2: point(589, 235))
        path.addCurve(to: point(844, 503), control1: point(620, 531), control2: point(724, 575))
        return path.strokedPath(StrokeStyle(lineWidth: 93 * scale, lineCap: .round, lineJoin: .round))
    }
}
