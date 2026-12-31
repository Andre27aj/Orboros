import Foundation

public struct Stockage: Sendable {
    public let racine: URL
    private let projetsForces: URL?
    public var projets: URL { projetsForces ?? URL(fileURLWithPath: (reglages().dossierProjets as NSString).expandingTildeInPath) }
    public init(racine: URL? = nil, projets: URL? = nil) {
        let m = FileManager.default.homeDirectoryForCurrentUser
        self.racine = racine ?? m.appendingPathComponent("Library/Application Support/Orboros")
        projetsForces = projets
        try? FileManager.default.createDirectory(at: self.racine.appendingPathComponent("salons"), withIntermediateDirectories: true)
    }
    private func fichier(_ p: UUID) -> URL { racine.appendingPathComponent("salons/\(p.uuidString).json") }

    public func charger() -> [Projet] {
        let f = (try? FileManager.default.contentsOfDirectory(at: racine.appendingPathComponent("salons"), includingPropertiesForKeys: nil)) ?? []
        return f.filter { $0.pathExtension == "json" }.compactMap { u in
            guard var p = try? JSONDecoder().decode(Projet.self, from: Data(contentsOf: u)) else { return nil }
            p.interrompre("Interrompue à la fermeture de l'app.")
            return p
        }.sorted { $0.creation > $1.creation }
    }
    public func enregistrer(_ p: Projet) throws { try JSONEncoder().encode(p).write(to: fichier(p.id), options: .atomic) }
    /// Retire le salon de l'app, sans toucher au dossier du projet.
    public func oublier(_ p: Projet) { try? FileManager.default.trashItem(at: fichier(p.id), resultingItemURL: nil) }

    public func creerDossier(_ nom: String) throws -> URL {
        var u = projets.appendingPathComponent(slug(nom)); var n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = projets.appendingPathComponent("\(slug(nom))-\(n)"); n += 1 }
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    private func fichierBase(_ p: UUID) -> URL { racine.appendingPathComponent("bases/\(p.uuidString).json") }
    func base(_ p: UUID) throws -> Copie.Base { try JSONDecoder().decode(Copie.Base.self, from: Data(contentsOf: fichierBase(p))) }
    func enregistrer(_ b: Copie.Base, _ p: UUID) throws {
        try FileManager.default.createDirectory(at: racine.appendingPathComponent("bases"), withIntermediateDirectories: true)
        try JSONEncoder().encode(b).write(to: fichierBase(p), options: .atomic)
    }
    func sauvegardes(_ p: UUID) -> URL { racine.appendingPathComponent("sauvegardes/\(p.uuidString)") }

    func retours(_ p: UUID) -> URL { racine.appendingPathComponent("retours/\(p.uuidString)") }
    private var journal: URL { racine.appendingPathComponent("consommation.jsonl") }
    public func usages() -> [Usage] {
        guard let d = try? Data(contentsOf: journal) else { return [] }
        return d.split(separator: 10).compactMap { try? JSONDecoder().decode(Usage.self, from: Data($0)) }
    }
    public func ajouter(_ u: Usage) throws {
        let ligne = try JSONEncoder().encode(u) + Data([10])
        if !FileManager.default.fileExists(atPath: journal.path) { try ligne.write(to: journal); return }
        let h = try FileHandle(forWritingTo: journal); defer { try? h.close() }
        try h.seekToEnd(); try h.write(contentsOf: ligne)
    }
    private var fichierEquipes: URL { racine.appendingPathComponent("equipes.json") }
    /// nil au tout premier lancement.
    public func equipes() -> [Equipe]? {
        guard let l = try? JSONDecoder().decode([Equipe].self, from: Data(contentsOf: fichierEquipes)), !l.isEmpty else { return nil }
        return l
    }
    public func enregistrer(_ l: [Equipe]) { try? JSONEncoder().encode(l).write(to: fichierEquipes, options: .atomic) }
    private var fichierMemoire: URL { racine.appendingPathComponent("memoire.json") }
    public func souvenirs() -> [Souvenir] { (try? JSONDecoder().decode([Souvenir].self, from: Data(contentsOf: fichierMemoire))) ?? [] }
    public func enregistrer(_ l: [Souvenir]) { try? JSONEncoder().encode(l).write(to: fichierMemoire, options: .atomic) }
    private var fichierRoles: URL { racine.appendingPathComponent("roles.json") }
    public func roles() -> [Membre] { (try? JSONDecoder().decode([Membre].self, from: Data(contentsOf: fichierRoles))) ?? [] }
    public func enregistrerRoles(_ l: [Membre]) { try? JSONEncoder().encode(l).write(to: fichierRoles, options: .atomic) }
    public func reglages() -> Reglages {
        (try? JSONDecoder().decode(Reglages.self, from: Data(contentsOf: racine.appendingPathComponent("reglages.json")))) ?? Reglages()
    }
    public func enregistrer(_ r: Reglages) { try? JSONEncoder().encode(r).write(to: racine.appendingPathComponent("reglages.json"), options: .atomic) }
}

extension Projet {
    /// Marque ce qui n'est pas fini, et garde de quoi reprendre.
    mutating func interrompre(_ raison: String) {
        var l: [UUID] = []
        for i in taches.indices where [.enCours, .relecture, .aFaire].contains(taches[i].etat) {
            l.append(taches[i].id); taches[i].etat = .echec; taches[i].fin = Date(); taches[i].resultat = raison
        }
        if reprise != nil, !interrompu { reprise!.arret = true; reprise!.restantes = l }
    }
}

public struct Resume: Equatable, Sendable {
    public var entree = 0, sortie = 0, cacheLu = 0, cacheEcrit = 0, appels = 0, echecs = 0, images = 0
    public var cout = 0.0, duree = 0.0
    public var vitesse: Double?
    public var estime = false
    public var total: Int { entree + sortie + cacheLu + cacheEcrit }
    public init(_ l: [Usage]) {
        for u in l {
            entree += u.entree; sortie += u.sortie; cacheLu += u.cacheLu; cacheEcrit += u.cacheEcrit
            appels += 1; cout += u.cout; duree += u.duree
            if !u.ok { echecs += 1 } else if u.image { images += 1 }
            if u.estime { estime = true }
        }
        let v = l.compactMap(\.vitesse)
        if !v.isEmpty { vitesse = v.reduce(0, +) / Double(v.count) }
    }
}
