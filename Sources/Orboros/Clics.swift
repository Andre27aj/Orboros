import SwiftUI
import OrborosCore

/// Outil de vérification : Orboros --clics <dossier vide> presse les vrais boutons des écrans, sur des données d'essai.
@MainActor
enum Clics {
    static func lancer(_ a: [String]) {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory)
        // Sans ça, SwiftUI ne décrit pas ses boutons.
        NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        let f = FileManager.default, base = URL(fileURLWithPath: a[0]), vrai = base.appendingPathComponent("boutique")
        try! f.createDirectory(at: vrai, withIntermediateDirectories: true)
        for n in ["garde.txt", "vieux.txt"] { try! "avant".write(to: vrai.appendingPathComponent(n), atomically: true, encoding: .utf8) }
        let m = Moteur(stock: Stockage(racine: base.appendingPathComponent("app"), projets: base.appendingPathComponent("projets"))), cat = Catalogue()
        m.equipes = [.developpement()]; cat.claude = true
        attendre(0.5)

        // 1. Ajouter un membre depuis un rôle prêt, puis le garder dans mes rôles.
        var w = fenetre(VueEquipes().environmentObject(m).environmentObject(cat), 1060, 1300)
        presser("Ajouter un membre", w); attendre(1)
        if let s = w.attachedSheet { presser("Rédacteur", s, debut: true) } else { print("ÉCHEC : la feuille ne s'ouvre pas") }
        attendre(1); verifier("rôle prêt ajouté", m.equipes[0].membres.last?.nom == "Rédacteur")
        presser("Garder dans mes rôles", w); attendre(0.5); verifier("rôle gardé", m.roles.map(\.nom) == ["Rédacteur"])
        presser("interrupteur 7", w); attendre(0.5); verifier("connexion GitHub activée", m.equipes[0].membres.last?.connexions == [.github])
        w.orderOut(nil)

        // 2. La carte de recrutement.
        var choix: [Candidat.Decision] = []
        let c = Candidat(projet: UUID(), membre: m.equipes[0].membres[0], raison: "essai")
        w = fenetre(CarteRecrue(candidat: c, chef: "Claude") { d, _ in choix.append(d) }.padding().environmentObject(m).environmentObject(cat), 640, 400)
        for t in ["Recruter pour ce salon", "Ajouter à l'équipe", "Refuser"] { presser(t, w); attendre(0.2) }
        verifier("trois réponses possibles", choix == [.salon, .equipe, .refuser]); w.orderOut(nil)

        // 3. Relire une suppression : rien sans la case, puis sans la confirmation.
        var id: UUID?
        Task { id = try? await m.creerDepuis(vrai, "Essai") }; attendre(1.5)
        guard let id, let d = m.projet(id)?.dossier else { print("ÉCHEC : projet"); return }
        try! f.removeItem(atPath: d + "/vieux.txt"); try! "après".write(toFile: d + "/garde.txt", atomically: true, encoding: .utf8)
        Task { await m.actualiserChangements(id) }; attendre(1)
        w = fenetre(VueChangements(id: id, m.changements[id] ?? []).environmentObject(m), 1040, 640)
        presser("Garder vieux.txt", w); attendre(0.3); presser("Appliquer 2 fichiers", w); attendre(1)
        verifier("confirmation demandée avant de supprimer", w.attachedSheet != nil && f.fileExists(atPath: vrai.path + "/vieux.txt"))
        if let s = w.attachedSheet { presser("Supprimer et appliquer le reste", s) }
        attendre(1.5); verifier("supprimé et appliqué après accord", !f.fileExists(atPath: vrai.path + "/vieux.txt") && (try? String(contentsOf: vrai.appendingPathComponent("garde.txt"), encoding: .utf8)) == "après")
        w.orderOut(nil)
        w = fenetre(Salon(id: id).environmentObject(m).environmentObject(cat), 1200, 900)
        presser("Annuler les 2 derniers fichiers appliqués", w); attendre(1.5)
        verifier("annulation", ["garde.txt", "vieux.txt"].allSatisfy { (try? String(contentsOf: vrai.appendingPathComponent($0), encoding: .utf8)) == "avant" })
    }
    private static func verifier(_ t: String, _ ok: Bool) { print(ok ? "OK    " : "ÉCHEC ", t) }
    private static func attendre(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    private static func fenetre<V: View>(_ v: V, _ l: CGFloat, _ h: CGFloat) -> NSWindow {
        let w = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: l, height: h), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.contentView = NSHostingView(rootView: v.frame(width: l, height: h)); w.orderBack(nil); attendre(1); return w
    }
    private static func presser(_ t: String, _ w: NSWindow, debut: Bool = false) {
        var vus: [String] = [], n = 0, rang = 0
        func lire(_ o: NSObject, _ s: String) -> Any? { o.responds(to: Selector(s)) ? o.value(forKey: s) : nil }
        func chercher(_ x: Any) -> Bool {
            n += 1; guard n < 5000, let e = x as? NSObject else { return false }
            let noms = ["accessibilityLabel", "accessibilityTitle"].compactMap { lire(e, $0) as? String }.filter { !$0.isEmpty }, r = lire(e, "accessibilityRole") as? String ?? ""
            if ["AXButton", "AXCheckBox", "AXMenuButton", "AXSwitch"].contains(r) {
                vus += noms
                // Le nom d'un interrupteur est porté par le texte voisin : on le vise par son rang.
                if noms.isEmpty { rang += 1; if t == "interrupteur \(rang)" { _ = e.perform(Selector(("accessibilityPerformPress"))); return true } }
                if noms.contains(where: { debut ? $0.hasPrefix(t) : $0 == t }) { _ = e.perform(Selector(("accessibilityPerformPress"))); return true }
            }
            return (lire(e, "accessibilityChildren") as? [Any] ?? []).contains(where: chercher)
        }
        if !chercher(w.contentView as Any) { print("ÉCHEC : bouton « \(t) » introuvable (\(n) éléments). Vus :", vus.prefix(40)) }
    }
}
