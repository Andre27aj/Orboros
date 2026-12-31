import AppKit

/// Une IA repérée sur ce Mac.
public struct Trouvee: Identifiable, Equatable, Sendable {
    public var ia: IA, modele: String, titre: String
    /// Ce qui l'empêche de marcher, en clair ; nil si elle est prête.
    public var souci: String?
    public var id: String { ia.rawValue + ":" + modele }
    public init(_ ia: IA, _ modele: String = "", titre: String, souci: String? = nil) { self.ia = ia; self.modele = modele; self.titre = titre; self.souci = souci }
    /// Le membre proposé : nom, rôle et droits de départ, que le patron peut changer.
    public var membre: Membre {
        switch ia {
        case .claude: Membre(nom: "Claude", role: "Tu aides l'équipe selon tes forces.", ia: .claude, modele: "sonnet", teinte: .gris, talents: [.texte, .fichiers, .avis])
        case .gemini: Membre(nom: "Gemini", role: "Tu apportes des idées et un œil critique, et tu crées les images avec Nano Banana.", ia: .gemini, teinte: .gris, talents: [.texte, .images, .avis])
        case .codex: Membre(nom: "Codex", role: RoleType.tous[0].role, ia: .codex, teinte: .gris, talents: [.texte, .fichiers, .relecture])
        case .ollama: Membre(nom: Membre.nomIA(.ollama, modele), role: "Tu résumes, tu tries et tu reformules." + Membre.roleLocal, ia: .ollama, modele: modele, teinte: .gris, talents: [.texte])
        case .antigravity: Membre(nom: "Antigravity", role: "Tu apportes des idées et un autre regard, et tu crées les images avec Nano Banana.", ia: .antigravity, modele: modele, teinte: .gris, symbole: "paperplane.fill", talents: [.texte, .fichiers, .images, .avis])
        case .geminiCLI, .service: Membre(nom: Membre.nomIA(ia, modele), role: "Tu apportes des idées, des recherches et un autre regard.", ia: ia, modele: modele, teinte: .gris, talents: [.texte, .fichiers, .avis])
        }
    }
}

public enum Detection {
    public struct Resultat: Equatable, Sendable {
        public var antigravity: Trouvee?, codex: Trouvee?
        /// Identifiant et nom lisible des modèles d'Antigravity.
        public var modelesAntigravity: [Modele] = []
        /// Repérées, mais Orboros ne sait pas encore leur parler.
        public var autres: [String] = []
        public init() {}
    }
    public struct Modele: Equatable, Hashable, Sendable { public var id: String, nom: String }

    static let programmes = [("vibe", "Mistral Vibe"), ("opencode", "OpenCode"), ("qwen", "Qwen Code"), ("copilot", "Copilot CLI"), ("cursor-agent", "Cursor Agent"), ("goose", "Goose"), ("crush", "Crush"), ("aider", "Aider"), ("amp", "Amp"), ("droid", "Droid"), ("kimi", "Kimi"), ("grok", "Grok")]
    static let apps = [("com.openai.chat", "ChatGPT"), ("com.openai.codex", "ChatGPT"), ("com.todesktop.230313mzl4w4u92", "Cursor"), ("dev.zed.Zed", "Zed")]

    /// Ne consomme aucun token : on demande seulement à chaque programme s'il marche et s'il est connecté.
    public static func chercher() async -> Resultat {
        var r = Resultat()
        async let a = antigravity()
        async let c = codex()
        (r.antigravity, r.modelesAntigravity) = await a
        r.codex = await c
        var noms = programmes.filter { Outils.chemin($0.0) != nil }.map(\.1)
        for (id, nom) in apps where !noms.contains(nom) && NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil { noms.append(nom) }
        r.autres = noms
        return r
    }
    private static func antigravity() async -> (Trouvee?, [Modele]) {
        guard Outils.chemin("agy") != nil else { return (nil, []) }
        let r = try? await Processus.lancer("agy", ["models"], entree: "", dossier: NSTemporaryDirectory(), delai: 25)
        let l = modeles(String(decoding: r?.sortie ?? Data(), as: UTF8.self))
        return (Trouvee(.antigravity, titre: "Antigravity", souci: l.isEmpty ? "Antigravity ne répond pas. Lance « agy login » dans le Terminal pour le connecter." : nil), l)
    }
    static func modeles(_ s: String) -> [Modele] {
        s.split(whereSeparator: \.isNewline).compactMap { l in
            let x = l.split(separator: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
            return x.count == 2 && !x[0].isEmpty && !x[0].contains(" ") ? Modele(id: x[0], nom: x[1]) : nil
        }
    }
    private static func codex() async -> Trouvee? {
        guard Outils.chemin("codex") != nil else { return nil }
        var souci: String?
        // Le lanceur peut être là sans le vrai programme : seul un essai le dit.
        if (try? await Processus.lancer("codex", ["--version"], entree: "", dossier: NSTemporaryDirectory(), delai: 15))?.code != 0 { souci = "Codex est installé mais ne démarre pas. Réinstalle-le : npm install -g @openai/codex" }
        else if (try? await Processus.lancer("codex", ["login", "status"], entree: "", dossier: NSTemporaryDirectory(), delai: 15))?.code != 0 { souci = "Codex n'est pas connecté. Lance « codex login » dans le Terminal." }
        return Trouvee(.codex, titre: "Codex", souci: souci)
    }

    /// Celles que l'équipe n'a pas encore.
    public static func manquantes(_ l: [Trouvee], dans e: Equipe) -> [Trouvee] {
        l.filter { t in !e.membres.contains { $0.ia == t.ia && (t.ia != .ollama || $0.modele == t.modele) } }
    }
}

/// Ces programmes savent lire et écrire partout sur le Mac. Ici, ils ne voient que leurs réglages et un dossier vide :
/// l'app leur donne le texte utile et écrit elle-même les fichiers du projet.
enum Enclos {
    static let profil = """
    (version 1)
    (allow default)
    (deny file-write*)
    (deny file-read* (subpath (param "MAISON")) (subpath "/Volumes"))
    (allow file-read-metadata)
    (allow file-read* (subpath (string-append (param "MAISON") "/.nvm")) (subpath (string-append (param "MAISON") "/.bun")) (subpath (string-append (param "MAISON") "/.volta")) (subpath (string-append (param "MAISON") "/.npm-global")) (subpath (string-append (param "MAISON") "/.local/bin")) (subpath (string-append (param "MAISON") "/Library/Keychains")))
    (allow file-read* (subpath (string-append (param "MAISON") "/.gemini")))
    (deny file-read* (subpath (string-append (param "MAISON") "/.gemini/antigravity-browser-profile")))
    (allow file-read* file-write* (subpath (param "ETAT")) (subpath (param "BAC")))
    (deny file-write* (literal (string-append (param "ETAT") "/settings.json")) (literal (string-append (param "ETAT") "/config.toml")) (subpath (string-append (param "ETAT") "/mcp")))
    (allow file-write* (literal "/dev/null") (literal "/dev/tty") (literal "/dev/dtracehelper"))
    """
    static func lancer(_ nom: String, _ args: [String], entree: String = "", etat: String, pieces: [URL] = [], delai: Double) async throws -> (code: Int32, sortie: Data, erreurs: String) {
        guard let p = nom.hasPrefix("/") ? nom : Outils.chemin(nom) else { throw Erreur.introuvable(nom) }
        let f = FileManager.default, t = f.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("orboros-ia-\(UUID().uuidString)")
        let bac = t.path.hasPrefix("/var/") ? "/private" + t.path : t.path
        try f.createDirectory(atPath: bac + "/tmp", withIntermediateDirectories: true); try f.createDirectory(atPath: bac + "/vide", withIntermediateDirectories: true)
        defer { try? f.removeItem(atPath: bac) }
        for p in pieces {
            // Une référence n'a pas besoin de sa taille réelle : plus petite, elle coûte moins de tokens.
            if let j = Jointes.jpeg(p, max: 768), ["jpg", "jpeg"].contains(p.pathExtension.lowercased()) { try j.write(to: URL(fileURLWithPath: bac + "/vide/" + p.lastPathComponent)) }
            else { try f.copyItem(atPath: p.path, toPath: bac + "/vide/" + p.lastPathComponent) }
        }
        do {
            return try await Processus.lancer("sandbox-exec", ["-D", "MAISON=\(Outils.maison)", "-D", "ETAT=\(Outils.maison)/\(etat)", "-D", "BAC=\(bac)", "-p", profil, "/usr/bin/env", "TMPDIR=\(bac)/tmp", p] + args, entree: entree, dossier: bac + "/vide", delai: delai)
        } catch Erreur.delai { throw Erreur.delai(nom == "agy" ? "Antigravity" : "Codex") }
    }
}

extension VraiesIA {
    func antigravity(_ d: Demande, schema: String?) async throws -> Reponse {
        var a = ["--no-server", "--disable-slash-commands", "--output-format", "json"]
        if !d.membre.modele.isEmpty { a += ["--model", d.membre.modele] }
        if let schema { a += ["--json-schema", schema] }
        let r = try await Enclos.lancer("agy", a + ["-p", Self.consigne(d)], etat: ".gemini/antigravity-cli", delai: 240)
        var x = try Self.lireAntigravity(r.sortie, erreurs: r.erreurs, carte: d.membre.carte, modele: d.membre.modele)
        x.discussion = nil
        return x
    }
    func imageAntigravity(_ prompt: String, vers: URL, membre: Membre, pieces: [URL]) async throws -> Reponse {
        let debut = Date(), refs = pieces.filter(Jointes.estImage)
        var a = ["--no-server", "--disable-slash-commands", "--output-format", "json"]
        if !membre.modele.isEmpty { a += ["--model", membre.modele] }
        let q = "Crée une seule image avec ton outil de génération d'images, une seule fois, puis réponds par une phrase courte. N'écris aucun autre fichier.\(refs.isEmpty ? "" : " Images de référence, dans le dossier courant : \(refs.map(\.lastPathComponent).joined(separator: ", ")). Donne directement ces fichiers en référence à l'outil d'image, sans les ouvrir ni les analyser avant, et ne relis pas l'image obtenue.")\n\nImage : \(prompt)"
        let s = try await Enclos.lancer("agy", a + ["-p", q], etat: ".gemini/antigravity-cli", pieces: refs, delai: 300)
        var r = try Self.lireAntigravity(s.sortie, erreurs: s.erreurs, carte: membre.carte, modele: membre.modele)
        r.usages[0].image = true
        guard let f = Self.imageCreee(r.discussion, depuis: debut, racine: URL(fileURLWithPath: Outils.maison + "/.gemini/antigravity-cli/brain")) else {
            r.usages[0].ok = false
            throw EchecAvecUsage(erreur: .appel("Antigravity n'a pas créé d'image : \(r.texte.coupe(200))"), usages: r.usages)
        }
        try FileManager.default.createDirectory(at: vers.deletingLastPathComponent(), withIntermediateDirectories: true)
        let final = vers.deletingPathExtension().appendingPathExtension(f.pathExtension.lowercased())
        try? FileManager.default.removeItem(at: final)
        try FileManager.default.copyItem(at: f, to: final)
        r.texte = final.path
        // Cette discussion est celle d'Antigravity, pas la page Gemini du salon.
        r.discussion = nil
        return r
    }
    /// La dernière image rangée par Antigravity dans le dossier de cette discussion. Le chemin annoncé dans sa réponse n'est pas suivi.
    static func imageCreee(_ discussion: String?, depuis: Date, racine: URL) -> URL? {
        guard let id = discussion.flatMap(UUID.init(uuidString:)) else { return nil }
        let l = (try? FileManager.default.contentsOfDirectory(at: racine.appendingPathComponent(id.uuidString.lowercased()), includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])) ?? []
        return l.filter { ["png", "jpg", "jpeg", "webp"].contains($0.pathExtension.lowercased()) }
            .compactMap { u in (try? u.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])).flatMap { v in v.isRegularFile == true ? v.contentModificationDate.map { (u, $0) } : nil } }
            .filter { $0.1 >= depuis.addingTimeInterval(-1) }.max { $0.1 < $1.1 }?.0
    }
    func codex(_ d: Demande) async throws -> Reponse {
        var a = ["exec", "--skip-git-repo-check", "--sandbox", "read-only", "--json"]
        if !d.membre.modele.isEmpty { a += ["--model", d.membre.modele] }
        let debut = Date()
        let r = try await Enclos.lancer("codex", a + ["-"], entree: Self.consigne(d), etat: ".codex", delai: 240)
        var x = try Self.lireCodex(r.sortie, erreurs: r.erreurs, carte: d.membre.carte, modele: d.membre.modele)
        for i in x.usages.indices { x.usages[i].duree = Date().timeIntervalSince(debut) }
        return x
    }
    private static func consigne(_ d: Demande) -> String {
        d.systeme + "\n\nRéponds directement, sans utiliser d'outil : tout ce qu'il te faut est ci-dessous.\n\n" + Jointes.recopie(d.pieces, limite: 40000, images: false) + d.prompt
    }
    static func lireAntigravity(_ s: Data, erreurs: String, carte: Carte, modele: String) throws -> Reponse {
        let t = String(decoding: s, as: UTF8.self)
        guard let i = t.firstIndex(of: "{"), let j = try? JSONSerialization.jsonObject(with: Data(t[i...].utf8)) as? [String: Any] else { throw Erreur.appel("Antigravity : " + (erreurs.isEmpty ? t : erreurs).coupe(300)) }
        let rep = (j["response"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard j["status"] as? String == "SUCCESS", !rep.isEmpty else { throw Erreur.appel("Antigravity : " + (j["error"] as? String ?? "réponse vide").coupe(300)) }
        let u = j["usage"] as? [String: Any] ?? [:]
        var x = Usage(carte, modele: modele.isEmpty ? "antigravity" : modele)
        x.cacheLu = u["cache_read_tokens"] as? Int ?? 0
        // Vérifié en vrai : le cache est compté à part, il peut même dépasser input_tokens.
        x.entree = u["input_tokens"] as? Int ?? 0
        x.sortie = u["output_tokens"] as? Int ?? 0
        x.duree = j["duration_seconds"] as? Double ?? 0
        var r = Reponse(texte: rep, usages: [x]); r.discussion = j["conversation_id"] as? String
        return r
    }
    /// Une ligne JSON par évènement : on garde le dernier message et les compteurs.
    static func lireCodex(_ s: Data, erreurs: String, carte: Carte, modele: String) throws -> Reponse {
        var rep = "", souci = "", x = Usage(carte, modele: modele.isEmpty ? "codex" : modele)
        for l in String(decoding: s, as: UTF8.self).split(whereSeparator: \.isNewline) {
            guard let j = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any] else { continue }
            if let i = j["item"] as? [String: Any], i["type"] as? String == "agent_message", let t = i["text"] as? String { rep = t }
            if let u = j["usage"] as? [String: Any] {
                x.cacheLu = u["cached_input_tokens"] as? Int ?? 0
                x.entree = max(0, (u["input_tokens"] as? Int ?? 0) - x.cacheLu); x.sortie = u["output_tokens"] as? Int ?? 0
            }
            souci = (j["error"] as? [String: Any])?["message"] as? String ?? (j["type"] as? String == "error" ? j["message"] as? String : nil) ?? souci
        }
        guard !rep.isEmpty else { throw Erreur.appel("Codex : " + (souci.isEmpty ? erreurs.isEmpty ? "réponse vide" : erreurs : souci).coupe(300)) }
        return Reponse(texte: rep, usages: [x])
    }
}
