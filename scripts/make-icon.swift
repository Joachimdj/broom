// Draws the app icon. Usage: swift scripts/make-icon.swift <folder.iconset>
import AppKit

let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)

func draw(_ pixels: Int) -> Data {
    let image = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
        NSColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
    }
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(16, 118, 128), ending: color(64, 196, 180))!.draw(in: plate, angle: 90)
    plate.addClip()

    // The broom is drawn upright around its own centre, then tilted.
    context.translateBy(x: 512, y: 512)
    context.rotate(by: -.pi / 5)
    color(250, 240, 220).setFill()
    NSBezierPath(roundedRect: NSRect(x: -24, y: -20, width: 48, height: 400), xRadius: 24, yRadius: 24).fill()

    let bristles = NSBezierPath()
    bristles.move(to: NSPoint(x: -92, y: -60))
    bristles.line(to: NSPoint(x: 92, y: -60))
    bristles.curve(to: NSPoint(x: 190, y: -330), controlPoint1: NSPoint(x: 110, y: -150), controlPoint2: NSPoint(x: 150, y: -250))
    bristles.curve(to: NSPoint(x: -190, y: -330), controlPoint1: NSPoint(x: 80, y: -375), controlPoint2: NSPoint(x: -80, y: -375))
    bristles.curve(to: NSPoint(x: -92, y: -60), controlPoint1: NSPoint(x: -150, y: -250), controlPoint2: NSPoint(x: -110, y: -150))
    color(255, 200, 92).setFill()
    bristles.fill()
    color(214, 146, 40).setStroke()
    for offset in [-1.0, -0.5, 0, 0.5, 1.0] {
        let line = NSBezierPath()
        line.move(to: NSPoint(x: offset * 56, y: -110))
        line.line(to: NSPoint(x: offset * 116, y: -290))
        line.lineWidth = 11
        line.lineCapStyle = .round
        line.stroke()
    }
    color(255, 255, 255).setFill()
    NSBezierPath(roundedRect: NSRect(x: -104, y: -78, width: 208, height: 74), xRadius: 26, yRadius: 26).fill()
    return image.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: URL(fileURLWithPath: "\(folder)/icon_\(size)x\(size)@2x.png"))
}
