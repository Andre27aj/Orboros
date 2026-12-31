import Foundation

/// Un membre que le chef propose d'ajouter. Personne n'entre dans l'équipe sans l'accord du patron.
public struct Candidat: Identifiable, Equatable, Sendable {
    public enum Decision: Sendable { case refuser, salon, equipe }
    public var id = UUID()
    public var projet: UUID
    public var membre: Membre
    public var raison: String
    /// Le modèle Ollama à installer d'abord, avec sa taille en Go.
    public var installer: String?
    public var go: Double?
    public init(projet: UUID, membre: Membre, raison: String, installer: String? = nil, go: Double? = nil) { self.projet = projet; self.membre = membre; self.raison = raison; self.installer = installer; self.go = go }
}

/// La description d'un membre telle qu'une IA l'écrit. Tout est revérifié avant d'en faire un vrai membre.
struct FicheIA: Decodable {
    var nom: String, role: String, ia: String
    var talents: [String]?, symbole: String?, raison: String?

    static let consigne = "role = 4 à 8 phrases concrètes, à la deuxième personne : sa mission, sa façon de travailler étape par étape, ce qu'il rend et sous quelle forme, ce qu'il vérifie avant de rendre, ce qu'il ne fait pas. Évite les généralités comme « tu es créatif et rigoureux ». nom = un métier précis, 3 mots maximum. talents = seulement ce dont il a besoin."
    static func schema(_ ias: [String]) -> [String: Any] {
        ["type": "object", "required": ["nom", "role", "ia", "talents"], "properties": ["nom": ["type": "string"], "role": ["type": "string"], "ia": ["type": "string", "description": "une de ces IA, ou ollama:<modèle à installer> : " + ias.joined(separator: ", ")], "raison": ["type": "string"], "symbole": ["type": "string", "enum": Membre.symboles] as [String: Any],
            "talents": ["type": "array", "items": ["type": "string", "enum": Talent.allCases.map(\.rawValue)] as [String: Any]] as [String: Any]] as [String: Any]]
    }
    /// Ce que l'IA qui rédige doit savoir pour bien choisir.
    static func guide(_ dispo: [Trouvee]) -> String {
        let installes = Set(dispo.filter { $0.ia == .ollama }.map(\.modele))
        let l = Ollama.conseils.filter { $0.go <= Ollama.maximum && !installes.contains($0.id) }.map { "\($0.id) (\($0.usage), \($0.go) Go)" }
        return "IA disponibles : \(cles(dispo).joined(separator: ", ")). claude:haiku = rapide et économe, claude:sonnet = bon partout et pour le code, claude:opus = raisonnement difficile, cher ; ollama = gratuit et privé, mais lent et moins fort. images seulement avec gemini ou antigravity ; direction demande une IA claude."
            + (l.isEmpty ? "" : " Si un modèle local spécialisé apporterait vraiment quelque chose, tu peux proposer ollama:<nom> à installer, par exemple \(l.joined(separator: ", ")).")
    }
    static func cles(_ dispo: [Trouvee]) -> [String] {
        dispo.flatMap { t -> [String] in t.ia == .claude ? ["claude:haiku", "claude:sonnet", "claude:opus"] : t.ia == .ollama ? ["ollama:" + t.modele] : [t.ia.rawValue] }
    }
    /// Une IA inconnue est remplacée par une disponible ; un modèle local absent est rendu à part.
    func membre(_ dispo: [Trouvee], defaut: Membre) -> (Membre, String?) {
        let m = ia.split(separator: ":", maxSplits: 1).map(String.init), source = IA(rawValue: m.first ?? ""), modele = m.count > 1 ? m[1] : ""
        var x = Membre(nom: nom.split(whereSeparator: \.isNewline).joined(separator: " ").coupe(30), role: role.coupe(2500), ia: defaut.ia, modele: defaut.modele, service: defaut.service, teinte: .gris,
                       symbole: symbole.flatMap { Membre.symboles.contains($0) ? $0 : nil }, talents: Set((talents ?? []).compactMap(Talent.init(rawValue:))))
        if x.talents.isEmpty { x.talents = [.texte] }
        var absent: String?
        if source == .claude, dispo.contains(where: { $0.ia == .claude }) { x.ia = .claude; x.modele = ["haiku", "sonnet", "opus"].contains(modele) ? modele : "sonnet"; x.service = nil }
        else if source == .ollama, Ollama.valide(modele) {
            x.ia = .ollama; x.modele = modele; x.service = nil
            if !dispo.contains(where: { $0.ia == .ollama && ($0.modele == modele || $0.modele + ":latest" == modele) }) { absent = modele }
        } else if let source, let t = dispo.first(where: { $0.ia == source && $0.ia != .ollama && $0.ia != .claude }) { x.ia = source; x.modele = t.modele; x.service = nil }
        if !x.ia.dessine { x.talents.remove(.images) }
        if x.talents.isEmpty { x.talents = [.texte] }
        return (x, absent)
    }
}

public extension Membre {
    static let symboles = ["paintpalette.fill", "chevron.left.forwardslash.chevron.right", "pencil.line", "magnifyingglass", "checkmark.seal", "exclamationmark.bubble", "megaphone.fill", "building.columns.fill", "lightbulb.fill", "chart.bar.fill", "graduationcap.fill", "gamecontroller.fill", "music.note", "globe", "shield.fill"]
    /// Les connexions que son IA sait vraiment utiliser.
    var acces: Set<Connexion> { (connexions ?? []).filter { $0.possible(ia) } }
}
