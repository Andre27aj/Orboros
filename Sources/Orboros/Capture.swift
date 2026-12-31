import SwiftUI
import OrborosCore

/// Outil de vérification : Orboros --capture <données> <projets> <sortie> dessine les écrans dans des PNG, sans toucher aux vrais salons.
@MainActor
enum Capture {
    static func lancer(_ a: [String]) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let m = Moteur(stock: Stockage(racine: URL(fileURLWithPath: a[0]), projets: URL(fileURLWithPath: a[1])))
        let sortie = URL(fileURLWithPath: a[2])
        let cat = Catalogue()
        Task { await cat.actualiser([]) }
        RunLoop.main.run(until: Date().addingTimeInterval(2))
        Task { await cat.lireLimites() }; RunLoop.main.run(until: Date().addingTimeInterval(9))
        for sombre in [false, true] {
            let s = sombre ? "sombre" : "clair"
            image(Dashboard().environmentObject(m).environmentObject(cat), 980, 1150, sombre, sortie.appendingPathComponent("dashboard-\(s).png"))
            if let p = m.projets.first {
                image(Salon(id: p.id, joints: (p.messages.compactMap(\.fichiers).first ?? []).map { URL(fileURLWithPath: p.dossier).appendingPathComponent($0) }).environmentObject(m).environmentObject(cat), 1100, 900, sombre, sortie.appendingPathComponent("salon-\(s).png"))
                if let x = m.equipe(p.id).chef { image(ReglageMembre(id: p.id, membre: x.id).environmentObject(m).environmentObject(cat), 340, 420, sombre, sortie.appendingPathComponent("membre-\(s).png")) }
            }
        }
        let a = Accord(projet: UUID(), titre: "Calculer l'addition", commande: "node --test tests/addition.test.js", raison: "Vérifie que les totaux et la TVA sont justes.")
        for s in [false, true] { image(CarteAccord(accord: a) { _, _ in }.padding(20), 700, 300, s, sortie.appendingPathComponent("accord-\(s ? "sombre" : "clair").png")) }
        var vraie = Accord(projet: UUID(), titre: "Claude", commande: "sh ./build.sh --install && gh release create v1.5.1 build/NotchIsland.zip", raison: "Compile NotchIsland, remplace la version installée, puis met la 1.5.1 en ligne."); vraie.dossier = NSHomeDirectory() + "/Projets/NotchIsland"; vraie.enAttente = 2
        for s in [false, true] { image(VStack(spacing: 0) { CarteAccord(accord: vraie) { _, _ in }.padding(20); BandeauCommandes {} }, 700, 430, s, sortie.appendingPathComponent("commande-\(s ? "sombre" : "clair").png")) }
        let recrue = Candidat(projet: UUID(), membre: Membre(nom: "Équilibreur de combats", role: "Tu calcules la durée et le risque de chaque combat, puis tu rends un tableau des étages trop durs.", ia: .ollama, modele: "phi4:14b", teinte: .violet, symbole: "gamecontroller.fill", talents: [.texte]), raison: "Personne ici ne sait simuler tes combats, et tes données resteraient sur ton Mac.", installer: "phi4:14b", go: 9.1)
        m.garderRole(recrue.membre)
        for s in [false, true] {
            let n = s ? "sombre" : "clair"
            image(CarteRecrue(candidat: recrue, chef: "Claude") { _, _ in }.padding(20).environmentObject(m).environmentObject(cat), 640, 400, s, sortie.appendingPathComponent("recrue-\(n).png"))
            image(NouveauMembre(type: { _ in recrue.membre }, ajouter: { _ in }).environmentObject(m).environmentObject(cat), 560, 640, s, sortie.appendingPathComponent("nouveau-\(n).png"))
        }
        m.souvenirs = [Souvenir("Toujours en français"), Souvenir("J'aime les couleurs vives et les mises en page simples", salon: "Café Lune")]
        image(VueMemoire().environmentObject(m), 900, 520, false, sortie.appendingPathComponent("memoire.png"))
        if let p = m.projets.first, let f = p.messages.compactMap(\.livres).first {
            let d = URL(fileURLWithPath: p.dossier)
            for x in f { image(Apercu(livre: Livre(url: d.appendingPathComponent(x), dossier: d)), 980, 640, false, sortie.appendingPathComponent("apercu-\(x.replacingOccurrences(of: "/", with: "-")).png")) }
        }
        if let p = m.projets.first(where: { $0.source != nil }) {
            Task { await m.actualiserChangements(p.id) }; RunLoop.main.run(until: Date().addingTimeInterval(1))
            for s in [false, true] {
                image(Salon(id: p.id).environmentObject(m).environmentObject(cat), 1100, 900, s, sortie.appendingPathComponent("existant-\(s ? "sombre" : "clair").png"))
                image(VueChangements(id: p.id, m.changements[p.id] ?? []).environmentObject(m), 1040, 640, s, sortie.appendingPathComponent("changements-\(s ? "sombre" : "clair").png"))
            }
        }
        for s in [false, true] { image(VueEquipes().environmentObject(m).environmentObject(cat), 1060, 1320, s, sortie.appendingPathComponent("equipes-\(s ? "sombre" : "clair").png")) }
        Task { await cat.verifierClaude() }; RunLoop.main.run(until: Date().addingTimeInterval(1))
        var e = Envoi(projet: UUID(), auteur: recrue.membre.carte, sorte: .issue); e.depot = "moi/mon-jeu"; e.titre = "Le boss de l'étage 12 est trop long"; e.corps = "Le combat dure 6 minutes en moyenne, contre 2 pour les autres étages.\n\nProposition : baisser sa vie de 30 %."; e.visible = true
        var f = Envoi(projet: UUID(), auteur: recrue.membre.carte, sorte: .drive); f.fichiers = ["docs/histoire.md", "images/potion.png"]
        for s in [false, true] {
            let n = s ? "sombre" : "clair"
            image(VStack(spacing: 20) { CarteEnvoi(envoi: e, projet: "Mon jeu") { _ in }; CarteEnvoi(envoi: f, projet: "Mon jeu") { _ in } }.padding(20), 700, 560, s, sortie.appendingPathComponent("envoi-\(n).png"))
            image(MiseEnRoute {}.environmentObject(m).environmentObject(cat), 860, 620, s, sortie.appendingPathComponent("route-\(n).png"))
            image(MiseEnRoute {}.environmentObject(m).environmentObject(Catalogue()), 860, 760, s, sortie.appendingPathComponent("route-vide-\(n).png"))
        }
        image(Accueil {}.environmentObject(m), 800, 500, false, sortie.appendingPathComponent("accueil.png"))
        image(VueReglages().environmentObject(m).environmentObject(cat).environmentObject(Majeur()), 560, 640, false, sortie.appendingPathComponent("reglages.png"))
    }
    private static func image<V: View>(_ v: V, _ l: CGFloat, _ h: CGFloat, _ sombre: Bool, _ u: URL) {
        let w = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: l, height: h), styleMask: [.titled], backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: sombre ? .darkAqua : .aqua)
        let vue = NSHostingView(rootView: v.frame(width: l, height: h).background(Color(nsColor: .windowBackgroundColor)))
        w.contentView = vue
        w.orderBack(nil); w.makeFirstResponder(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        vue.layoutSubtreeIfNeeded()
        if let r = vue.bitmapImageRepForCachingDisplay(in: vue.bounds) {
            vue.cacheDisplay(in: vue.bounds, to: r)
            try? r.representation(using: .png, properties: [:])?.write(to: u)
        }
        w.orderOut(nil)
    }
}
