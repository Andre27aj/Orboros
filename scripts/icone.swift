import AppKit
// Découpe design/icone.jpeg (dessinée par Gemini) au format d'icône macOS : icone.swift <source> <sortie.png>
let src = NSImage(contentsOfFile: CommandLine.arguments[1])!
let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let c = NSGraphicsContext(bitmapImageRep: r)!; NSGraphicsContext.current = c; c.imageInterpolation = .high
let cadre = NSRect(x: 100, y: 100, width: 824, height: 824)
let forme = NSBezierPath(roundedRect: cadre, xRadius: 185, yRadius: 185)
c.saveGraphicsState()
let o = NSShadow(); o.shadowColor = .black.withAlphaComponent(0.35); o.shadowBlurRadius = 22; o.shadowOffset = NSSize(width: 0, height: -10); o.set()
NSColor.black.setFill(); forme.fill()
c.restoreGraphicsState(); c.saveGraphicsState(); forme.addClip()
let s = src.size, m = s.width * 0.05
src.draw(in: cadre, from: NSRect(x: m, y: m, width: s.width - 2 * m, height: s.height - 2 * m), operation: .sourceOver, fraction: 1)
c.restoreGraphicsState()
NSColor.white.withAlphaComponent(0.12).setStroke(); let b = NSBezierPath(roundedRect: cadre.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183); b.lineWidth = 4; b.stroke()
try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
