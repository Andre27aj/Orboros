import XCTest
@testable import OrborosCore

final class FausseIA: Fournisseur, @unchecked Sendable {
    let v = NSLock()
    var journal: [String] = []
    var plan = #"{"message":"ok","style":"pixel","taches":[]}"#
    var genre = "projet"
    var avis = [#"{"ok":true,"remarque":"bien"}"#]
    var discussions: [String?] = []
    var geminiEnPanne = false, lent = false
    func note(_ s: String) { v.withLock { journal.append(s) } }
    var fichiers = #"[{"chemin":"src/a.js","contenu":"1"},{"chemin":"../dehors.txt","contenu":"x"}]"#
    var demandes: [Demande] = []
    func demander(_ d: Demande) async throws -> Reponse {
        var u = Usage(d.membre.carte, modele: d.membre.modele); u.entree = 10; u.sortie = 5
        v.withLock { demandes.append(d) }
        if lent { try await Task.sleep(for: .seconds(20)) }
        func j(_ s: String) -> Reponse { Reponse(texte: s, json: Data(s.utf8), usages: [u]) }
        guard let s = d.schema else {
            if d.membre.ia == .gemini {
                note("gemini"); if geminiEnPanne { throw Erreur.geminiDeconnecte }
                discussions.append(d.discussion)
                var r = Reponse(texte: "avis gemini", usages: [u]); r.discussion = "https://gemini.google.com/app/abc"; return r
            }
            note(d.acces == .ecriture ? "ecrit:\(d.membre.nom)" : d.membre.nom); return Reponse(texte: "fait", usages: [u])
        }
        if s.contains("contenu") { note("fichiers:\(d.membre.nom)"); return j(#"{"message":"ok","fichiers":\#(fichiers)}"#) }
        if s.contains("\"discussion\"") { note("tri"); return j(#"{"message":"idée","genre":"\#(genre)"}"#) }
        if s.contains("taches") { note("plan"); return j(plan) }
        if s.contains("remarque") { note("avis:\(d.membre.nom)"); return j(v.withLock { avis.count > 1 ? avis.removeFirst() : avis[0] }) }
        if s.contains("prompt") { note("prompt:\(d.membre.nom)"); return j(#"{"message":"go","prompt":"un tacos"}"#) }
        note("bilan"); return j(#"{"message":"livré"}"#)
    }
    func image(_ prompt: String, vers: URL, membre: Membre, discussion: String?) async throws -> Reponse {
        discussions.append(discussion)
        note("image"); var u = Usage(membre.carte, modele: "nb"); u.image = true
        return Reponse(texte: vers.path, usages: [u])
    }
    func maillage(image: URL, nom: String, membre: Membre) async throws -> Reponse { note("3d"); return Reponse(texte: "modèle créé") }
}

@MainActor
final class MoteurTests: XCTestCase {
    var ia: FausseIA!, m: Moteur!, id: UUID!, tmp: URL!
    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ia = FausseIA(); m = Moteur(ia: ia, stock: Stockage(racine: tmp.appendingPathComponent("a"), projets: tmp.appendingPathComponent("p")))
        m.equipes = [.polyvalente(ollama: ["ministral-3:14b"])]
        id = try m.creer("Été à Paris")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: tmp) }
    func lancer(_ t: String = "go") async { m.envoyer(t, id); await m.attendreFin(id) }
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
        ia.lent = true; m.envoyer("go", id); try? await Task.sleep(for: .milliseconds(100)); let d = Date()
        m.arreter(id); await m.attendreFin(id)
        XCTAssertLessThan(Date().timeIntervalSince(d), 2); XCTAssertEqual(m.projet(id)!.messages.last!.texte, "Travail arrêté.")
    }
    func testMessagePendantLeTravail() async {
        ia.genre = "discussion"; m.envoyer("un", id); m.envoyer("deux", id); await m.attendreFin(id)
        XCTAssertGreaterThanOrEqual(ia.journal.count, 1); XCTAssertTrue(m.enMarche.isEmpty)
        if case .agent = m.projet(id)!.messages.last!.auteur {} else { XCTFail("dernier message sans réponse") }
    }
    func testPauseBloque() async {
        ia.genre = "discussion"; m.envoyer("un", id); m.pause(id); try? await Task.sleep(for: .milliseconds(500))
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
    func testRechargement() async {
        plan(t("A", "mistral", "texte")); await lancer()
        XCTAssertEqual(Moteur(ia: ia, stock: m.stock).projets, m.projets)
        XCTAssertEqual(URL(fileURLWithPath: m.projet(id)!.dossier).lastPathComponent, "ete-a-paris")
        let deux = try! m.creer("Été à Paris"); XCTAssertTrue(m.projet(deux)!.dossier.hasSuffix("-2"))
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
