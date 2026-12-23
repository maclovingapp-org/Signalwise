// Draws the Signalwise app icon in code and writes the layers of Signalwise/Resources/AppIcon.icon.
// Usage: swift script/render-icon.swift   (from the repository root)
// Colours are Display P3. The artwork fills the 1024 square; macOS cuts the rounded shape. Coordinates have y pointing down.
import AppKit

let size = 1024
let side = CGFloat(size)
let space = CGColorSpace(name: CGColorSpace.displayP3)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255,
                                            CGFloat(hex & 255) / 255, alpha])!
}

func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
}

func makeContext() -> CGContext {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: side)
    context.scaleBy(x: 1, y: -1)
    return context
}

extension CGContext {
    func vertical(_ stops: [(CGFloat, CGColor)], from top: CGFloat = 0, to bottom: CGFloat = 1024) {
        drawLinearGradient(gradient(stops), start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Draws `body` in a layer, then keeps only what the vertical alpha ramp lets through.
    func faded(_ ramp: [(CGFloat, CGFloat)], from top: CGFloat, to bottom: CGFloat, _ body: () -> Void) {
        beginTransparencyLayer(auxiliaryInfo: nil)
        body()
        setBlendMode(.destinationIn)
        vertical(ramp.map { ($0.0, color(0, $0.1)) }, from: top, to: bottom)
        endTransparencyLayer()
    }
}

/// The wave on the left edge: two soft steps down, then a tail that fades out before the arrows.
func wave() -> CGMutablePath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: -40, y: 283))
    path.addLine(to: CGPoint(x: 0, y: 283))
    path.addCurve(to: CGPoint(x: 146, y: 380), control1: CGPoint(x: 54, y: 283), control2: CGPoint(x: 78, y: 380))
    path.addCurve(to: CGPoint(x: 178, y: 382), control1: CGPoint(x: 158, y: 380), control2: CGPoint(x: 167, y: 380))
    path.addCurve(to: CGPoint(x: 318, y: 509), control1: CGPoint(x: 232, y: 392), control2: CGPoint(x: 218, y: 499))
    path.addCurve(to: CGPoint(x: 395, y: 526), control1: CGPoint(x: 345, y: 512), control2: CGPoint(x: 375, y: 519))
    return path
}

/// The arrow that points down, its tip above the middle.
func arrow() -> CGPath {
    let shaft = CGMutablePath()
    shaft.move(to: CGPoint(x: 512, y: 200))
    shaft.addLine(to: CGPoint(x: 512, y: 420))
    let head = CGMutablePath()
    head.move(to: CGPoint(x: 414, y: 336))
    head.addLine(to: CGPoint(x: 512, y: 434))
    head.addLine(to: CGPoint(x: 610, y: 336))
    return shaft.copy(strokingWithWidth: 81, lineCap: .round, lineJoin: .round, miterLimit: 10)
        .union(head.copy(strokingWithWidth: 70, lineCap: .round, lineJoin: .round, miterLimit: 10))
}

func flipped(_ context: CGContext, _ body: () -> Void) {
    context.saveGState()
    context.translateBy(x: 0, y: side + 2)
    context.scaleBy(x: 1, y: -1)
    body()
    context.restoreGState()
}

func mirrored(_ context: CGContext, _ body: () -> Void) {
    context.saveGState()
    context.translateBy(x: side, y: 0)
    context.scaleBy(x: -1, y: 1)
    body()
    context.restoreGState()
}

func drawSide(_ c: CGContext) {
    let curve = wave()
    let below = curve.mutableCopy()!
    below.addLine(to: CGPoint(x: 395, y: side))
    below.addLine(to: CGPoint(x: -40, y: side))
    below.closeSubpath()
    // The lit panel under the wave: bright at the edge, gone towards the middle and the bottom.
    c.saveGState()
    c.addPath(below)
    c.clip()
    c.faded([(0, 1), (0.35, 0.62), (0.7, 0.25), (1, 0)], from: 290, to: 830) {
        c.drawLinearGradient(gradient([(0, color(0xD0FFE9, 0.5)), (0.4, color(0xB8FFDD, 0.34)), (1, color(0xA0F8CF, 0))]),
                             start: .zero, end: CGPoint(x: 390, y: 0), options: [.drawsBeforeStartLocation])
    }
    c.restoreGState()
    // The bright line on its edge.
    c.saveGState()
    c.addPath(curve.copy(strokingWithWidth: 13, lineCap: .round, lineJoin: .round, miterLimit: 10))
    c.clip()
    c.drawLinearGradient(gradient([(0, color(0xF4FFFA)), (0.25, color(0xE4FFF3, 0.96)), (0.5, color(0xB4FFDD, 0.8)),
                                   (0.72, color(0x86F5C2, 0.55)), (1, color(0x6CE8B0, 0))]),
                         start: .zero, end: CGPoint(x: 388, y: 0), options: [.drawsBeforeStartLocation])
    c.restoreGState()
}

func drawArrow(_ c: CGContext) {
    let shape = arrow()
    // Soft, wide shadow plus a tight one that lifts the arrow.
    for (blur, alpha) in [(CGFloat(70), CGFloat(0.30)), (16, 0.30)] {
        c.saveGState()
        c.setShadow(offset: .zero, blur: blur, color: color(0x00402B, alpha))
        c.setFillColor(color(0xFFFFFF))
        c.addPath(shape)
        c.fillPath()
        c.restoreGState()
    }
    c.saveGState()
    c.addPath(shape)
    c.clip()
    c.vertical([(0, color(0xCDE6DB)), (0.2, color(0xDCF0E7)), (0.45, color(0xEAF7F1)), (0.7, color(0xF4FBF8)),
                (0.92, color(0xFFFFFF))], from: 160, to: 467)
    // Shading inside the edge, strongest at the shaft's end, none at the tip.
    c.faded([(0, 1), (0.45, 0.8), (0.8, 0.12), (1, 0)], from: 160, to: 460) {
        let outside = CGMutablePath()
        outside.addRect(CGRect(x: -500, y: -500, width: 2024, height: 2024))
        outside.addPath(shape)
        c.setShadow(offset: .zero, blur: 34, color: color(0x5FB694, 0.85))
        c.setFillColor(color(0x5FB694))
        c.addPath(outside)
        c.fillPath(using: .evenOdd)
        c.setShadow(offset: .zero, blur: 0, color: nil)
    }
    c.restoreGState()
}

func drawIcon() -> CGImage {
    let c = makeContext()
    c.vertical([(0, color(0x2CF0A2)), (0.07, color(0x24E99B)), (0.23, color(0x1BDD91)), (0.35, color(0x16D188)),
                (0.54, color(0x10BF7B)), (0.69, color(0x0CAE6F)), (0.82, color(0x089D63)), (0.91, color(0x06915B)),
                (1, color(0x048653))])
    // The middle is a little deeper, so the arrows stand out.
    c.faded([(0, 0.25), (0.25, 0.8), (0.5, 1), (0.8, 0.9), (1, 0.35)], from: 0, to: side) {
        c.drawLinearGradient(gradient([(0, color(0x00563A, 0)), (0.28, color(0x00563A, 0.2)), (0.5, color(0x00563A, 0.42)),
                                       (0.72, color(0x00563A, 0.2)), (1, color(0x00563A, 0))]),
                             start: CGPoint(x: 100, y: 0), end: CGPoint(x: 924, y: 0), options: [])
    }
    drawSide(c)
    mirrored(c) { drawSide(c) }
    drawArrow(c)
    flipped(c) { drawArrow(c) }
    return c.makeImage()!
}

func gray(_ image: CGImage) -> CGImage {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    return context.makeImage()!
}

let out = URL(fileURLWithPath: "Signalwise/Resources/AppIcon.icon/Assets", isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let icon = drawIcon()
// Light and dark share the artwork; the tinted appearance needs it in gray.
for (name, image) in [("light.png", icon), ("dark.png", icon), ("tinted.png", gray(icon))] {
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    print("wrote \(name)")
}
