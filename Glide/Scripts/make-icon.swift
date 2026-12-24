import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let rect = NSRect(x: 0, y: 0, width: size, height: size)
NSColor(calibratedRed: 0.07, green: 0.09, blue: 0.14, alpha: 1).setFill()
rect.fill()

let inset = rect.insetBy(dx: 96, dy: 96)
let path = NSBezierPath(roundedRect: inset, xRadius: 220, yRadius: 220)
NSColor(calibratedRed: 0.18, green: 0.72, blue: 0.78, alpha: 1).setFill()
path.fill()

let mark = NSBezierPath()
mark.move(to: NSPoint(x: 300, y: 620))
mark.curve(to: NSPoint(x: 730, y: 430), controlPoint1: NSPoint(x: 430, y: 760), controlPoint2: NSPoint(x: 620, y: 700))
mark.lineWidth = 54
mark.lineCapStyle = .round
NSColor.white.setStroke()
mark.stroke()

let dot = NSBezierPath(ovalIn: NSRect(x: 690, y: 360, width: 92, height: 92))
NSColor(calibratedRed: 0.98, green: 0.62, blue: 0.22, alpha: 1).setFill()
dot.fill()
image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Could not render icon\n", stderr)
    exit(1)
}

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
try png.write(to: URL(fileURLWithPath: output))
