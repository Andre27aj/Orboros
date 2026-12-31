import Foundation

/// Taille et date d'un fichier : assez pour savoir s'il a bougé, sans le relire.
public struct Empreinte: Codable, Equatable, Sendable {
    public var taille: Int, date: Double
    static let perimee = Empreinte(taille: -1, date: 0)
    init(taille: Int, date: Double) { self.taille = taille; self.date = date }
    init?(_ chemin: String) {
        guard let a = try? FileManager.default.attributesOfItem(atPath: chemin), a[.type] as? FileAttributeType == .typeRegular else { return nil }
        self.init(a)
    }
    init(_ a: [FileAttributeKey: Any]) { taille = (a[.size] as? NSNumber)?.intValue ?? 0; date = (a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0 }
}

/// Ce que l'équipe voudrait changer dans le vrai dossier.
public struct Changement: Identifiable, Equatable, Sendable {
    public var id: String { chemin }
    public var chemin: String
    public var ajout: Bool
    /// Le patron a lui aussi modifié ce fichier depuis la copie.
    public var conflit: Bool
    /// L'équipe propose de retirer ce fichier.
    public var suppression = false
    /// Coché d'avance dans l'aperçu.
    public var propose = true
}

/// Des changements posés dans le vrai dossier, avec de quoi revenir en arrière.
public struct Application: Codable, Identifiable, Equatable, Sendable {
    public struct Fait: Codable, Equatable, Sendable { public var chemin: String; public var existait: Bool; var apres: Empreinte; var supprime: Bool? }
    public var id = UUID()
    public var date = Date()
    public var faits: [Fait]
}

/// L'équipe travaille sur une copie d'un dossier existant. Le vrai dossier ne change que par `appliquer` et `annuler`.
public enum Copie {
    public struct Paire: Codable, Equatable, Sendable { var source: Empreinte, copie: Empreinte }
    public typealias Base = [String: Paire]
    public static let fichiersMax = 40_000
    private static let ignores: Set<String> = ["node_modules", "DerivedData", "Pods", "__pycache__", "venv"]
    private static let secrets: Set<String> = ["pem", "key", "p8", "p12", "pfx", "jks", "keystore", "mobileprovision"]
    private static var f: FileManager { .default }

    /// Les clés et les mots de passe ne doivent pas arriver chez une IA.
    static func secret(_ nom: String) -> Bool {
        let n = nom.lowercased()
        return secrets.contains((n as NSString).pathExtension) || ["id_rsa", "id_ed25519", "id_ecdsa", "credentials", "secrets.", "service-account"].contains { n.hasPrefix($0) }
    }

    /// Les fichiers ordinaires, sans les fichiers cachés, les liens, les clés ni les paquets installés.
    static func lister(_ dossier: String) throws -> [String: Empreinte] {
        guard let e = f.enumerator(atPath: dossier) else { throw Erreur.appel("Le dossier \(dossier) est introuvable.") }
        var r: [String: Empreinte] = [:]
        while let c = e.nextObject() as? String {
            let a = e.fileAttributes ?? [:], nom = (c as NSString).lastPathComponent, type = a[.type] as? FileAttributeType
            if type == .typeDirectory { if nom.hasPrefix(".") || ignores.contains(nom) { e.skipDescendants() }; continue }
            guard type == .typeRegular, !nom.hasPrefix("."), !secret(nom) else { continue }
            r[c] = Empreinte(a)
            guard r.count <= fichiersMax else { throw Erreur.appel("Ce dossier a plus de \(fichiersMax) fichiers. Choisis plutôt un sous-dossier.") }
        }
        return r
    }

    /// Refuse un dossier trop large, ou qui contient les données de l'app.
    static func verifier(_ source: URL, interdits: [URL]) throws {
        let s = source.resolvingSymlinksInPath().path, m = f.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path
        var d: ObjCBool = false
        guard f.fileExists(atPath: s, isDirectory: &d), d.boolValue else { throw Erreur.appel("Choisis un dossier.") }
        func dans(_ a: String, _ b: String) -> Bool { a == b || a.hasPrefix(b.hasSuffix("/") ? b : b + "/") }
        guard !dans(m, s), !dans(s, m + "/Library"), !["/System", "/Library", "/usr", "/bin", "/sbin", "/private/etc"].contains(where: { dans(s, $0) }) else { throw Erreur.appel("Ce dossier est trop large ou réservé au système. Choisis le dossier d'un seul projet.") }
        for i in interdits.map({ $0.resolvingSymlinksInPath().path }) where dans(i, s) || dans(s, i) { throw Erreur.appel("Ce dossier sert déjà à Orboros. Choisis-en un autre.") }
    }

    /// Pose un fichier d'un coup : jamais de fichier à moitié écrit.
    private static func poser(_ de: String, _ vers: String) throws {
        let d = (vers as NSString).deletingLastPathComponent, t = d + "/.orboros-" + UUID().uuidString
        try f.createDirectory(atPath: d, withIntermediateDirectories: true)
        do {
            try f.copyItem(atPath: de, toPath: t)
            if let p = (try? f.attributesOfItem(atPath: vers))?[.posixPermissions] { try f.setAttributes([.posixPermissions: p], ofItemAtPath: t) }
            guard rename(t, vers) == 0 else { throw Erreur.appel("Impossible d'écrire « \((vers as NSString).lastPathComponent) » : \(String(cString: strerror(errno))).") }
        } catch { try? f.removeItem(atPath: t); throw error }
    }
    private static func empreinte(_ c: String) throws -> Empreinte {
        guard let e = Empreinte(c) else { throw Erreur.appel("« \((c as NSString).lastPathComponent) » est introuvable.") }
        return e
    }

    /// Reprend ce que le patron a changé de son côté, sans toucher au travail de l'équipe.
    static func synchroniser(source: String, copie: String, base: Base) throws -> Base {
        let s = try lister(source), c = try lister(copie)
        var b = base
        for (x, e) in s where b[x]?.source != e {
            // L'équipe y a déjà touché : on garde les deux, l'aperçu signalera le conflit.
            if let la = c[x], la != b[x]?.copie { continue }
            try Task.checkCancellation()
            try poser(source + "/" + x, copie + "/" + x)
            b[x] = Paire(source: e, copie: try empreinte(copie + "/" + x))
        }
        for (x, p) in base where s[x] == nil && c[x] == p.copie { try? f.removeItem(atPath: copie + "/" + x); b[x] = nil }
        return b
    }

    static func changements(source: String, copie: String, base: Base) throws -> [Changement] {
        let c = try lister(copie)
        // Copié au départ, disparu de la copie, toujours chez le patron : l'équipe l'a supprimé ou déplacé.
        let partis = base.compactMap { x, p -> Changement? in
            guard c[x] == nil, Empreinte(copie + "/" + x) == nil, let la = Empreinte(source + "/" + x) else { return nil }
            return Changement(chemin: x, ajout: false, conflit: la != p.source, suppression: true)
        }
        return (partis + c.compactMap { x, e -> Changement? in
            let p = base[x], la = Empreinte(source + "/" + x)
            if p?.copie == e || (p == nil && x.hasPrefix(Jointes.dossier + "/")) { return nil }
            if la != nil, f.contentsEqual(atPath: source + "/" + x, andPath: copie + "/" + x) { return nil }
            return Changement(chemin: x, ajout: la == nil, conflit: la != p?.source)
        }).sorted { $0.chemin.localizedStandardCompare($1.chemin) == .orderedAscending }
    }

    /// Tout est appliqué, ou rien. Les fichiers remplacés sont gardés dans `sauvegarde`.
    static func appliquer(_ l: [String], source: String, copie: String, base: Base, sauvegarde: URL) throws -> (Application, Base) {
        for x in l { guard Ecriture.cible(x, dans: source) != nil, Empreinte(copie + "/" + x) != nil || base[x] != nil else { throw Erreur.appel("« \(x) » ne peut pas être appliqué : son chemin n'est pas sûr.") } }
        var a = Application(faits: []), b = base
        let garde = sauvegarde.appendingPathComponent(a.id.uuidString).path
        let deja = Set(l.filter { f.fileExists(atPath: source + "/" + $0) })
        for x in deja { try poser(source + "/" + x, garde + "/" + x) }
        do {
            for x in l {
                guard f.fileExists(atPath: copie + "/" + x) else {
                    if let e = Empreinte(source + "/" + x) {
                        try f.trashItem(at: URL(fileURLWithPath: source + "/" + x), resultingItemURL: nil)
                        a.faits.append(.init(chemin: x, existait: true, apres: e, supprime: true))
                    }
                    b[x] = nil; continue
                }
                try poser(copie + "/" + x, source + "/" + x)
                let e = try empreinte(source + "/" + x)
                a.faits.append(.init(chemin: x, existait: deja.contains(x), apres: e))
                b[x] = Paire(source: e, copie: try empreinte(copie + "/" + x))
            }
        } catch {
            let (_, rates, _) = annuler(a, source: source, base: b, sauvegarde: sauvegarde)
            throw Erreur.appel(error.localizedDescription + (rates.isEmpty ? " Rien n'a été changé dans ton dossier." : " À vérifier dans ton dossier : \(rates.joined(separator: ", "))."))
        }
        return (a, b)
    }

    /// Remet les fichiers d'avant. Ceux que le patron a retouchés depuis sont laissés tels quels.
    static func annuler(_ a: Application, source: String, base: Base, sauvegarde: URL) -> (remis: [String], gardes: [String], base: Base) {
        var remis: [String] = [], gardes: [String] = [], b = base
        for x in a.faits {
            let la = source + "/" + x.chemin
            guard Ecriture.cible(x.chemin, dans: source) != nil, x.supprime == true ? !f.fileExists(atPath: la) : Empreinte(la) == x.apres else { gardes.append(x.chemin); continue }
            do {
                if x.existait {
                    try poser(sauvegarde.appendingPathComponent(a.id.uuidString).path + "/" + x.chemin, la)
                    b[x.chemin] = Paire(source: try empreinte(la), copie: .perimee)
                } else {
                    try f.trashItem(at: URL(fileURLWithPath: la), resultingItemURL: nil); b[x.chemin] = nil
                }
                remis.append(x.chemin)
            } catch { gardes.append(x.chemin) }
        }
        return (remis, gardes, b)
    }

    /// Le patron n'en veut pas : la copie redevient comme son dossier.
    static func rejeter(_ l: [String], source: String, copie: String, base: Base) throws -> Base {
        var b = base
        for x in l where Ecriture.cible(x, dans: copie) != nil {
            if let e = Empreinte(source + "/" + x) { try poser(source + "/" + x, copie + "/" + x); b[x] = Paire(source: e, copie: try empreinte(copie + "/" + x)) }
            else { try f.trashItem(at: URL(fileURLWithPath: copie + "/" + x), resultingItemURL: nil); b[x] = nil }
        }
        return b
    }
}

/// Les différences entre deux textes, ligne par ligne.
public enum Differences {
    public enum Sorte: Sendable { case pareil, plus, moins, saut }
    public struct Ligne: Identifiable, Equatable, Sendable { public var id: Int; public var sorte: Sorte; public var texte: String }

    /// nil si le texte est trop long pour être comparé.
    public static func lignes(_ avant: String, _ apres: String, contexte: Int = 3) -> [Ligne]? {
        func l(_ s: String) -> [String] { s.isEmpty ? [] : s.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init) }
        let a = l(avant), b = l(apres)
        var d = 0; while d < a.count, d < b.count, a[d] == b[d] { d += 1 }
        var z = 0; while z < a.count - d, z < b.count - d, a[a.count - 1 - z] == b[b.count - 1 - z] { z += 1 }
        let ma = Array(a[d..<(a.count - z)]), mb = Array(b[d..<(b.count - z)])
        guard ma.isEmpty || mb.isEmpty || ma.count + mb.count <= 6000 else { return nil }
        var ote = Set<Int>(), mis = Set<Int>()
        for c in mb.difference(from: ma) { switch c { case .remove(let i, _, _): ote.insert(i); case .insert(let i, _, _): mis.insert(i) } }
        var r: [(Sorte, String)] = a[..<d].map { (.pareil, $0) }
        var i = 0, j = 0
        while i < ma.count || j < mb.count {
            if i < ma.count, ote.contains(i) { r.append((.moins, ma[i])); i += 1 }
            else if j < mb.count, mis.contains(j) { r.append((.plus, mb[j])); j += 1 }
            else { r.append((.pareil, ma[i])); i += 1; j += 1 }
        }
        r += a[(a.count - z)...].map { (.pareil, $0) }
        // Seulement les lignes proches d'un changement.
        var pres = [Bool](repeating: false, count: r.count)
        for k in r.indices where r[k].0 != .pareil { for q in max(0, k - contexte)...min(r.count - 1, k + contexte) { pres[q] = true } }
        var s: [Ligne] = []
        for k in r.indices {
            if pres[k] { s.append(Ligne(id: s.count, sorte: r[k].0, texte: r[k].1)) }
            else if s.last?.sorte != .saut { s.append(Ligne(id: s.count, sorte: .saut, texte: "")) }
        }
        return s.allSatisfy { $0.sorte == .saut } ? [] : s
    }
}
