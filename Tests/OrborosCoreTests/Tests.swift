import AppKit
import CryptoKit
import XCTest
@testable import OrborosCore

final class FausseIA: Fournisseur, @unchecked Sendable {
    let v = NSLock()
    var journal: [String] = []
    var plan = #"{"message":"ok","style":"pixel","taches":[]}"#
    var genre = "projet"
    var avis = [#"{"ok":true,"remarque":"bien"}"#]
    var discussions: [String?] = []
    var piecesImage: [[String]] = []
    var geste = #"{"message":"salut","action":"repondre"}"#, retenir = "[]"
    var geminiEnPanne = false, lent = false
    var pannes = 0, enPanne: @Sendable () async -> Void = {}
    var dessin: Data?, prompts: [String] = []
    func note(_ s: String) { v.withLock { journal.append(s) } }
    var fichiers = #"[{"chemin":"src/a.js","contenu":"1"},{"chemin":"../dehors.txt","contenu":"x"}]"#
    var demandes: [Demande] = []
    var envois = #"{"envois":[]}"#
    var pas: [String] = [], commandes = false
    var rangement = "", lectures: [String] = [], fiche = ""
    func demander(_ d: Demande) async throws -> Reponse {
        var u = Usage(d.membre.carte, modele: d.membre.modele); u.entree = 10; u.sortie = 5
        v.withLock { demandes.append(d) }
        if v.withLock({ pannes > 0 ? { pannes -= 1; return true }() : false }) { await enPanne(); throw Erreur.appel("coupé") }
        if lent { try await Task.sleep(for: .seconds(20)) }
        func j(_ s: String) -> Reponse { Reponse(texte: s, json: Data(s.utf8), usages: [u]) }
        if d.schema?.contains("\"envois\"") == true { note("envoi"); return j(envois) }
        guard let s = d.schema else {
            if d.membre.ia == .gemini {
                note("gemini"); if geminiEnPanne { throw Erreur.geminiDeconnecte }
                discussions.append(d.discussion)
                var r = Reponse(texte: "avis gemini", usages: [u]); r.discussion = "https://gemini.google.com/app/abc"; r.recus = d.pieces; return r
            }
            note(d.acces == .ecriture ? "ecrit:\(d.membre.nom)" : d.membre.nom); return Reponse(texte: "fait", usages: [u])
        }
        if s.contains("\"action\"") { note("direct:\(d.membre.nom)"); return j(geste) }
        if s.contains("\"commande\"") && s.contains("\"message\"") { note("pas"); return j(v.withLock { pas.isEmpty ? #"{"message":"Fini.","commande":""}"# : pas.removeFirst() }) }
        if s.contains("\"commande\"") { note("commande"); return j(#"{"commande":"node src/a.js","raison":"démarre"}"#) }
        if s.contains("contenu") { note("fichiers:\(d.membre.nom)"); return j(#"{"message":"ok","fichiers":\#(fichiers)\#(rangement)}"#) }
        if s.contains("deplacer") { note("ecrit:\(d.membre.nom)"); return rangement.isEmpty ? Reponse(texte: "fait", usages: [u]) : j(#"{"message":"rangé"\#(rangement)}"#) }
        if s.contains("chemins") { note("github"); return j(#"{"chemins":\#(v.withLock { lectures.isEmpty ? "[]" : lectures.removeFirst() })}"#) }
        if s.contains("\"discussion\"") { note("tri"); return j(#"{"message":"idée","genre":"\#(genre)","commandes":\#(commandes),"retenir":\#(retenir)}"#) }
        if s.contains("taches") { note("plan"); return j(plan) }
        if s.contains("talents") { note("role"); return j(fiche) }
        if s.contains("remarque") { note("avis:\(d.membre.nom)"); return j(v.withLock { avis.count > 1 ? avis.removeFirst() : avis[0] }) }
        if s.contains("prompt") { note("prompt:\(d.membre.nom)"); return j(#"{"message":"go","prompt":"un tacos"}"#) }
        note("bilan"); return j(#"{"message":"livré"}"#)
    }
    func image(_ prompt: String, vers: URL, membre: Membre, discussion: String?, pieces: [URL]) async throws -> Reponse {
        discussions.append(discussion); piecesImage.append(pieces.map(\.lastPathComponent))
        prompts.append(prompt)
        if let dessin { try FileManager.default.createDirectory(at: vers.deletingLastPathComponent(), withIntermediateDirectories: true); try dessin.write(to: vers) }
        note("image"); var u = Usage(membre.carte, modele: "nb"); u.image = true
        return Reponse(texte: vers.path, usages: [u])
    }
    func maillage(image: URL, nom: String, membre: Membre) async throws -> Reponse { note("3d"); return Reponse(texte: "modèle créé") }
}

@MainActor
final class MoteurTests: XCTestCase {
    var ia: FausseIA!, m: Moteur!, id: UUID!, tmp: URL!, prevenus: [String] = []
    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ia = FausseIA(); m = Moteur(ia: ia, stock: Stockage(racine: tmp.appendingPathComponent("a"), projets: tmp.appendingPathComponent("p")))
        m.equipes = [.polyvalente(ollama: ["ministral-3:14b"])]; m.reglages.proposerTests = false
        m.prevenir = { [unowned self] _, t, _ in prevenus.append(t) }
        id = try m.creer("Été à Paris")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: tmp) }
    func lancer(_ t: String = "go") async { try! m.envoyer(t, id); await m.attendreFin(id) }
    func t(_ titre: String, _ qui: String, _ genre: String, _ dep: String = "[]") -> String { #"{"titre":"\#(titre)","consigne":"c","responsable":"\#(qui)","genre":"\#(genre)","depend":\#(dep)}"# }
    func plan(_ l: String...) { ia.plan = #"{"message":"ok","style":"pixel","taches":["# + l.joined(separator: ",") + "]}" }

    func testDiscussionSansProjet() async {
        ia.genre = "discussion"; await lancer()
        XCTAssertEqual(ia.journal, ["tri"]); XCTAssertEqual(m.projet(id)!.messages.count, 2); XCTAssertTrue(m.enMarche.isEmpty)
    }
    func testDerouleComplet() async {
        plan(t("Résumer", "mistral", "texte"), t("Coder", "gemini", "fichiers", "[0]"))
        await lancer()
        XCTAssertEqual(ia.journal, ["tri", "gemini", "plan", "Mistral", "avis:Claude", "ecrit:Claude", "avis:Directeur artistique", "bilan"])
        XCTAssertTrue(m.projet(id)!.taches.allSatisfy { $0.etat == .finie })
        XCTAssertEqual(m.projet(id)!.taches[1].responsable.nom, "Claude", "le code revient à celui qui a le droit de créer des fichiers")
        XCTAssertEqual(m.fichiers(id).count, 1)
        XCTAssertEqual(m.usages.count, 8)
        XCTAssertEqual(m.stock.usages().count, 8)
    }
    func testGeminiEnPanneNeBloquePas() async {
        ia.geminiEnPanne = true; plan(t("A", "gemini", "texte"), t("B", "mistral", "texte", "[0]"), t("C", "mistral", "texte", "[1]"), t("D", "mistral", "texte"))
        await lancer()
        XCTAssertEqual(m.projet(id)!.taches.map(\.etat), [.echec, .echec, .echec, .finie])
        XCTAssertEqual(ia.journal.last, "bilan"); XCTAssertEqual(m.usages.filter { !$0.ok }.count, 2)
    }
    func testCorrectionUneSeuleFois() async {
        ia.avis = [#"{"ok":false,"remarque":"oubli"}"#]; plan(t("A", "mistral", "texte")); await lancer()
        XCTAssertEqual(ia.journal.filter { $0 == "Mistral" }.count, 2); XCTAssertEqual(m.projet(id)!.taches[0].etat, .finie)
    }
    func testImagePuisValidationPuis3D() async {
        ia.avis = [#"{"ok":false,"remarque":"flou"}"#, #"{"ok":true,"remarque":"top"}"#]; plan(t("Tacos", "claude", "image3d")); await lancer()
        var x = m.projet(id)!.taches[0]
        XCTAssertEqual(x.etat, .aValider); XCTAssertEqual(x.essais, 2); XCTAssertEqual(ia.journal.filter { $0 == "image" }.count, 2)
        m.refaire(x.id, id, remarque: "plus rond"); await m.attendreFin(id)
        x = m.projet(id)!.taches[0]
        XCTAssertEqual(x.essais, 3); XCTAssertTrue(x.fichier!.hasSuffix("-v3.png")); XCTAssertEqual(ia.journal.filter { $0 == "tri" }.count, 1)
        m.passerEn3D(x.id, id); await m.attendreFin(id)
        XCTAssertEqual(ia.journal.last, "3d"); XCTAssertEqual(m.projet(id)!.taches[0].etat, .finie)
    }
    func testUneSeuleDiscussionGeminiParProjet() async {
        plan(t("A", "gemini", "image"), t("B", "gemini", "texte")); await lancer()
        let u = "https://gemini.google.com/app/abc"
        XCTAssertEqual(ia.discussions, [nil, u, u]); XCTAssertEqual(m.projet(id)!.gemini, u)
    }
    func testImageLimitee() async {
        ia.avis = [#"{"ok":false,"remarque":"non"}"#]; plan(t("X", "gemini", "image")); await lancer()
        XCTAssertEqual(ia.journal.filter { $0 == "image" }.count, 2); XCTAssertEqual(m.projet(id)!.taches[0].etat, .aValider)
    }
    func testPlafond() async {
        m.reglages.appelsMax = 4; plan(t("A", "mistral", "texte"), t("B", "mistral", "texte")); await lancer()
        XCTAssertTrue(m.projet(id)!.messages.last!.texte.contains("Plafond")); XCTAssertFalse(m.projet(id)!.taches.contains { $0.etat == .aFaire || $0.etat == .enCours })
    }
    func testArret() async {
        ia.lent = true; try! m.envoyer("go", id); try? await Task.sleep(for: .milliseconds(100)); let d = Date()
        m.arreter(id); await m.attendreFin(id)
        XCTAssertLessThan(Date().timeIntervalSince(d), 2); XCTAssertEqual(m.projet(id)!.messages.last!.texte, "Travail arrêté.")
    }
    func testMessagePendantLeTravail() async {
        ia.genre = "discussion"; try! m.envoyer("un", id); try! m.envoyer("deux", id); await m.attendreFin(id)
        XCTAssertGreaterThanOrEqual(ia.journal.count, 1); XCTAssertTrue(m.enMarche.isEmpty)
        if case .agent = m.projet(id)!.messages.last!.auteur {} else { XCTFail("dernier message sans réponse") }
    }
    func testPauseBloque() async {
        ia.genre = "discussion"; try! m.envoyer("un", id); m.pause(id); try? await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(ia.journal, []); m.pause(id); await m.attendreFin(id); XCTAssertEqual(ia.journal, ["tri"])
    }
    func equipe(_ l: Membre...) { m.equipes = [Equipe(nom: "Test", membres: l)] }
    func membre(_ n: String, _ ia: IA, _ t: Set<Talent>) -> Membre { Membre(nom: n, role: "rôle de \(n)", ia: ia, modele: "m", teinte: .bleu, talents: t) }

    func testEquipeSurMesure() async {
        equipe(membre("Zoé", .ollama, [.texte]), membre("Max", .service, [.fichiers]), membre("Léa", .claude, [.avis, .relecture]))
        plan(t("Coder", "zoe", "fichiers"), t("Écrire", "ZOÉ", "texte"), t("Dessiner", "Max", "image")); await lancer()
        XCTAssertEqual(ia.journal.prefix(3), ["tri", "Léa", "plan"], "Léa donne son avis, le chef est Zoé")
        XCTAssertEqual(ia.demandes[0].membre.nom, "Zoé")
        XCTAssertEqual(m.projet(id)!.taches.map(\.responsable.nom), ["Max", "Zoé"], "l'image est laissée de côté")
        XCTAssertTrue(m.projet(id)!.messages.contains { $0.texte.contains("personne dans l'équipe ne sait créer d'image") })
        XCTAssertEqual(ia.journal.filter { $0 == "avis:Léa" }.count, 2)
        XCTAssertTrue(ia.demandes[0].systeme.contains("rôle de Max") && ia.demandes[0].systeme.contains("Tu es Zoé, chef"))
        let plan = ia.demandes.first { $0.schema?.contains("taches") == true }!.schema!
        XCTAssertFalse(plan.contains("image3d")); XCTAssertTrue(plan.contains("Léa"))
    }
    func testFichiersDUneAutreIARestentDansLeDossier() async {
        equipe(membre("Max", .service, [.fichiers]), membre("Léa", .ollama, [.relecture]))
        plan(t("Coder", "Max", "fichiers")); await lancer()
        XCTAssertEqual(m.fichiers(id), ["src/a.js"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp.appendingPathComponent("p/dehors.txt").path))
        XCTAssertTrue(m.projet(id)!.taches[0].resultat.contains("Refusés"))
        XCTAssertTrue(ia.demandes.first { $0.schema?.contains("remarque") == true }!.prompt.contains("--- src/a.js"), "le relecteur voit le code")
    }
    func testEquipeDUnSeul() async {
        equipe(membre("Solo", .claude, [.texte])); plan(t("A", "Solo", "texte")); await lancer()
        XCTAssertEqual(ia.journal, ["tri", "plan", "Solo", "bilan"]); XCTAssertTrue(m.projet(id)!.taches[0].resultat.contains("Sans relecture"))
    }
    func testChangerEtSupprimerUneEquipe() async throws {
        let autre = Equipe.developpement(); m.equipes.append(autre); m.changerEquipe(autre.id, id)
        XCTAssertEqual(m.equipe(id).nom, "Développement"); XCTAssertEqual(Moteur(ia: ia, stock: m.stock).equipe(id).id, autre.id)
        m.equipes.removeLast(); XCTAssertEqual(m.equipe(id).nom, "Polyvalente")
    }
    func fichier(_ nom: String, _ c: String = "bonjour") -> URL {
        let d = tmp.appendingPathComponent("bureau"); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let u = d.appendingPathComponent(nom); try? Data(c.utf8).write(to: u); return u
    }
    func testToutLeMondeRecoitLesFichiers() async throws {
        plan(t("A", "mistral", "texte"), t("B", "claude", "fichiers"), t("C", "gemini", "image"))
        try m.envoyer("Lis ça", id, fichiers: [fichier("notes.txt")]); await m.attendreFin(id)
        XCTAssertEqual(m.projet(id)!.messages[0].fichiers, ["recus/notes.txt"])
        for d in ia.demandes where d.schema?.contains(#""required":["message"]"#) != true && d.image == nil { XCTAssertEqual(d.pieces.map(\.lastPathComponent), ["notes.txt"], d.membre.nom) }
        XCTAssertEqual(ia.piecesImage, [[]], "Gemini l'a déjà reçu dans la même discussion")
        XCTAssertTrue(ia.demandes[0].prompt.contains("recus/notes.txt"))
        XCTAssertFalse(m.contenus(id).contains("notes.txt"), "pas de doublon")
        ia.genre = "discussion"; try m.envoyer("Et ça", id, fichiers: [fichier("notes.txt", "autre")]); await m.attendreFin(id)
        XCTAssertEqual(ia.demandes.last!.pieces.map(\.lastPathComponent), ["notes.txt", "notes-2.txt"])
        XCTAssertEqual(m.pieces(id, pour: m.equipe(id).membres[2]).map(\.lastPathComponent), ["notes-2.txt"], "Gemini ne reçoit que le nouveau")
    }
    func testRenommer() {
        let d = m.projet(id)!.dossier
        m.renommer(id, "  Café\nLune "); XCTAssertEqual(m.projet(id)!.nom, "Café Lune"); XCTAssertEqual(m.projet(id)!.dossier, d)
        m.renommer(id, "   "); XCTAssertEqual(m.projet(id)!.nom, "Café Lune"); XCTAssertEqual(m.stock.charger()[0].nom, "Café Lune")
    }
    func testIAChoisieDansUnSalon() async throws {
        let autre = try m.creer("Autre"), avant = m.equipes
        var x = m.equipe(id).membres[3]; let vieux = x
        x.ia = .claude; x.modele = "haiku"; x.accorder(depuis: vieux); m.regler(x, id)
        XCTAssertEqual(m.equipe(id).membres[3].nom, "Claude 2"); XCTAssertFalse(m.equipe(id).membres[3].role.contains("privées"))
        XCTAssertEqual(m.equipes, avant); XCTAssertEqual(m.equipe(autre).membres[3].ia, .ollama)
        m.reposer(m.equipe(id).membres[2].id, true, id)
        ia.plan = #"{"message":"ok","taches":[]}"#; await lancer()
        XCTAssertFalse(ia.journal.contains("gemini"), "au repos, il ne donne pas son avis")
        XCTAssertEqual(m.equipeComplete(id).membres.count, 4)
        XCTAssertEqual(m.stock.charger().first { $0.id == id }?.surMesure, m.projet(id)!.surMesure)
        m.revenirEquipe(id); XCTAssertEqual(m.equipe(id), avant[0])
    }
    func testIlResteToujoursQuelquUn() {
        for x in m.equipeComplete(id).membres { m.reposer(x.id, true, id) }
        XCTAssertEqual(m.equipe(id).membres.count, 1); XCTAssertNotNil(m.equipe(id).chef)
        m.retirer(m.equipe(id).membres[0].id, id); XCTAssertEqual(m.equipe(id).membres.count, 1)
        XCTAssertNotNil(m.inviter(Membre(nom: "Claude", role: "", ia: .claude, teinte: .gris, talents: [.texte]), id)); XCTAssertEqual(m.equipe(id).membres.last!.nom, "Claude 2")
    }
    func testInterrompre() async throws {
        ia.lent = true; try m.envoyer("go", id); try await Task.sleep(for: .milliseconds(200))
        let e = m.equipeComplete(id); m.retirer(e.membres[1].id, id); XCTAssertEqual(m.equipeComplete(id), e, "pas de changement pendant le travail")
        let t = Date(); m.arreter(id); await m.attendreFin(id)
        XCTAssertLessThan(Date().timeIntervalSince(t), 2); XCTAssertTrue(m.enMarche.isEmpty); XCTAssertEqual(m.projet(id)!.messages.last!.texte, "Travail arrêté.")
        ia.lent = false; ia.genre = "discussion"; await lancer(); XCTAssertEqual(m.projet(id)!.messages.last!.texte, "idée")
    }
    func testModeRapide() async {
        ia.genre = "rapide"; plan(t("A", "mistral", "texte")); await lancer()
        XCTAssertEqual(ia.journal, ["tri", "plan", "Mistral", "avis:Claude"], "ni débat ni bilan"); XCTAssertEqual(prevenus.count, 1)
        ia.journal = []; plan(t("B", "mistral", "texte"), t("C", "mistral", "texte")); await lancer()
        XCTAssertEqual(ia.journal.last, "bilan", "plusieurs tâches : bilan quand même")
        ia.demandes = []; m.reglages.modeRapide = false; ia.genre = "projet"; ia.journal = []; await lancer()
        XCTAssertFalse(ia.demandes[0].schema!.contains("rapide")); XCTAssertTrue(ia.journal.contains("gemini"))
    }
    func testModeRapideEchecAvecBilan() async {
        ia.genre = "rapide"; ia.geminiEnPanne = true; plan(t("A", "gemini", "texte")); await lancer()
        XCTAssertEqual(ia.journal.last, "bilan", "un échec doit être expliqué")
    }
    func testFondTransparent() async throws {
        ia.dessin = Dessins.rond(); plan(t("Potion", "gemini", "image")); await lancer("une potion, fond transparent")
        var x = m.projet(id)!.taches[0]
        XCTAssertTrue(x.fichier!.hasSuffix("-v1-transparent.png")); XCTAssertEqual(x.etat, .aValider)
        XCTAssertTrue(FileManager.default.fileExists(atPath: x.fichier!.replacingOccurrences(of: "-transparent", with: "")), "l'original reste")
        XCTAssertTrue(ia.prompts[0].contains("couleur unie"))
        await lancer("une potion, fond blanc"); x = m.projet(id)!.taches[1]
        XCTAssertFalse(Detourage.estTransparente(x.fichier!)); XCTAssertFalse(ia.prompts[1].contains("couleur unie"))
        m.rendreTransparente(x.id, id); await m.attendreFin(id); XCTAssertTrue(Detourage.estTransparente(m.projet(id)!.taches[1].fichier!))
    }
    func testFondImpossibleGardeLImage() async {
        plan(t("Potion", "gemini", "image")); await lancer("une potion sans fond")
        let x = m.projet(id)!.taches[0]; XCTAssertEqual(x.etat, .aValider); XCTAssertFalse(Detourage.estTransparente(x.fichier!))
        XCTAssertTrue(m.projet(id)!.messages.contains { $0.texte.contains("n'a pas pu être retiré") })
    }
    func testMention() async throws {
        await lancer("@mistral résume ça, écris à a@claude.fr"); XCTAssertEqual(ia.journal, ["Mistral"], "lui seul, et l'adresse e-mail n'appelle personne")
        ia.journal = []; await lancer("@Directeur artistique, @claude ?"); XCTAssertEqual(ia.journal, ["Directeur artistique", "direct:Claude"])
        ia.journal = []; ia.geste = #"{"message":"ok","action":"image","titre":"Épée","consigne":"une épée"}"#
        await lancer("@Gemini fais une épée"); XCTAssertEqual(ia.journal, ["direct:Gemini", "image"]); XCTAssertEqual(m.projet(id)!.taches[0].etat, .aValider); XCTAssertEqual(prevenus.last, "Image à valider")
        m.reposer(m.equipe(id).membres[3].id, true, id); ia.journal = []; await lancer("@Mistral ?"); XCTAssertEqual(ia.journal, []); XCTAssertTrue(m.projet(id)!.messages.last!.texte.contains("repos"))
        XCTAssertTrue(Moteur.mentions("@Claudette @inconnu", m.equipe(id)).isEmpty)
    }
    func testMemoire() async throws {
        ia.genre = "discussion"; ia.retenir = #"["Toujours en français","toujours en francais"]"#; await lancer()
        XCTAssertEqual(m.souvenirs.map(\.texte), ["Toujours en français"]); XCTAssertEqual(m.stock.souvenirs(), m.souvenirs)
        ia.retenir = "[]"; let autre = try m.creer("Autre"); try m.envoyer("go", autre); await m.attendreFin(autre)
        XCTAssertTrue(ia.demandes.last!.systeme.contains("Toujours en français")); XCTAssertEqual(prevenus.last, "Claude t'a répondu")
        m.souvenirs = []; await lancer(); XCTAssertFalse(ia.demandes.last!.systeme.contains("Toujours en français"))
        XCTAssertLessThan(Moteur.memoire((0..<100).map { Souvenir("\($0)" + String(repeating: "x", count: 290)) }).count, 4200)
    }
    /// Une équipe dont le chef rend des fichiers par l'app.
    func preparerCode(_ codes: [Int32]) {
        m.reglages.proposerTests = true
        var e = Equipe.locale(ollama: ["ministral-3:14b"])!; e.membres[1].talents = [.relecture]; m.equipes = [e]
        ia.plan = #"{"message":"ok","taches":[{"titre":"Coder","consigne":"c","responsable":"Chef","genre":"fichiers"}]}"#
        let l = Suite(codes); m.lanceur = { _, _ in Essai(code: l.suivant(), sortie: "boum") }
    }
    func attendreAccord() async throws { for _ in 0..<200 where m.accords.isEmpty { try await Task.sleep(for: .milliseconds(10)) }; XCTAssertEqual(m.accords.count, 1) }
    func testCodeCorrigeApresEchec() async throws {
        preparerCode([1, 0]); try m.envoyer("go", id); try await attendreAccord()
        XCTAssertEqual(m.accords[0].commande, "node src/a.js"); XCTAssertEqual(prevenus, ["Ton accord est demandé"]); XCTAssertFalse(m.projet(id)!.messages.contains { $0.texte.hasPrefix("Test «") }, "rien n'est lancé sans accord")
        m.repondre(m.accords[0].id, true); await m.attendreFin(id)
        XCTAssertEqual(ia.journal.filter { $0 == "fichiers:Chef" }.count, 2); XCTAssertTrue(m.projet(id)!.taches[0].resultat.contains("réussi")); XCTAssertEqual(m.projet(id)!.taches[0].etat, .finie)
        XCTAssertEqual(m.projet(id)!.messages.first { $0.livres != nil }?.livres, ["src/a.js"]); XCTAssertEqual(prevenus.last, "L'équipe a fini")
    }
    func testAccordRefuseToujoursEtInterrompu() async throws {
        preparerCode([0]); try m.envoyer("go", id); try await attendreAccord(); m.repondre(m.accords[0].id, false); await m.attendreFin(id)
        XCTAssertTrue(m.projet(id)!.taches[0].resultat.contains("Non testé")); XCTAssertNil(m.projet(id)!.taches[0].test)
        try m.envoyer("go", id); try await attendreAccord(); m.arreter(id); await m.attendreFin(id); XCTAssertTrue(m.accords.isEmpty); XCTAssertEqual(m.projet(id)!.messages.last!.texte, "Travail arrêté.")
        ia.fichiers = #"[{"chemin":"b.js","contenu":"1"}]"#; try m.envoyer("go", id); try await attendreAccord(); m.repondre(m.accords[0].id, true, toujours: true); await m.attendreFin(id)
        ia.fichiers = #"[{"chemin":"c.js","contenu":"1"}]"#; await lancer(); XCTAssertEqual(m.projet(id)!.taches.last!.test, "node src/a.js", "plus de question")
        ia.fichiers = #"[{"chemin":"index.html","contenu":"1"}]"#; ia.journal = []; await lancer(); XCTAssertFalse(ia.journal.contains("commande"), "rien à lancer")
    }
    func testFichierRefuseNEnvoieRien() {
        XCTAssertThrowsError(try m.envoyer("go", id, fichiers: [fichier("a.txt"), tmp]))
        XCTAssertThrowsError(try m.envoyer("go", id, fichiers: [tmp.appendingPathComponent("absent.txt")]))
        XCTAssertTrue(m.projet(id)!.messages.isEmpty); XCTAssertTrue(m.fichiers(id).isEmpty); XCTAssertTrue(m.enMarche.isEmpty)
    }
    func testFichierIllisibleSignale() async throws {
        ia.genre = "discussion"; try m.envoyer("", id, fichiers: [fichier("x.zip", "PK\0\0")]); await m.attendreFin(id)
        XCTAssertTrue(m.projet(id)!.messages[1].texte.contains("x.zip"))
    }
    func testRechargement() async {
        plan(t("A", "mistral", "texte")); await lancer()
        XCTAssertEqual(Moteur(ia: ia, stock: m.stock).projets, m.projets)
        XCTAssertEqual(URL(fileURLWithPath: m.projet(id)!.dossier).lastPathComponent, "ete-a-paris")
        let deux = try! m.creer("Été à Paris"); XCTAssertTrue(m.projet(deux)!.dossier.hasSuffix("-2"))
    }
}

@MainActor
final class RecrutementTests: XCTestCase {
    var ia: FausseIA!, m: Moteur!, id: UUID!, tmp: URL!, telecharges: [String] = []
    let claude = Trouvee(.claude, titre: "Claude"), local = Trouvee(.ollama, "ministral-3:14b", titre: "m")
    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ia = FausseIA(); m = Moteur(ia: ia, stock: Stockage(racine: tmp.appendingPathComponent("a"), projets: tmp.appendingPathComponent("p")))
        m.equipes = [Equipe(nom: "T", membres: [Membre(nom: "Chef", role: "r", ia: .claude, modele: "sonnet", teinte: .bleu, talents: [.texte])])]
        m.reglages.proposerTests = false; m.disponibles = [claude, local]
        m.tailleModele = { $0 == "phi4:14b" ? 9 : $0 == "geant:1b" ? 5000 : nil }
        m.telechargeur = { [unowned self] n, f in f(0.5); await MainActor.run { telecharges.append(n) } }
        id = try m.creer("Jeu")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: tmp) }
    func plan(_ ia: String, _ nom: String = "Équilibreur") -> String { #"{"message":"ok","taches":[{"titre":"A","consigne":"c","responsable":"\#(nom)","genre":"texte"}],"recrues":[{"nom":"\#(nom)","role":"Tu équilibres.","ia":"\#(ia)","talents":["texte","avis"],"raison":"personne ne sait"}]}"# }
    func proposer() async throws -> Candidat {
        try m.envoyer("go", id)
        for _ in 0..<200 where m.candidats.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        return try XCTUnwrap(m.candidats.first)
    }
    func testRienSansAccordPuisRecrute() async throws {
        ia.plan = plan("claude:haiku"); let c = try await proposer()
        XCTAssertEqual(m.equipeComplete(id).membres.count, 1); XCTAssertFalse(ia.journal.contains("Équilibreur"))
        m.decider(c.id, .salon, c.membre); await m.attendreFin(id)
        XCTAssertEqual(m.equipeComplete(id).membres.map(\.nom), ["Chef", "Équilibreur"]); XCTAssertEqual(m.equipes[0].membres.count, 1, "seulement dans ce salon")
        XCTAssertEqual(m.projet(id)!.taches[0].responsable.nom, "Équilibreur"); XCTAssertEqual(m.equipeComplete(id).membres[1].modele, "haiku"); XCTAssertEqual(telecharges, [])
    }
    func testRefus() async throws {
        ia.plan = plan("claude:haiku"); let c = try await proposer(); m.decider(c.id, .refuser, c.membre); await m.attendreFin(id)
        XCTAssertEqual(m.equipeComplete(id).membres.count, 1); XCTAssertEqual(m.projet(id)!.taches[0].responsable.nom, "Chef"); XCTAssertEqual(m.projet(id)!.taches[0].etat, .finie)
    }
    func testDansLEquipeEtIAChoisieParLePatron() async throws {
        ia.plan = plan("claude:haiku"); let c = try await proposer(); var x = c.membre; x.modele = "opus"
        m.decider(c.id, .equipe, x); await m.attendreFin(id)
        XCTAssertEqual(m.equipes[0].membres.last?.nom, "Équilibreur"); XCTAssertEqual(m.equipes[0].membres.last?.modele, "opus")
    }
    func testInstallationSeulementApresAccord() async throws {
        ia.plan = plan("ollama:phi4:14b"); let c = try await proposer()
        XCTAssertEqual(c.installer, "phi4:14b"); XCTAssertEqual(c.go, 9); XCTAssertEqual(telecharges, [])
        m.decider(c.id, .salon, c.membre); await m.attendreFin(id)
        XCTAssertEqual(telecharges, ["phi4:14b"]); XCTAssertEqual(m.equipeComplete(id).membres[1].modele, "phi4:14b"); XCTAssertTrue(m.installations.isEmpty)
    }
    func testModeleInconnuOuTropLourd() async throws {
        for n in ["ollama:inconnu:1b", "ollama:geant:1b", "ollama:../../x"] {
            ia.plan = plan(n); let c = try await proposer(); XCTAssertNil(c.installer, n); XCTAssertEqual(c.membre.ia, .claude, n)
            m.decider(c.id, .refuser, c.membre); await m.attendreFin(id)
        }
        XCTAssertEqual(telecharges, [])
    }
    func testInstallationRatee() async throws {
        m.telechargeur = { _, _ in throw Erreur.appel("coupé") }
        ia.plan = plan("ollama:phi4:14b"); let c = try await proposer(); m.decider(c.id, .salon, c.membre); await m.attendreFin(id)
        XCTAssertEqual(m.equipeComplete(id).membres[1].ia, .claude); XCTAssertEqual(m.projet(id)!.taches[0].etat, .finie)
    }
    func testInterrompreFermeLaProposition() async throws {
        ia.plan = plan("claude:haiku"); _ = try await proposer(); m.arreter(id); await m.attendreFin(id)
        XCTAssertTrue(m.candidats.isEmpty); XCTAssertEqual(m.equipeComplete(id).membres.count, 1)
    }
    func testDesactive() async throws {
        m.reglages.recrutement = false; ia.plan = plan("claude:haiku"); try m.envoyer("go", id); await m.attendreFin(id)
        XCTAssertTrue(m.candidats.isEmpty); XCTAssertEqual(m.equipeComplete(id).membres.count, 1)
        XCTAssertFalse(ia.demandes.contains { $0.schema?.contains("recrues") == true })
    }
    func testRoleEcritPuisGarde() async throws {
        ia.fiche = #"{"nom":"Testeur de combats","role":"Tu joues.","ia":"ollama:phi4:14b","talents":["texte","images","vol"],"symbole":"faux"}"#
        let r = try await m.redigerRole("équilibre mes combats")
        XCTAssertEqual(r.membre.nom, "Testeur de combats"); XCTAssertEqual(r.installer, "phi4:14b"); XCTAssertEqual(r.membre.talents, [.texte]); XCTAssertNil(r.membre.symbole)
        m.garderRole(r.membre); var v = r.membre; v.role = "v2"; m.garderRole(v)
        XCTAssertEqual(m.stock.roles().map(\.role), ["v2"], "même nom : mis à jour")
    }
    func testGitHubLuParLApp() async throws {
        let lus = Boite(); m.lecteurGitHub = { c in lus.ajouter(c); return "3 issues ouvertes" }
        ia.genre = "discussion"; ia.lectures = [#"["repos/a/b/issues?state=open"]"#, "[]"]
        try m.envoyer("combien d'issues sur mon dépôt ?", id); await m.attendreFin(id); XCTAssertEqual(lus.l, [], "pas d'accès sans connexion")
        m.equipes[0].membres[0].connexions = [.github]
        try m.envoyer("combien d'issues sur mon dépôt ?", id); await m.attendreFin(id)
        XCTAssertEqual(lus.l, ["repos/a/b/issues?state=open"]); XCTAssertTrue(ia.demandes.last!.prompt.contains("3 issues ouvertes"))
        let n = ia.journal.filter { $0 == "github" }.count; try m.envoyer("bonjour", id); await m.attendreFin(id); XCTAssertEqual(ia.journal.filter { $0 == "github" }.count, n)
    }
}
final class Boite: @unchecked Sendable { private let v = NSLock(); private(set) var l: [String] = []; func ajouter(_ s: String) { v.withLock { l.append(s) } } }

final class ConnexionTests: XCTestCase {
    func testGitHubSeulementEnLecture() {
        for c in ["user/repos?sort=updated&per_page=30", "/repos/a/b", "repos/a/b.c/contents/src/x.swift", "repos/a/b/issues?state=open", "search/issues?q=repo:a/b+is:open", "repos/a/b/issues/3/comments"] { XCTAssertNotNil(GitHub.valide(c), c) }
        for c in ["user", "user/keys", "--method DELETE", "repos/a/b -X DELETE", "repos/a/b/actions/secrets", "repos/a/b/hooks", "repos/a/b/../../../user", "graphql", "https://evil.com/repos/a/b", "repos/a/b\nrepos/c/d", "gists", "repos/a/b/keys", "repos/a/b/x/../hooks"] { XCTAssertNil(GitHub.valide(c), c) }
    }
    func testAllege() {
        let s = GitHub.alleger(Data(#"[{"id":1,"name":"x","html_url":"h","keys_url":"k","private":true,"owner":{"login":"moi"},"body":null}]"#.utf8))
        XCTAssertEqual(s, #"[{"html_url":"h","name":"x","private":true}]"#); XCTAssertEqual(GitHub.alleger(Data("# Titre".utf8)), "# Titre")
    }
    func testOutilsSansEcriture() {
        for o in Connexion.allCases.flatMap(\.outils) { for x in ["create", "update", "delete", "trash", "share", "copy", "send", "respond", "move"] { XCTAssertFalse(o.lowercased().contains(x), o) } }
        XCTAssertEqual(GitHub.connecteurs("claude.ai Google Drive: https://x - ✔ Connected\nclaude.ai Notion: https://x - ✔ Connected\nclaude.ai Google Calendar: https://x - ! Needs authentication\nplugin:x:google calendar: x - ✔ Connected"), [.drive, .notion])
        var x = Membre(nom: "a", role: "", ia: .ollama, teinte: .bleu, talents: []); x.connexions = [.github, .drive]; XCTAssertEqual(x.acces, [.github])
    }
    func testObstacles() {
        XCTAssertNotNil(Ollama.obstacle(40, maximum: 30, libre: 500)); XCTAssertNotNil(Ollama.obstacle(9, maximum: 30, libre: 12)); XCTAssertNil(Ollama.obstacle(9, maximum: 30, libre: 100))
        for n in ["phi4:14b", "qwen2.5-coder:7b", "llama3"] { XCTAssertTrue(Ollama.valide(n)) }; for n in ["", "a/b", "../x", "x y", "http://x", "a:b:c"] { XCTAssertFalse(Ollama.valide(n), n) }
    }
}

@MainActor
final class ProjetExistantTests: XCTestCase {
    var ia: FausseIA!, m: Moteur!, tmp: URL!, vrai: URL!, id: UUID!
    let f = FileManager.default
    override func setUp() async throws {
        tmp = f.temporaryDirectory.appendingPathComponent(UUID().uuidString); vrai = tmp.appendingPathComponent("Mon jeu")
        for (c, s) in ["src/a.js": "ancien", "lisez.md": "salut", ".env": "SECRET=1", ".git/config": "x", "cle.pem": "PRIVE", "node_modules/x/i.js": "x"] { try ecrire(c, s) }
        try f.setAttributes([.posixPermissions: 0o755], ofItemAtPath: vrai.path + "/src/a.js")
        ia = FausseIA(); ia.fichiers = #"[{"chemin":"src/a.js","contenu":"neuf"},{"chemin":"src/b.js","contenu":"b"}]"#
        m = Moteur(ia: ia, stock: Stockage(racine: tmp.appendingPathComponent("a"), projets: tmp.appendingPathComponent("p")))
        m.reglages.proposerTests = false
        m.equipes = [Equipe(nom: "T", membres: [Membre(nom: "Max", role: "r", ia: .service, modele: "m", teinte: .bleu, talents: [.fichiers])])]
        ia.plan = #"{"message":"ok","taches":[{"titre":"Coder","consigne":"change a.js","responsable":"Max","genre":"fichiers"}]}"#
        id = try await m.creerDepuis(vrai, "Mon jeu")
    }
    override func tearDown() async throws { try? f.removeItem(at: tmp) }
    func ecrire(_ c: String, _ s: String) throws { let u = vrai.appendingPathComponent(c); try f.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try s.write(to: u, atomically: true, encoding: .utf8) }
    func lire(_ c: String) -> String? { try? String(contentsOf: vrai.appendingPathComponent(c), encoding: .utf8) }
    func copie(_ c: String) -> String { m.projet(id)!.dossier + "/" + c }
    func lancer() async throws { try m.envoyer("améliore a.js", id); await m.attendreFin(id) }

    func testRienDeSecretDansLaCopie() {
        XCTAssertEqual(m.fichiers(id), ["lisez.md", "src/a.js"])
        for c in [".env", ".git", "cle.pem", "node_modules"] { XCTAssertFalse(f.fileExists(atPath: copie(c)), c) }
    }
    func testAppliquerPuisAnnuler() async throws {
        try await lancer()
        XCTAssertEqual(lire("src/a.js"), "ancien", "rien ne bouge sans accord"); XCTAssertNil(lire("src/b.js"))
        XCTAssertEqual(m.changements[id]!.filter(\.propose).map(\.chemin), ["src/a.js", "src/b.js"])
        XCTAssertTrue(ia.demandes.contains { $0.schema?.contains("contenu") == true && $0.prompt.contains("--- src/a.js\nancien") && !$0.prompt.contains("--- lisez.md") })
        m.appliquer(["src/a.js", "src/b.js"], id); await m.attendreFin(id)
        XCTAssertEqual(lire("src/a.js"), "neuf"); XCTAssertEqual(lire("src/b.js"), "b"); XCTAssertEqual(m.changements[id], [])
        XCTAssertEqual(try f.attributesOfItem(atPath: vrai.path + "/src/a.js")[.posixPermissions] as? Int, 0o755)
        XCTAssertEqual(lire(".env"), "SECRET=1")
        m.annulerApplication(id); await m.attendreFin(id)
        XCTAssertEqual(lire("src/a.js"), "ancien"); XCTAssertNil(lire("src/b.js"))
        XCTAssertEqual(m.changements[id]!.map(\.chemin), ["src/a.js", "src/b.js"], "le travail reste proposé"); XCTAssertEqual(m.projet(id)!.applications, [])
    }
    func testDeplacerEtSupprimer() async throws {
        ia.fichiers = "[]"; ia.rangement = #","deplacer":[{"de":"src/a.js","vers":"code/a.js"},{"de":"lisez.md","vers":"../dehors.md"}],"supprimer":["lisez.md","../../x",".env"]"#
        try await lancer()
        XCTAssertEqual(lire("src/a.js"), "ancien"); XCTAssertEqual(lire("lisez.md"), "salut", "rien ne bouge sans accord")
        let l = m.changements[id]!
        XCTAssertEqual(l.filter(\.suppression).map(\.chemin), ["lisez.md", "src/a.js"]); XCTAssertEqual(l.filter(\.propose).map(\.chemin), ["code/a.js"], "une suppression n'est jamais cochée d'avance")
        m.appliquer(l.map(\.chemin), id); await m.attendreFin(id)
        XCTAssertNil(lire("src/a.js")); XCTAssertNil(lire("lisez.md")); XCTAssertEqual(lire("code/a.js"), "ancien"); XCTAssertEqual(lire(".env"), "SECRET=1"); XCTAssertEqual(m.changements[id], [])
        m.annulerApplication(id); await m.attendreFin(id)
        XCTAssertEqual(lire("src/a.js"), "ancien"); XCTAssertEqual(lire("lisez.md"), "salut"); XCTAssertNil(lire("code/a.js"))
        m.rejeter(m.changements[id]!.map(\.chemin), id); await m.attendreFin(id)
        XCTAssertEqual(m.changements[id], []); XCTAssertEqual(m.fichiers(id), ["lisez.md", "src/a.js"], "la copie redevient comme l'original")
    }
    func testAnnulerRespecteLesRetouches() async throws {
        try await lancer(); m.appliquer(["src/a.js", "src/b.js"], id); await m.attendreFin(id)
        try ecrire("src/a.js", "retouché à la main"); m.annulerApplication(id); await m.attendreFin(id)
        XCTAssertEqual(lire("src/a.js"), "retouché à la main"); XCTAssertNil(lire("src/b.js"))
        XCTAssertTrue(m.projet(id)!.messages.last!.texte.contains("Laissés tels quels"))
    }
    func testConflitEtSynchronisation() async throws {
        try await lancer()
        try ecrire("src/a.js", "changé par le patron"); try ecrire("lisez.md", "v2"); try ecrire("neuf.txt", "n")
        await m.actualiserChangements(id)
        let c = m.changements[id]!.first { $0.chemin == "src/a.js" }!
        XCTAssertTrue(c.conflit); XCTAssertFalse(c.propose)
        ia.genre = "discussion"; try m.envoyer("ça va ?", id); await m.attendreFin(id)
        XCTAssertEqual(try String(contentsOfFile: copie("lisez.md"), encoding: .utf8), "v2"); XCTAssertTrue(f.fileExists(atPath: copie("neuf.txt")))
        XCTAssertEqual(try String(contentsOfFile: copie("src/a.js"), encoding: .utf8), "neuf", "le travail de l'équipe est gardé")
        try f.removeItem(at: vrai.appendingPathComponent("lisez.md")); try m.envoyer("et là ?", id); await m.attendreFin(id)
        XCTAssertFalse(f.fileExists(atPath: copie("lisez.md"))); XCTAssertEqual(m.changements[id]!.map(\.chemin), ["src/a.js", "src/b.js"])
    }
    func testEcarter() async throws {
        try await lancer(); m.rejeter(["src/a.js", "src/b.js"], id); await m.attendreFin(id)
        XCTAssertEqual(m.changements[id], []); XCTAssertEqual(lire("src/a.js"), "ancien"); XCTAssertEqual(try String(contentsOfFile: copie("src/a.js"), encoding: .utf8), "ancien")
    }
    func testToutOuRien() async throws {
        try await lancer()
        try f.setAttributes([.posixPermissions: 0o555], ofItemAtPath: vrai.path + "/src")
        defer { try? f.setAttributes([.posixPermissions: 0o755], ofItemAtPath: vrai.path + "/src") }
        try "x".write(toFile: copie("lisez.md"), atomically: true, encoding: .utf8)
        m.appliquer(["lisez.md", "src/a.js"], id); await m.attendreFin(id)
        XCTAssertEqual(lire("lisez.md"), "salut"); XCTAssertEqual(lire("src/a.js"), "ancien"); XCTAssertNil(m.projet(id)!.applications)
        XCTAssertTrue(m.projet(id)!.messages.last!.texte.contains("Rien n'a été changé"))
    }
    func testLienQuiSort() async throws {
        try await lancer(); let dehors = tmp.appendingPathComponent("dehors"); try f.createDirectory(at: dehors, withIntermediateDirectories: true)
        try f.removeItem(at: vrai.appendingPathComponent("src")); try f.createSymbolicLink(at: vrai.appendingPathComponent("src"), withDestinationURL: dehors)
        m.appliquer(["src/b.js"], id); await m.attendreFin(id)
        XCTAssertEqual(try f.contentsOfDirectory(atPath: dehors.path), [])
    }
    func testDossiersRefuses() {
        let m = f.homeDirectoryForCurrentUser
        for u in [URL(fileURLWithPath: "/"), m, m.deletingLastPathComponent(), m.appendingPathComponent("Library"), tmp!, tmp.appendingPathComponent("p")] { XCTAssertThrowsError(try Copie.verifier(u, interdits: [tmp.appendingPathComponent("p")]), u.path) }
        XCTAssertNoThrow(try Copie.verifier(vrai, interdits: [tmp.appendingPathComponent("p")]))
    }
    func testDifferences() {
        let l = Differences.lignes((1...20).map(String.init).joined(separator: "\n"), (1...20).map { $0 == 10 ? "dix" : String($0) }.joined(separator: "\n"))!
        XCTAssertEqual(l.filter { $0.sorte == .plus }.map(\.texte), ["dix"]); XCTAssertEqual(l.filter { $0.sorte == .moins }.map(\.texte), ["10"])
        XCTAssertEqual(l.filter { $0.sorte == .pareil }.count, 6); XCTAssertEqual(l.filter { $0.sorte == .saut }.count, 2)
        XCTAssertEqual(Differences.lignes("a", "a"), []); XCTAssertEqual(Differences.lignes("", "a\nb")!.count, 2)
    }
}

@MainActor
final class SerieEtRepriseTests: XCTestCase {
    var ia: FausseIA!, m: Moteur!, id: UUID!, tmp: URL!
    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ia = FausseIA(); m = neuf(); m.reglages.proposerTests = false
        m.equipes = [Equipe(nom: "T", membres: [Membre(nom: "Léa", role: "r", ia: .claude, modele: "m", teinte: .bleu, talents: [.texte, .direction]), Membre(nom: "Anti", role: "r", ia: .antigravity, modele: "m", teinte: .vert, talents: [.images])])]
        let c = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: 40, height: 40)); c.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 10, y: 10, width: 20, height: 20))
        ia.dessin = NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])
        id = try m.creer("Icônes")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: tmp) }
    func neuf() -> Moteur { Moteur(ia: ia, stock: Stockage(racine: tmp.appendingPathComponent("a"), projets: tmp.appendingPathComponent("p"))) }
    let serie = #"{"message":"ok","taches":[{"titre":"Reliques","consigne":"style doré","responsable":"Anti","genre":"serie","elements":["une coupe","une lame","un anneau"]}]}"#
    var taches: [Tache] { m.projet(id)!.taches }

    func testSerieAttendLeModele() async throws {
        ia.genre = "rapide"; ia.plan = serie; try m.envoyer("3 icônes", id); await m.attendreFin(id)
        XCTAssertEqual(ia.prompts.count, 1, "les autres attendent la validation"); XCTAssertEqual(m.serieEnAttente(taches[0].id, id)?.restants, ["une lame", "un anneau"])
        XCTAssertFalse(m.projet(id)!.interrompu)
        m.valider(taches[0].id, id); await m.attendreFin(id)
        XCTAssertEqual(ia.prompts.count, 3); XCTAssertEqual(taches.map(\.etat), [.finie, .aValider, .aValider])
        let ref = (taches[0].fichier! as NSString).lastPathComponent
        XCTAssertEqual(ia.piecesImage.suffix(2), [[ref], [ref]]); XCTAssertTrue(ia.prompts[1].contains("une lame") && ia.prompts[1].contains("style doré"))
        let p = m.projet(id)!.messages.last!; XCTAssertEqual(p.serie, taches[0].serie); XCTAssertNotNil(NSImage(contentsOfFile: p.image!))
        m.validerSerie(p.serie!, id); XCTAssertTrue(taches.allSatisfy { $0.etat == .finie }); XCTAssertNil(m.serieEnAttente(taches[0].id, id))
    }
    func testSerieRefaitCeQuiDetonne() async throws {
        ia.genre = "rapide"; ia.plan = serie; ia.avis = [#"{"ok":true,"remarque":"bien"}"#, #"{"remarque":"la 3 est bleue","refaire":[1,3,9]}"#]
        try m.envoyer("3 icônes", id); await m.attendreFin(id); m.valider(taches[0].id, id); await m.attendreFin(id)
        XCTAssertEqual(taches.map(\.essais), [1, 1, 2], "ni le modèle ni un numéro inventé"); XCTAssertTrue(ia.prompts.last!.contains("la 3 est bleue"))
    }
    func testSerieTransparente() async throws {
        ia.genre = "rapide"; ia.plan = serie; try m.envoyer("3 icônes fond transparent", id); await m.attendreFin(id); m.valider(taches[0].id, id); await m.attendreFin(id)
        XCTAssertTrue(taches.allSatisfy { Detourage.estTransparente($0.fichier!) }); XCTAssertFalse(ia.piecesImage.last![0].contains("transparent"), "le modèle envoyé est l'original")
    }
    func testReprendreApresFermeture() async throws {
        ia.plan = #"{"message":"ok","taches":[{"titre":"A","consigne":"c","responsable":"Léa","genre":"texte"},{"titre":"B","consigne":"c","responsable":"Léa","genre":"texte","depend":[0]}]}"#
        try m.envoyer("go", id); await m.attendreFin(id)
        // Comme si l'app avait été coupée pendant B.
        var p = m.projet(id)!; let a = p.taches[0]
        p.taches[1].etat = .enCours; p.reprise = Reprise(lot: p.taches.map(\.id)); try m.stock.enregistrer(p)
        ia.journal = []; m = neuf()
        XCTAssertTrue(m.projet(id)!.interrompu); XCTAssertEqual(taches[1].etat, .echec)
        m.reprendre(id); await m.attendreFin(id)
        XCTAssertEqual(taches.map(\.etat), [.finie, .finie]); XCTAssertEqual(taches[0], a, "ce qui était fini n'est pas refait")
        XCTAssertEqual(ia.journal, ["Léa", "avis:Anti", "bilan"]); XCTAssertNil(m.projet(id)!.reprise)
    }
    func testReprendreAvantLePlanEtAbandonner() async throws {
        ia.lent = true; ia.genre = "discussion"; try m.envoyer("go", id); try await Task.sleep(for: .milliseconds(100)); m.arreter(id); await m.attendreFin(id)
        XCTAssertTrue(m.projet(id)!.interrompu); ia.lent = false
        m.reprendre(id); await m.attendreFin(id)
        XCTAssertNil(m.projet(id)!.reprise); XCTAssertEqual(m.projet(id)!.messages.last!.texte, "idée")
        ia.lent = true; try m.envoyer("go", id); try await Task.sleep(for: .milliseconds(100)); m.arreter(id); await m.attendreFin(id); m.abandonner(id)
        XCTAssertFalse(m.projet(id)!.interrompu)
    }
    func testReprendreApresPlafond() async throws {
        m.reglages.appelsMax = 3; ia.plan = #"{"message":"ok","taches":[{"titre":"A","consigne":"c","responsable":"Léa","genre":"texte"}]}"#
        try m.envoyer("go", id); await m.attendreFin(id); XCTAssertTrue(m.projet(id)!.interrompu)
        m.reprendre(id); await m.attendreFin(id); XCTAssertEqual(taches[0].etat, .finie); XCTAssertNil(m.projet(id)!.reprise)
    }
    func testAppelCoupeParLaVeille() async throws {
        ia.genre = "discussion"; m.delaiReveil = .milliseconds(5); ia.pannes = 1; ia.enPanne = { [m] in await MainActor.run { m!.reveil() } }
        try m.envoyer("go", id); await m.attendreFin(id); XCTAssertEqual(m.projet(id)!.messages.last!.texte, "idée")
        ia.pannes = 1; ia.enPanne = {}
        try m.envoyer("go", id); await m.attendreFin(id); XCTAssertTrue(m.projet(id)!.interrompu, "sans veille, une panne n'est pas répétée")
    }
}

final class LectureTests: XCTestCase {
    let max = Membre(nom: "Max", role: "", ia: .service, modele: "gpt-5", teinte: .bleu, talents: [])

    func testCheminsDangereux() throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); defer { try? FileManager.default.removeItem(at: d) }
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: d.appendingPathComponent("lien"), withDestinationURL: URL(fileURLWithPath: "/tmp"))
        for c in ["../a", "/etc/a", "~/a", ".git/config", "a/../../b", "a/.env", "", "a//b", "lien/a", "lien"] { XCTAssertNil(Ecriture.cible(c, dans: d.path), c) }
        for c in ["index.html", "src/app.js", "été/page 1.md"] { XCTAssertNotNil(Ecriture.cible(c, dans: d.path), c) }
    }
    func testServiceSansFuiteDeCle() {
        XCTAssertNil(Service(nom: "x", adresse: "http://exemple.com/v1").url("models")); XCTAssertNil(Service(nom: "x", adresse: "").url("models"))
        XCTAssertEqual(Service(nom: "x", adresse: "https://api.mistral.ai/v1").url("models")?.absoluteString, "https://api.mistral.ai/v1/models")
        XCTAssertNotNil(Service(nom: "x", adresse: "http://127.0.0.1:1234/v1").url("models")); XCTAssertNil(Service(nom: "x", adresse: "http://localhost.evil.com/v1").url("models"))
    }
    func testReponseDeService() throws {
        let r = try VraiesIA.lireService(Data(#"{"choices":[{"message":{"content":"salut"}}],"usage":{"prompt_tokens":100,"completion_tokens":7,"prompt_tokens_details":{"cached_tokens":40}}}"#.utf8), membre: max, duree: 1)
        XCTAssertEqual(r.texte, "salut"); XCTAssertEqual(r.usages[0].entree, 60); XCTAssertEqual(r.usages[0].total, 107); XCTAssertEqual(r.usages[0].qui.logo, "openai")
        XCTAssertThrowsError(try VraiesIA.lireService(Data("{}".utf8), membre: max, duree: 1))
    }
    func testJSONEntoure() {
        XCTAssertNotNil(VraiesIA.extraireJSON("Voici :\n```json\n{\"a\":{\"b\":1}}\n```")); XCTAssertNil(VraiesIA.extraireJSON("rien")); XCTAssertNil(VraiesIA.extraireJSON("} {"))
    }
    func testNomsUniquesEtCopie() {
        let e = Equipe.polyvalente(); XCTAssertEqual(e.nomLibre("claude"), "claude 2"); XCTAssertEqual(e.nomLibre("Claude", pour: e.membres[0].id), "Claude")
        let c = e.copie(); XCTAssertNotEqual(c.id, e.id); XCTAssertEqual(c.chef?.nom, "Claude"); XCTAssertTrue(Set(c.membres.map(\.id)).isDisjoint(with: e.membres.map(\.id)))
        XCTAssertEqual(Equipe.polyvalente(ollama: ["qwen3.5", "ministral-3:14b"]).membres.last?.modele, "ministral-3:14b"); XCTAssertNil(Equipe.locale(ollama: []))
    }
    func testTextesEtLimites() throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); defer { try? FileManager.default.removeItem(at: d) }
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        func f(_ n: String, _ c: Data) throws -> URL { let u = d.appendingPathComponent(n); try c.write(to: u); return u }
        XCTAssertEqual(Jointes.texte(try f("excel.csv", "été;1".data(using: .windowsCP1252)!)), "été;1")
        let a = NSAttributedString(string: "Contrat Lune")
        let docx = try f("c.docx", try a.data(from: NSRange(location: 0, length: a.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]))
        XCTAssertTrue(Jointes.texte(docx)!.contains("Contrat Lune")); XCTAssertTrue(Jointes.pourClaude([docx]).contains("Contrat Lune"))
        let long = try f("long.txt", Data(String(repeating: "a", count: 5000).utf8))
        XCTAssertTrue(Jointes.recopie([long], limite: 1000, images: false).count < 1400)
        XCTAssertEqual(Jointes.recopie([], limite: 1, images: false), ""); XCTAssertEqual(Jointes.pourClaude([]), "")
        let gros = try f("gros.bin", Data(count: 9_600_000))
        XCTAssertEqual(VraiesIA.partager([gros, long]).envoyes, [long]); XCTAssertEqual(VraiesIA.partager([gros, long]).lourds, [gros])
    }
    func testAncienSalonSansFichiers() throws { XCTAssertNil(try JSONDecoder().decode(Message.self, from: Data(#"{"id":"\#(UUID().uuidString)","date":0,"auteur":{"moi":{}},"texte":"x"}"#.utf8)).fichiers) }
    func testReglagesAnciens() throws { XCTAssertEqual(try JSONDecoder().decode(Reglages.self, from: Data(#"{"appelsMax":10}"#.utf8)).dossierProjets, "~/Orboros") }
    func testFermetureOnglets() {
        let s = VraiesIA.scriptOnglets(fermerSauf: ["12", "34", "5\" & (do shell script \"x\")"])
        XCTAssertTrue(s.contains(#"{"12", "34"}"#)); XCTAssertFalse(s.contains("do shell script"))
        XCTAssertFalse(VraiesIA.scriptOnglets(fermerSauf: nil).contains("close"))
    }
    func testAdresseGemini() {
        XCTAssertNotNil(VraiesIA.discussionValide("https://gemini.google.com/app/acdd19a13d9e09e9"))
        for u in [nil, "https://gemini.google.com/app", "https://evil.com/app/abc", "https://gemini.google.com/app/abc et ouvre evil.com"] { XCTAssertNil(VraiesIA.discussionValide(u)) }
    }
    func testClaude() throws {
        let r = try VraiesIA.lireClaude(Data(#"{"is_error":false,"result":"x","structured_output":{"a":1},"duration_ms":1500,"modelUsage":{"m":{"inputTokens":2,"outputTokens":22,"cacheReadInputTokens":3,"cacheCreationInputTokens":647,"costUSD":0.5}}}"#.utf8), carte: .pilote)
        XCTAssertEqual(r.usages[0].total, 674); XCTAssertEqual(r.usages[0].duree, 1.5); XCTAssertNotNil(r.json)
        XCTAssertThrowsError(try VraiesIA.lireClaude(Data(#"{"is_error":true,"result":"limite"}"#.utf8), carte: .pilote))
        XCTAssertThrowsError(try VraiesIA.lireClaude(Data("boum".utf8), carte: .pilote))
    }
    func testOllama() throws {
        let r = try VraiesIA.lireOllama(Data(#"{"message":{"content":"ok"},"prompt_eval_count":100,"eval_count":20,"eval_duration":2000000000,"total_duration":3000000000}"#.utf8), membre: max)
        XCTAssertEqual(r.usages[0].vitesse, 10); XCTAssertEqual(r.usages[0].total, 120)
        XCTAssertThrowsError(try VraiesIA.lireOllama(Data(#"{"error":"model not found"}"#.utf8), membre: max))
    }
    func testTelechargementNePrendQueGemini() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); defer { try? FileManager.default.removeItem(at: d) }
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try Data([1]).write(to: d.appendingPathComponent("Gemini_Generated_Image_vieux.png")); try await Task.sleep(for: .milliseconds(50)); let t = Date()
        try Data([1]).write(to: d.appendingPathComponent("vacances.png"))
        let rien = await VraiesIA.attendreImage(depuis: t, dossier: d, secondes: 1); XCTAssertNil(rien)
        try Data([1]).write(to: d.appendingPathComponent("Gemini_Generated_Image_neuf.png"))
        let f = await VraiesIA.attendreImage(depuis: t, dossier: d, secondes: 1); XCTAssertEqual(f?.lastPathComponent, "Gemini_Generated_Image_neuf.png")
    }
    func testProcessusDelaiEtGrosseSortie() async throws {
        let r = try await Processus.lancer("cat", [], entree: String(repeating: "a", count: 300_000), dossier: "/", delai: 10); XCTAssertEqual(r.sortie.count, 300_000)
        do { _ = try await Processus.lancer("sleep", ["20"], entree: "", dossier: "/", delai: 0.5); XCTFail() } catch { XCTAssertEqual(error as? Erreur, .delai("Sleep")) }
    }
}

final class MiseAJourTests: XCTestCase {
    var d: URL!; let k = Curve25519.Signing.PrivateKey()
    override func setUpWithError() throws { d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath(); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    override func tearDown() { try? FileManager.default.removeItem(at: d) }
    func lancer(_ p: String, _ a: String...) throws { let x = Process(); x.executableURL = URL(fileURLWithPath: p); x.arguments = a; x.standardError = FileHandle.nullDevice; try x.run(); x.waitUntilExit(); XCTAssertEqual(x.terminationStatus, 0) }
    func app(_ ou: String, _ version: String, id: String = "test.orboros") throws -> URL {
        let u = d.appendingPathComponent(ou + "/Orboros.app"), c = u.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: c.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: c.appendingPathComponent("MacOS/Orboros").path)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "Orboros", "CFBundlePackageType": "APPL"], format: .xml, options: 0).write(to: c.appendingPathComponent("Info.plist"))
        try lancer("/usr/bin/codesign", "--force", "--sign", "-", u.path)
        return u
    }
    /// Publie une fausse version et rend l'outil de mise à jour d'une app en 0.4.0.
    func publier(annonce: String, contenu: String? = nil, id: String = "test.orboros", cle: Curve25519.Signing.PrivateKey? = nil, sig: Bool = true) throws -> MiseAJour {
        let zip = d.appendingPathComponent("Orboros.zip"), s = d.appendingPathComponent("Orboros.zip.sig")
        try lancer("/usr/bin/ditto", "-c", "-k", "--norsrc", "--keepParent", try app("neuve", contenu ?? annonce, id: id).path, zip.path)
        try Data((cle ?? k).signature(for: Data(contentsOf: zip)).base64EncodedString().utf8).write(to: s)
        let l = [["name": "Orboros.zip", "browser_download_url": zip.absoluteString]] + (sig ? [["name": "Orboros.zip.sig", "browser_download_url": s.absoluteString]] : [])
        let j = d.appendingPathComponent("latest.json"); try JSONSerialization.data(withJSONObject: ["tag_name": "v" + annonce, "assets": l]).write(to: j)
        return MiseAJour(app: try app("ici", "0.4.0"), source: j, cle: k.publicKey.rawRepresentation.base64EncodedString())
    }
    func refus(_ m: MiseAJour, _ mot: String, ligne: UInt = #line) async {
        do { _ = try await m.chercher(); XCTFail("aurait dû refuser", line: ligne) } catch { XCTAssertTrue(error.localizedDescription.contains(mot), error.localizedDescription, line: ligne) }
        XCTAssertEqual(MiseAJour.info(m.app)?.version, "0.4.0", line: ligne)
    }
    func testInstalleLaNouvelleVersion() async throws {
        let m = try publier(annonce: "0.10.0"); let trouvee = try await m.chercher(); let p = try XCTUnwrap(trouvee)
        XCTAssertEqual(MiseAJour.info(m.app)?.version, "0.4.0", "rien ne change avant l'installation")
        try m.installer(p)
        XCTAssertEqual(MiseAJour.info(m.app)?.version, "0.10.0"); XCTAssertTrue(MiseAJour.intacte(m.app)); XCTAssertFalse(FileManager.default.fileExists(atPath: p.dossier.path))
    }
    func testDejaAJour() async throws { for v in ["0.4.0", "0.3.9"] { try? FileManager.default.removeItem(at: d); try setUpWithError(); let p = try await publier(annonce: v).chercher(); XCTAssertNil(p) } }
    func testMauvaiseCle() async throws { await refus(try publier(annonce: "0.5.0", cle: .init()), "signature") }
    func testSansSignature() async throws { await refus(try publier(annonce: "0.5.0", sig: false), "complète") }
    func testAncienneVersionRejouee() async throws { await refus(try publier(annonce: "0.5.0", contenu: "0.2.0"), "abîmée") }
    func testAutreApp() async throws { await refus(try publier(annonce: "0.5.0", id: "autre.app"), "abîmée") }
    func testModifieeApresTelechargement() async throws {
        let m = try publier(annonce: "0.5.0"); let trouvee = try await m.chercher(); let p = try XCTUnwrap(trouvee)
        try Data("x".utf8).write(to: p.app.appendingPathComponent("Contents/MacOS/Orboros"))
        XCTAssertThrowsError(try m.installer(p)); XCTAssertEqual(MiseAJour.info(m.app)?.version, "0.4.0")
    }
    func testRemplaceeSurLeMac() throws {
        let u = try app("ici", "0.4.0"), m = MiseAJour(app: u), e = m.empreinte
        XCTAssertNotNil(e); XCTAssertFalse(m.remplacee(depuis: e)); XCTAssertFalse(m.remplacee(depuis: nil))
        // Même numéro de version : c'est le cas des constructions locales.
        _ = try FileManager.default.replaceItemAt(u, withItemAt: try app("neuve", "0.4.0"))
        XCTAssertTrue(m.remplacee(depuis: e))
        try Data("x".utf8).write(to: u.appendingPathComponent("Contents/MacOS/Orboros")); XCTAssertFalse(m.remplacee(depuis: e), "copie incomplète")
    }
    func testVersions() {
        XCTAssertTrue(MiseAJour.plusRecente("0.10.0", que: "0.9.9")); XCTAssertTrue(MiseAJour.plusRecente("1.0", que: "0.9.9")); XCTAssertFalse(MiseAJour.plusRecente("1.0", que: "1.0.0")); XCTAssertFalse(MiseAJour.plusRecente("beta", que: "0.1")); XCTAssertFalse(MiseAJour.plusRecente("", que: "0.1"))
        XCTAssertEqual(Data(base64Encoded: MiseAJour.clePublique)?.count, 32)
    }
}

final class Suite: @unchecked Sendable { let v = NSLock(); var l: [Int32]; init(_ l: [Int32]) { self.l = l }; func suivant() -> Int32 { v.withLock { l.count > 1 ? l.removeFirst() : l[0] } } }

/// Le vrai espace isolé.
final class BacTests: XCTestCase {
    var d: URL!
    override func setUpWithError() throws { d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true); try Data("print('salut')".utf8).write(to: d.appendingPathComponent("a.py")) }
    override func tearDown() { try? FileManager.default.removeItem(at: d) }
    func testMarcheSurUneCopie() async throws {
        let e = try await BacASable.lancer("cat a.py > b.txt && rm a.py && cat b.txt && ls", dossier: d.path)
        XCTAssertTrue(e.ok, e.sortie); XCTAssertTrue(e.sortie.contains("salut")); XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: d.path), ["a.py"], "l'original n'est pas touché")
        let r = try await BacASable.lancer("exit 3", dossier: d.path); XCTAssertEqual(r.code, 3); XCTAssertFalse(r.ok)
    }
    func testOutils() async throws {
        for (o, c) in [("python3", "python3 a.py"), ("node", "node -e 'console.log(\"salut\")'")] where BacASable.outils.contains(o) { let e = try await BacASable.lancer(c, dossier: d.path); XCTAssertEqual(e.sortie, "salut"); XCTAssertTrue(e.ok) }
    }
    func testRienNeSort() async throws {
        let h = NSHomeDirectory(), t = h + "/orboros-essai-\(UUID().uuidString)"
        for c in ["ls \(h)", "touch \(t)", "touch \(d.path)/x", "curl -sS -m 3 https://example.com", "curl -sS -m 3 http://127.0.0.1:11434/", "open -a Calculator", "osascript -e 'tell application \"Finder\" to get name'", "launchctl list", "security list-keychains"] {
            let e = try await BacASable.lancer(c, dossier: d.path); XCTAssertFalse(e.ok, "\(c) : \(e.sortie)")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: t)); XCTAssertFalse(FileManager.default.fileExists(atPath: d.path + "/x"))
        setenv("SECRET_ESSAI", "abc", 1); let e = try await BacASable.lancer("env", dossier: d.path); XCTAssertFalse(e.sortie.contains("SECRET_ESSAI"))
    }
    func testArretEtMenage() async throws {
        let m = "3\(Int.random(in: 1000...9999))"
        let e = try await BacASable.lancer("sleep \(m) & sleep \(m)", dossier: d.path, delai: 1); XCTAssertTrue(e.tropLong); XCTAssertFalse(e.ok)
        _ = try await BacASable.lancer("sleep \(m) & true", dossier: d.path)
        let t = Task { try await BacASable.lancer("sleep \(m)", dossier: d.path) }; try await Task.sleep(for: .milliseconds(400)); t.cancel()
        do { _ = try await t.value; XCTFail() } catch { XCTAssertTrue(error is CancellationError) }
        try await Task.sleep(for: .milliseconds(300))
        let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep"); p.arguments = ["-f", "sleep \(m)"]; p.standardOutput = o; try p.run(); p.waitUntilExit()
        XCTAssertEqual(String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), "", "rien ne reste derrière")
    }
}

final class DetectionTests: XCTestCase {
    let c = Membre(nom: "A", role: "", ia: .antigravity, teinte: .bleu, talents: []).carte
    func testLectures() throws {
        XCTAssertEqual(Detection.modeles("Fetching available models...\ngem-low\tGemini (Low)\nerreur sans onglet\n").map(\.id), ["gem-low"])
        let a = try VraiesIA.lireAntigravity(Data(#"note {"status":"SUCCESS","response":"oui\n","duration_seconds":2,"usage":{"input_tokens":100,"output_tokens":5,"cache_read_tokens":60}}"#.utf8), erreurs: "", carte: c, modele: "")
        XCTAssertEqual(a.texte, "oui"); XCTAssertEqual([a.usages[0].entree, a.usages[0].cacheLu, a.usages[0].sortie], [100, 60, 5])
        XCTAssertThrowsError(try VraiesIA.lireAntigravity(Data(#"{"status":"ERROR","response":"","error":"quota"}"#.utf8), erreurs: "", carte: c, modele: "")) { XCTAssertTrue($0.localizedDescription.contains("quota")) }
        let x = try VraiesIA.lireCodex(Data("{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"text\":\"salut\"}}\n{\"type\":\"turn.completed\",\"usage\":{\"input_tokens\":10,\"cached_input_tokens\":4,\"output_tokens\":2}}".utf8), erreurs: "", carte: c, modele: "")
        XCTAssertEqual(x.texte, "salut"); XCTAssertEqual(x.usages[0].entree, 6)
        XCTAssertThrowsError(try VraiesIA.lireCodex(Data(), erreurs: "ENOENT", carte: c, modele: ""))
    }
    func testPropositions() {
        let e = Equipe.polyvalente(ollama: ["ministral-3:14b"])
        let l = [Trouvee(.claude, titre: "c"), Trouvee(.antigravity, titre: "a"), Trouvee(.ollama, "ministral-3:14b", titre: "m"), Trouvee(.ollama, "qwen3.5:latest", titre: "q")]
        XCTAssertEqual(Detection.manquantes(l, dans: e).map(\.titre), ["a", "q"])
        XCTAssertEqual(l[1].membre.nom, "Antigravity"); XCTAssertEqual(l[3].membre.nom, "Qwen"); XCTAssertTrue(l[1].membre.sait(.images)); XCTAssertFalse(l[3].membre.sait(.images))
    }
    func testImageAntigravity() throws {
        let f = FileManager.default, d = f.temporaryDirectory.appendingPathComponent(UUID().uuidString), id = UUID().uuidString.lowercased(), t = Date()
        try f.createDirectory(at: d.appendingPathComponent(id), withIntermediateDirectories: true); defer { try? f.removeItem(at: d) }
        XCTAssertNil(VraiesIA.imageCreee(id, depuis: t, racine: d))
        for n in ["a.jpg", "note.md"] { try Data("x".utf8).write(to: d.appendingPathComponent(id + "/" + n)) }
        XCTAssertEqual(VraiesIA.imageCreee(id, depuis: t, racine: d)?.lastPathComponent, "a.jpg")
        XCTAssertNil(VraiesIA.imageCreee(id, depuis: t.addingTimeInterval(60), racine: d), "ancienne image"); XCTAssertNil(VraiesIA.imageCreee("../..", depuis: t, racine: d)); XCTAssertNil(VraiesIA.imageCreee(nil, depuis: t, racine: d))
    }
    func testEnclos() async throws {
        let h = Outils.maison, cible = h + "/orboros-enclos-\(UUID().uuidString)"
        func sh(_ c: String) async throws -> Int32 { try await Enclos.lancer("/bin/sh", ["-c", c], etat: ".orboros-inexistant", delai: 10).code }
        let ici = try await sh("echo ok > a && cat a && echo ok > $TMPDIR/b"); XCTAssertEqual(ici, 0)
        for c in ["ls \(h)", "ls \(h)/Documents", "touch \(cible)", "touch /private/tmp/orboros-enclos", "ls \(h)/.gemini/antigravity-browser-profile"] { let r = try await sh(c); XCTAssertNotEqual(r, 0, c) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: cible))
    }
}

final class ProcessusTests: XCTestCase {
    /// Un programme terminé très vite, ou qui laisse un enfant derrière lui, ne doit jamais bloquer l'équipe.
    func testNeResteJamaisBloque() async throws {
        try await withThrowingTaskGroup(of: String.self) { g in
            for i in 0..<300 { g.addTask { String(decoding: try await Processus.lancer("sh", ["-c", "cat; echo \(i)"], entree: "x", dossier: "/", delai: 20).sortie, as: UTF8.self) } }
            var n = 0; for try await r in g { XCTAssertTrue(r.hasPrefix("x")); n += 1 }; XCTAssertEqual(n, 300)
        }
        let t = Date(), r = try await Processus.lancer("sh", ["-c", "echo ok; sleep 6 &"], entree: "", dossier: "/", delai: 20)
        XCTAssertEqual(String(decoding: r.sortie, as: UTF8.self), "ok\n"); XCTAssertLessThan(Date().timeIntervalSince(t), 3)
        do { _ = try await Processus.lancer("sh", ["-c", "sleep 30"], entree: "", dossier: "/", delai: 0.5); XCTFail() } catch { XCTAssertTrue(error is Erreur) }
        let gros = try await Processus.lancer("sh", ["-c", "head -c 3000000 /dev/zero; echo e >&2"], entree: "", dossier: "/", delai: 20); XCTAssertEqual(gros.sortie.count, 3_000_000); XCTAssertEqual(gros.erreurs, "e\n")
    }
}

enum Dessins {
    /// Un rond violet cerné de noir, avec un reflet blanc, sur un fond uni ou un dégradé.
    static func rond(fond: NSColor = .white, degrade: Bool = false, trou: Bool = true) -> Data {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 200, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        fond.setFill(); NSRect(x: 0, y: 0, width: 200, height: 200).fill()
        if degrade { NSGradient(starting: .black, ending: .white)!.draw(in: NSRect(x: 0, y: 0, width: 200, height: 200), angle: 90) }
        NSColor.black.setFill(); NSBezierPath(ovalIn: NSRect(x: 40, y: 40, width: 120, height: 120)).fill()
        NSColor.purple.setFill(); NSBezierPath(ovalIn: NSRect(x: 48, y: 48, width: 104, height: 104)).fill()
        if trou { NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: 90, y: 90, width: 20, height: 20)).fill() }
        NSGraphicsContext.restoreGraphicsState(); return r.representation(using: .png, properties: [:])!
    }
}

final class DetourageTests: XCTestCase {
    func testDemande() {
        for s in ["Une épée, fond transparent", "logo en PNG transparent", "détoure l'image", "enlève le fond", "sans arrière-plan", "Fond bien transparent"] { XCTAssertTrue(Detourage.voulu(s), s) }
        for s in ["un vase transparent", "fond blanc", "pas de fond transparent", "au fond de la mer", "un détour par Paris"] { XCTAssertFalse(Detourage.voulu(s), s) }
    }
    func testFondUni() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: d) }
        for (n, f) in [("blanc", NSColor.white), ("vert", NSColor.green)] {
            let u = d.appendingPathComponent("\(n).png"); try Dessins.rond(fond: f).write(to: u)
            let r = NSBitmapImageRep(data: try Data(contentsOf: try await Detourage.detourer(u)))!
            XCTAssertEqual(r.pixelsWide, 200); XCTAssertEqual(r.colorAt(x: 2, y: 2)!.alphaComponent, 0); XCTAssertEqual(r.colorAt(x: 100, y: 60)!.alphaComponent, 1)
            let reflet = r.colorAt(x: 100, y: 100)!; XCTAssertEqual(reflet.alphaComponent, 1, "le reflet blanc reste"); XCTAssertGreaterThan(reflet.redComponent, 0.95)
            var doux = 0
            for y in 0..<200 { for x in 0..<200 { let c = r.colorAt(x: x, y: y)!; if c.alphaComponent > 0.1 && c.alphaComponent < 0.9 { doux += 1; XCTAssertLessThan(max(c.redComponent, c.greenComponent, c.blueComponent), 0.35, "liseré du fond en \(x),\(y)") } } }
            XCTAssertGreaterThan(doux, 50, "bords lissés")
            do { _ = try await Detourage.detourer(d.appendingPathComponent("\(n)-transparent.png")); XCTFail() } catch { XCTAssertTrue(error.localizedDescription.contains("déjà")) }
        }
    }
    func testTrous() async throws {
        let d = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: d) }
        let u = d.appendingPathComponent("anneau.png"); try Dessins.rond(fond: .white).write(to: u)
        let a = try await Detourage.detourer(u), b = try await Detourage.detourer(u, trous: true)
        XCTAssertEqual(NSBitmapImageRep(data: try Data(contentsOf: a))!.colorAt(x: 100, y: 100)!.alphaComponent, 1); XCTAssertEqual(NSBitmapImageRep(data: try Data(contentsOf: b))!.colorAt(x: 100, y: 100)!.alphaComponent, 0)
        XCTAssertFalse(Detourage.estVidee(a.path)); XCTAssertTrue(Detourage.estVidee(b.path) && Detourage.estTransparente(b.path))
        for x in [a, b] { XCTAssertEqual(Detourage.original(x.path), u.path) }
    }
    func testDegradeNEstPasUni() throws {
        let i = NSBitmapImageRep(data: Dessins.rond(degrade: true))!.cgImage!; XCTAssertNil(try Detourage.fondUni(i))
    }
}

final class Appels: @unchecked Sendable {
    private let v = NSLock(); private var l: [(String, String, [String: String]?)] = []
    var tous: [(String, String, [String: String]?)] { v.withLock { l } }
    var ecrits: [(String, String, [String: String]?)] { tous.filter { $0.0 != "GET" } }
    func note(_ m: String, _ c: String, _ x: [String: String]?) { v.withLock { l.append((m, c, x)) } }
}

@MainActor
final class EnvoiTests: XCTestCase {
    var ia: FausseIA!, m: Moteur!, id: UUID!, tmp: URL!, gh: Appels!
    let f = FileManager.default
    override func setUp() async throws {
        tmp = f.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ia = FausseIA(); ia.genre = "discussion"; gh = Appels()
        m = Moteur(ia: ia, stock: Stockage(racine: tmp.appendingPathComponent("a"), projets: tmp.appendingPathComponent("p")))
        var x = Membre(nom: "Chef", role: "r", ia: .claude, modele: "sonnet", teinte: .bleu, talents: [.texte]); x.ecritures = [.github, .drive]
        m.equipes = [Equipe(nom: "T", membres: [x])]; m.reglages.proposerTests = false
        let g = gh!, d = tmp.appendingPathComponent("drive")
        m.apiGitHub = { a, c, x in
            g.note(a, c, x)
            if c.contains("absent") { throw Erreur.appel("404") }
            if a == "GET", c == "repos/moi/jeu" { return ["private": true, "default_branch": "main"] }
            if a == "GET", c == "repos/moi/public" { return ["private": false, "default_branch": "main"] }
            if c.contains("/git/ref/heads/") { return ["object": ["sha": "abc"]] }
            if a == "GET" { throw Erreur.appel("404") }
            return ["html_url": "https://github.com/x/1"]
        }
        m.racineDrive = { d }
        id = try m.creer("Mon: jeu/1")
        for (c, s) in ["a.md": "salut", "src/b.js": "b", ".env": "S=1", "cle.pem": "P"] { let u = URL(fileURLWithPath: m.projet(id)!.dossier).appendingPathComponent(c); try f.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try s.write(to: u, atomically: true, encoding: .utf8) }
    }
    override func tearDown() async throws { try? f.removeItem(at: tmp) }
    func proposer(_ s: String, _ e: String) async throws -> Envoi {
        ia.envois = #"{"envois":["# + e + "]}"; try m.envoyer(s, id)
        for _ in 0..<200 where m.envois.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        return try XCTUnwrap(m.envois.first)
    }
    let issue = #"{"sorte":"issue","depot":"moi/jeu","titre":"Bug","corps":"détail"}"#
    func testRienNePartSansAccord() async throws {
        let e = try await proposer("crée une issue sur github", issue)
        XCTAssertEqual(gh.ecrits.count, 0); XCTAssertFalse(e.visible)
        m.decider(e.id, false); await m.attendreFin(id)
        XCTAssertEqual(gh.ecrits.count, 0); XCTAssertEqual(m.projet(id)!.messages.last!.texte, "Rien n'a été envoyé.")
    }
    func testInterrompreNEnvoieRien() async throws {
        _ = try await proposer("crée une issue sur github", issue); m.arreter(id); await m.attendreFin(id)
        XCTAssertEqual(gh.ecrits.count, 0); XCTAssertTrue(m.envois.isEmpty)
    }
    func testIssueEnvoyeeUneSeuleFois() async throws {
        let e = try await proposer("crée une issue sur github", issue); m.decider(e.id, true); m.decider(e.id, true); await m.attendreFin(id)
        XCTAssertEqual(gh.ecrits.map(\.1), ["repos/moi/jeu/issues"]); XCTAssertEqual(gh.ecrits[0].2, ["title": "Bug", "body": "détail"])
    }
    func testFichiersSurUneBrancheAPart() async throws {
        let e = try await proposer("envoie les fichiers sur mon dépôt github", #"{"sorte":"fichiers","depot":"moi/public","titre":"Ajout","corps":"c","fichiers":["a.md","src/b.js",".env","cle.pem","../x","absent.txt"]}"#)
        XCTAssertEqual(e.fichiers, ["a.md", "src/b.js"], "ni caché, ni secret, ni dehors"); XCTAssertTrue(e.visible)
        m.decider(e.id, true); await m.attendreFin(id)
        let b = "orboros-" + e.id.uuidString.prefix(8).lowercased()
        XCTAssertEqual(gh.ecrits.map(\.1), ["repos/moi/public/git/refs", "repos/moi/public/contents/a.md", "repos/moi/public/contents/src/b.js", "repos/moi/public/pulls"])
        XCTAssertEqual(gh.ecrits[0].2?["ref"], "refs/heads/" + b)
        for x in gh.ecrits.filter({ $0.0 == "PUT" }) { XCTAssertEqual(x.2?["branch"], b) }
        XCTAssertEqual(gh.ecrits[3].2?["base"], "main"); XCTAssertEqual(gh.ecrits[3].2?["head"], b)
    }
    func testDriveSansRemplacer() async throws {
        for _ in 0..<2 { let e = try await proposer("mets le fichier dans mon drive", #"{"sorte":"drive","fichiers":["a.md"]}"#); m.decider(e.id, true); await m.attendreFin(id) }
        let l = try f.contentsOfDirectory(atPath: tmp.path + "/drive/Orboros/Mon  jeu 1").sorted()
        XCTAssertEqual(l, ["a 2.md", "a.md"]); XCTAssertEqual(gh.tous.count, 0)
    }
    func testSansDroitNiDemandeAucunEnvoi() async throws {
        try m.envoyer("quels sont mes dépôts github", id); await m.attendreFin(id); XCTAssertFalse(ia.journal.contains("envoi"))
        m.equipes[0].membres[0].ecritures = nil; ia.envois = #"{"envois":["# + issue + "]}"
        let n = try m.creer("Autre"); try m.envoyer("crée une issue sur github", n); await m.attendreFin(n)
        XCTAssertFalse(ia.journal.contains("envoi")); XCTAssertEqual(gh.tous.count, 0)
    }
    func testDepotIntrouvable() async throws {
        ia.envois = #"{"envois":[{"sorte":"issue","depot":"moi/absent","titre":"t"},{"sorte":"issue","depot":"../user","titre":"t"}]}"#
        try m.envoyer("crée une issue sur github", id); await m.attendreFin(id); XCTAssertEqual(gh.ecrits.count, 0); XCTAssertTrue(m.envois.isEmpty)
    }
    func testConnecteursSeulementSiUtiles() async throws {
        m.equipes[0].membres[0].connexions = [.drive, .agenda]
        try m.envoyer("bonjour", id); await m.attendreFin(id); XCTAssertEqual(ia.demandes.last!.connexions, [])
        try m.envoyer("cherche dans mon drive", id); await m.attendreFin(id); XCTAssertTrue(ia.demandes.contains { $0.connexions == [.drive] })
    }
    func testMasquesGardentLesOutilsDeLecture() {
        let l = Connexion.masques([.drive]); XCTAssertTrue(l.contains("mcp__claude_ai_Notion")); XCTAssertFalse(l.contains("mcp__claude_ai_Google_Drive"))
        for o in Connexion.allCases.flatMap(\.outils) { XCTAssertFalse(Connexion.superflus.contains(o), o) }
    }
    func testEquipeAdaptee() {
        m.disponibles = []; XCTAssertNil(m.equipeAdaptee())
        m.disponibles = [Trouvee(.ollama, "ministral-3:14b", titre: "m")]; XCTAssertTrue(m.equipeAdaptee()!.membres.allSatisfy { $0.ia == .ollama })
        m.disponibles = [Trouvee(.claude, titre: "Claude")]; let e = m.equipeAdaptee()!; XCTAssertTrue(e.membres.contains { $0.ia == .claude }); XCTAssertFalse(e.membres.contains { $0.ia == .gemini || $0.ia == .ollama })
    }
}

@MainActor
final class CommandeTests: XCTestCase {
    var ia: FausseIA!, m: Moteur!, id: UUID!, tmp: URL!, lancees: Appels!
    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ia = FausseIA(); ia.genre = "discussion"; ia.commandes = true; lancees = Appels()
        m = Moteur(ia: ia, stock: Stockage(racine: tmp.appendingPathComponent("a"), projets: tmp.appendingPathComponent("p")))
        m.equipes = [Equipe(nom: "T", membres: [Membre(nom: "Chef", role: "r", ia: .claude, modele: "sonnet", teinte: .bleu, talents: [.texte]), Membre(nom: "Max", role: "r", ia: .claude, modele: "haiku", teinte: .vert, talents: [.texte, .fichiers])])]
        let l = lancees!; m.terminal = { c, d in l.note(c, d, nil); return (0, "sortie de \(c)", false) }
        id = try m.creer("Jeu")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: tmp) }
    func c(_ s: String) -> String { #"{"message":"ok","commande":"\#(s)","raison":"r"}"# }
    func attendre() async throws -> Accord {
        for _ in 0..<300 where m.accords.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        return try XCTUnwrap(m.accords.first)
    }
    func testRienSansAccord() async throws {
        ia.pas = [c("make")]; try m.envoyer("compile", id); let a = try await attendre()
        XCTAssertEqual(a.dossier, m.projet(id)!.dossier); XCTAssertEqual(lancees.tous.count, 0)
        m.repondre(a.id, false); await m.attendreFin(id); XCTAssertEqual(lancees.tous.count, 0); XCTAssertEqual(ia.journal.filter { $0 == "pas" }.count, 1, "un refus arrête tout")
    }
    func testInterrompre() async throws {
        ia.pas = [c("make")]; try m.envoyer("compile", id); _ = try await attendre(); m.arreter(id); await m.attendreFin(id)
        XCTAssertEqual(lancees.tous.count, 0); XCTAssertTrue(m.accords.isEmpty)
    }
    func testChaqueCommandeRedemande() async throws {
        ia.pas = [c("git status"), c("make")]; try m.envoyer("compile", id)
        let a = try await attendre(); m.repondre(a.id, true)
        let b = try await attendre(); XCTAssertEqual(lancees.tous.map(\.0), ["git status"]); XCTAssertEqual(b.commande, "make")
        m.repondre(b.id, true); await m.attendreFin(id)
        XCTAssertEqual(lancees.tous.map(\.0), ["git status", "make"]); XCTAssertTrue(ia.demandes.last!.prompt.contains("sortie de make"))
    }
    func testToutAccepterPourLaSession() async throws {
        ia.pas = [c("git status"), c("sudo rm x"), c("make")]; try m.envoyer("compile", id)
        let a = try await attendre(); m.repondre(a.id, true, toujours: true); await m.attendreFin(id)
        XCTAssertEqual(lancees.tous.map(\.0), ["git status", "make"], "sudo reste bloqué"); XCTAssertTrue(m.accords.isEmpty)
        XCTAssertNil(m.projet(id)!.testsAcceptes)
        // Un autre salon demande toujours, et rien ne survit à une réouverture.
        let autre = try m.creer("Autre"); ia.pas = [c("ls")]; try m.envoyer("compile", autre)
        let b = try await attendre(); XCTAssertEqual(b.projet, autre); m.repondre(b.id, false); await m.attendreFin(autre)
        XCTAssertTrue(Moteur(ia: ia, stock: Stockage(racine: tmp.appendingPathComponent("a"), projets: tmp.appendingPathComponent("p"))).commandesAcceptees.isEmpty)
        m.redemanderCommandes(id); ia.pas = [c("date")]; try m.envoyer("compile", id)
        let d = try await attendre(); XCTAssertEqual(d.commande, "date"); m.repondre(d.id, false); await m.attendreFin(id)
        XCTAssertEqual(lancees.tous.count, 2)
    }
    func testRevenirAvantUneCommande() async throws {
        let d = m.projet(id)!.dossier; try "v1".write(toFile: d + "/a", atomically: true, encoding: .utf8)
        m.terminal = { c, d in if c == "make" { try "v2 plus long".write(toFile: d + "/a", atomically: true, encoding: .utf8) }; return (0, "", false) }
        ia.pas = [c("ls"), c("make")]; try m.envoyer("compile", id)
        for _ in 0..<2 { let a = try await attendre(); XCTAssertTrue(a.retour); m.repondre(a.id, true); try await Task.sleep(for: .milliseconds(150)) }
        await m.attendreFin(id); XCTAssertEqual(m.projet(id)!.retours?.map(\.commande), ["make"], "ls n'a rien changé")
        m.revenir(m.projet(id)!.retours![0].id, id); await m.attendreFin(id); XCTAssertEqual(try String(contentsOfFile: d + "/a", encoding: .utf8), "v1"); XCTAssertEqual(m.projet(id)!.retours?.count, 2)
        m.revenir(m.projet(id)!.retours![1].id, id); await m.attendreFin(id); XCTAssertEqual(try String(contentsOfFile: d + "/a", encoding: .utf8), "v2 plus long", "on peut revenir sur le retour")
    }
    func testSeulLeChef() async throws {
        ia.geste = #"{"message":"ok","action":"commandes"}"#; ia.pas = [c("make")]
        try m.envoyer("@Max compile", id); await m.attendreFin(id); XCTAssertFalse(ia.journal.contains("pas")); XCTAssertEqual(lancees.tous.count, 0)
        try m.envoyer("@Chef compile", id); let a = try await attendre(); XCTAssertEqual(a.titre, "Chef"); m.repondre(a.id, true); await m.attendreFin(id); XCTAssertEqual(lancees.tous.count, 1)
    }
    func testDesactive() async throws {
        m.reglages.commandes = false; ia.pas = [c("make")]; try m.envoyer("compile", id); await m.attendreFin(id); XCTAssertFalse(ia.journal.contains("pas"))
    }
    func testCommandeInterditeJamaisMontree() async throws {
        ia.pas = [c("sudo rm x")]; try m.envoyer("compile", id); await m.attendreFin(id); XCTAssertEqual(lancees.tous.count, 0); XCTAssertTrue(m.accords.isEmpty)
        for x in ["a\nb", "ls \u{202E}x", "ls; sudo x", "x\u{200B}", String(repeating: "a", count: 2000)] { XCTAssertNotNil(Terminal.refus(x), x) }
        for x in ["sh ./build.sh --install", "git log | head -3", "echo pseudo"] { XCTAssertNil(Terminal.refus(x), x) }
    }
    func testAlertes() {
        XCTAssertEqual(Terminal.alertes("git status"), [])
        for x in ["git push origin main", "gh release create v1 a.zip", "git -C x push"] { XCTAssertTrue(Terminal.alertes(x).contains { $0.contains("publier") }, x) }
        for x in ["rm -rf build", "git reset --hard", "gh release delete v1"] { XCTAssertTrue(Terminal.alertes(x).contains { $0.contains("effacer") }, x) }
        XCTAssertEqual(Terminal.alertes("sh ./build.sh --install").count, 2)
    }
    func testVraiTerminal() async throws {
        let d = tmp.path; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let r = try await Terminal.lancer("echo un; echo deux >&2; pwd; exit 3", d)
        XCTAssertEqual(r.code, 3); XCTAssertTrue(r.sortie.hasPrefix("un\ndeux\n")); XCTAssertTrue(r.sortie.hasSuffix(tmp.lastPathComponent))
    }
    func testInterrompreArreteLesSousProgrammes() async throws {
        let d = tmp.path; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
        let t = Task { try await Terminal.lancer("sh -c 'sleep 2; touch reste' & wait", d) }
        try await Task.sleep(for: .milliseconds(700)); t.cancel(); _ = try? await t.value
        try await Task.sleep(for: .seconds(2)); XCTAssertFalse(FileManager.default.fileExists(atPath: d + "/reste"))
    }
}
final class LimiteTests: XCTestCase {
    func testClaude() throws {
        let l = try XCTUnwrap(Limites.claude("You are…\n\nCurrent session: 40% used · 1h 52m of 5h · resets Jan 1, 2027 at 12:50am (Europe/Paris)\nCurrent week (all models): 25% used · day 3 of 7 · resets Jan 5, 2027 at 11am (Europe/Paris)\n  91%  Start fresh"))
        XCTAssertEqual(l.session, 40); XCTAssertEqual(l.semaine, 25)
        XCTAssertEqual(l.finSession, try Date("2026-12-31T23:50:00Z", strategy: .iso8601)); XCTAssertEqual(l.finSemaine, try Date("2027-01-05T10:00:00Z", strategy: .iso8601))
        XCTAssertNil(Limites.claude("Not logged in")); XCTAssertEqual(Limites.claude("Current session: 3% used")?.session, 3)
    }
    func testAntigravity() throws {
        let l = Limites.antigravity("Gemini Models\tWeekly Limit Remaining\t92%\t2027-01-07T12:54:39Z\nGemini Models\tFive Hour Limit Remaining\t87%\t2026-12-31T22:54:39Z\nClaude and GPT models\tWeekly Limit Remaining\t100%\t\nClaude and GPT models\tFive Hour Limit Remaining\t100%\t\nbruit")
        XCTAssertEqual(l.map(\.session), [13, 0]); XCTAssertEqual(l[0].semaine, 8); XCTAssertNotNil(l[0].finSession); XCTAssertNil(l[1].finSession)
        var x = Membre(nom: "a", role: "", ia: .antigravity, modele: "Gemini 3 Low", teinte: .bleu, talents: []); XCTAssertEqual(x.limite(l)?.source, .gemini); x.modele = "Claude Sonnet"; XCTAssertEqual(x.limite(l)?.source, .autres); x.ia = .ollama; XCTAssertNil(x.limite(l))
    }
}

final class RetourTests: XCTestCase {
    let f = FileManager.default; var tmp: URL!, d: URL!
    override func setUp() { tmp = f.temporaryDirectory.appendingPathComponent(UUID().uuidString); d = tmp.appendingPathComponent("jeu"); try? f.createDirectory(at: d.appendingPathComponent(".git"), withIntermediateDirectories: true); ecrire("a", "1"); ecrire(".git/HEAD", "x"); try? f.createSymbolicLink(at: d.appendingPathComponent("lien"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts")) }
    override func tearDown() { try? f.removeItem(at: tmp) }
    func ecrire(_ n: String, _ s: String) { try! s.write(to: d.appendingPathComponent(n), atomically: true, encoding: .utf8) }
    func lire(_ n: String) -> String? { try? String(contentsOf: d.appendingPathComponent(n), encoding: .utf8) }
    func testRemetTout() throws {
        let g = tmp.appendingPathComponent("garde/1"), avant = Retours.empreinte(d.path); XCTAssertNotNil(avant)
        try Retours.prendre(d.path, vers: g); XCTAssertEqual(Retours.empreinte(d.path), avant)
        ecrire("a", "22"); ecrire("neuf", "n"); try f.removeItem(at: d.appendingPathComponent(".git")); XCTAssertNotEqual(Retours.empreinte(d.path), avant)
        try Retours.remettre(g, dans: d.path)
        XCTAssertEqual(lire("a"), "1"); XCTAssertNil(lire("neuf")); XCTAssertEqual(lire(".git/HEAD"), "x"); XCTAssertEqual(try f.destinationOfSymbolicLink(atPath: d.path + "/lien"), "/etc/hosts"); XCTAssertTrue(f.fileExists(atPath: "/etc/hosts"))
        XCTAssertTrue(f.fileExists(atPath: g.path + "/a"), "le point reste utilisable")
    }
    func testDossiersTropGeneraux() {
        for x in ["/", "/Users", "/Users/moi", "/Users/moi/Documents", "/Users/moi/Library"] { XCTAssertFalse(Retours.permis(x, maison: "/Users/moi"), x) }
        for x in ["/Users/moi/Perso/Code/Jeu", "/Users/moi/Documents/Jeu", "/Volumes/D/Jeu"] { XCTAssertTrue(Retours.permis(x, maison: "/Users/moi"), x) }
        XCTAssertThrowsError(try Retours.remettre(tmp.appendingPathComponent("absent"), dans: d.path)); XCTAssertEqual(lire("a"), "1")
    }
}
@MainActor
final class RelaisTests: XCTestCase {
    var ia: FausseIA!, m: Moteur!, id: UUID!, tmp: URL!
    let bientot = Date().addingTimeInterval(3600)
    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ia = FausseIA(); ia.genre = "discussion"
        m = Moteur(ia: ia, stock: Stockage(racine: tmp.appendingPathComponent("a"), projets: tmp.appendingPathComponent("p")))
        equipe([.claude, .antigravity]); id = try m.creer("Jeu")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: tmp) }
    func equipe(_ l: [IA]) { m.equipes = [Equipe(nom: "T", membres: l.enumerated().map { Membre(nom: $0 == 0 ? "Chef" : "M\($0)", role: "r", ia: $1, modele: "x", teinte: .bleu, talents: [.texte]) })] }
    func testRelaisPuisRetour() async throws {
        m.limites = [Limite(.claude, session: 89, finSession: bientot)]; XCTAssertEqual(m.equipe(id).chef!.ia, .claude)
        m.limites = [Limite(.claude, session: 92, finSession: bientot)]
        XCTAssertEqual(m.equipe(id).chef!.ia, .antigravity); XCTAssertEqual(m.equipe(id).chef!.nom, "Chef"); XCTAssertEqual(m.equipeComplete(id).chef!.ia, .claude, "l'équipe enregistrée ne change pas")
        try m.envoyer("salut", id); await m.attendreFin(id); XCTAssertEqual(ia.demandes.last!.membre.ia, .antigravity); XCTAssertTrue(m.projet(id)!.messages.contains { $0.texte.contains("92 %") })
        m.limites = [Limite(.claude, session: 92, finSession: Date().addingTimeInterval(-1))]; XCTAssertEqual(m.equipe(id).chef!.ia, .claude, "la session est repartie")
    }
    func testJamaisUneIAHorsDuSalon() {
        equipe([.claude]); m.disponibles = [Trouvee(.antigravity, titre: "a"), Trouvee(.ollama, "ministral-3:14b", titre: "m")]
        m.limites = [Limite(.claude, session: 95, finSession: bientot)]; XCTAssertEqual(m.equipe(id).chef!.ia, .ollama)
        m.disponibles = [Trouvee(.antigravity, titre: "a")]; XCTAssertEqual(m.equipe(id).chef!.ia, .claude)
    }
    func testAttendPuisContinue() async throws {
        equipe([.claude]); m.limites = [Limite(.claude, session: 95, finSession: Date().addingTimeInterval(1.5))]
        try m.envoyer("salut", id); try await Task.sleep(for: .milliseconds(500)); XCTAssertEqual(ia.demandes.count, 0)
        await m.attendreFin(id); XCTAssertEqual(ia.demandes.count, 1)
    }
    func testInterrompreLAttenteEtContinuerQuandMeme() async throws {
        equipe([.claude]); m.limites = [Limite(.claude, session: 95, finSession: bientot)]
        try m.envoyer("salut", id); try await Task.sleep(for: .milliseconds(200)); m.arreter(id); await m.attendreFin(id); XCTAssertEqual(ia.demandes.count, 0)
        m.reglages.relais = .rien; try m.envoyer("salut", id); await m.attendreFin(id); XCTAssertEqual(ia.demandes.count, 1)
    }
}
