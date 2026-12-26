// SPDX-License-Identifier: MIT
import SwiftUI

extension ChatTheme {
    /// Resolve at presentation time so a sheet, system appearance change or
    /// theme preview uses its own scheme. Exported colors stay lossless.
    var actionColor: Color {
        guard accent.rgb == 0 else { return accent.color }
        #if os(iOS)
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark ? .white : .black
            })
        #else
            return Color(nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .white : .black
            })
        #endif
    }
}
