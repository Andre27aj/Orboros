import Foundation

/// Un envoi préparé par un membre. L'app l'exécute elle-même, tel que le patron l'a vu, et seulement après son accord.
public struct Envoi: Identifiable, Equatable, Sendable {
    public enum Sorte: String, Sendable { case issue, commentaire, fichiers, drive }
    public var id = UUID()
    public var projet: UUID, auteur: Carte, sorte: Sorte
    public var depot = "", numero = 0, titre = "", corps = ""
    public var fichiers: [String] = []
    /// Le dépôt est visible par tout le monde.
    public var visible = false
    public init(projet: UUID, auteur: Carte, sorte: Sorte) { self.projet = projet; self.auteur = auteur; self.sorte = sorte }
}

enum Publication {
    static let fichiersMax = 30, tailleMax = 5_000_000
    struct Propositions: Decodable {
        struct P: Decodable { var sorte: String; var depot: String?; var numero: Int?; var titre: String?; var corps: String?; var fichiers: [String]? }
        var envois: [P]
    }
    private static func a(_ s: String, _ r: String) -> Bool { s.range(of: r, options: [.regularExpression, .caseInsensitive]) != nil }
    /// Le patron parle-t-il d'envoyer quelque chose ? Rend les destinations possibles.
    static func voulues(_ s: String) -> Set<Connexion> {
        let t = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
        guard a(t, #"\b(cree[rsz]?|creer|ouvr\w*|post\w*|publi\w*|envoi\w*|envoy\w*|pouss\w*|push\w*|depos\w*|mets?|mettre|mettez|comment\w*|ajout\w*|sauvegard\w*|enregistr\w*|copi\w*|export\w*|repond\w*|signal\w*|propos\w*|fais|faire|upload\w*|livr\w*|rang\w*)\b"#) else { return [] }
        var r = Set<Connexion>()
        if GitHub.concerne(s) || a(t, #"\btickets?\b"#) { r.insert(.github) }
        if a(t, #"\bdrive\b"#) { r.insert(.drive) }
        return r
    }
    static func depotValide(_ d: String) -> Bool { d.range(of: #"^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil && !d.contains("..") }
    /// Seulement des fichiers ordinaires du projet, ni cachés ni secrets.
    static func fichiers(_ l: [String], dans dossier: String) -> [String] {
        var vus = Set<String>()
        return l.filter { c in
            guard vus.insert(c).inserted, !c.split(separator: "/").contains(where: { $0.hasPrefix(".") }), !Copie.secret((c as NSString).lastPathComponent),
                  let u = Ecriture.cible(c, dans: dossier), let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), v.isRegularFile == true else { return false }
            return (v.fileSize ?? .max) <= tailleMax
        }
    }
    static func envoi(_ p: Propositions.P, _ m: Membre, _ projet: UUID, dossier: String) -> Envoi? {
        guard let s = Envoi.Sorte(rawValue: p.sorte), m.peutEcrire(s == .drive ? .drive : .github) else { return nil }
        var e = Envoi(projet: projet, auteur: m.carte, sorte: s)
        e.depot = p.depot ?? ""; e.numero = p.numero ?? 0
        e.titre = (p.titre ?? "").split(whereSeparator: \.isNewline).joined(separator: " ").coupe(200); e.corps = (p.corps ?? "").coupe(30000)
        e.fichiers = Array(fichiers(p.fichiers ?? [], dans: dossier).prefix(fichiersMax))
        switch s {
        case .issue: return depotValide(e.depot) && !e.titre.isEmpty ? e : nil
        case .commentaire: return depotValide(e.depot) && e.numero > 0 && !e.corps.isEmpty ? e : nil
        case .fichiers: return depotValide(e.depot) && !e.titre.isEmpty && !e.fichiers.isEmpty ? e : nil
        case .drive: return e.fichiers.isEmpty ? nil : e
        }
    }

    // MARK: Google Drive

    /// Le dossier que l'app Google Drive synchronise sur ce Mac.
    static func racineDrive(_ nuages: URL = URL(fileURLWithPath: Outils.maison + "/Library/CloudStorage")) -> URL? {
        let l = ((try? FileManager.default.contentsOfDirectory(atPath: nuages.path)) ?? []).filter { $0.hasPrefix("GoogleDrive-") }.sorted()
        for n in l { for d in ["Mon Drive", "My Drive"] { let u = nuages.appendingPathComponent(n).appendingPathComponent(d); if FileManager.default.fileExists(atPath: u.path) { return u } } }
        return nil
    }
    static func nomDossier(_ projet: String) -> String {
        let n = projet.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.newlines)).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ". ")).coupe(60)
        return n.isEmpty ? "Projet" : n
    }
    /// Copie sans jamais remplacer : un nom déjà pris reçoit un numéro.
    static func versDrive(_ l: [String], dossier: String, projet: String, racine: URL) throws -> String {
        let f = FileManager.default, base = racine.appendingPathComponent("Orboros").appendingPathComponent(nomDossier(projet))
        for c in fichiers(l, dans: dossier) {
            guard let de = Ecriture.cible(c, dans: dossier) else { continue }
            var vers = base.appendingPathComponent(c), n = 2
            try f.createDirectory(at: vers.deletingLastPathComponent(), withIntermediateDirectories: true)
            let nom = vers.deletingPathExtension().lastPathComponent, ext = vers.pathExtension
            while f.fileExists(atPath: vers.path) { vers = vers.deletingLastPathComponent().appendingPathComponent("\(nom) \(n)" + (ext.isEmpty ? "" : ".\(ext)")); n += 1 }
            try f.copyItem(at: de, to: vers)
        }
        return "Google Drive, dossier Orboros/\(nomDossier(projet))"
    }

    // MARK: GitHub

    typealias Api = @Sendable (_ methode: String, _ chemin: String, _ corps: [String: String]?) async throws -> [String: Any]
    static let gh: Api = { methode, chemin, corps in
        let e = try corps.map { String(decoding: try JSONSerialization.data(withJSONObject: $0), as: UTF8.self) } ?? ""
        let r = try await Processus.lancer("gh", ["api", "--method", methode, "-H", "Accept: application/vnd.github+json", chemin] + (corps == nil ? [] : ["--input", "-"]), entree: e, dossier: NSTemporaryDirectory(), delai: 90)
        guard r.code == 0 else { throw Erreur.appel("GitHub a refusé : \(r.erreurs.trimmingCharacters(in: .whitespacesAndNewlines).coupe(250))") }
        return (try? JSONSerialization.jsonObject(with: r.sortie) as? [String: Any]) ?? [:]
    }
    static func prive(_ depot: String, _ api: Api) async throws -> Bool { (try await api("GET", "repos/\(depot)", nil))["private"] as? Bool ?? false }
    /// Rend l'adresse de ce qui a été créé.
    static func versGitHub(_ e: Envoi, dossier: String, _ api: Api) async throws -> String {
        guard depotValide(e.depot) else { throw Erreur.appel("Ce nom de dépôt n'est pas valide.") }
        let d = "repos/\(e.depot)"
        switch e.sorte {
        case .issue: return (try await api("POST", d + "/issues", ["title": e.titre, "body": e.corps]))["html_url"] as? String ?? ""
        case .commentaire: return (try await api("POST", d + "/issues/\(e.numero)/comments", ["body": e.corps]))["html_url"] as? String ?? ""
        case .drive: return ""
        case .fichiers:
            // Toujours une branche à part et une proposition de fusion : la branche principale ne bouge pas.
            let principale = (try await api("GET", d, nil))["default_branch"] as? String ?? "main"
            guard let sha = ((try await api("GET", d + "/git/ref/heads/\(principale)", nil))["object"] as? [String: Any])?["sha"] as? String else { throw Erreur.appel("Ce dépôt est vide : ajoute-lui d'abord un premier fichier.") }
            let branche = "orboros-" + e.id.uuidString.prefix(8).lowercased()
            _ = try await api("POST", d + "/git/refs", ["ref": "refs/heads/" + branche, "sha": sha])
            do {
                for c in fichiers(e.fichiers, dans: dossier) {
                    guard let u = Ecriture.cible(c, dans: dossier) else { continue }
                    let ou = d + "/contents/" + (c.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~/"))) ?? c)
                    var q = ["message": "\(e.titre) : \(c)", "content": try Data(contentsOf: u).base64EncodedString(), "branch": branche]
                    if let s = (try? await api("GET", ou + "?ref=" + branche, nil))?["sha"] as? String { q["sha"] = s }
                    try Task.checkCancellation()
                    _ = try await api("PUT", ou, q)
                }
                return (try await api("POST", d + "/pulls", ["title": e.titre, "body": e.corps, "head": branche, "base": principale]))["html_url"] as? String ?? ""
            } catch { throw Erreur.appel("\(error.localizedDescription) La branche « \(branche) » est restée sur le dépôt, sans rien changer à la branche principale.") }
        }
    }
}

public extension Membre {
    /// Écrire demande toujours l'accord du patron, envoi par envoi.
    func peutEcrire(_ c: Connexion) -> Bool { c.ecritPossible && (ecritures ?? []).contains(c) }
}
public extension Connexion {
    var ecritPossible: Bool { self == .github || self == .drive }
    static var drivePret: Bool { Publication.racineDrive() != nil }
}
