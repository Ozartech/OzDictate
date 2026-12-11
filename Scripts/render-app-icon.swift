import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: swift render-app-icon.swift <output.iconset>\n".utf8))
    exit(2)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let variants = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
]
let space = CGColorSpace(name: CGColorSpace.sRGB)!
for (pixels, name) in variants {
    let canvas = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                           bytesPerRow: pixels * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = Double(pixels) / 1024
    canvas.scaleBy(x: scale, y: scale)

    let tile = CGPath(roundedRect: CGRect(x: 88, y: 96, width: 848, height: 848),
                      cornerWidth: 183, cornerHeight: 183, transform: nil)
    canvas.saveGState()
    canvas.setShadow(offset: CGSize(width: 0, height: -18), blur: 27, color: color(0.04, 0.08, 0.14, 0.36))
    canvas.addPath(tile)
    canvas.setFillColor(color(0.06, 0.13, 0.21))
    canvas.fillPath()
    canvas.restoreGState()

    canvas.saveGState()
    canvas.addPath(tile)
    canvas.clip()
    let base = CGGradient(colorsSpace: space, colors: [
        color(0.21, 0.32, 0.58), color(0.09, 0.21, 0.37), color(0.03, 0.10, 0.17)
    ] as CFArray, locations: [0, 0.52, 1])!
    canvas.drawLinearGradient(base, start: CGPoint(x: 220, y: 985), end: CGPoint(x: 820, y: 90),
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let glow = CGGradient(colorsSpace: space, colors: [
        color(0.33, 0.90, 0.80, 0.32), color(0.20, 0.65, 0.74, 0.10), color(0.12, 0.50, 0.75, 0)
    ] as CFArray, locations: [0, 0.48, 1])!
    let center = CGPoint(x: 710, y: 650)
    canvas.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: 570,
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    canvas.restoreGState()

    canvas.addPath(tile)
    canvas.setStrokeColor(color(0.55, 0.77, 0.91, 0.42))
    canvas.setLineWidth(5)
    canvas.strokePath()

    canvas.setLineWidth(6)
    canvas.setLineCap(.round)
    canvas.setStrokeColor(color(0.62, 0.94, 0.93, 0.30))
    let ringCenter = CGPoint(x: 512, y: 520)
    canvas.addArc(center: ringCenter, radius: 281, startAngle: 0.21 * .pi, endAngle: 0.79 * .pi, clockwise: false)
    canvas.strokePath()
    canvas.addArc(center: ringCenter, radius: 281, startAngle: 1.21 * .pi, endAngle: 1.79 * .pi, clockwise: false)
    canvas.strokePath()

    let wave = CGMutablePath()
    for (x, height) in [(312.0, 109.0), (412.0, 236.0), (512.0, 376.0), (612.0, 266.0), (712.0, 142.0)] {
        wave.addRoundedRect(in: CGRect(x: x - 25, y: 520 - height / 2, width: 50, height: height),
                            cornerWidth: 25, cornerHeight: 25)
    }
    canvas.saveGState()
    canvas.setShadow(offset: .zero, blur: 32, color: color(0.50, 0.93, 0.89, 0.38))
    canvas.setFillColor(color(0.69, 0.96, 0.96))
    canvas.addPath(wave)
    canvas.fillPath()
    canvas.restoreGState()
    canvas.addPath(wave)
    canvas.clip()
    let sound = CGGradient(colorsSpace: space, colors: [
        color(0.99, 1, 1), color(0.45, 0.94, 0.87)
    ] as CFArray, locations: [0, 1])!
    canvas.drawLinearGradient(sound, start: CGPoint(x: 510, y: 728), end: CGPoint(x: 510, y: 325),
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    let path = output.appendingPathComponent(name) as CFURL
    let writer = CGImageDestinationCreateWithURL(path, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(writer, canvas.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(writer))
}
