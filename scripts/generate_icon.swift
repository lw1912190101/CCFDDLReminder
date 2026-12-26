import AppKit

// Render at a fixed pixel size, independent of the display scale of the build host.
let output = CommandLine.arguments.dropFirst().first ?? "assets/AppIcon-1024.png"
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func polygon(_ points: [(Int, Int)]) -> NSBezierPath {
    let result = NSBezierPath()
    for (index, xy) in points.enumerated() {
        let point = NSPoint(x: xy.0, y: xy.1)
        if index == 0 { result.move(to: point) } else { result.line(to: point) }
    }
    result.close()
    return result
}
func gradient(_ path: NSBezierPath, _ bottom: Int, _ top: Int, _ angle: CGFloat = 90) {
    NSGradient(starting: color(bottom), ending: color(top))!.draw(in: path, angle: angle)
}
func stroke(_ path: NSBezierPath, _ ink: NSColor, _ width: CGFloat) {
    ink.setStroke()
    path.lineWidth = width
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.stroke()
}

let square = NSBezierPath(roundedRect: NSRect(x: 60, y: 60, width: 904, height: 904),
                          xRadius: 205, yRadius: 205)
square.addClip()
gradient(square, 0x207875, 0x00212b, 78)
let moon = NSBezierPath(ovalIn: NSRect(x: 520, y: 462, width: 288, height: 288))
gradient(moon, 0xffad58, 0xffedba)
gradient(polygon([(0, 486), (213, 547), (412, 436), (665, 563), (752, 520), (1024, 638),
                  (1024, 0), (0, 0)]), 0x0c4248, 0x63a794)
gradient(polygon([(0, 330), (266, 517), (419, 412), (701, 298), (0, 0)]), 0x083f40, 0x339187)
gradient(polygon([(0, 151), (425, 596), (481, 562), (549, 632), (846, 332), (1024, 409),
                  (1024, 0), (0, 0)]), 0x001722, 0x0c525a)
gradient(polygon([(0, 151), (425, 596), (481, 562), (549, 632), (460, 437), (438, 458),
                  (318, 312), (252, 306), (0, 91)]), 0x0a514d, 0x87dec8)
color(0xffeed0).setFill()
polygon([(348, 515), (425, 596), (481, 562), (549, 632), (651, 529), (571, 564), (533, 525),
         (540, 571), (482, 519), (430, 548)]).fill()
gradient(polygon([(0, 287), (265, 187), (439, 252), (523, 242), (749, 385), (822, 355),
                  (1024, 477), (1024, 0), (0, 0)]), 0x001a22, 0x17736e, 59)
gradient(polygon([(0, 332), (228, 275), (372, 209), (547, 168), (740, 247), (1024, 319),
                  (1024, 0), (0, 0)]), 0x00141f, 0x00343e)
// Calendar outline and binding tabs are optically thicker than the edge highlight.
let page = NSBezierPath(roundedRect: NSRect(x: 196, y: 218, width: 632, height: 552),
                        xRadius: 95, yRadius: 95)
stroke(page, color(0xfff3cf, 0.98), 36)
for x in [358, 666] {
    let tab = NSBezierPath()
    tab.move(to: NSPoint(x: x, y: 715))
    tab.line(to: NSPoint(x: x, y: 827))
    stroke(tab, color(0x073139), 76)
    stroke(tab, color(0xffdf99), 44)
}
stroke(square, color(0x9feeda, 0.23), 9)
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
