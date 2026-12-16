import AppKit

private func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

private func square(x: CGFloat, y: CGFloat, size: CGFloat, radius: CGFloat,
                    rotation: CGFloat = 0) -> NSBezierPath {
    // Continuous corners taper into the straight edges of the grid.
    let result = NSBezierPath()
    let a = size / 2, b = a - radius * 1.47, c = a - radius * 0.19
    result.move(to: .init(x: -b, y: -a))
    for i in 0..<4 {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let angle = Double(i) * .pi / 2
            return CGPoint(x: x * cos(angle) - y * sin(angle), y: x * sin(angle) + y * cos(angle))
        }
        result.line(to: p(b, -a))
        result.curve(to: p(a, -b), controlPoint1: p(c, -a), controlPoint2: p(a, -c))
    }
    result.close()
    var transform = AffineTransform(translationByX: x, byY: y)
    transform.rotate(byDegrees: rotation)
    result.transform(using: transform)
    return result
}

private func icon(_ pixels: Int) throws -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let graphics = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = graphics
    graphics.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let plate = square(x: 512, y: 512, size: 824, radius: 186)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = CGFloat(pixels) * 0.029
    shadow.shadowOffset = .init(width: 0, height: -CGFloat(pixels) * 0.02)
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
    shadow.set()
    NSColor.white.setFill()
    plate.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [color(0xffffff), color(0xe6eaf3), color(0xbfc6d4)])?.draw(in: plate, angle: -90)
    plate.lineWidth = 3
    NSColor.white.withAlphaComponent(0.71).setStroke()
    plate.stroke()
    let colors = [[0x91f650, 0x1dc64b], [0x71e8ff, 0x118bff], [0xff8d77, 0xff645e, 0xff1e30],
                  [0xffca65, 0xff8616], [0x69a7ff, 0x3454df], [0xff86bd, 0xec3595],
                  [0xff8789, 0xf22b2d], [0x7ff5d6, 0x13b898], [0xc294ff, 0x843de4]]
    for (i, stops) in colors.enumerated() {
        // Keep the raised top-right tile centered so its outer margins stay even.
        let raised = i == 2
        let cell = square(x: 512 + CGFloat(i % 3 - 1) * 218, y: 512 - CGFloat(i / 3 - 1) * 218,
                          size: raised ? 196 : 172, radius: raised ? 44 : 39,
                          rotation: raised ? -10 : 0)
        if raised {
            NSGraphicsContext.saveGraphicsState()
            graphics.cgContext.translateBy(x: 0, y: -2)
            let lift = NSShadow()
            lift.shadowBlurRadius = CGFloat(pixels) * 0.02
            lift.shadowOffset = .init(width: -CGFloat(pixels) * 0.004, height: -CGFloat(pixels) * 0.01)
            lift.shadowColor = color(0x211b38).withAlphaComponent(0.44)
            lift.set()
            color(0xcf1621).setFill()
            cell.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        NSGradient(colors: stops.map(color))?.draw(in: cell, angle: -90)
    }
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for side in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let filename = "icon_\(side)x\(side)" + (scale == 2 ? "@2x" : "") + ".png"
        try icon(side * scale).write(to: root.appendingPathComponent(filename))
    }
}
