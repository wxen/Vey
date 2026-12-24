// Run with swift brand/DrawIcon.swift from the repository root.
// Vey artwork and code for the marks are reserved. See NOTICE.md.
import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

typealias P = CGPoint
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: space,
        components: [
            CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255, a,
        ])!
}
struct Shape {
    var p: CGMutablePath = CGMutablePath()
    init(_ x: CGFloat, _ y: CGFloat) { p.move(to: P(x: x, y: y)) }
    func c(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) -> Shape {
        p.addCurve(to: P(x: x, y: y), control1: P(x: x1, y: y1), control2: P(x: x2, y: y2)); return self
    }
}
func paint(_ g: CGContext, _ i: Int, _ fg: Int) {
    func f(_ s: Shape, _ opacity: CGFloat = 1) {
        g.addPath(s.p); g.setFillColor(color(fg, opacity)); g.fillPath(using: .evenOdd)
    }
    func line(_ s: Shape, _ w: CGFloat) {
        g.addPath(s.p); g.setLineCap(.round); g.setLineJoin(.round); g.setStrokeColor(color(fg)); g.setLineWidth(w);
        g.strokePath()
    }
    func move(_ x: CGFloat, _ y: CGFloat, _ angle: CGFloat = 0, _ scale: CGFloat = 1) {
        g.translateBy(x: x, y: y); g.rotate(by: angle); g.scaleBy(x: scale, y: scale)
    }
    switch i {
    case 20:
        line(
            Shape(182, 349).c(230, 228, 339, 246, 364, 388)
                .c(384, 513, 341, 728, 470, 728)
                .c(598, 728, 772, 432, 775, 333)
                .c(779, 185, 589, 235, 605, 387)
                .c(620, 531, 724, 575, 844, 503), 93)
    case 21:
        f(
            Shape(155, 320).c(133, 225, 247, 179, 334, 252)
                .c(393, 302, 432, 389, 452, 453)
                .c(473, 519, 420, 600, 352, 649)
                .c(304, 558, 175, 406, 155, 320))
        f(
            Shape(352, 708).c(502, 604, 476, 410, 677, 239)
                .c(774, 156, 908, 218, 861, 326)
                .c(807, 452, 655, 667, 542, 763)
                .c(463, 832, 377, 795, 352, 708))
    case 22:
        move(509, 513, 0.21)
        for j in 0..<5 {
            g.saveGState(); g.rotate(by: CGFloat(j) * .pi * 2 / 5)
            f(
                Shape(0, -51).c(-75, -106, -175, -199, -113, -292)
                    .c(-53, -385, 94, -358, 122, -268)
                    .c(158, -158, 56, -128, 0, -51))
            g.restoreGState()
        }
    default:
        break
    }
}
func render(_ i: Int, _ side: Int, _ base: Bool, _ path: String, mac: Bool = false) {
    let n = max(side * 3, 384)
    let info = base && !mac ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast
    let g = CGContext(
        data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info.rawValue
    )!
    g.translateBy(x: 0, y: CGFloat(n))
    let scale = CGFloat(n) / 1024
    g.scaleBy(x: scale, y: -scale)
    g.setAllowsAntialiasing(true)
    if mac {
        g.translateBy(x: 100, y: 100); g.scaleBy(x: 824 / 1024, y: 824 / 1024)
        let shape = CGPath(
            roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerWidth: 233, cornerHeight: 233,
            transform: nil)
        g.saveGState();
        g.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 22 * scale, color: color(0x0D1B36, 0.27))
        g.addPath(shape); g.fillPath(); g.restoreGState(); g.addPath(shape); g.clip()
    }
    let palette = variants[i]!
    if base {
        g.setFillColor(color(palette.bg))
        g.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    }
    paint(g, i, palette.ink)
    let src = g.makeImage()!
    let dst = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: info.rawValue)!
    dst.interpolationQuality = .high
    dst.draw(src, in: CGRect(x: 0, y: 0, width: side, height: side))
    let url = URL(fileURLWithPath: path)
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let png = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(png, dst.makeImage()!, nil); precondition(CGImageDestinationFinalize(png))
}

let variants: [Int: (name: String, bg: Int, ink: Int)] = [
    20: ("Script", 0x161619, 0xFFFCF6),
    21: ("Fold", 0xFFFEFB, 0x17171A),
    22: ("Bloom", 0xF25133, 0xFFFCF6),
]
let assets = "platforms/apple/Assets.xcassets"
let phoneAssets = "platforms/apple/PhoneIcons.xcassets"
func catalog(_ path: String, _ images: [[String: String]]? = nil) throws {
    var fields: [String: Any] = ["info": ["author": "xcode", "version": 1]]
    if let images { fields["images"] = images }
    let data = try JSONSerialization.data(
        withJSONObject: fields, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    try data.write(to: URL(fileURLWithPath: path + "/Contents.json"))
}
try catalog(assets)
try catalog(phoneAssets)
for i in variants.keys.sorted() {
    let name = variants[i]!.name
    let target = i == 20 ? assets : phoneAssets
    render(i, 1024, true, "brand/" + (i == 20 ? "Icon" : name) + ".png")
    render(i, 1024, false, "brand/" + (i == 20 ? "" : name) + "Mark.png")
    let icon = target + "/" + (i == 20 ? "AppIcon" : name) + ".appiconset"
    render(i, 1024, true, icon + "/icon.png")
    try catalog(icon, [["filename": "icon.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"]])
    let mark = target + "/Preview" + name + ".imageset"
    var imgs = [[String: String]]()
    for scale in 1...3 {
        let file = "Mark@" + String(scale) + "x.png"
        render(i, 112 * scale, true, mark + "/" + file)
        imgs.append(["filename": file, "idiom": "universal", "scale": String(scale) + "x"])
    }
    try catalog(mark, imgs)
}
var icons = [[String: String]]()
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 1 ? "" : "@2x"
        let file = "icon_\(size)\(suffix).png"
        render(20, size * scale, true, assets + "/MacIcon.appiconset/" + file, mac: true)
        icons.append(["size": "\(size)x\(size)", "idiom": "mac", "scale": "\(scale)x", "filename": file])
    }
}
try catalog(assets + "/MacIcon.appiconset", icons)
