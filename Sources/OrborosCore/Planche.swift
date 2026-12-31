import AppKit

/// Toutes les images d'une série côte à côte et numérotées : un seul regard suffit pour les comparer.
enum Planche {
    static func creer(_ l: [String], vers: URL) throws {
        let cote = 360, colonnes = min(4, max(1, Int(Double(l.count).squareRoot().rounded(.up)))), rangs = (l.count + colonnes - 1) / colonnes
        guard !l.isEmpty, let c = CGContext(data: nil, width: colonnes * cote, height: rangs * cote, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw Erreur.appel("La planche n'a pas pu être créée.") }
        c.setFillColor(CGColor(gray: 0.93, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        for (i, f) in l.enumerated() {
            let x = CGFloat(i % colonnes * cote), y = CGFloat((rangs - 1 - i / colonnes) * cote), n = CGFloat(cote)
            if let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: f) as CFURL, nil),
               let m = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: cote] as CFDictionary) {
                let k = min((n - 24) / CGFloat(m.width), (n - 24) / CGFloat(m.height)), w = CGFloat(m.width) * k, h = CGFloat(m.height) * k
                c.draw(m, in: CGRect(x: x + (n - w) / 2, y: y + (n - h) / 2, width: w, height: h))
            }
            ("\(i + 1)" as NSString).draw(at: NSPoint(x: x + 16, y: y + n - 38), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 24), .foregroundColor: NSColor.black, .strokeColor: NSColor.white, .strokeWidth: -4])
        }
        guard let i = c.makeImage(), let d = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) else { throw Erreur.appel("La planche n'a pas pu être créée.") }
        try FileManager.default.createDirectory(at: vers.deletingLastPathComponent(), withIntermediateDirectories: true)
        try d.write(to: vers, options: .atomic)
    }
}
