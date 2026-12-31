import AppKit
import Foundation
import EquipeCore
// Essais réels, hors de l'app : essai gemini|image|mistral|projet "texte"
let a = CommandLine.arguments
guard a.count > 2 else { print("essai gemini|image|mistral|projet|onglets \"texte\""); exit(2) }
let base = FileManager.default.temporaryDirectory.appendingPathComponent("equipe-essai-\(UUID().uuidString.prefix(6))")
let ia = VraiesIA()
do {
    switch a[1] {
    case "gemini": let r = try await ia.gemini(a[2], parChrome: true); print(r.texte); print("discussion :", r.discussion ?? "aucune")
        if a.count > 3 { let s = try await ia.gemini(a[3], parChrome: true, discussion: r.discussion); print(s.texte); print("discussion :", s.discussion ?? "aucune") }
    case "onglets":
        // Ouvre une page Gemini en arrière-plan, puis vérifie qu'elle seule est refermée.
        let avant = await VraiesIA.onglets(); print("avant :", avant?.count ?? -1)
        guard avant != nil else { break }
        let c = NSWorkspace.OpenConfiguration(); c.activates = false
        _ = try await NSWorkspace.shared.open([URL(string: "https://gemini.google.com/app")!], withApplicationAt: NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome")!, configuration: c)
        try await Task.sleep(for: .seconds(4))
        print("pendant :", await VraiesIA.onglets()?.count ?? -1)
        print("fermés :", await VraiesIA.fermerGemini(sauf: avant)); print("après :", await VraiesIA.onglets()?.count ?? -1)
    case "image": let r = try await ia.image(a[2], vers: base.appendingPathComponent("image.png")); print(r.texte); r.usages.forEach { print($0.agent, $0.modele, $0.total, $0.duree) }
    case "mistral": let r = try await ia.mistral(a[2], modele: "mistral-equipe"); print(r.texte, r.usages)
    default:
        let m = await Moteur(ia: ia, stock: Stockage(racine: base.appendingPathComponent("app"), projets: base.appendingPathComponent("projets")))
        let id = try await m.creer("Essai")
        await m.envoyer(a[2], id); await m.attendreFin(id)
        let p = await m.projet(id)!
        for x in p.messages { print("[\(x.nomAuteur)] \(x.texte.coupe(500))\n") }
        for t in p.taches { print(t.etat.rawValue, t.responsable.rawValue, t.genre.rawValue, t.titre, t.fichier ?? "") }
        for u in await m.usages { print(u.agent.rawValue, u.motif, u.modele, u.total, String(format: "%.1fs", u.duree), u.ok) }
        print(p.dossier, await m.fichiers(id))
    }
} catch { print("ERREUR", error.localizedDescription); exit(1) }
