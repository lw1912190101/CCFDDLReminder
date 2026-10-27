import AppKit
let output = CommandLine.arguments[1]
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: 1024, height: 1024).fill()
let tile = NSBezierPath(roundedRect: NSRect(x: 56, y: 56, width: 912, height: 912), xRadius: 205, yRadius: 205)
NSGradient(starting: NSColor(red: 0.08, green: 0.24, blue: 0.46, alpha: 1), ending: NSColor(red: 0.03, green: 0.10, blue: 0.25, alpha: 1))!.draw(in: tile, angle: -80)
NSColor(white: 1, alpha: 0.98).setFill()
NSBezierPath(roundedRect: NSRect(x: 214, y: 250, width: 584, height: 548), xRadius: 88, yRadius: 88).fill()
NSColor(red: 0.13, green: 0.62, blue: 0.73, alpha: 1).setFill()
let header = NSBezierPath(roundedRect: NSRect(x: 214, y: 636, width: 584, height: 162), xRadius: 88, yRadius: 88)
header.fill()
NSRect(x: 214, y: 636, width: 584, height: 82).fill()
NSColor(white: 1, alpha: 1).setStroke()
for x in [355.0, 657.0] {
    let ring = NSBezierPath();ring.lineWidth=32;ring.lineCapStyle = .round
    ring.move(to: NSPoint(x:x, y:758));ring.line(to:NSPoint(x:x,y:838));ring.stroke()
}
NSColor(red: 0.16, green: 0.30, blue: 0.46, alpha: 1).setFill()
for x in [303.0, 439.0, 575.0] {
    for y in [406.0, 532.0] {
        NSBezierPath(roundedRect: NSRect(x:x,y:y,width:64,height:52),xRadius:13,yRadius:13).fill()
    }
}
NSColor(red: 0.03, green: 0.10, blue: 0.25, alpha: 1).setFill()
NSBezierPath(ovalIn:NSRect(x:526,y:158,width:342,height:342)).fill()
NSColor(red: 1, green: 0.61, blue: 0.24, alpha: 1).setFill()
NSBezierPath(ovalIn:NSRect(x:546,y:178,width:302,height:302)).fill()
NSColor(red: 0.12, green: 0.18, blue: 0.27, alpha: 1).setStroke()
let hands=NSBezierPath();hands.lineWidth=25;hands.lineCapStyle = .round;hands.lineJoinStyle = .round
hands.move(to:NSPoint(x:697,y:427));hands.line(to:NSPoint(x:697,y:329));hands.line(to:NSPoint(x:761,y:289));hands.stroke()
image.unlockFocus()
let bitmap=NSBitmapImageRep(data:image.tiffRepresentation!)!
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:output))
