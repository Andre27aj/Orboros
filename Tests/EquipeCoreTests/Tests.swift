import XCTest
@testable import EquipeCore

final class FausseIA: Fournisseur, @unchecked Sendable {
    let v = NSLock()
    var journal: [String] = []
    var plan = #"{"message":"ok","style":"pixel","taches":[]}"#
    var genre = "projet"
    var avis = [#"{"ok":true,"remarque":"bien"}"#]
    var discussions: [String?] = []
    var geminiEnPanne = false, lent = false
    func note(_ s: String) { v.withLock { journal.append(s) } }
    func claude(_ d: DemandeClaude) async throws -> Reponse {
        var u = Usage(agent: d.agent, modele: d.modele); u.entree = 10; u.sortie = 5
        if lent { try await Task.sleep(for: .seconds(20)) }
        func j(_ s: String) -> Reponse { Reponse(texte: s, json: Data(s.utf8), usages: [u]) }
        guard let s = d.schema else { note("claude:\(d.acces)"); return Reponse(texte: "fait", usages: [u]) }
        if s.contains("discussion") { note("tri"); return j(#"{"message":"idée","genre":"\#(genre)"}"#) }
        if s.contains("taches") { note("plan"); return j(plan) }
        if s.contains("remarque") { note("avis:\(d.agent.rawValue)"); return j(v.withLock { avis.count > 1 ? avis.removeFirst() : avis[0] }) }
        if s.contains("prompt") { note("prompt"); return j(#"{"message":"go","prompt":"un tacos"}"#) }
        note("bilan"); return j(#"{"message":"livré"}"#)
    }
    func gemini(_ prompt: String, parChrome: Bool, discussion: String?) async throws -> Reponse {
        note("gemini"); if geminiEnPanne { throw Erreur.geminiDeconnecte }
        discussions.append(discussion)
        var r = Reponse(texte: "avis gemini", usages: [Usage(agent: .gemini, modele: "g")]); r.discussion = "https://gemini.google.com/app/abc"; return r
    }
    func mistral(_ prompt: String, modele: String) async throws -> Reponse { note("mistral"); return Reponse(texte: "résumé", usages: [Usage(agent: .mistral, modele: modele)]) }
    func image(_ prompt: String, vers: URL, discussion: String?) async throws -> Reponse {
        discussions.append(discussion)
        note("image"); var u = Usage(agent: .gemini, modele: "nb"); u.image = true
        return Reponse(texte: vers.path, usages: [u])
    }
    func maillage(image: URL, nom: String, modele: String) async throws -> Reponse { note("3d"); return Reponse(texte: "modèle créé") }
}

@MainActor
final class MoteurTests: XCTestCase {
    var ia: FausseIA!, m: Moteur!, id: UUID!, tmp: URL!
    override func setUp() async throws {
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ia = FausseIA(); m = Moteur(ia: ia, stock: Stockage(racine: tmp.appendingPathComponent("a"), projets: tmp.appendingPathComponent("p")))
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
        XCTAssertEqual(ia.journal, ["tri", "gemini", "plan", "mistral", "avis:claude", "claude:ecriture", "avis:artiste", "bilan"])
        XCTAssertTrue(m.projet(id)!.taches.allSatisfy { $0.etat == .finie })
        XCTAssertEqual(m.projet(id)!.taches[1].responsable, .claude, "le code revient toujours à Claude")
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
        XCTAssertEqual(ia.journal.filter { $0 == "mistral" }.count, 2); XCTAssertEqual(m.projet(id)!.taches[0].etat, .finie)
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
    func testRechargement() async {
        plan(t("A", "mistral", "texte")); await lancer()
        XCTAssertEqual(Moteur(ia: ia, stock: m.stock).projets, m.projets)
        XCTAssertEqual(URL(fileURLWithPath: m.projet(id)!.dossier).lastPathComponent, "ete-a-paris")
        let deux = try! m.creer("Été à Paris"); XCTAssertTrue(m.projet(deux)!.dossier.hasSuffix("-2"))
    }
}

final class LectureTests: XCTestCase {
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
        let r = try VraiesIA.lireClaude(Data(#"{"is_error":false,"result":"x","structured_output":{"a":1},"duration_ms":1500,"modelUsage":{"m":{"inputTokens":2,"outputTokens":22,"cacheReadInputTokens":3,"cacheCreationInputTokens":647,"costUSD":0.5}}}"#.utf8), agent: .claude)
        XCTAssertEqual(r.usages[0].total, 674); XCTAssertEqual(r.usages[0].duree, 1.5); XCTAssertNotNil(r.json)
        XCTAssertThrowsError(try VraiesIA.lireClaude(Data(#"{"is_error":true,"result":"limite"}"#.utf8), agent: .claude))
        XCTAssertThrowsError(try VraiesIA.lireClaude(Data("boum".utf8), agent: .claude))
    }
    func testOllama() throws {
        let r = try VraiesIA.lireOllama(Data(#"{"message":{"content":"ok"},"prompt_eval_count":100,"eval_count":20,"eval_duration":2000000000,"total_duration":3000000000}"#.utf8), modele: "m")
        XCTAssertEqual(r.usages[0].vitesse, 10); XCTAssertEqual(r.usages[0].total, 120)
        XCTAssertThrowsError(try VraiesIA.lireOllama(Data(#"{"error":"model not found"}"#.utf8), modele: "m"))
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
