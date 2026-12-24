// SPDX-License-Identifier: MIT
// Optional desktop render of the SwiftUI content. It does not simulate WidgetKit placement.
import AppKit
import SwiftUI

@main struct RenderWidgetContent {
    @MainActor
    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let locale = Locale(identifier: CommandLine.arguments[2])
        let dark = CommandLine.arguments[3] == "dark"
        let size: DynamicTypeSize = CommandLine.arguments.contains("large") ? .xxLarge : .large
        let sample = VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                VeySmallWidget().padding(15)
                    .frame(width: 158, height: 158).background(VeyWidgetPaper())
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                VeyMediumWidget().padding(15)
                    .frame(width: 338, height: 158).background(VeyWidgetPaper())
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            VeyProgressRow(phase: .researching, stale: false)
                .frame(width: 338)
                .background(VeyWidgetPaper())
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            VeyProgressRow(phase: .connecting, stale: true)
                .frame(width: 338)
                .background(VeyWidgetPaper())
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .padding(18)
        .background(dark ? Color(white: 0.035) : Color(white: 0.92))
        .environment(\.colorScheme, dark ? .dark : .light)
        .environment(\.locale, locale)
        .environment(\.dynamicTypeSize, size)
        let renderer = ImageRenderer(content: sample)
        renderer.scale = 2
        guard let image = renderer.cgImage,
            let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try data.write(
            to: folder.appendingPathComponent(locale.identifier + "-" + CommandLine.arguments[3] + ".png"))
    }
}
