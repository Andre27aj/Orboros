import Foundation
import Combine

public enum Activite: Equatable, Sendable {
    case attend, reflechit(Date), travaille(String, Date)
    public var actif: Bool { self != .attend }
}

@MainActor
public final class Moteur: ObservableObject {
    @Published public private(set) var projets: [Projet] = []
    @Published public private(set) var usages: [Usage] = []
    @Published public private(set) var activites: [UUID: [Agent: Activite]] = [:]
    @Published public private(set) var enMarche: Set<UUID> = []
    @Published public private(set) var enPause: Set<UUID> = []
    @Published public var reglages: Reglages { didSet { stock.enregistrer(reglages) } }

    public let stock: Stockage
    private let ia: Fournisseur
    private var courses: [UUID: Task<Void, Never>] = [:]
    private var appels: [UUID: Int] = [:]
    /// Nombre de messages du patron déjà vus par le chef.
    private var vus: [UUID: Int] = [:]
    public static let essaisImage = 2
    public static let tachesMax = 8

    public init(ia: Fournisseur = VraiesIA(), stock: Stockage = Stockage()) {
        self.ia = ia; self.stock = stock
        reglages = stock.reglages(); projets = stock.charger(); usages = stock.usages()
    }

    // MARK: Accès

    public func projet(_ id: UUID?) -> Projet? { projets.first { $0.id == id } }
    public func activite(_ a: Agent, _ p: UUID) -> Activite { activites[p]?[a] ?? .attend }
    private func modifier(_ id: UUID, _ f: (inout Projet) -> Void) {
        guard let i = projets.firstIndex(where: { $0.id == id }) else { return }
        f(&projets[i])
        try? stock.enregistrer(projets[i])
    }
    private func modifierTache(_ id: UUID, _ t: UUID, _ f: (inout Tache) -> Void) {
        modifier(id) { p in if let i = p.taches.firstIndex(where: { $0.id == t }) { f(&p.taches[i]) } }
    }
    private func tache(_ id: UUID, _ t: UUID) -> Tache? { projet(id)?.taches.first { $0.id == t } }
    private func dire(_ id: UUID, _ m: Message) { modifier(id) { $0.messages.append(m) } }
    private func dire(_ id: UUID, _ a: Agent, _ t: String, image: String? = nil, tache: UUID? = nil) {
        let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { dire(id, Message(.agent(a), t, image: image, tache: tache)) }
    }

    // MARK: Actions du patron

    @discardableResult
    public func creer(_ nom: String) throws -> UUID {
        let p = Projet(nom: nom, dossier: try stock.creerDossier(nom).path)
        try stock.enregistrer(p)
        projets.insert(p, at: 0)
        return p.id
    }
    public func oublier(_ id: UUID) {
        arreter(id)
        if let p = projet(id) { stock.oublier(p) }
        projets.removeAll { $0.id == id }
    }
    public func envoyer(_ texte: String, _ id: UUID) {
        dire(id, Message(.moi, texte))
        demarrer(id) { [weak self] in await self?.boucle(id) }
    }
    public func pause(_ id: UUID) { if enPause.contains(id) { enPause.remove(id) } else { enPause.insert(id) } }
    public func arreter(_ id: UUID) { enPause.remove(id); courses[id]?.cancel() }

    public func valider(_ t: UUID, _ id: UUID) { modifierTache(id, t) { $0.etat = .finie } }
    public func refaire(_ t: UUID, _ id: UUID, remarque: String) {
        guard !enMarche.contains(id), let x = tache(id, t) else { return }
        if !remarque.isEmpty { dire(id, Message(.moi, "« \(x.titre) » : \(remarque)", tache: t)) }
        vus[id] = nombreDuPatron(id)
        demarrer(id) { [weak self] in
            await self?.garde(id) { m in
                m.modifierTache(id, t) { $0.etat = .aFaire; if !remarque.isEmpty { $0.consigne += "\nRemarque du patron : \(remarque)" } }
                try await m.faire(t, id)
            }
        }
    }
    public func passerEn3D(_ t: UUID, _ id: UUID) {
        guard !enMarche.contains(id), let x = tache(id, t), let f = x.fichier else { return }
        demarrer(id) { [weak self] in
            await self?.garde(id) { m in
                let r = try await m.appel(.claude, id, motif: "3D", travail: "3D : \(x.titre)") { [ia = m.ia, modele = m.reglages.modeleChef] in
                    try await ia.maillage(image: URL(fileURLWithPath: f), nom: x.titre, modele: modele)
                }
                m.modifierTache(id, t) { $0.etat = .finie }
                m.dire(id, .claude, r.texte, tache: t)
            }
        }
    }

    private func demarrer(_ id: UUID, _ f: @escaping @MainActor () async -> Void) {
        guard !enMarche.contains(id) else { return }
        enMarche.insert(id); appels[id] = 0
        courses[id] = Task { [weak self] in
            await f()
            guard let self else { return }
            enMarche.remove(id); enPause.remove(id); activites[id] = nil; courses[id] = nil
            // Un message arrivé au tout dernier moment ne doit pas rester sans réponse.
            if !Task.isCancelled, let v = vus[id], nombreDuPatron(id) > v { demarrer(id) { [weak self] in await self?.boucle(id) } }
        }
    }
    public func attendreFin(_ id: UUID) async { while let c = courses[id] { await c.value } }

    private func garde(_ id: UUID, _ f: @MainActor (Moteur) async throws -> Void) async {
        do { try await f(self) } catch {
            vus[id] = nombreDuPatron(id)
            let stop = error is CancellationError || Task.isCancelled
            modifier(id) { p in
                for i in p.taches.indices where [.enCours, .relecture, .aFaire].contains(p.taches[i].etat) {
                    p.taches[i].etat = .echec; p.taches[i].fin = Date()
                    p.taches[i].resultat = stop ? "Arrêtée." : error.localizedDescription
                }
            }
            dire(id, Message(.systeme, stop ? "Travail arrêté." : error.localizedDescription))
        }
    }

    // MARK: Un appel à une IA (pause, plafond, compteur)

    private func appel(_ a: Agent, _ id: UUID, motif: String, travail: String? = nil, _ f: @escaping @Sendable () async throws -> Reponse) async throws -> Reponse {
        while enPause.contains(id) { try await Task.sleep(for: .milliseconds(300)) }
        try Task.checkCancellation()
        guard appels[id, default: 0] < reglages.appelsMax else { throw Erreur.plafond(reglages.appelsMax) }
        appels[id, default: 0] += 1
        activites[id, default: [:]][a] = travail.map { .travaille($0, Date()) } ?? .reflechit(Date())
        defer { activites[id]?[a] = .attend }
        do {
            let r = try await f()
            compter(r.usages, id, motif)
            if let g = r.discussion { modifier(id) { $0.gemini = g } }
            return r
        } catch {
            // Une longue discussion peut se figer : la prochaine demande repartira d'une neuve.
            if a == .gemini, !(error is CancellationError) { modifier(id) { $0.gemini = nil } }
            if let e = error as? EchecAvecUsage { compter(e.usages, id, motif) }
            if !(error is CancellationError) {
                var u = Usage(agent: a, modele: "échec"); u.ok = false
                compter([u], id, motif)
            }
            throw error
        }
    }
    private func compter(_ l: [Usage], _ id: UUID, _ motif: String) {
        for u in l {
            var u = u; u.projet = id; if u.motif.isEmpty { u.motif = motif }
            usages.append(u); try? stock.ajouter(u)
        }
    }

    private func demander<T: Decodable>(_ type: T.Type, _ a: Agent, _ id: UUID, motif: String, systeme: String, prompt: String, schema: String, acces: DemandeClaude.Acces = .aucun) async throws -> T {
        guard let p = projet(id) else { throw CancellationError() }
        let d = DemandeClaude(systeme: systeme, prompt: prompt, modele: a == .artiste ? reglages.modeleArtiste : reglages.modeleChef, schema: schema, acces: acces, dossier: p.dossier, agent: a)
        let r = try await appel(a, id, motif: motif) { [ia] in try await ia.claude(d) }
        guard let j = r.json, let v = try? JSONDecoder().decode(T.self, from: j) else { throw Erreur.appel("\(a.nom) a rendu une réponse illisible.") }
        return v
    }

    // MARK: Le déroulé

    private struct Tri: Decodable { var message: String; var genre: String }
    private struct Plan: Decodable {
        struct T: Decodable { var titre: String; var consigne: String; var responsable: String; var genre: String; var depend: [Int]? }
        var message: String; var style: String?; var taches: [T]
    }
    private struct Avis: Decodable { var ok: Bool; var remarque: String }
    private struct Dessin: Decodable { var message: String; var prompt: String }
    private struct Texte: Decodable { var message: String }

    static let equipe = """
    Tu fais partie d'une petite équipe d'IA qui discute dans un salon, comme des collègues. Le patron, c'est l'utilisateur.
    Claude : chef d'équipe, écrit le code et les fichiers. Gemini : recherche, idées, critique, images avec Nano Banana. Mistral : petit modèle local et lent, pour résumer, trier, reformuler. Directeur artistique : écrit les prompts d'image et vérifie le résultat.
    Ton naturel, en français, bref, sans flatterie. Tutoie le patron. Parle toujours en ton nom ; pour approuver un collègue, écris « d'accord avec Gemini », jamais « je suis Gemini ». N'affirme jamais une chose qui n'a pas été faite. Personne dans l'équipe ne peut exécuter du code, publier, payer ou supprimer hors du dossier : si c'est nécessaire, dis au patron ce qu'il doit faire lui-même.
    """

    private func nombreDuPatron(_ id: UUID) -> Int { projet(id)?.messages.filter { $0.auteur == .moi }.count ?? 0 }

    private func salon(_ id: UUID, _ n: Int = 16) -> String {
        guard let p = projet(id) else { return "" }
        let m = p.messages.suffix(n).map { "\($0.nomAuteur) : \($0.texte.coupe($0.auteur == .moi ? 4000 : 700))" }.joined(separator: "\n")
        let t = p.taches.suffix(20).map { "- [\($0.etat.titre)] \($0.titre) (\($0.responsable.nom))\($0.fichier.map { " → \($0)" } ?? "")" }.joined(separator: "\n")
        return "Projet : \(p.nom)\n\(t.isEmpty ? "" : "Tableau des tâches :\n\(t)\n")Salon :\n\(m)"
    }

    private func boucle(_ id: UUID) async {
        await garde(id) { m in
            repeat {
                m.vus[id] = m.nombreDuPatron(id)
                try await m.demande(id)
            } while m.nombreDuPatron(id) > m.vus[id, default: 0]
        }
    }

    private func demande(_ id: UUID) async throws {
        let tri = try await demander(Tri.self, .claude, id, motif: "Tri", systeme: Self.equipe + "\nTu es Claude.",
            prompt: salon(id) + "\n\nRéponds au dernier message du patron. genre = « projet » s'il y a quelque chose à produire maintenant (dans ce cas, message = ta première idée en 1 à 3 phrases, l'équipe en débat ensuite) ; « discussion » si une réponse suffit ou s'il manque une information indispensable (alors pose une seule question).",
            schema: #"{"type":"object","properties":{"message":{"type":"string"},"genre":{"type":"string","enum":["discussion","projet"]}},"required":["message","genre"]}"#)
        dire(id, .claude, tri.message)
        guard tri.genre == "projet" else { return }

        do {
            let q = Self.equipe + "\nTu es Gemini.\n\n" + salon(id, 8) + "\n\nDonne ton avis sur la proposition de Claude en 4 phrases maximum : ce que tu changerais, un risque, une idée. Réponds seulement avec ton message."
            let r = try await appel(.gemini, id, motif: "Débat") { [ia, c = reglages.geminiParChrome, g = projet(id)?.gemini] in try await ia.gemini(q, parChrome: c, discussion: g) }
            dire(id, .gemini, r.texte)
        } catch let e where !(e is CancellationError) && e as? Erreur != .plafond(reglages.appelsMax) {
            dire(id, Message(.systeme, "Gemini n'a pas pu donner son avis : \(e.localizedDescription) L'équipe continue."))
        }

        let plan = try await demander(Plan.self, .claude, id, motif: "Plan", systeme: Self.equipe + "\nTu es Claude, le chef : tu tranches et tu répartis.",
            prompt: salon(id) + """


            Tranche le débat et découpe en tâches, le moins possible, \(Self.tachesMax) au maximum. Dans message, annonce ta décision en 1 à 3 phrases.
            genre : « fichiers » = code ou fichiers à créer (responsable claude) ; « texte » = recherche, avis, rédaction (gemini ou mistral, ou claude) ; « image » = une image par tâche (responsable gemini) ; « image3d » = image d'un objet seul destinée à devenir un modèle 3D (responsable gemini).
            Donne à mistral seulement des tâches courtes. consigne = tout ce qu'il faut savoir, car celui qui la reçoit ne lit pas le salon. depend = numéros (à partir de 0) des tâches précédentes nécessaires. style = fiche de style visuelle courte s'il y a des images, sinon vide. Ne crée pas de tâche de relecture ni de bilan : c'est automatique.
            """,
            schema: #"{"type":"object","properties":{"message":{"type":"string"},"style":{"type":"string"},"taches":{"type":"array","items":{"type":"object","properties":{"titre":{"type":"string"},"consigne":{"type":"string"},"responsable":{"type":"string","enum":["claude","gemini","mistral"]},"genre":{"type":"string","enum":["texte","fichiers","image","image3d"]},"depend":{"type":"array","items":{"type":"integer"}}},"required":["titre","consigne","responsable","genre"]}}},"required":["message","taches"]}"#)
        dire(id, .claude, plan.message)
        var lot: [Tache] = []
        for (i, t) in plan.taches.prefix(Self.tachesMax).enumerated() {
            let g = Genre(rawValue: t.genre) ?? .texte
            let qui: Agent = switch g { case .fichiers: .claude; case .image, .image3d: .gemini; case .texte: Agent(rawValue: t.responsable) ?? .claude }
            var x = Tache(titre: t.titre, consigne: t.consigne, responsable: qui, genre: g)
            // Seulement vers une tâche d'avant : pas de boucle possible.
            x.depend = (t.depend ?? []).filter { $0 >= 0 && $0 < i }.map { lot[$0].id }
            lot.append(x)
        }
        guard !lot.isEmpty else { return }
        modifier(id) { p in p.taches += lot; if let s = plan.style, !s.isEmpty { p.style = s } }

        try await executer(lot.map(\.id), id)

        let faites = lot.compactMap { tache(id, $0.id) }.map { "- \($0.titre) (\($0.responsable.nom)) : \($0.etat.titre). \($0.resultat.coupe(500))\($0.fichier.map { " Fichier : \($0)" } ?? "")" }.joined(separator: "\n")
        let bilan = try await demander(Texte.self, .claude, id, motif: "Bilan", systeme: Self.equipe + "\nTu es Claude, le chef.",
            prompt: salon(id, 4) + "\n\nRésultats réels :\n\(faites)\n\nFichiers dans le dossier : \(fichiers(id).joined(separator: ", "))\n\nLivre le résultat au patron en quelques phrases : ce qui est prêt, où, ce qui a échoué ou n'a pas été vérifié (le code n'a pas été exécuté), et ce qu'il doit valider.",
            schema: #"{"type":"object","properties":{"message":{"type":"string"}},"required":["message"]}"#)
        dire(id, .claude, bilan.message)
    }

    public func fichiers(_ id: UUID) -> [String] {
        guard let p = projet(id), let e = FileManager.default.enumerator(at: URL(fileURLWithPath: p.dossier), includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { return [] }
        let base = URL(fileURLWithPath: p.dossier).resolvingSymlinksInPath().path + "/"
        var l: [String] = []
        for case let u as URL in e where (try? u.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            l.append(u.resolvingSymlinksInPath().path.replacingOccurrences(of: base, with: ""))
            if l.count >= 100 { break }
        }
        return l.sorted()
    }

    /// Lance chaque tâche dès que ses dépendances sont prêtes, une seule à la fois par IA.
    private func executer(_ ids: [UUID], _ id: UUID) async throws {
        try await withThrowingTaskGroup(of: UUID.self) { g in
            var lancees = Set<UUID>(), occupes: [UUID: Agent] = [:]
            while true {
                for t in ids.compactMap({ tache(id, $0) }) where t.etat == .aFaire && !lancees.contains(t.id) {
                    let deps = t.depend.compactMap { tache(id, $0) }
                    if deps.contains(where: { $0.etat == .echec }) {
                        modifierTache(id, t.id) { $0.etat = .echec; $0.resultat = "Bloquée : une tâche nécessaire a échoué." }
                        continue
                    }
                    guard deps.allSatisfy(\.etat.debloque), !occupes.values.contains(t.responsable) else { continue }
                    lancees.insert(t.id); occupes[t.id] = t.responsable
                    g.addTask { @MainActor in
                        do { try await self.faire(t.id, id) }
                        catch let e {
                            if e is CancellationError { throw e }
                            if case Erreur.plafond = e { throw e }
                            self.modifierTache(id, t.id) { $0.etat = .echec; $0.resultat = e.localizedDescription; $0.fin = Date() }
                            self.dire(id, Message(.systeme, "« \(t.titre) » a échoué : \(e.localizedDescription)", tache: t.id))
                        }
                        return t.id
                    }
                }
                if let fini = try await g.next() { occupes[fini] = nil; continue }
                // Plus rien ne tourne : on s'arrête sauf si un échec vient de libérer un blocage en chaîne.
                if !ids.contains(where: { tache(id, $0)?.etat == .aFaire }) { break }
            }
        }
    }

    private func faire(_ tid: UUID, _ id: UUID) async throws {
        guard let t = tache(id, tid) else { return }
        modifierTache(id, tid) { $0.etat = .enCours; $0.debut = Date(); $0.fin = nil; $0.renvois = 0 }
        if t.genre == .image || t.genre == .image3d { try await dessiner(tid, id); return }
        var r = try await produire(t, id, remarque: nil)
        modifierTache(id, tid) { $0.resultat = r; $0.etat = .relecture }
        dire(id, t.responsable, t.genre == .texte ? r.coupe(1500) : r, tache: tid)
        do {
            let (qui, a) = try await relire(t, r, id)
            if !a.ok {
                dire(id, qui, "Sur « \(t.titre) » : \(a.remarque)", tache: tid)
                modifierTache(id, tid) { $0.etat = .enCours; $0.renvois = 1 }
                r = try await produire(t, id, remarque: a.remarque)
                dire(id, t.responsable, t.genre == .texte ? r.coupe(1500) : r, tache: tid)
                modifierTache(id, tid) { $0.resultat = r + "\n(Corrigé après relecture, sans deuxième relecture.)" }
            }
        } catch let e where !(e is CancellationError) {
            if case Erreur.plafond = e { throw e }
            modifierTache(id, tid) { $0.resultat = r + "\n(Relecture impossible : \(e.localizedDescription))" }
        }
        modifierTache(id, tid) { $0.etat = .finie; $0.fin = Date() }
    }

    private func produire(_ t: Tache, _ id: UUID, remarque: String?) async throws -> String {
        guard let p = projet(id) else { throw CancellationError() }
        let deps = t.depend.compactMap { tache(id, $0) }.map { "- \($0.titre)\($0.fichier.map { " (fichier \($0))" } ?? "") : \($0.resultat.coupe(1500))" }.joined(separator: "\n")
        var q = "Projet : \(p.nom)\nTa tâche : \(t.titre)\n\(t.consigne)"
        if !deps.isEmpty { q += "\n\nRésultats des collègues :\n\(deps)" }
        if let r = remarque { q += "\n\nTa version précédente :\n\(tache(id, t.id)?.resultat.coupe(3000) ?? "")\n\nUn collègue l'a relue et demande : \(r)\nCorrige." }
        let rep: Reponse
        switch (t.responsable, t.genre) {
        case (_, .fichiers):
            let d = DemandeClaude(systeme: Self.equipe + "\nTu es Claude. Tu écris uniquement dans le dossier courant. Termine par 1 à 3 phrases pour le salon : ce que tu as créé et ce qui reste incertain.", prompt: q, modele: reglages.modeleChef, acces: .ecriture, dossier: p.dossier)
            rep = try await appel(.claude, id, motif: "Fichiers", travail: t.titre) { [ia] in try await ia.claude(d) }
            return rep.texte
        case (.gemini, _):
            let prompt = Self.equipe + "\nTu es Gemini. Rends directement le résultat.\n\n" + q
            rep = try await appel(.gemini, id, motif: "Texte", travail: t.titre) { [ia, c = reglages.geminiParChrome, g = p.gemini] in try await ia.gemini(prompt, parChrome: c, discussion: g) }
        case (.mistral, _):
            // Mistral lit lentement : il ne reçoit que sa tâche.
            rep = try await appel(.mistral, id, motif: "Texte", travail: t.titre) { [ia, q, m = reglages.modeleMistral] in try await ia.mistral(q.coupe(8000), modele: m) }
        default:
            let d = DemandeClaude(systeme: Self.equipe + "\nTu es Claude. Rends directement le résultat.", prompt: q, modele: reglages.modeleChef, acces: .lecture, dossier: p.dossier)
            rep = try await appel(.claude, id, motif: "Texte", travail: t.titre) { [ia] in try await ia.claude(d) }
        }
        guard !rep.texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Erreur.appel("\(t.responsable.nom) a rendu une réponse vide.") }
        let f = URL(fileURLWithPath: p.dossier).appendingPathComponent("livrables/\(slug(t.titre))-\(t.id.uuidString.prefix(4)).md")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try rep.texte.write(to: f, atomically: true, encoding: .utf8)
        modifierTache(id, t.id) { $0.fichier = f.path }
        return rep.texte
    }

    /// L'auteur ne valide jamais son propre travail : Claude relit les autres, une session neuve du directeur artistique relit Claude.
    private func relire(_ t: Tache, _ r: String, _ id: UUID) async throws -> (Agent, Avis) {
        let qui: Agent = t.responsable == .claude ? .artiste : .claude
        let role = qui == .claude ? "Tu es Claude, relecteur." : "Tu remplaces le relecteur habituel : tu relis le travail de Claude avec un œil neuf."
        let a = try await demander(Avis.self, qui, id, motif: "Relecture", systeme: Self.equipe + "\n" + role,
            prompt: "Tâche : \(t.titre)\n\(t.consigne)\n\nRésultat annoncé :\n\(r.coupe(8000))\n\n\(t.genre == .fichiers ? "Lis les fichiers du dossier pour vérifier." : "") ok=false seulement pour un vrai problème (erreur, oubli, hors sujet), pas pour une question de goût. remarque = quoi corriger, en 2 phrases maximum, vide si ok.",
            schema: #"{"type":"object","properties":{"ok":{"type":"boolean"},"remarque":{"type":"string"}},"required":["ok","remarque"]}"#, acces: t.genre == .fichiers ? .lecture : .aucun)
        return (qui, a)
    }

    private func dessiner(_ tid: UUID, _ id: UUID) async throws {
        guard let t = tache(id, tid), let p = projet(id) else { return }
        var remarque = "", dernier = ""
        let depart = t.essais
        for n in 1...Self.essaisImage {
            let d = try await demander(Dessin.self, .artiste, id, motif: "Prompt d'image", systeme: Self.equipe + "\nTu es le directeur artistique. Tu écris les prompts pour Nano Banana.",
                prompt: "Projet : \(p.nom)\nFiche de style : \(p.style.isEmpty ? "à toi de choisir" : p.style)\nImage voulue : \(t.titre)\n\(t.consigne)\n\(t.genre == .image3d ? "Elle servira à créer un modèle 3D : un seul objet entier, vue de trois quarts, fond blanc uni, lumière douce, sans ombre portée, sans texte.\n" : "")\(dernier.isEmpty ? "" : "Prompt précédent : \(dernier)\nDéfaut constaté : \(remarque)\n")prompt = un seul paragraphe précis (sujet, composition, style, couleurs, lumière, fond). message = une phrase en français pour le salon ; Gemini lance l'image juste après, inutile de le demander.",
                schema: #"{"type":"object","properties":{"message":{"type":"string"},"prompt":{"type":"string"}},"required":["message","prompt"]}"#)
            dernier = d.prompt
            dire(id, .artiste, d.message + "\n\n*Prompt :* " + d.prompt, tache: tid)
            // Première demande : Gemini doit savoir pour quel projet il dessine.
            let contexte = projet(id)?.gemini == nil ? "Contexte du projet « \(p.nom) » : \(p.messages.first { $0.auteur == .moi }?.texte.coupe(600) ?? ""). \(p.style) Image demandée : " : ""
            let vers = URL(fileURLWithPath: p.dossier).appendingPathComponent("assets/\(slug(t.titre))-\(t.id.uuidString.prefix(4))-v\(depart + n).png")
            let r = try await appel(.gemini, id, motif: "Image", travail: "Image : \(t.titre)") { [ia, g = projet(id)?.gemini] in try await ia.image(contexte + d.prompt, vers: vers, discussion: g) }
            modifierTache(id, tid) { $0.essais = depart + n; $0.fichier = r.texte; $0.resultat = "Image créée." }
            dire(id, .gemini, "Voilà « \(t.titre) »" + (n > 1 ? ", version \(n)." : "."), image: r.texte, tache: tid)
            if n == Self.essaisImage { dire(id, .artiste, "J'ai atteint la limite d'essais, je te laisse juger.", tache: tid); break }
            modifierTache(id, tid) { $0.etat = .relecture }
            let a: Avis
            do {
                a = try await demander(Avis.self, .artiste, id, motif: "Contrôle d'image", systeme: Self.equipe + "\nTu es le directeur artistique.",
                    prompt: "Ouvre l'image \(r.texte) avec Read. Correspond-elle à la demande ? \(t.titre) : \(t.consigne)\nok=false seulement si l'image est inutilisable : mauvais sujet, objet coupé, texte parasite, déformation flagrante. Un écart de détail avec la consigne reste ok=true, signale-le simplement : le patron juge ensuite. remarque = le défaut en une phrase, ou ce qui est réussi si ok.",
                    schema: #"{"type":"object","properties":{"ok":{"type":"boolean"},"remarque":{"type":"string"}},"required":["ok","remarque"]}"#, acces: .lecture)
            } catch let e where !(e is CancellationError) {
                if case Erreur.plafond = e { throw e }
                dire(id, Message(.systeme, "Image non contrôlée : \(e.localizedDescription)", tache: tid)); break
            }
            dire(id, .artiste, a.remarque, tache: tid)
            if a.ok { break }
            remarque = a.remarque
            modifierTache(id, tid) { $0.etat = .enCours }
        }
        modifierTache(id, tid) { $0.etat = .aValider; $0.fin = Date() }
    }
}
