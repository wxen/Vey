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
    public static func display(_ source: String, size: Double, design: Font.Design,
                               emphasis: ReplyEmphasis = .standard) -> AttributedString {
        var value = ReplyMarkdown.inline(source)
        let weight: Font.Weight
        switch emphasis {
        case .standard: weight = .semibold
        case .subtle: weight = .medium
        case .plain: weight = .regular
        }
        for run in value.runs {
            if run[Link.self] != nil {
                value[run.range][Underline.self] = Text.LineStyle(pattern: .solid, color: .secondary)
            }
            if let intent = run[Intent.self], intent.contains(.stronglyEmphasized) {
                if emphasis == .plain {
                    // SwiftUI can bold an explicit regular font when the
                    // strong intent is still present. Change only this copy.
                    let other = intent.subtracting(.stronglyEmphasized)
                    value[run.range][Intent.self] = other.isEmpty ? nil : other
                } else if !intent.contains(.code) {
                    value[run.range][Typeface.self] = .system(size: size, weight: weight, design: design)
                }
            }
        }
        return value
    }
}
#endif
