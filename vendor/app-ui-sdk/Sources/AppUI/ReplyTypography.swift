// SPDX-License-Identifier: MIT
// Copyright (c) 2026 wxen and contributors
#if canImport(SwiftUI) && canImport(Darwin)
import SwiftUI

private typealias Link = AttributeScopes.FoundationAttributes.LinkAttribute
private typealias Intent = AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute
private typealias Underline = AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute
private typealias Typeface = AttributeScopes.SwiftUIAttributes.FontAttribute

/// SwiftUI font and link styling for an individual piece of reply text.
/// The cue for a link remains visible with a monochrome accent.
public enum ReplyTypography {
    public static func display(_ source: String, size: Double, design: Font.Design) -> AttributedString {
        var value = ReplyMarkdown.inline(source)
        for run in value.runs {
            if run[Link.self] != nil {
                value[run.range][Underline.self] = Text.LineStyle(pattern: .solid, color: .secondary)
            }
            if let intent = run[Intent.self], intent.contains(.stronglyEmphasized),
               !intent.contains(.code) {
                value[run.range][Typeface.self] = .system(size: size, weight: .semibold, design: design)
            }
        }
        return value
    }
}
#endif
