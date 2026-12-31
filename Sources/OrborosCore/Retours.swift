import Foundation

/// L'état du dossier juste avant une commande du chef.
public struct Retour: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var date = Date()
    public var commande: String
}

enum Retours {
    static let garder = 5, fichiersMax = 150_000
    private static var f: FileManager { .default }
    /// Jamais le dossier personnel entier, ni un dossier qui le contient.
    static func permis(_ dossier: String, maison: String = Outils.maison) -> Bool {
        let d = URL(fileURLWithPath: dossier).resolvingSymlinksInPath().path, m = URL(fileURLWithPath: maison).resolvingSymlinksInPath().path
        return d != m && !(m + "/").hasPrefix(d == "/" ? d : d + "/") && !["Library", "Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music"].contains { d == m + "/" + $0 }
    }
    /// Change dès qu'un fichier est ajouté, retiré ou modifié. nil si le dossier est trop gros pour être copié.
    static func empreinte(_ dossier: String) -> Int? {
        guard permis(dossier), let e = f.enumerator(at: URL(fileURLWithPath: dossier), includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isDirectoryKey]) else { return nil }
        var somme = 0, n = 0
        for case let u as URL in e {
            n += 1; if n > fichiersMax { return nil }
            let v = try? u.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isDirectoryKey])
            var h = Hasher(); h.combine(u.path)
            // La date d'un dossier bouge pour un rien ; celle des fichiers suffit.
            if v?.isDirectory != true { h.combine(v?.contentModificationDate); h.combine(v?.fileSize) }
            somme ^= h.finalize()
        }
        return somme
    }
    /// Sur un disque APFS, une copie ne prend presque pas de place tant que rien ne change.
    static func prendre(_ dossier: String, vers: URL) throws {
        try f.createDirectory(at: vers.deletingLastPathComponent(), withIntermediateDirectories: true)
        try f.copyItem(at: URL(fileURLWithPath: dossier).resolvingSymlinksInPath(), to: vers)
    }
    /// Remet le contenu gardé. Le dossier lui-même reste en place ; en cas d'échec, tout revient comme avant l'essai.
    static func remettre(_ garde: URL, dans dossier: String) throws {
        guard permis(dossier), f.fileExists(atPath: garde.path) else { throw Erreur.appel("Ce point de retour n'existe plus.") }
        let d = URL(fileURLWithPath: dossier).resolvingSymlinksInPath()
        let t = try f.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: d, create: true)
        defer { try? f.removeItem(at: t) }
        let neuf = t.appendingPathComponent("neuf"), vieux = t.appendingPathComponent("vieux")
        try f.copyItem(at: garde, to: neuf); try f.createDirectory(at: vieux, withIntermediateDirectories: true)
        var sortis: [String] = [], poses: [String] = []
        do {
            for n in try f.contentsOfDirectory(atPath: d.path) { try f.moveItem(at: d.appendingPathComponent(n), to: vieux.appendingPathComponent(n)); sortis.append(n) }
            for n in try f.contentsOfDirectory(atPath: neuf.path) { try f.moveItem(at: neuf.appendingPathComponent(n), to: d.appendingPathComponent(n)); poses.append(n) }
        } catch {
            for n in poses { try? f.moveItem(at: d.appendingPathComponent(n), to: neuf.appendingPathComponent(n)) }
            for n in sortis { try? f.moveItem(at: vieux.appendingPathComponent(n), to: d.appendingPathComponent(n)) }
            throw error
        }
    }
}
