import AppKit
import Foundation

enum Artwork {
    case light
    case dark
    case pencil
    case ink
}

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha).cgColor
}

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func gradient(_ colors: [CGColor], locations: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: locations)!
}

func shade(_ path: CGPath, in context: CGContext, with colors: [CGColor], locations: [CGFloat]? = nil,
           from start: CGPoint, to end: CGPoint) {
    context.saveGState()
    context.addPath(path)
    context.clip()
    context.drawLinearGradient(gradient(colors, locations: locations), start: start, end: end,
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()
}

func fill(_ path: CGPath, in context: CGContext, with color: CGColor) {
    context.setFillColor(color)
    context.addPath(path)
    context.fillPath()
}

func drawPlate(_ rect: CGRect, in context: CGContext, dark: Bool) -> CGPath {
    let radius = rect.width * 0.255
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    let pearl = dark ? color(0.125, 0.151, 0.192) : color(0.99, 0.99, 1)
    let shadeColor = dark ? color(0.030, 0.042, 0.060) : color(0.81, 0.84, 0.92)
    let upperLeft = CGPoint(x: rect.minX, y: rect.maxY)
    let lowerRight = CGPoint(x: rect.maxX, y: rect.minY)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -13), blur: 26,
                      color: color(0.08, 0.11, 0.17, dark ? 0.38 : 0.26))
    fill(path, in: context, with: shadeColor)
    context.restoreGState()

    shade(path, in: context, with: [pearl, shadeColor], from: upperLeft, to: lowerRight)
    context.saveGState()
    context.addPath(path)
    context.clip()
    let softLight = gradient([color(0.93, 0.96, 1, dark ? 0.06 : 0.47), color(0.93, 0.96, 1, 0)])
    context.drawRadialGradient(softLight, startCenter: upperLeft, startRadius: 0,
                               endCenter: upperLeft, endRadius: rect.width * 0.72, options: [])
    context.restoreGState()

    let rim = CGPath(roundedRect: rect.insetBy(dx: 2, dy: 2),
                     cornerWidth: radius - 2, cornerHeight: radius - 2, transform: nil)
    let rimBand = rim.copy(strokingWithWidth: 3.5, lineCap: .round, lineJoin: .round, miterLimit: 4)
    shade(rimBand, in: context,
          with: [color(1, 1, 1, dark ? 0.24 : 0.82), color(0.76, 0.81, 0.92, dark ? 0.05 : 0.15)],
          from: upperLeft, to: lowerRight)
    return path
}

func makePencilReflection(shoulder: CGFloat) -> CGImage {
    let width = 320
    let height = 768
    let reflection = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                               bytesPerRow: 0, space: colorSpace,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let lacquer = gradient([color(0.26, 0.56, 0.91), color(0.34, 0.65, 0.97), color(0.59, 0.83, 0.99),
                            color(0.28, 0.63, 0.97), color(0.19, 0.54, 0.94), color(0.12, 0.43, 0.83),
                            color(0.08, 0.29, 0.62)], locations: [0, 0.09, 0.21, 0.35, 0.57, 0.82, 1])
    reflection.setShouldAntialias(false)
    for row in 0..<height {
        let y = CGFloat(row) + 0.5
        // Move the highlight inward gradually as the pencil narrows.
        let taper = max(0, 1 - y / (CGFloat(height) * shoulder))
        let shift = CGFloat(width) * 0.29 * taper * taper
        reflection.saveGState()
        reflection.clip(to: CGRect(x: 0, y: row, width: width, height: 1))
        reflection.drawLinearGradient(lacquer, start: CGPoint(x: shift, y: y),
                                      end: CGPoint(x: CGFloat(width) + shift, y: y),
                                      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        reflection.restoreGState()
    }
    return reflection.makeImage()!
}

struct PencilLayout {
    let plate: CGRect

    private static let shoulderHeight: CGFloat = 0.502
    private static let tipHeight: CGFloat = 0.244
    private static let reflection = makePencilReflection(shoulder: (shoulderHeight - tipHeight) / (1 - tipHeight))
    private var center: CGFloat { plate.midX }
    private var halfWidth: CGFloat { plate.width * 0.139 }
    private var shoulder: CGFloat { plate.minY + plate.height * Self.shoulderHeight }
    private var tip: CGFloat { plate.minY + plate.height * Self.tipHeight }

    func drawInk(in context: CGContext, with ink: CGColor, pixels: Int) {
        let thickness = max(plate.height * 0.012, 560 / CGFloat(pixels))
        context.setFillColor(ink)
        context.fill(CGRect(x: plate.minX, y: tip - thickness * 0.42,
                            width: center - plate.minX, height: thickness))
    }

    func drawPencil(in context: CGContext, shadow: Bool, dark: Bool) {
        let left = center - halfWidth
        let right = center + halfWidth
        let bend = halfWidth * 0.110
        let nose = plate.width * 0.033
        let taper = plate.minY + plate.height * 0.445
        let noseShoulder = tip + plate.height * 0.037
        let noseControl = tip + plate.height * 0.016
        let shoulderControl = shoulder - plate.height * 0.023
        let taperControl = taper + plate.height * 0.014
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: plate.maxY))
        path.addLine(to: CGPoint(x: left, y: shoulder))
        path.addCurve(to: CGPoint(x: left + bend, y: taper),
                      control1: CGPoint(x: left, y: shoulderControl),
                      control2: CGPoint(x: left + bend * 0.44, y: taperControl))
        path.addLine(to: CGPoint(x: center - nose, y: noseShoulder))
        path.addCurve(to: CGPoint(x: center, y: tip),
                      control1: CGPoint(x: center - nose * 0.62, y: noseControl),
                      control2: CGPoint(x: center - nose * 0.32, y: tip))
        path.addCurve(to: CGPoint(x: center + nose, y: noseShoulder),
                      control1: CGPoint(x: center + nose * 0.32, y: tip),
                      control2: CGPoint(x: center + nose * 0.62, y: noseControl))
        path.addLine(to: CGPoint(x: right - bend, y: taper))
        path.addCurve(to: CGPoint(x: right, y: shoulder),
                      control1: CGPoint(x: right - bend * 0.44, y: taperControl),
                      control2: CGPoint(x: right, y: shoulderControl))
        path.addLine(to: CGPoint(x: right, y: plate.maxY))
        path.closeSubpath()

        if shadow {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 9, height: -8), blur: 19,
                              color: color(0.03, 0.10, 0.23, dark ? 0.37 : 0.24))
            fill(path, in: context, with: color(0.19, 0.54, 0.94))
            context.restoreGState()
        }

        context.saveGState()
        context.addPath(path)
        context.clip()
        context.interpolationQuality = .high
        context.draw(Self.reflection, in: CGRect(x: left, y: tip, width: right - left, height: plate.maxY - tip))
        context.restoreGState()
        shade(path, in: context, with: [color(0.02, 0.12, 0.37, 0), color(0.02, 0.12, 0.37, 0.36)],
              from: CGPoint(x: center, y: tip + plate.height * 0.13), to: CGPoint(x: center, y: tip))
    }
}

func drawIcon(pixels: Int, artwork: Artwork) throws -> Data {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                       isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileWriteUnknown) }
    let context = graphics.cgContext
    context.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)
    context.setShouldAntialias(true)

    let canvas = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    switch artwork {
    case .pencil:
        // Icon Composer supplies the plate mask and shadow around these layers.
        PencilLayout(plate: canvas).drawPencil(in: context, shadow: false, dark: false)
    case .ink:
        PencilLayout(plate: canvas).drawInk(in: context, with: color(1, 1, 1), pixels: pixels)
    case .light, .dark:
        let plate = canvas.insetBy(dx: 96, dy: 96)
        let dark = artwork == .dark
        let path = drawPlate(plate, in: context, dark: dark)
        context.saveGState()
        context.addPath(path)
        context.clip()
        let layout = PencilLayout(plate: plate)
        let ink = dark ? color(221.0 / 255, 231.0 / 255, 244.0 / 255) : color(0, 0, 0)
        layout.drawInk(in: context, with: ink, pixels: pixels)
        layout.drawPencil(in: context, shadow: true, dark: dark)
        context.restoreGState()
    }

    guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    return png
}

let arguments = CommandLine.arguments
let usage = "Usage: swift scripts/make-icon.swift /path/to/output [--dark-preview | --foreground | --adaptive-assets]"
guard arguments.count == 2 || arguments.count == 3 else { fatalError(usage) }
let directory = URL(fileURLWithPath: arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let artwork: Artwork
switch arguments.count == 3 ? arguments[2] : "" {
case "": artwork = .light
case "--dark-preview": artwork = .dark
case "--foreground": artwork = .pencil
case "--adaptive-assets":
    try drawIcon(pixels: 1024, artwork: .pencil).write(to: directory.appendingPathComponent("Pencil.png"), options: .atomic)
    try drawIcon(pixels: 1024, artwork: .ink).write(to: directory.appendingPathComponent("Ink.png"), options: .atomic)
    exit(0)
default: fatalError(usage)
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        let file = directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try drawIcon(pixels: size * scale, artwork: artwork).write(to: file, options: .atomic)
    }
}
