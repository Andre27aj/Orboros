import Foundation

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
    public var responsable: Carte
    public var genre: Genre
    public var depend: [UUID] = []
    public var etat: EtatTache = .aFaire
    public var resultat = ""
    public var fichier: String?
    public var essais = 0
    public var renvois = 0
    /// Demandée à un seul membre avec @ : pas de relecture ni de directeur artistique.
    public var direct: Bool?
    /// La commande acceptée par le patron pour vérifier cette tâche.
    public var test: String?
    /// La série dont cette image fait partie.
    public var serie: UUID?
    public var debut: Date?
    public var fin: Date?
    public init(titre: String, consigne: String, responsable: Carte, genre: Genre) {
        self.titre = titre; self.consigne = consigne; self.responsable = responsable; self.genre = genre
    }
}

public struct Message: Codable, Identifiable, Equatable, Sendable {
    public enum Auteur: Codable, Equatable, Sendable { case moi, systeme, agent(Carte) }
    public var id = UUID()
    public var date = Date()
    public var auteur: Auteur
    public var texte: String
    public var image: String?
    public var tache: UUID?
    /// Fichiers donnés par le patron, relatifs au dossier du projet.
    public var fichiers: [String]?
    /// Fichiers produits par l'équipe, relatifs au dossier du projet.
    public var livres: [String]?
    /// La série montrée par cette planche.
    public var serie: UUID?
    public init(_ auteur: Auteur, _ texte: String, image: String? = nil, tache: UUID? = nil, fichiers: [String]? = nil, livres: [String]? = nil) {
        self.auteur = auteur; self.texte = texte; self.image = image; self.tache = tache; self.fichiers = fichiers; self.livres = livres
    }
    public var nomAuteur: String {
        switch auteur { case .moi: "Patron"; case .systeme: "Info"; case .agent(let a): a.nom }
    }
}

/// Des images du même style. La première sert de modèle : les autres attendent qu'elle soit validée.
public struct Serie: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var titre: String
    public var consigne: String
    public var modele: UUID
    public var restants: [String]
    public static let max = 20
}

/// De quoi repartir après une coupure.
public struct Reprise: Codable, Equatable, Sendable {
    /// Toutes les tâches de la demande ; vide si l'équipe n'avait pas encore de plan.
    public var lot: [UUID] = []
    /// Celles qui n'étaient pas finies.
    public var restantes: [UUID] = []
    public var rapide = false
    public var serie: UUID?
    /// Membres appelés avec @ qui n'ont pas encore répondu.
    public var membres: [UUID] = []
    /// Faux pendant le travail, vrai une fois interrompu.
    public var arret = false
    public init(lot: [UUID] = [], rapide: Bool = false, serie: UUID? = nil) { self.lot = lot; self.rapide = rapide; self.serie = serie }
}

public struct Projet: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var nom: String
    public var dossier: String
    public var creation = Date()
    public var style = ""
    /// Adresse de la discussion Gemini du projet : une seule, réutilisée à chaque demande.
    public var gemini: String?
    /// Fichiers déjà envoyés dans cette discussion : inutile de les renvoyer.
    public var geminiRecus: [String]?
    public var messages: [Message] = []
    public var taches: [Tache] = []
    /// Son équipe. Si elle a été supprimée, la première de la liste prend le relais.
    public var equipe: UUID?
    /// L'équipe adaptée à ce salon seulement. nil tant que rien n'y a été changé.
    public var surMesure: Equipe?
    /// Membres au repos dans ce salon.
    public var repos: Set<UUID>?
    /// Le patron a choisi « Toujours dans ce salon » pour les tests.
    public var testsAcceptes: Bool?
    /// Le vrai dossier du patron, quand l'équipe travaille sur une copie. `dossier` est alors la copie.
    public var source: String?
    /// Ce qui a été posé dans le vrai dossier, du plus ancien au plus récent.
    public var applications: [Application]?
    public var series: [Serie]?
    /// États gardés avant les commandes du chef, du plus ancien au plus récent.
    public var retours: [Retour]?
    public var reprise: Reprise?
    public var interrompu: Bool { reprise?.arret == true }
    public init(nom: String, dossier: String, equipe: UUID? = nil) { self.nom = nom; self.dossier = dossier; self.equipe = equipe }
}

/// Un goût ou une règle du patron, valable dans tous les salons.
public struct Souvenir: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var date = Date()
    public var texte: String
    /// Le salon où il a été retenu ; nil si le patron l'a écrit lui-même.
    public var salon: String?
    public init(_ texte: String, salon: String? = nil) { self.texte = texte; self.salon = salon }
}

/// Une commande de test qui attend l'accord du patron.
public struct Accord: Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var projet: UUID
    public var titre: String
    public var commande: String
    public var raison: String
    /// Le vrai dossier où elle tourne ; nil pour un test dans l'espace isolé.
    public var dossier: String?
    /// Changements de l'équipe qui n'y sont pas encore.
    public var enAttente = 0
    /// Une copie du dossier peut être gardée juste avant.
    public var retour = false
    public init(projet: UUID, titre: String, commande: String, raison: String) { self.projet = projet; self.titre = titre; self.commande = commande; self.raison = raison }
}

/// Un appel à une IA, tel qu'il est compté dans le dashboard.
public struct Usage: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var date = Date()
    public var qui: Carte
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
    public init(_ qui: Carte, modele: String) { self.qui = qui; self.modele = modele }
    public var total: Int { entree + sortie + cacheLu + cacheEcrit }
}

public struct Reglages: Codable, Equatable, Sendable {
    public var services: [Service] = []
    /// Où sont rangés les nouveaux projets.
    public var dossierProjets = "~/Orboros"
    public var appelsMax = 40
    /// En pour cent de la session.
    public var alerteSession = 80
    /// Quand une session est presque pleine.
    public enum Relais: String, Codable, CaseIterable, Sendable { case autre, attendre, rien }
    public var relais = Relais.autre, seuilRelais = 90
    /// Le chef peut proposer des commandes ; chacune attend l'accord du patron.
    public var commandes = true
    /// Proposer de lancer le code produit, dans un espace isolé.
    public var proposerTests = true
    /// Les petites demandes se font sans débat ni bilan.
    public var modeRapide = true
    /// Le guide de départ a été vu.
    public var guideVu = false
    /// Le chef peut proposer de nouveaux membres pour un projet.
    public var recrutement = true
    public init() {}
    /// Un réglage absent garde sa valeur par défaut : une nouvelle version ne remet pas tout à zéro.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        services = try c.decodeIfPresent([Service].self, forKey: .services) ?? services
        dossierProjets = try c.decodeIfPresent(String.self, forKey: .dossierProjets) ?? dossierProjets
        appelsMax = try c.decodeIfPresent(Int.self, forKey: .appelsMax) ?? appelsMax
        proposerTests = try c.decodeIfPresent(Bool.self, forKey: .proposerTests) ?? proposerTests
        modeRapide = try c.decodeIfPresent(Bool.self, forKey: .modeRapide) ?? modeRapide
        guideVu = try c.decodeIfPresent(Bool.self, forKey: .guideVu) ?? guideVu
        recrutement = try c.decodeIfPresent(Bool.self, forKey: .recrutement) ?? recrutement
        alerteSession = try c.decodeIfPresent(Int.self, forKey: .alerteSession) ?? alerteSession
        relais = (try? c.decodeIfPresent(Relais.self, forKey: .relais)) ?? relais
        seuilRelais = try c.decodeIfPresent(Int.self, forKey: .seuilRelais) ?? seuilRelais
        commandes = try c.decodeIfPresent(Bool.self, forKey: .commandes) ?? commandes
    }
}

public enum Erreur: LocalizedError, Equatable {
    case introuvable(String), delai(String), appel(String), geminiDeconnecte, plafond(Int), imageAbsente
    public var errorDescription: String? {
        switch self {
        case .introuvable(let n): "\(n) est introuvable sur ce Mac."
        case .delai(let n): "\(n) n'a pas répondu à temps."
        case .appel(let m): m
        case .geminiDeconnecte: "Gemini n'est pas connecté en ligne de commande. Lance « gemini » une fois dans le Terminal, ou choisis « Gemini (dans Chrome) » pour ce membre."
        case .plafond(let n): "Plafond de \(n) appels atteint pour cette demande. Clique sur Reprendre pour continuer."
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
