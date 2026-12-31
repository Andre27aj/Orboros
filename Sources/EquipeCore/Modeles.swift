import Foundation

public enum Agent: String, Codable, CaseIterable, Identifiable, Sendable {
    case claude, artiste, gemini, mistral
    public var id: String { rawValue }
    public var nom: String {
        switch self {
        case .claude: "Claude"
        case .artiste: "Directeur artistique"
        case .gemini: "Gemini"
        case .mistral: "Mistral"
        }
    }
    public var role: String {
        switch self {
        case .claude: "Chef d'équipe, code"
        case .artiste: "Prompts et style"
        case .gemini: "Recherche, avis, images"
        case .mistral: "Résumés, tri, local"
        }
    }
}

public enum Genre: String, Codable, Sendable { case texte, fichiers, image, image3d }

public enum EtatTache: String, Codable, CaseIterable, Sendable {
    case aFaire, enCours, relecture, aValider, finie, echec
    public var titre: String {
        switch self {
        case .aFaire: "À faire"
        case .enCours: "En cours"
        case .relecture: "Relecture"
        case .aValider: "À valider"
        case .finie: "Finie"
        case .echec: "Échec"
        }
    }
    /// Une tâche qui en dépend peut démarrer.
    public var debloque: Bool { self == .finie || self == .aValider }
}

public struct Tache: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var titre: String
    public var consigne: String
    public var responsable: Agent
    public var genre: Genre
    public var depend: [UUID] = []
    public var etat: EtatTache = .aFaire
    public var resultat = ""
    public var fichier: String?
    public var essais = 0
    public var renvois = 0
    public var debut: Date?
    public var fin: Date?
    public init(titre: String, consigne: String, responsable: Agent, genre: Genre) {
        self.titre = titre; self.consigne = consigne; self.responsable = responsable; self.genre = genre
    }
}

public struct Message: Codable, Identifiable, Equatable, Sendable {
    public enum Auteur: Codable, Equatable, Sendable { case moi, systeme, agent(Agent) }
    public var id = UUID()
    public var date = Date()
    public var auteur: Auteur
    public var texte: String
    public var image: String?
    public var tache: UUID?
    public init(_ auteur: Auteur, _ texte: String, image: String? = nil, tache: UUID? = nil) {
        self.auteur = auteur; self.texte = texte; self.image = image; self.tache = tache
    }
    public var nomAuteur: String {
        switch auteur { case .moi: "Patron"; case .systeme: "Info"; case .agent(let a): a.nom }
    }
}

public struct Projet: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var nom: String
    public var dossier: String
    public var creation = Date()
    public var style = ""
    /// Adresse de la discussion Gemini du projet : une seule, réutilisée à chaque demande.
    public var gemini: String?
    public var messages: [Message] = []
    public var taches: [Tache] = []
    public init(nom: String, dossier: String) { self.nom = nom; self.dossier = dossier }
}

/// Un appel à une IA, tel qu'il est compté dans le dashboard.
public struct Usage: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var date = Date()
    public var agent: Agent
    public var projet: UUID?
    public var modele: String
    public var motif = ""
    public var entree = 0
    public var sortie = 0
    public var cacheLu = 0
    public var cacheEcrit = 0
    public var cout = 0.0
    public var duree = 0.0
    public var vitesse: Double?
    /// Tokens devinés d'après la longueur du texte (le site de Gemini ne les donne pas).
    public var estime = false
    public var image = false
    public var ok = true
    public init(agent: Agent, modele: String) { self.agent = agent; self.modele = modele }
    public var total: Int { entree + sortie + cacheLu + cacheEcrit }
}

public struct Reglages: Codable, Equatable, Sendable {
    public var modeleChef = "sonnet"
    public var modeleArtiste = "haiku"
    public var modeleMistral = "mistral-equipe"
    public var geminiParChrome = true
    public var appelsMax = 40
    public var alerteTokensJour = 10_000_000
    public init() {}
}

public enum Erreur: LocalizedError, Equatable {
    case introuvable(String), delai(String), appel(String), geminiDeconnecte, plafond(Int), imageAbsente
    public var errorDescription: String? {
        switch self {
        case .introuvable(let n): "\(n) est introuvable sur ce Mac."
        case .delai(let n): "\(n) n'a pas répondu à temps."
        case .appel(let m): m
        case .geminiDeconnecte: "Gemini n'est pas connecté en ligne de commande. Lance « gemini » une fois dans le Terminal, ou choisis « Chrome » dans les Réglages."
        case .plafond(let n): "Plafond de \(n) appels atteint pour cette demande. Écris « continue » pour repartir."
        case .imageAbsente: "Aucune image n'est arrivée dans Téléchargements."
        }
    }
}

public func slug(_ s: String) -> String {
    let plat = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).lowercased()
    let mots = plat.split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
    let r = String(mots.joined(separator: "-").prefix(48))
    return r.isEmpty ? "projet" : r
}

public extension String {
    func coupe(_ n: Int) -> String { count <= n ? self : String(prefix(n)) + "…" }
}
