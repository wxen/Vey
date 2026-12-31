import Foundation

public struct Ink: Codable, Equatable, Sendable {
    public let rgb: UInt32
    public init(_ rgb: UInt32) { self.rgb = rgb & 0xffffff }
    public init?(hex: String) {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard s.utf8.count == 6, s.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }),
              let value = UInt32(s, radix: 16) else { return nil }
        self.init(value)
    }
    public var hex: String { String(format: "#%06X", rgb) }
    public var channels: [Double] {
        [16,8,0].map { Double((rgb >> $0) & 255) / 255.0 }
    }
    public var luminance: Double {
        let c = channels.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return c[0] * 0.2126 + c[1] * 0.7152 + c[2] * 0.0722
    }
    public func contrast(with other: Ink) -> Double {
        let l = luminance, r = other.luminance
        return (max(l,r) + 0.05) / (min(l,r) + 0.05)
    }
    public var foreground: Ink {
        let white = Ink(0xffffff), black = Ink(0)
        return contrast(with: white) > contrast(with: black) ? white : black
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        guard let ink = Ink(hex: try c.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Expected an sRGB color with six hex digits")
        }
        self = ink
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(hex)
    }
}

/// In-text emphasis is a display preference. It does not rewrite the reply,
/// affect headings or change the words copied, spoken or sent to a model.
public enum ReplyEmphasis: String, Codable, CaseIterable, Sendable {
    case standard, subtle, plain
}

/// A data-only theme. Decoding enforces safe layout bounds and never loads external resources.
public struct ChatTheme: Equatable, Codable, Sendable {
    public enum Surface: String, Codable, CaseIterable, Sendable { case glass, matte, flat }
    public enum Appearance: String, Codable, CaseIterable, Sendable { case system, light, dark }
    public enum Typeface: String, Codable, CaseIterable, Sendable { case system, rounded, serif, monospaced }
    public var surface: Surface
    public var appearance: Appearance
    public var typeface: Typeface
    public var replyEmphasis: ReplyEmphasis
    public var accent: Ink
    public var paper: Ink
    public var night: Ink
    public var textSize: Double { didSet { textSize = Self.clamp(textSize, 13...26) } }
    public var radius: Double { didSet { radius = Self.clamp(radius, 4...32) } }
    public var lineGap: Double { didSet { lineGap = Self.clamp(lineGap, 0...14) } }
    public var contentWidth: Double { didSet { contentWidth = Self.clamp(contentWidth, 500...1160) } }
    public var tintedMessages: Bool
    public var showToolActivity: Bool
    public var reduceMotion: Bool
    private static func clamp(_ v: Double, _ range: ClosedRange<Double>) -> Double {
        v.isFinite ? min(max(v, range.lowerBound), range.upperBound) : range.lowerBound
    }
    public init(surface: Surface = .glass, appearance: Appearance = .system,
                typeface: Typeface = .system, accent: Ink = Ink(0x2466d7),
                paper: Ink = Ink(0xfcfcfd), night: Ink = Ink(0x161619),
                textSize: Double = 17, radius: Double = 21, lineGap: Double = 5,
                contentWidth: Double = 766, tintedMessages: Bool = false,
                showToolActivity: Bool = true, reduceMotion: Bool = false,
                replyEmphasis: ReplyEmphasis = .subtle) {
        self.surface = surface
        self.appearance = appearance
        self.typeface = typeface
        self.replyEmphasis = replyEmphasis
        self.accent = accent
        self.paper = paper
        self.night = night
        self.textSize = Self.clamp(textSize, 13...26)
        self.radius = Self.clamp(radius, 4...32)
        self.lineGap = Self.clamp(lineGap, 0...14)
        self.contentWidth = Self.clamp(contentWidth, 500...1160)
        self.tintedMessages = tintedMessages
        self.showToolActivity = showToolActivity
        self.reduceMotion = reduceMotion
    }
    private enum CodingKeys: String, CodingKey {
        case surface, appearance, typeface, accent, paper, night, textSize, radius, lineGap, contentWidth
        case tintedMessages, showToolActivity, reduceMotion, replyEmphasis
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ChatTheme()
        self.init(surface: try c.decodeIfPresent(Surface.self, forKey: .surface) ?? d.surface,
                  appearance: try c.decodeIfPresent(Appearance.self, forKey: .appearance) ?? d.appearance,
                  typeface: try c.decodeIfPresent(Typeface.self, forKey: .typeface) ?? d.typeface,
                  accent: try c.decodeIfPresent(Ink.self, forKey: .accent) ?? d.accent,
                  paper: try c.decodeIfPresent(Ink.self, forKey: .paper) ?? d.paper,
                  night: try c.decodeIfPresent(Ink.self, forKey: .night) ?? d.night,
                  textSize: try c.decodeIfPresent(Double.self,forKey:.textSize) ?? d.textSize,
                  radius: try c.decodeIfPresent(Double.self,forKey:.radius) ?? d.radius,
                  lineGap: try c.decodeIfPresent(Double.self,forKey:.lineGap) ?? d.lineGap,
                  contentWidth: try c.decodeIfPresent(Double.self,forKey:.contentWidth) ?? d.contentWidth,
                  tintedMessages: try c.decodeIfPresent(Bool.self,forKey:.tintedMessages) ?? d.tintedMessages,
                  showToolActivity: try c.decodeIfPresent(Bool.self,forKey:.showToolActivity) ?? d.showToolActivity,
                  reduceMotion: try c.decodeIfPresent(Bool.self,forKey:.reduceMotion) ?? d.reduceMotion,
                  replyEmphasis: (try? c.decode(ReplyEmphasis.self, forKey: .replyEmphasis)) ?? d.replyEmphasis)
    }
}
