#if canImport(SwiftUI)
import SwiftUI

public extension Ink {
    var color: Color {
        let rgb = channels
        return Color(.sRGB, red: rgb[0], green: rgb[1], blue: rgb[2], opacity: 1)
    }
}

public extension ChatTheme {
    var colorScheme: ColorScheme? {
        switch appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
    var design: Font.Design {
        switch typeface {
        case .system: .default
        case .rounded: .rounded
        case .serif: .serif
        case .monospaced: .monospaced
        }
    }
    func background(in scheme: ColorScheme) -> Ink { scheme == .dark ? night : paper }
}

private struct AdaptiveSurface: ViewModifier {
    let theme: ChatTheme
    let radius: CGFloat
    let responds: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    private var box: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }
    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased || theme.surface == .flat {
            content.background(scheme == .dark ? Color(white: 0.18) : .white, in: box)
                .overlay(box.strokeBorder(.primary.opacity(contrast == .increased ? 0.45 : 0.12),lineWidth:1).allowsHitTesting(false))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0,macOS 26.0,*) , theme.surface == .glass {
                content.glassEffect(responds ? .regular.interactive() : .regular, in: box)
            } else {
                content.background(.regularMaterial, in: box)
                    .overlay(box.strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false))
            }
            #else
            content.background(.regularMaterial, in: box)
                .overlay(box.strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false))
            #endif
        }
    }
}
public extension View {
    func chatSurface(_ theme: ChatTheme, radius: CGFloat = 24, interactive: Bool = false) -> some View {
        modifier(AdaptiveSurface(theme:theme,radius:radius,responds:interactive))
    }
}

/// A discrete slider with a named value for assistive technologies.
public struct EffortScale: View {
    @Binding var index: Int
    public let values: [String]
    public let title: String
    public let accent: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    public init(selection: Binding<Int>, title: String, values: [String], accent: Color) {
        _index = selection
        self.title = title
        self.values = values
        self.accent = accent
    }
    public var body: some View {
        if values.count >= 2 {
            let n = values.count - 1
            let i = max(min(index,n),0)
            let value = Binding<Double>(get: {Double(i)},set:{index = min(max(0,Int($0.rounded())),n)})
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Text(verbatim:title).font(.headline)
                    Spacer()
                    Text(verbatim:values[i]).fontWeight(.semibold)
                        .contentTransition(.numericText())
                }
                Slider(value:value, in:0...Double(n), step:1)
                    .tint(i == 0 ? accent : Color(hue:0.52 + Double(i)/Double(n)*0.25, saturation:0.75, brightness:0.92))
                    .background {
                        if contrast != .increased && i > 0 {
                            Capsule().fill(LinearGradient(colors:[.clear,accent,.purple,.orange], startPoint:.leading,endPoint:.trailing))
                                .frame(height:6).blur(radius:8).opacity(0.22*Double(i)/Double(n))
                        }
                    }
                    .accessibilityLabel(Text(verbatim:title))
                    .accessibilityValue(Text(verbatim:values[i]))
                HStack {
                    Text(verbatim:values[0])
                    Spacer()
                    Text(verbatim:values[n])
                }.font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .animation(reduceMotion ? nil : .easeOut(duration:0.16), value:i)
        }
    }
}
#endif
