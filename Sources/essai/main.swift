import AppKit
import Foundation
import OrborosCore
// Essais réels, hors de l'app et de ses vrais salons.
let a = CommandLine.arguments
guard a.count > 2 else { print("essai gemini|local|image|maj|onglets|projet|interrompre|equipe-locale|equipe-dev \"texte\" [fichiers…]"); exit(2) }
let base = FileManager.default.temporaryDirectory.appendingPathComponent("equipe-essai-\(UUID().uuidString.prefix(6))")
let ia = VraiesIA()
do {
    switch a[1] {
    case "gemini", "local":
        let e = Equipe.polyvalente(ollama: await VraiesIA.modelesOllama() ?? [])
        let m = e.membres.first { $0.ia == (a[1] == "local" ? .ollama : .gemini) }!
        print(m.nom, m.modele)
        let r = try await ia.demander(Demande(membre: m, systeme: "Tu es \(m.nom).", prompt: a[2], schema: #"{"type":"object","properties":{"ok":{"type":"boolean"},"message":{"type":"string"}},"required":["ok","message"]}"#, dossier: "/", pieces: a.dropFirst(3).map { URL(fileURLWithPath: $0) }))
        print(String(decoding: r.json ?? Data(), as: UTF8.self)); r.usages.forEach { print($0.qui.nom, $0.modele, $0.total, $0.vitesse ?? 0) }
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
    case "image": let r = try await ia.image(a[2], vers: base.appendingPathComponent("image.png"), membre: Equipe.polyvalente().membres[2], discussion: nil, pieces: a.dropFirst(3).map { URL(fileURLWithPath: $0) }); print(r.texte); r.usages.forEach { print($0.qui.nom, $0.modele, $0.total, $0.duree) }
    default:
        let m = await Moteur(ia: ia, stock: Stockage(racine: base.appendingPathComponent("app"), projets: base.appendingPathComponent("projets")))
        let l = await VraiesIA.modelesOllama() ?? []
        let e: Equipe = switch a[1] { case "equipe-locale": Equipe.locale(ollama: l)!; case "equipe-dev": .developpement(); default: .polyvalente(ollama: l) }
        await MainActor.run { m.equipes = [e] }
        print("équipe :", e.membres.map { "\($0.nom) = \($0.ia.rawValue) \($0.modele)" })
        let id = try await m.creer("Essai")
        try await m.envoyer(a[2], id, fichiers: a.dropFirst(3).map { URL(fileURLWithPath: $0) })
        // Remplace le patron : accepte chaque test proposé.
        let oui = Task { @MainActor in while !Task.isCancelled { for x in m.accords { print("ACCORD :", x.commande, "|", x.raison); m.repondre(x.id, true) }; try? await Task.sleep(for: .milliseconds(200)) } }
        defer { oui.cancel() }
        if a[1] == "interrompre" {
            try await Task.sleep(for: .seconds(3)); let t = Date()
            await m.arreter(id); await m.attendreFin(id); print("arrêté en", Date().timeIntervalSince(t), "s")
        }
        await m.attendreFin(id)
        let p = await m.projet(id)!
        for x in p.messages { print("[\(x.nomAuteur)] \(x.texte.coupe(500))\n") }
        for t in p.taches { print(t.etat.rawValue, t.responsable.nom, t.genre.rawValue, t.titre, t.fichier ?? "") }
        for u in await m.usages { print(u.qui.nom, u.motif, u.modele, u.total, String(format: "%.1fs", u.duree), u.ok) }
        print(p.dossier, await m.fichiers(id))
        print("mémoire :", await m.souvenirs.map(\.texte))
    }
} catch { print("ERREUR", error.localizedDescription); exit(1) }
