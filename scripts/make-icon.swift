import AppKit
import Foundation
let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()
NSColor(calibratedRed: 0.025, green: 0.06, blue: 0.14, alpha: 1).setFill()
NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()
NSColor(calibratedRed: 0.2, green: 0.65, blue: 1, alpha: 1).setStroke()
for (i, height) in [170.0, 310.0, 470.0, 630.0, 470.0, 310.0, 170.0].enumerated() {
    let path = NSBezierPath()
    path.lineWidth = 48; path.lineCapStyle = .round
    let x = 224.0 + Double(i) * 96
    path.move(to: NSPoint(x: x, y: 512-height/2))
    path.line(to: NSPoint(x: x, y: 512+height/2)); path.stroke()
}
image.unlockFocus()
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Resources/Assets.xcassets/AppIcon.appiconset/Icon.png"))
