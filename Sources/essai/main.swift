import AppKit
import Foundation
import OrborosCore
// Essais réels, hors de l'app et de ses vrais salons.
let a = CommandLine.arguments
guard a.count > 2 || a.last == "limites" else { print("essai gemini|local|image|mac|maj|onglets|projet|interrompre|equipe-locale|equipe-dev|equipe-fichier \"texte\" [fichiers…]"); exit(2) }
let base = FileManager.default.temporaryDirectory.appendingPathComponent("equipe-essai-\(UUID().uuidString.prefix(6))")
let ia = VraiesIA()
do {
    switch a[1] {
    case "gemini", "local":
        let e = Equipe.polyvalente(ollama: await VraiesIA.modelesOllama() ?? [])
        let m = e.membres.first { $0.ia == (a[1] == "local" ? .ollama : .gemini) }!
        print(m.nom, m.modele)
        let r = try await ia.demander(Demande(membre: m, systeme: "Tu es \(m.nom).", prompt: a[2], schema: #"{"type":"object","properties":{"ok":{"type":"boolean"},"message":{"type":"string"}},"required":["ok","message"]}"#, dossier: "/", pieces: a.dropFirst(3).filter { $0 != "--agy" }.map { URL(fileURLWithPath: $0) }))
        print(String(decoding: r.json ?? Data(), as: UTF8.self)); r.usages.forEach { print($0.qui.nom, $0.modele, $0.total, $0.vitesse ?? 0) }
    case "mac":
        // Les IA trouvées sur ce Mac, et un vrai échange avec Antigravity.
        let r = await Detection.chercher()
        print("antigravity :", r.antigravity?.souci ?? (r.antigravity == nil ? "absent" : "prêt"), r.modelesAntigravity.count, "modèles"); print("codex :", r.codex?.souci ?? (r.codex == nil ? "absent" : "prêt")); print("autres :", r.autres)
        guard let m = r.antigravity?.membre else { break }
        let d = Demande(membre: m, systeme: "Tu t'appelles Antigravity. Réponds en français.", prompt: "Propose un nom de café.", schema: #"{"type":"object","properties":{"nom":{"type":"string"}},"required":["nom"]}"#, dossier: "/tmp")
        let x = try await VraiesIA().demander(d)
        print(String(decoding: x.json ?? Data(), as: UTF8.self), x.usages.map { [$0.entree, $0.cacheLu, $0.sortie, Int($0.duree)] })
    case "role":
        let m = await Moteur(stock: Stockage(racine: base.appendingPathComponent("app"), projets: base.appendingPathComponent("projets")))
        let l = (await VraiesIA.modelesOllama() ?? []).map { Trouvee(.ollama, $0, titre: $0) } + [Trouvee(.claude, titre: "Claude"), Trouvee(.antigravity, titre: "Antigravity")]
        await MainActor.run { m.disponibles = l; m.equipes = [.polyvalente()] }
        let r = try await m.redigerRole(a[2]); print(r.membre.nom, "|", r.membre.ia.rawValue, r.membre.modele, "| à installer :", r.installer ?? "rien", "|", r.membre.talents.map(\.rawValue), r.membre.symbole ?? "-", "\n" + r.membre.role)
    case "connexion":
        // essai connexion github|drive|notion|agenda "question"
        var x = Trouvee(.claude, titre: "Claude").membre; x.modele = "haiku"; x.connexions = [Connexion(rawValue: a[2])!]
        print("connectés :", await GitHub.connexions().map(\.nom).sorted())
        let m = await Moteur(stock: Stockage(racine: base.appendingPathComponent("app"), projets: base.appendingPathComponent("projets")))
        await MainActor.run { [x] in m.equipes = [Equipe(nom: "T", membres: [x])] }
        let id = try await m.creer("Essai"); try await m.envoyer("@Claude " + a[3], id); await m.attendreFin(id)
        for y in await m.projet(id)!.messages.dropFirst() { print("[\(y.nomAuteur)] \(y.texte.coupe(700))") }
        for u in await m.usages { print(u.motif, u.total, String(format: "%.1fs", u.duree), u.ok) }
    case "limites": for l in await Limites.lire() { print(l.nom, "session", l.session ?? -1, l.finSession.map { "\($0)" } ?? "-", "semaine", l.semaine ?? -1, l.finSemaine.map { "\($0)" } ?? "-") }
    case "commande":
        // essai commande <vrai dossier d'essai> "demande" : accepte tout, à lancer seulement sur un dossier jetable.
        var x = Trouvee(.claude, titre: "Claude").membre; x.modele = "haiku"
        let m = await Moteur(stock: Stockage(racine: base.appendingPathComponent("app"), projets: base.appendingPathComponent("projets")))
        await MainActor.run { [x] in m.equipes = [Equipe(nom: "T", membres: [x])] }
        let id = try await m.creerDepuis(URL(fileURLWithPath: a[2]), "Essai"); try await m.envoyer(a[3], id)
        let veille = Task { @MainActor in while !Task.isCancelled { for c in m.accords { print("DEMANDÉ", c.commande, "|", c.raison, "|", Terminal.alertes(c.commande)); m.repondre(c.id, true) }; try? await Task.sleep(for: .milliseconds(100)) } }
        await m.attendreFin(id); veille.cancel()
        for y in await m.projet(id)!.messages.dropFirst() { print("[\(y.nomAuteur)] \(y.texte.coupe(500))") }
    case "envoi":
        // essai envoi "demande" : prépare un vrai envoi, l'affiche et le refuse toujours. Rien ne part.
        var x = Trouvee(.claude, titre: "Claude").membre; x.modele = "haiku"; x.ecritures = [.github, .drive]
        let m = await Moteur(stock: Stockage(racine: base.appendingPathComponent("app"), projets: base.appendingPathComponent("projets")))
        await MainActor.run { [x] in m.equipes = [Equipe(nom: "T", membres: [x])] }
        let id = try await m.creer("Essai"); try "# Notes".write(toFile: await m.projet(id)!.dossier + "/notes.md", atomically: true, encoding: .utf8)
        try await m.envoyer(a[2], id)
        let veille = Task { @MainActor in while !Task.isCancelled { for e in m.envois { print("PROPOSÉ", e.sorte.rawValue, e.depot, "public:", e.visible, "|", e.titre, "|", e.corps.coupe(300), "|", e.fichiers); m.decider(e.id, false) }; try? await Task.sleep(for: .milliseconds(100)) } }
        await m.attendreFin(id); veille.cancel()
        for y in await m.projet(id)!.messages.dropFirst() { print("[\(y.nomAuteur)] \(y.texte.coupe(500))") }
        for u in await m.usages { print(u.motif, u.total, String(format: "%.1fs", u.duree), u.ok) }
    case "installer":
        let m = await Moteur(stock: Stockage(racine: base.appendingPathComponent("app"), projets: base.appendingPathComponent("projets")))
        print("taille", try await Ollama.taille(a[2]) ?? 0); try await m.installer(a[2]); print("installé")
    case "trous": print(try await Detourage.detourer(URL(fileURLWithPath: a[2]), trous: true).path)
    case "maj":
        // Cherche et vérifie la version en ligne pour cette app, sans l'installer.
        let t = Date(), p = try await MiseAJour(app: URL(fileURLWithPath: a[2])).chercher()
        print(p.map { "version \($0.version) vérifiée" } ?? "à jour", Date().timeIntervalSince(t), "s"); p.map(MiseAJour.jeter)
    case "onglets":
        // Ouvre une page Gemini en arrière-plan, puis vérifie qu'elle seule est refermée.
        let avant = await VraiesIA.onglets(); print("avant :", avant?.count ?? -1)
        guard avant != nil else { break }
        let c = NSWorkspace.OpenConfiguration(); c.activates = false
        _ = try await NSWorkspace.shared.open([URL(string: "https://gemini.google.com/app")!], withApplicationAt: NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome")!, configuration: c)
        try await Task.sleep(for: .seconds(4))
        print("pendant :", await VraiesIA.onglets()?.count ?? -1)
        print("fermés :", await VraiesIA.fermerGemini(sauf: avant)); print("après :", await VraiesIA.onglets()?.count ?? -1)
    case "copie":
        // Mesure la copie d'un vrai dossier, sans aucune IA. L'original est seulement lu.
        let m = await Moteur(ia: ia, stock: Stockage(racine: base.appendingPathComponent("app"), projets: base.appendingPathComponent("projets")))
        var t = Date(); let id = try await m.creerDepuis(URL(fileURLWithPath: a[2]), "copie"); print("copie :", Date().timeIntervalSince(t), "s")
        t = Date(); await m.actualiserChangements(id); print("changements :", await m.changements[id]?.count ?? -1, Date().timeIntervalSince(t), "s")
        print("fichiers :", await m.fichiers(id, max: 100_000).count); try? FileManager.default.removeItem(at: base)
    case "transparent": print(try await Detourage.detourer(URL(fileURLWithPath: a[2])).path)
    case "image": let r = try await ia.image(a[2], vers: base.appendingPathComponent("image.png"), membre: a.contains("--agy") ? Trouvee(.antigravity, "gemini-4-carbon-low", titre: "").membre : Equipe.polyvalente().membres[2], discussion: nil, pieces: a.dropFirst(3).filter { $0 != "--agy" }.map { URL(fileURLWithPath: $0) }); print(r.texte); r.usages.forEach { print($0.qui.nom, $0.modele, $0.total, $0.duree) }
    default:
        let m = await Moteur(ia: ia, stock: Stockage(racine: base.appendingPathComponent("app"), projets: base.appendingPathComponent("projets")))
        let l = await VraiesIA.modelesOllama() ?? []
        let e: Equipe = switch a[1] { case "equipe-locale": Equipe.locale(ollama: l)!; case "equipe-dev": .developpement(); case "equipe-fichier": try JSONDecoder().decode([Equipe].self, from: Data(contentsOf: URL(fileURLWithPath: ProcessInfo.processInfo.environment["EQUIPES"] ?? "")))[0]; default: .polyvalente(ollama: l) }
        await MainActor.run { m.equipes = [e]; if ProcessInfo.processInfo.environment["RECRUTER"] != nil { m.disponibles = l.map { Trouvee(.ollama, $0, titre: $0) } + [Trouvee(.claude, titre: "Claude"), Trouvee(.antigravity, titre: "Antigravity")] } }
        print("équipe :", e.membres.map { "\($0.nom) = \($0.ia.rawValue) \($0.modele)" })
        let vrai = ProcessInfo.processInfo.environment["DOSSIER"].map { URL(fileURLWithPath: $0) }
        let id = vrai == nil ? try await m.creer("Essai") : try await m.creerDepuis(vrai!, "Essai")
        try await m.envoyer(a[2], id, fichiers: a.dropFirst(3).map { URL(fileURLWithPath: $0) })
        // Remplace le patron : accepte chaque test proposé.
        let oui = Task { @MainActor in while !Task.isCancelled { for x in m.accords { print("ACCORD :", x.commande, "|", x.raison); m.repondre(x.id, true) }; for c in m.candidats { print("RECRUE :", c.membre.nom, c.membre.ia.rawValue, c.membre.modele, "| installer :", c.installer ?? "rien", "|", c.raison); m.decider(c.id, .salon, c.installer == nil ? c.membre : { var x = c.membre; x.ia = .claude; x.modele = "haiku"; return x }()) }; try? await Task.sleep(for: .milliseconds(200)) } }
        defer { oui.cancel() }
        if a[1] == "interrompre" {
            try await Task.sleep(for: .seconds(3)); let t = Date()
            await m.arreter(id); await m.attendreFin(id); print("arrêté en", Date().timeIntervalSince(t), "s")
        }
        await m.attendreFin(id)
        // Remplace le patron : valide le modèle d'une série, puis applique les changements proposés.
        if let x = await m.projet(id)!.taches.first(where: { $0.serie != nil }), x.etat == .aValider { await m.valider(x.id, id); await m.attendreFin(id) }
        if vrai != nil { let l = await m.changements[id] ?? []; print("CHANGEMENTS :", l.map { "\($0.chemin) \($0.propose)" }); if ProcessInfo.processInfo.environment["APPLIQUER"] != nil { await m.appliquer(l.filter(\.propose).map(\.chemin), id); await m.attendreFin(id) } }
        let p = await m.projet(id)!
        for x in p.messages { print("[\(x.nomAuteur)] \(x.texte.coupe(500))\n") }
        for t in p.taches { print(t.etat.rawValue, t.responsable.nom, t.genre.rawValue, t.titre, t.fichier ?? "") }
        for u in await m.usages { print(u.qui.nom, u.motif, u.modele, u.total, String(format: "%.1fs", u.duree), u.ok) }
        print(p.dossier, await m.fichiers(id))
        print("mémoire :", await m.souvenirs.map(\.texte))
    }
} catch { print("ERREUR", error.localizedDescription); exit(1) }
