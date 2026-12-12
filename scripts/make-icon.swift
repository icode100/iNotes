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
    let pearl = dark ? color(0.21, 0.23, 0.27) : color(0.99, 0.99, 1)
    let shadeColor = dark ? color(0.07, 0.084, 0.109) : color(0.81, 0.84, 0.92)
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
    let softLight = gradient([color(0.93, 0.96, 1, dark ? 0.12 : 0.47), color(0.93, 0.96, 1, 0)])
    context.drawRadialGradient(softLight, startCenter: upperLeft, startRadius: 0,
                               endCenter: upperLeft, endRadius: rect.width * 0.72, options: [])
    context.restoreGState()

    let rim = CGPath(roundedRect: rect.insetBy(dx: 2, dy: 2),
                     cornerWidth: radius - 2, cornerHeight: radius - 2, transform: nil)
    let rimBand = rim.copy(strokingWithWidth: 3.5, lineCap: .round, lineJoin: .round, miterLimit: 4)
    shade(rimBand, in: context,
          with: [color(1, 1, 1, dark ? 0.30 : 0.82), color(0.76, 0.81, 0.92, dark ? 0.05 : 0.15)],
          from: upperLeft, to: lowerRight)
    return path
}

struct PencilLayout {
    let plate: CGRect

    private var center: CGFloat { plate.midX }
    private var halfWidth: CGFloat { plate.width * 0.150 }
    private var shoulder: CGFloat { plate.minY + plate.height * 0.470 }
    private var tip: CGFloat { plate.minY + plate.height * 0.241 }

    func drawInk(in context: CGContext, with ink: CGColor, pixels: Int) {
        let thickness = max(plate.height * 0.017, 560 / CGFloat(pixels))
        context.setFillColor(ink)
        context.fill(CGRect(x: plate.minX, y: tip - thickness * 0.42,
                            width: center - plate.minX, height: thickness))
    }

    func drawPencil(in context: CGContext, shadow: Bool, dark: Bool) {
        let left = center - halfWidth
        let right = center + halfWidth
        let turn = plate.width * 0.010
        let nose = plate.width * 0.015
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: plate.maxY))
        path.addLine(to: CGPoint(x: left, y: shoulder + turn))
        path.addQuadCurve(to: CGPoint(x: left + turn, y: shoulder - turn),
                          control: CGPoint(x: left, y: shoulder))
        path.addLine(to: CGPoint(x: center - nose, y: tip + nose * 0.78))
        path.addQuadCurve(to: CGPoint(x: center, y: tip),
                          control: CGPoint(x: center - nose * 0.54, y: tip))
        path.addQuadCurve(to: CGPoint(x: center + nose, y: tip + nose * 0.78),
                          control: CGPoint(x: center + nose * 0.54, y: tip))
        path.addLine(to: CGPoint(x: right - turn, y: shoulder - turn))
        path.addQuadCurve(to: CGPoint(x: right, y: shoulder + turn),
                          control: CGPoint(x: right, y: shoulder))
        path.addLine(to: CGPoint(x: right, y: plate.maxY))
        path.closeSubpath()

        let gold = color(1, 0.765, 0.015)
        if shadow {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 9, height: -8), blur: 19,
                              color: color(0.10, 0.07, 0.03, dark ? 0.37 : 0.22))
            fill(path, in: context, with: gold)
            context.restoreGState()
        }

        // Wide transitions across the lacquer create reflections without adding
        // ruled lines or outlines to the barrel.
        shade(path, in: context,
              with: [color(1, 0.74, 0.01), color(1, 0.855, 0.28), color(1, 0.918, 0.51),
                     color(1, 0.812, 0.095), gold, color(0.92, 0.640, 0.008), color(0.87, 0.565, 0)],
              locations: [0, 0.10, 0.23, 0.43, 0.64, 0.91, 1],
              from: CGPoint(x: left, y: shoulder), to: CGPoint(x: right, y: shoulder))

        context.saveGState()
        context.clip(to: CGRect(x: left, y: tip, width: right - left, height: shoulder - tip))
        shade(path, in: context,
              with: [color(0.92, 0.61, 0.01, 0.27), color(1, 0.77, 0.01, 0.08), color(0.91, 0.57, 0.01, 0.31)],
              locations: [0, 0.53, 1],
              from: CGPoint(x: left, y: shoulder), to: CGPoint(x: right, y: tip))
        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.clip()
        let crown = gradient([color(1, 0.98, 0.70, 0.54), color(1, 0.98, 0.70, 0)])
        context.drawLinearGradient(crown, start: CGPoint(x: center, y: plate.maxY),
                                   end: CGPoint(x: center, y: plate.maxY - 5), options: [])
        context.restoreGState()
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
