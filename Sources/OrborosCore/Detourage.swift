import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// Retire le fond d'une image, sur ce Mac, sans appeler d'IA. L'original n'est jamais modifié.
public enum Detourage {
    static let suffixe = "-transparent.png"
    static let suffixeVide = "-vide-transparent.png"
    /// Les trous du sujet ont aussi été vidés.
    public static func estVidee(_ chemin: String) -> Bool { chemin.hasSuffix(suffixeVide) }
    /// L'image d'avant, posée à côté.
    public static func original(_ f: String) -> String {
        guard estTransparente(f) else { return f }
        let b = String(f.dropLast(estVidee(f) ? suffixeVide.count : suffixe.count))
        return ["png", "jpg", "jpeg", "webp"].map { b + "." + $0 }.first { FileManager.default.fileExists(atPath: $0) } ?? f
    }
    public static func estTransparente(_ chemin: String) -> Bool { chemin.hasSuffix(suffixe) }

    /// Le patron veut-il un fond transparent ? « Un vase transparent » ne compte pas.
    public static func voulu(_ s: String) -> Bool {
        let t = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).lowercased()
        func a(_ r: String) -> Bool { t.range(of: r, options: .regularExpression) != nil }
        if a(#"(pas|non|jamais)\s+(de\s+|un\s+|le\s+)?(fond|arriere[- ]plan)\s+transparent"#) { return false }
        return a(#"(fond|arriere[- ]plan|png)\s+(\w+\s+)?transparent"#) || a(#"transparent\s+background"#) || a(#"sans\s+(fond|arriere[- ]plan)\b"#)
            || a(#"\bdetour(e|er|ee|es|ees|age)\b"#) || a(#"\b(enleve|enlever|retire|retirer|supprime|supprimer|vire|virer)\s+(le\s+|l['’]\s*)(fond|arriere[- ]plan)"#)
    }

    /// Rend le chemin de la nouvelle image, posée à côté de l'original.
    public static func detourer(_ source: URL, trous: Bool = false) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            guard let s = CGImageSourceCreateWithURL(source as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { throw Erreur.appel("Image illisible.") }
            guard let r = try fondUni(i, trous: trous) ?? (trous ? nil : sujet(i)) else { throw Erreur.appel(trous ? "Les trous ne se vident que sur un fond d'une seule couleur." : "Le sujet ne se distingue pas assez du fond.") }
            let vers = source.deletingLastPathComponent().appendingPathComponent(source.deletingPathExtension().lastPathComponent + (trous ? suffixeVide : suffixe))
            guard let d = CGImageDestinationCreateWithURL(vers as CFURL, UTType.png.identifier as CFString, 1, nil) else { throw Erreur.appel("Impossible d'écrire l'image.") }
            CGImageDestinationAddImage(d, r, nil)
            guard CGImageDestinationFinalize(d) else { throw Erreur.appel("Impossible d'écrire l'image.") }
            return vers
        }.value
    }

    /// Fond d'une seule couleur : on part des bords, donc un reflet blanc à l'intérieur du sujet reste. nil si le fond n'est pas uni.
    static func fondUni(_ i: CGImage, trous: Bool = false) throws -> CGImage? {
        let l = i.width, h = i.height, n = l * h, seuil = 28
        guard l > 8, h > 8, n <= 64_000_000, let c = CGContext(data: nil, width: l, height: h, bitsPerComponent: 8, bytesPerRow: l * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let brut = c.data else { return nil }
        c.draw(i, in: CGRect(x: 0, y: 0, width: l, height: h))
        let p = brut.bindMemory(to: UInt8.self, capacity: n * 4)

        var bord: [Int] = []
        for x in 0..<l { bord.append(x); bord.append((h - 1) * l + x) }
        for y in 1..<(h - 1) { bord.append(y * l); bord.append(y * l + l - 1) }
        guard bord.allSatisfy({ p[$0 * 4 + 3] == 255 }) else { throw Erreur.appel("Cette image a déjà un fond transparent.") }
        let fond = (0..<3).map { k in bord.map { Int(p[$0 * 4 + k]) }.sorted()[bord.count / 2] }
        func ecart(_ j: Int) -> Int { max(abs(Int(p[j * 4]) - fond[0]), abs(Int(p[j * 4 + 1]) - fond[1]), abs(Int(p[j * 4 + 2]) - fond[2])) }
        guard bord.filter({ ecart($0) <= seuil }).count * 100 >= bord.count * 90 else { return nil }

        // 0 = sujet, 1 = fond, 2 et 3 = contour, du dehors vers le dedans.
        var zone = [UInt8](repeating: 0, count: n), pile: [Int] = []
        func voisins(_ j: Int, _ f: (Int) -> Void) {
            let x = j % l
            if x > 0 { f(j - 1) }; if x < l - 1 { f(j + 1) }; if j >= l { f(j - l) }; if j < n - l { f(j + l) }
        }
        for j in bord where zone[j] == 0 && ecart(j) <= seuil { zone[j] = 1; pile.append(j) }
        var vide = pile
        while let j = pile.popLast() { voisins(j) { if zone[$0] == 0 && ecart($0) <= seuil { zone[$0] = 1; pile.append($0); vide.append($0) } } }
        if trous {
            // Une plage fermée de la couleur exacte du fond, assez grande pour ne pas être un simple reflet.
            var vu = [Bool](repeating: false, count: n)
            for d in 0..<n where zone[d] == 0 && !vu[d] && ecart(d) <= 10 {
                var plage = [d], k = 0; vu[d] = true
                while k < plage.count { voisins(plage[k]) { if zone[$0] == 0 && !vu[$0] && ecart($0) <= seuil { vu[$0] = true; plage.append($0) } }; k += 1 }
                if plage.count * 4000 >= n { for j in plage { zone[j] = 1 }; vide += plage }
            }
        }
        guard vide.count * 100 >= n * 2, vide.count * 1000 <= n * 995 else { return nil }
        var contour: [Int] = [], front = vide
        for k in UInt8(2)...3 {
            var suite: [Int] = []
            for j in front { voisins(j) { if zone[$0] == 0 { zone[$0] = k; suite.append($0) } } }
            contour += suite; front = suite
        }

        // Le contour mélange le sujet et le fond : on retrouve la part de chacun, sinon il reste un liseré.
        var neufs: [(Int, UInt8, UInt8, UInt8, UInt8)] = []
        for j in contour {
            let x = j % l, y = j / l
            var pur = j, loin = -1, sur = false
            for v in max(0, y - 3)...min(h - 1, y + 3) {
                for u in max(0, x - 3)...min(l - 1, x + 3) {
                    let q = v * l + u
                    guard zone[q] != 1 else { continue }
                    let dedans = zone[q] == 0, e = ecart(q)
                    if (dedans && !sur) || (dedans == sur && e > loin) { pur = q; loin = e; sur = dedans }
                }
            }
            guard loin > seuil * 2 else { continue }
            var haut = 0.0, bas = 0.0
            for k in 0..<3 { let f = Double(Int(p[pur * 4 + k]) - fond[k]); haut += Double(Int(p[j * 4 + k]) - fond[k]) * f; bas += f * f }
            let a = min(1, max(0, haut / bas))
            guard a < 0.98 else { continue }
            // Couleurs déjà multipliées par la transparence, comme l'attend l'image.
            func v(_ k: Int) -> UInt8 { UInt8(min(a * 255, max(0, Double(p[j * 4 + k]) - (1 - a) * Double(fond[k]))).rounded(.down)) }
            neufs.append((j, v(0), v(1), v(2), UInt8((a * 255).rounded(.down))))
        }
        for (j, r, v, b, a) in neufs { p[j * 4] = r; p[j * 4 + 1] = v; p[j * 4 + 2] = b; p[j * 4 + 3] = a }
        for j in vide { for k in 0..<4 { p[j * 4 + k] = 0 } }
        return c.makeImage()
    }

    /// Décor ou dégradé : macOS repère lui-même le sujet.
    static func sujet(_ i: CGImage) throws -> CGImage? {
        let r = VNGenerateForegroundInstanceMaskRequest(), h = VNImageRequestHandler(cgImage: i)
        try h.perform([r])
        guard let o = r.results?.first, !o.allInstances.isEmpty else { return nil }
        let b = CIImage(cvPixelBuffer: try o.generateMaskedImage(ofInstances: o.allInstances, from: h, croppedToInstancesExtent: false))
        return CIContext().createCGImage(b, from: b.extent)
    }
}
