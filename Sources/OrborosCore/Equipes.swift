import Foundation

/// D'où vient l'IA d'un membre.
public enum IA: String, Codable, CaseIterable, Sendable {
    case claude, gemini, geminiCLI, ollama, service, antigravity, codex
    public var dessine: Bool { self == .gemini || self == .antigravity }
    public var nom: String {
        switch self {
        case .claude: "Claude"
        case .gemini: "Gemini (dans Chrome)"
        case .geminiCLI: "Gemini (ligne de commande)"
        case .ollama: "Ollama (sur ce Mac)"
        case .service: "Service en ligne"
        case .antigravity: "Antigravity"
        case .codex: "Codex"
        }
    }
}

/// Ce qu'un membre a le droit de faire dans l'équipe.
public enum Talent: String, Codable, CaseIterable, Sendable {
    case texte, fichiers, images, direction, relecture, avis
    public var titre: String {
        switch self {
        case .texte: "Rédiger et rechercher"
        case .fichiers: "Créer des fichiers et du code"
        case .images: "Créer des images"
        case .direction: "Diriger les images"
        case .relecture: "Relire les autres"
        case .avis: "Donner son avis avant le plan"
        }
    }
}

public enum Teinte: String, Codable, CaseIterable, Sendable { case terracotta, vert, bleu, ambre, violet, rose, turquoise, gris }

/// La signature d'un membre, copiée dans les messages et les compteurs : ils restent lisibles même si le membre change ou part.
public struct Carte: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var nom: String
    public var ia: IA
    public var teinte: Teinte
    /// Symbole choisi à la place du logo de l'IA.
    public var symbole: String?
    public var logo: String?
    /// Chrome est conduit par Claude pour le compte de Gemini : compté à part, pour ne tromper personne.
    public static let pilote = Carte(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000C0")!, nom: "Pilote de Chrome", ia: .claude, teinte: .gris, symbole: nil, logo: "claude")
}

public struct Membre: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var nom: String
    public var role: String
    public var ia: IA
    public var modele: String
    /// Le service en ligne utilisé quand ia == .service.
    public var service: UUID?
    public var teinte: Teinte
    public var symbole: String?
    public var talents: Set<Talent>
    /// Ce qu'il peut consulter hors du projet.
    public var connexions: Set<Connexion>?
    /// Où il peut proposer d'envoyer quelque chose.
    public var ecritures: Set<Connexion>?
    public init(nom: String, role: String, ia: IA, modele: String = "", service: UUID? = nil, teinte: Teinte, symbole: String? = nil, talents: Set<Talent>) {
        self.nom = nom; self.role = role; self.ia = ia; self.modele = modele; self.service = service; self.teinte = teinte; self.symbole = symbole; self.talents = talents
    }
    /// Le nom courant d'une IA : « Claude », « Mistral », « GPT »…
    public static func nomIA(_ ia: IA, _ modele: String) -> String {
        switch ia {
        case .claude: return "Claude"
        case .gemini, .geminiCLI: return "Gemini"
        case .antigravity: return "Antigravity"
        case .codex: return "Codex"
        case .ollama, .service:
            let noms = ["mistralai": "Mistral", "qwen": "Qwen", "deepseek": "DeepSeek", "googlegemini": "Gemini", "claude": "Claude", "meta": "Llama", "openai": "GPT", "x": "Grok"]
            return logo(ia, modele).flatMap { noms[$0] } ?? (ia == .ollama ? "Local" : "IA")
        }
    }
    static let roleLocal = " Tu tournes sur le Mac du patron : les données privées passent par toi. Tu es lent, donc prends des tâches courtes."
    /// Après un changement d'IA, le nom et le rôle ne doivent pas mentir sur celle qui répond.
    public mutating func accorder(depuis avant: Membre) {
        if nom == Self.nomIA(avant.ia, avant.modele) { nom = Self.nomIA(ia, modele) }
        if ia != .ollama { role = role.replacingOccurrences(of: Self.roleLocal, with: "") }
    }
    public var carte: Carte { Carte(id: id, nom: nom, ia: ia, teinte: teinte, symbole: symbole, logo: Self.logo(ia, modele)) }
    /// Nano Banana, par le site de Gemini ou par Antigravity.
    public func sait(_ t: Talent) -> Bool { talents.contains(t) && (t != .images || ia.dessine) }

    public static func logo(_ ia: IA, _ modele: String) -> String? {
        switch ia {
        case .claude: return "claude"
        case .gemini, .geminiCLI: return "googlegemini"
        case .codex: return "openai"
        // Antigravity propose aussi des modèles Claude.
        case .antigravity: return modele.hasPrefix("claude") ? "claude" : "googlegemini"
        case .ollama, .service:
            let m = modele.lowercased()
            let marques: [(String, [String])] = [
                ("mistralai", ["mistral", "ministral", "magistral", "codestral", "devstral", "mixtral"]), ("qwen", ["qwen", "qwq"]), ("deepseek", ["deepseek"]),
                ("googlegemini", ["gemma", "gemini"]), ("claude", ["claude"]), ("meta", ["llama"]), ("openai", ["gpt", "chatgpt"]), ("x", ["grok"]),
            ]
            return marques.first { $0.1.contains(where: m.contains) }?.0 ?? (ia == .ollama ? "ollama" : nil)
        }
    }
}

public struct Equipe: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var nom: String
    public var membres: [Membre]
    public var chefID: UUID?
    public static let membresMax = 8
    public init(nom: String, membres: [Membre]) { self.nom = nom; self.membres = membres; chefID = membres.first?.id }

    public var chef: Membre? { membres.first { $0.id == chefID } ?? membres.first }
    public func membre(_ id: UUID) -> Membre? { membres.first { $0.id == id } }
    public func premier(_ t: Talent, sauf: UUID? = nil) -> Membre? { membres.first { $0.sait(t) && $0.id != sauf } }

    /// Deux membres du même nom seraient impossibles à distinguer dans la discussion.
    public func nomLibre(_ n: String, pour id: UUID? = nil) -> String {
        let base = n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Membre" : n.trimmingCharacters(in: .whitespacesAndNewlines)
        let pris = Set(membres.filter { $0.id != id }.map { $0.nom.lowercased() })
        var r = base, i = 2
        while pris.contains(r.lowercased()) { r = "\(base) \(i)"; i += 1 }
        return r
    }
    public func teinteLibre() -> Teinte { Teinte.allCases.first { t in !membres.contains { $0.teinte == t } } ?? .gris }
    public func copie() -> Equipe {
        var e = self; e.id = UUID(); e.nom += " (copie)"
        for i in e.membres.indices { let vieux = e.membres[i].id; e.membres[i].id = UUID(); if chefID == vieux { e.chefID = e.membres[i].id } }
        return e
    }
}

// MARK: Modèles d'équipe et de rôle

public struct RoleType: Identifiable, Sendable {
    public var nom: String, role: String, talents: Set<Talent>, symbole: String
    public var id: String { nom }
    public static let tous: [RoleType] = [
        .init(nom: "Développeur", role: "Tu écris du code simple, propre et complet. Tu dis ce qui n'a pas été testé.", talents: [.texte, .fichiers], symbole: "chevron.left.forwardslash.chevron.right"),
        .init(nom: "Rédacteur", role: "Tu écris des textes clairs, vivants et sans jargon, adaptés à la personne qui va les lire.", talents: [.texte], symbole: "pencil.line"),
        .init(nom: "Chercheur", role: "Tu rassembles les informations utiles, tu compares les options et tu signales ce qui est incertain.", talents: [.texte, .avis], symbole: "magnifyingglass"),
        .init(nom: "Relecteur", role: "Tu cherches les erreurs, les oublis et les contradictions. Tu es exigeant mais juste.", talents: [.relecture, .avis], symbole: "checkmark.seal"),
        .init(nom: "Avocat du diable", role: "Tu cherches ce qui pourrait mal tourner et tu proposes toujours une solution plus simple.", talents: [.avis], symbole: "exclamationmark.bubble"),
        .init(nom: "Directeur artistique", role: "Tu fixes le style visuel, tu écris les prompts d'image et tu vérifies le résultat.", talents: [.direction, .relecture], symbole: "paintpalette.fill"),
        .init(nom: "Designer", role: "Tu penses l'interface pour la personne qui l'utilise : hiérarchie, lisibilité, simplicité.", talents: [.texte, .avis], symbole: "square.on.square.dashed"),
        .init(nom: "Marketing", role: "Tu trouves l'angle, l'accroche et les mots qui donnent envie, sans exagérer.", talents: [.texte, .avis], symbole: "megaphone.fill"),
    ]
}

public extension Equipe {
    static func modeleLocal(_ l: [String]) -> String? { l.first { $0.contains("ministral") } ?? l.first { $0.contains("mistral") } ?? l.first }

    static func polyvalente(ollama: [String] = []) -> Equipe {
        var l = [
            Membre(nom: "Claude", role: "Tu mènes l'équipe, tu décides et tu écris le code et les fichiers.", ia: .claude, modele: "sonnet", teinte: .terracotta, talents: [.texte, .fichiers, .relecture]),
            Membre(nom: "Directeur artistique", role: RoleType.tous[5].role, ia: .claude, modele: "haiku", teinte: .vert, symbole: "paintpalette.fill", talents: [.direction, .relecture]),
            Membre(nom: "Gemini", role: "Tu apportes des idées, des recherches et un œil critique, et tu crées les images avec Nano Banana.", ia: .gemini, teinte: .bleu, talents: [.texte, .images, .avis]),
        ]
        if let m = modeleLocal(ollama) {
            l.append(Membre(nom: Membre.logo(.ollama, m) == "mistralai" ? "Mistral" : "Local", role: "Tu résumes, tu tries et tu reformules." + Membre.roleLocal, ia: .ollama, modele: m, teinte: .ambre, talents: [.texte]))
        }
        return Equipe(nom: "Polyvalente", membres: l)
    }
    static func developpement() -> Equipe {
        Equipe(nom: "Développement", membres: [
            Membre(nom: "Architecte", role: "Tu conçois la solution la plus simple qui marche et tu découpes le travail.", ia: .claude, modele: "opus", teinte: .terracotta, symbole: "building.columns.fill", talents: [.texte, .relecture]),
            Membre(nom: "Développeur", role: RoleType.tous[0].role, ia: .claude, modele: "sonnet", teinte: .bleu, symbole: RoleType.tous[0].symbole, talents: [.texte, .fichiers]),
            Membre(nom: "Avocat du diable", role: RoleType.tous[4].role, ia: .claude, modele: "haiku", teinte: .ambre, symbole: RoleType.tous[4].symbole, talents: [.avis, .relecture]),
        ])
    }
    static func locale(ollama: [String]) -> Equipe? {
        guard let a = modeleLocal(ollama) else { return nil }
        let b = ollama.first { Membre.logo(.ollama, $0) != Membre.logo(.ollama, a) } ?? a
        return Equipe(nom: "100 % local", membres: [
            Membre(nom: "Chef", role: "Tu mènes l'équipe, tu décides et tu écris les fichiers.", ia: .ollama, modele: a, teinte: .ambre, talents: [.texte, .fichiers, .relecture]),
            Membre(nom: "Relecteur", role: RoleType.tous[3].role, ia: .ollama, modele: b, teinte: .violet, talents: [.texte, .avis, .relecture]),
        ])
    }
}

// MARK: Services en ligne

/// Un service qui parle le format d'OpenAI. Sa clé est dans le trousseau, jamais dans ce fichier.
public struct Service: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var nom: String
    public var adresse: String
    public init(nom: String, adresse: String) { self.nom = nom; self.adresse = adresse }
    public static let connus: [Service] = [
        .init(nom: "Mistral", adresse: "https://api.mistral.ai/v1"), .init(nom: "OpenAI", adresse: "https://api.openai.com/v1"),
        .init(nom: "OpenRouter", adresse: "https://openrouter.ai/api/v1"), .init(nom: "DeepSeek", adresse: "https://api.deepseek.com/v1"),
        .init(nom: "xAI", adresse: "https://api.x.ai/v1"), .init(nom: "Groq", adresse: "https://api.groq.com/openai/v1"),
        .init(nom: "LM Studio (sur ce Mac)", adresse: "http://127.0.0.1:1234/v1"),
    ]
    public var local: Bool { ["localhost", "127.0.0.1", "::1"].contains(URL(string: adresse)?.host() ?? "") }
    /// Une clé ne part jamais en clair sur le réseau : https, sauf sur ce Mac.
    public func url(_ chemin: String) -> URL? {
        guard let u = URL(string: adresse.trimmingCharacters(in: .whitespacesAndNewlines)), let h = u.host(), !h.isEmpty, u.scheme == "https" || (u.scheme == "http" && local) else { return nil }
        return u.appendingPathComponent(chemin)
    }
}

public enum Trousseau {
    private static func base(_ id: UUID) -> [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.ajoaquim.orboros", kSecAttrAccount: id.uuidString] }
    public static func lire(_ id: UUID) -> String? {
        var q = base(id), r: CFTypeRef?
        q[kSecReturnData] = true
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }
        return String(decoding: d, as: UTF8.self)
    }
    @discardableResult public static func ecrire(_ cle: String, _ id: UUID) -> Bool {
        SecItemDelete(base(id) as CFDictionary)
        let c = cle.trimmingCharacters(in: .whitespacesAndNewlines)
        if c.isEmpty { return true }
        var q = base(id); q[kSecValueData] = Data(c.utf8)
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

// MARK: Fichiers proposés par une IA qui ne sait pas écrire elle-même

public struct Deplacement: Codable, Sendable { public var de: String; public var vers: String }
public struct FichierPropose: Codable, Sendable { public var chemin: String; public var contenu: String }

public enum Ecriture {
    /// Le chemin vient d'une IA : il doit rester dans le dossier, sans fichier caché ni lien qui en sort.
    public static func cible(_ chemin: String, dans dossier: String) -> URL? {
        let c = chemin.trimmingCharacters(in: .whitespacesAndNewlines)
        let morceaux = c.split(separator: "/", omittingEmptySubsequences: false)
        guard !c.isEmpty, c.count < 200, !c.hasPrefix("/"), !c.hasPrefix("~"), !c.contains("\0"), morceaux.allSatisfy({ !$0.isEmpty && !$0.hasPrefix(".") }) else { return nil }
        let racine = URL(fileURLWithPath: dossier).resolvingSymlinksInPath()
        let u = racine.appendingPathComponent(c)
        // Un lien symbolique déjà présent ne doit mener nulle part ailleurs.
        var x = racine
        for m in morceaux {
            x.appendPathComponent(String(m))
            if (try? FileManager.default.destinationOfSymbolicLink(atPath: x.path)) != nil { return nil }
        }
        return u
    }
    /// Déplace ou retire des fichiers du dossier de travail. Ce qui est retiré va à la corbeille.
    static func ranger(_ deplacer: [Deplacement], _ supprimer: [String], dans dossier: String) -> (faits: [String], refuses: [String]) {
        let f = FileManager.default; var ok: [String] = [], non: [String] = []
        func fichier(_ c: String) -> URL? {
            var d: ObjCBool = false
            guard let u = cible(c, dans: dossier), !c.hasPrefix(Jointes.dossier + "/"), f.fileExists(atPath: u.path, isDirectory: &d), !d.boolValue else { return nil }
            return u
        }
        for x in deplacer.prefix(100) {
            guard let a = fichier(x.de), let b = cible(x.vers, dans: dossier), !f.fileExists(atPath: b.path) else { non.append(x.de); continue }
            do { try f.createDirectory(at: b.deletingLastPathComponent(), withIntermediateDirectories: true); try f.moveItem(at: a, to: b); ok.append("\(x.de) → \(x.vers)") } catch { non.append(x.de) }
        }
        for x in supprimer.prefix(100) {
            guard let u = fichier(x) else { non.append(x); continue }
            do { try f.trashItem(at: u, resultingItemURL: nil); ok.append("\(x) retiré") } catch { non.append(x) }
        }
        return (ok, non)
    }
    public static func ecrire(_ l: [FichierPropose], dans dossier: String) throws -> (ecrits: [String], refuses: [String]) {
        var ok: [String] = [], non: [String] = []
        for f in l.prefix(40) {
            guard let u = cible(f.chemin, dans: dossier) else { non.append(f.chemin); continue }
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try f.contenu.write(to: u, atomically: true, encoding: .utf8)
            ok.append(f.chemin)
        }
        return (ok, non)
    }
}
