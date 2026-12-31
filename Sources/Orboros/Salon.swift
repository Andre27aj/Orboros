import SwiftUI
import OrborosCore

struct Salon: View {
    @EnvironmentObject var m: Moteur
    let id: UUID
    @StateObject private var dictee = Dictee()
    @State private var texte = ""
    @State private var panneau = true
    @State private var aRefaire: Tache?
    @State private var remarque = ""
    @State private var joints: [URL] = []
    @State private var survol = false
    @State private var erreur: String?
    @State private var apercu: Livre?
    @State private var relire = false
    @FocusState private var saisie: Bool

    init(id: UUID, joints: [URL] = []) { self.id = id; _joints = State(initialValue: joints) }

    private var p: Projet { m.projet(id) ?? Projet(nom: "", dossier: "/") }
    private var marche: Bool { m.enMarche.contains(id) }
    private var pause: Bool { m.enPause.contains(id) }

    var body: some View {
        HStack(spacing: 0) {
            conversation
            if panneau {
                Rectangle().fill(Console.trait).frame(width: 1)
                Panneau(id: id, montrer: montrer, relire: { relire = true }).frame(width: 372)
            }
        }
        .background(Console.fond)
        .navigationTitle(p.nom)
        .navigationSubtitle(pause ? "En pause" : marche ? "L'équipe travaille" : "")
        .toolbar {
            if marche {
                Button { m.pause(id) } label: { Label(pause ? "Reprendre" : "Pause", systemImage: pause ? "play.fill" : "pause.fill") }.help(pause ? "Reprendre" : "Mettre en pause après l'étape en cours")
            }
            Button { NotificationCenter.default.post(name: .renommerSalon, object: id) } label: { Label("Renommer", systemImage: "pencil") }.help("Renommer le salon")
            Button { NSWorkspace.shared.open(URL(fileURLWithPath: p.source ?? p.dossier)) } label: { Label("Dossier", systemImage: "folder") }.help("Ouvrir le dossier du projet")
            Button { panneau.toggle() } label: { Label("Console", systemImage: "slider.vertical.3") }.help("Afficher ou masquer la console")
        }
        .onAppear { saisie = true }
        .onDisappear { dictee.arreter() }
        .alert("Dictée", isPresented: .init(get: { dictee.erreur != nil }, set: { if !$0 { dictee.erreur = nil } })) { Button("OK") {} } message: { Text(dictee.erreur ?? "") }
        .task { if !marche { await m.actualiserChangements(id) } }
        .sheet(item: $apercu) { Apercu(livre: $0) }
        .sheet(isPresented: $relire) { VueChangements(id: id, changements).environmentObject(m) }
        .alert("Refaire « \(aRefaire?.titre ?? "") »", isPresented: .init(get: { aRefaire != nil }, set: { if !$0 { aRefaire = nil } })) {
            TextField("Ce qu'il faut changer", text: $remarque)
            Button("Refaire") { if let t = aRefaire { m.refaire(t.id, id, remarque: remarque) }; remarque = "" }
            Button("Annuler", role: .cancel) { remarque = "" }
        }
    }

    private var conversation: some View {
        fil.overlay {
            if survol {
                RoundedRectangle(cornerRadius: 14).fill(Console.fond.opacity(0.92))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Teinte.bleu.couleur, style: StrokeStyle(lineWidth: 2, dash: [8, 6])) }
                    .overlay { VStack(spacing: 12) { Image(systemName: "arrow.down.doc.fill").font(.system(size: 34)); Text("Dépose tes fichiers ici").font(.system(size: 16, weight: .semibold)) }.foregroundStyle(Teinte.bleu.couleur) }
                    .padding(14).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { l, _ in ajouter(l); return !l.isEmpty } isTargeted: { survol = $0 }
        .alert("Fichiers", isPresented: .init(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) { Button("OK") {} } message: { Text(erreur ?? "") }
    }
    private func ajouter(_ l: [URL]) {
        for u in l where u.isFileURL && !joints.contains(u) { joints.append(u) }
        saisie = true
    }
    private func choisir() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false; p.prompt = "Joindre"
        if p.runModal() == .OK { ajouter(p.urls) }
    }

    private var fil: some View {
        VStack(spacing: 0) {
            ScrollViewReader { s in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        if p.messages.isEmpty { vide }
                        ForEach(p.messages) { x in Ligne(message: x, dossier: p.dossier, tache: validation(x), serie: x.tache.flatMap { m.serieEnAttente($0, id) }, serieAValider: x.serie.map { s in p.taches.contains { $0.serie == s && $0.etat == .aValider } } ?? false, validerSerie: { m.validerSerie($0, id) }, occupe: marche, valider: { m.valider($0.id, id) }, refaire: { aRefaire = $0 }, troisD: { m.passerEn3D($0.id, id) }, transparente: { Detourage.estTransparente($0.fichier ?? "") ? m.viderTrous($0.id, id) : m.rendreTransparente($0.id, id) }, montrer: montrer) }
                        ForEach(m.equipe(id).membres.filter { m.activite($0.id, id).actif }) { a in EnTrain(membre: a, activite: m.activite(a.id, id), pause: pause) }
                        ForEach(m.accords.filter { $0.projet == id }) { a in CarteAccord(accord: a) { m.repondre(a.id, $0, toujours: $1) }.padding(.leading, 48) }
                        ForEach(m.candidats.filter { $0.projet == id }) { c in CarteRecrue(candidat: c, chef: m.equipe(id).chef?.nom ?? "Le chef") { m.decider(c.id, $0, $1) }.padding(.leading, 48) }
                        ForEach(m.envois.filter { $0.projet == id }) { e in CarteEnvoi(envoi: e, projet: p.nom) { m.decider(e.id, $0) }.padding(.leading, 48) }
                        if marche { ForEach(m.installations.sorted { $0.key < $1.key }, id: \.key) { k, v in ProgresModele(modele: k, avance: v).padding(.leading, 48) } }
                        if !marche { decisions.padding(.leading, 48) }
                        Color.clear.frame(height: 1).id("bas")
                    }.padding(.horizontal, 28).padding(.vertical, 26).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(.bottom)
                .onChange(of: m.accords.count) { withAnimation(.easeOut(duration: 0.2)) { s.scrollTo("bas", anchor: .bottom) } }
                .onChange(of: m.envois.count) { withAnimation(.easeOut(duration: 0.2)) { s.scrollTo("bas", anchor: .bottom) } }
                .onChange(of: m.candidats.count) { withAnimation(.easeOut(duration: 0.2)) { s.scrollTo("bas", anchor: .bottom) } }
                .onChange(of: marche) { withAnimation(.easeOut(duration: 0.2)) { s.scrollTo("bas", anchor: .bottom) } }
                .onChange(of: p.messages.count) { withAnimation(.easeOut(duration: 0.2)) { s.scrollTo("bas", anchor: .bottom) } }
            }
            Rectangle().fill(Console.trait).frame(height: 1)
            if m.commandesAcceptees.contains(id) { BandeauCommandes { m.redemanderCommandes(id) } }
            if !joints.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(joints, id: \.self) { u in Etiquette(url: u) { joints.removeAll { $0 == u } } } }.padding(.horizontal, 16).padding(.top, 12)
                }
            }
            if !appelables.isEmpty {
                HStack(spacing: 8) {
                    ForEach(appelables) { x in
                        Button { appeler(x) } label: { HStack(spacing: 6) { Logo(carte: x.carte, taille: 16); Text(x.nom).font(.system(size: 12, weight: .medium)).lineLimit(1) }.padding(.horizontal, 10).padding(.vertical, 7).background(x.teinte.surface, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle()) }
                            .buttonStyle(.plain).help("Parler seulement à \(x.nom)")
                    }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 16).padding(.top, 12)
            }
            HStack(alignment: .bottom, spacing: 10) {
                Button(action: choisir) { Image(systemName: "paperclip").font(.system(size: 16, weight: .medium)).frame(width: 34, height: 38).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Joindre des fichiers, ou glisse-les dans la conversation").accessibilityLabel("Joindre des fichiers")
                TextField(marche ? "Ajoute une remarque, l'équipe la lira après son travail en cours" : "Écris à l'équipe, ou @ pour une seule IA", text: $texte, axis: .vertical)
                    .textFieldStyle(.plain).lineLimit(1...8).focused($saisie).font(.system(size: 14))
                    // Sinon le champ avale le fichier déposé et écrit son chemin.
                    .disabled(survol)
                    .onSubmit(envoyer).padding(.horizontal, 14).padding(.vertical, 11)
                    .background(Console.creux, in: RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(saisie ? Teinte.bleu.couleur : Console.trait, lineWidth: saisie ? 1.5 : 1) }
                if marche {
                    Button { m.arreter(id) } label: { Label("Interrompre", systemImage: "stop.fill") }.buttonStyle(Touche(couleur: teinte(0xC0281F, 0xC93A30)))
                        .keyboardShortcut(".", modifiers: .command).help("Tout arrêter maintenant (⌘.)")
                }
                Button { dictee.basculer($texte) } label: { Image(systemName: dictee.active ? "mic.fill" : "mic").font(.system(size: 16, weight: .medium)).symbolEffect(.pulse, isActive: dictee.active).frame(width: 34, height: 38).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(dictee.active ? EtatTache.echec.couleur : .secondary).keyboardShortcut("d", modifiers: [.command, .shift])
                    .help(dictee.active ? "Arrêter la dictée (⇧⌘D)" : "Dicter ton message (⇧⌘D)").accessibilityLabel(dictee.active ? "Arrêter la dictée" : "Dicter")
                Button("Envoyer", action: envoyer).buttonStyle(Touche(couleur: Teinte.bleu.couleur)).disabled(vierge)
            }.padding(16)
        }.frame(minWidth: 380)
    }

    private var changements: [Changement] { m.changements[id] ?? [] }
    @ViewBuilder private var decisions: some View {
        if p.interrompu {
            let n = p.reprise?.restantes.count ?? 0
            CarteChoix(titre: "Travail interrompu", icone: "pause.circle.fill", texte: n > 0 ? "Il reste \(n) tâche\(n > 1 ? "s" : ""). Ce qui était déjà fini est gardé." : "L'équipe peut reprendre ta dernière demande.", t: .bleu) {
                Button("Reprendre") { m.reprendre(id) }.buttonStyle(Touche(couleur: Teinte.bleu.couleur))
                Button("Laisser tomber") { m.abandonner(id) }
            }
        }
        let l = changements.filter(\.propose).count, tous = changements.count
        if tous > 0 {
            CarteChoix(titre: l > 0 ? "\(l) changement\(l > 1 ? "s" : "") à relire" : "Des fichiers à relire", icone: "doc.badge.gearshape.fill", texte: "Ton dossier n'a pas encore bougé. Regarde ce que l'équipe a préparé, puis choisis ce que tu gardes.", t: .ambre) {
                Button("Relire et appliquer") { relire = true }.buttonStyle(Touche(couleur: teinte(0x1E7F53, 0x26895A)))
            }
        }
    }
    private var vide: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Que doit faire l'équipe ?").font(.system(size: 26, weight: .bold))
            Text(p.source == nil ? "Par exemple : « Fais 5 objets 3D pour mon jeu Roblox, style cartoon très coloré »." : "L'équipe travaille sur une copie de ton dossier. Rien n'y change sans ton accord. Par exemple : « Explique-moi ce projet, puis propose une amélioration ».").font(.system(size: 14)).foregroundStyle(.secondary)
        }.padding(.vertical, 40)
    }
    private func montrer(_ f: String) { let d = URL(fileURLWithPath: p.dossier); apercu = Livre(url: d.appendingPathComponent(f), dossier: d) }
    /// Ce qui est tapé après le dernier @, s'il commence un mot.
    private var debutAppel: String? {
        guard let i = texte.lastIndex(of: "@"), i == texte.startIndex || texte[texte.index(before: i)].isWhitespace else { return nil }
        return String(texte[texte.index(after: i)...])
    }
    private var appelables: [Membre] {
        guard let d = debutAppel else { return [] }
        return m.equipe(id).membres.filter { d.isEmpty || $0.nom.range(of: d, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }
    }
    private func appeler(_ x: Membre) {
        guard let i = texte.lastIndex(of: "@") else { return }
        texte = texte[..<i] + "@\(x.nom) "; saisie = true
    }
    private var vierge: Bool { joints.isEmpty && texte.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private func envoyer() { dictee.arreter(); 
        guard !vierge else { return }
        do { try m.envoyer(texte.trimmingCharacters(in: .whitespacesAndNewlines), id, fichiers: joints); texte = ""; joints = [] }
        catch { erreur = error.localizedDescription }
    }
    /// Les boutons n'apparaissent que sous la dernière image de la tâche.
    private func validation(_ x: Message) -> Tache? {
        guard let i = x.image, let t = p.taches.first(where: { $0.id == x.tache }), t.fichier == i, t.etat == .aValider || t.etat == .finie || t.etat == .echec else { return nil }
        return t
    }
}

struct Ligne: View {
    let message: Message
    let dossier: String
    let tache: Tache?
    var serie: Serie?
    var serieAValider = false
    var validerSerie: (UUID) -> Void = { _ in }
    let occupe: Bool
    var valider: (Tache) -> Void, refaire: (Tache) -> Void, troisD: (Tache) -> Void, transparente: (Tache) -> Void, montrer: (String) -> Void
    @State private var prompt = false

    var body: some View {
        if message.auteur == .systeme {
            VStack(alignment: .leading, spacing: 12) {
                Label(message.texte, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                if let i = message.image { Vignette(chemin: i, legende: "Planche de la série") }
                if serieAValider, let s = message.serie { Button { validerSerie(s) } label: { Label("Tout valider", systemImage: "checkmark.circle.fill") }.buttonStyle(Touche(couleur: teinte(0x1E7F53, 0x26895A))).disabled(occupe) }
            }.padding(.leading, 48)
        } else {
            HStack(alignment: .top, spacing: 16) {
                if case .agent(let a) = message.auteur { Logo(carte: a) }
                else { Image(systemName: "person.crop.circle.fill").resizable().frame(width: 32, height: 32).foregroundStyle(.secondary).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(message.auteur == .moi ? "Toi" : message.nomAuteur).font(.system(size: 14, weight: .semibold))
                        Text(message.date, format: .dateTime.hour().minute()).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    let morceaux = message.texte.components(separatedBy: "\n\n*Prompt :* ")
                    if !morceaux[0].isEmpty { Text(Self.riche(morceaux[0])).font(.system(size: 14)).lineSpacing(4).textSelection(.enabled) }
                    if morceaux.count > 1 {
                        DisclosureGroup("Voir le prompt", isExpanded: $prompt) {
                            Text(morceaux[1]).font(.system(size: 12)).lineSpacing(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                        }.font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if let l = message.fichiers {
                        let u = l.map { URL(fileURLWithPath: dossier).appendingPathComponent($0) }
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(u.filter(Jointes.estImage), id: \.self) { Vignette(chemin: $0.path, hauteur: 200, legende: $0.lastPathComponent) }
                            ForEach(u.filter { !Jointes.estImage($0) }, id: \.self) { Etiquette(url: $0) }
                        }.padding(.top, 6)
                    }
                    if let l = message.livres {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(l.prefix(8), id: \.self) { f in Etiquette(url: URL(fileURLWithPath: dossier).appendingPathComponent(f), aide: "Aperçu de", ouvrir: { montrer(f) }) }
                            if l.count > 8 { Text("et \(l.count - 8) autres, dans la console à droite").font(.system(size: 12)).foregroundStyle(.secondary) }
                        }.padding(.top, 6)
                    }
                    if let i = message.image { Vignette(chemin: i).padding(.top, 8) }
                    if let t = tache { boutons(t).padding(.top, 10) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    @ViewBuilder private func boutons(_ t: Tache) -> some View {
        HStack(spacing: 12) {
            if let s = serie, t.etat.debloque { Button { valider(t) } label: { Label("Valider et créer les \(s.restants.count) autres", systemImage: "checkmark.circle.fill") }.buttonStyle(Touche(couleur: teinte(0x1E7F53, 0x26895A))).disabled(occupe) }
            else if t.etat == .aValider { Button { valider(t) } label: { Label("Valider", systemImage: "checkmark.circle.fill") }.buttonStyle(Touche(couleur: teinte(0x1E7F53, 0x26895A))) }
            else if t.etat == .finie { Label("Validée", systemImage: "checkmark.circle.fill").fontWeight(.semibold).foregroundStyle(Teinte.vert.couleur) }
            Button { refaire(t) } label: { Label("Refaire", systemImage: "arrow.clockwise") }.buttonStyle(Touche(couleur: teinte(0xC4502F, 0xC9523A))).disabled(occupe)
            if let f = t.fichier, Detourage.estTransparente(f) { Button { transparente(t) } label: { Label(Detourage.estVidee(f) ? "Remettre les trous" : "Vider les trous", systemImage: "circle.dashed") }.buttonStyle(Touche(couleur: teinte(0x5B4BC4, 0x6656CF))).disabled(occupe).help(Detourage.estVidee(f) ? "Revient à la version où l'intérieur garde la couleur du fond" : "Rend aussi transparent l'intérieur d'un anneau ou d'une anse. À éviter si le sujet a de vraies zones de la couleur du fond.") }
            if let f = t.fichier, !Detourage.estTransparente(f) { Button { transparente(t) } label: { Label("Fond transparent", systemImage: "square.dashed") }.buttonStyle(Touche(couleur: teinte(0x5B4BC4, 0x6656CF))).disabled(occupe).help("Retire le fond sur ton Mac, sans utiliser de tokens") }
            if t.genre == .image3d && t.etat == .finie { Button { troisD(t) } label: { Label("Créer en 3D dans Roblox Studio", systemImage: "cube.fill") }.buttonStyle(Touche(couleur: teinte(0x1F63DB, 0x2A6BDB))).disabled(occupe) }
        }
    }
    static func riche(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// Le fond habituel derrière une image transparente.
struct Damier: View {
    var body: some View {
        Canvas { c, t in
            c.fill(Path(CGRect(origin: .zero, size: t)), with: .color(Color(white: 0.96)))
            for y in 0...Int(t.height / 12) { for x in 0...Int(t.width / 12) where (x + y) % 2 == 0 { c.fill(Path(CGRect(x: x * 12, y: y * 12, width: 12, height: 12)), with: .color(Color(white: 0.84))) } }
        }.accessibilityHidden(true)
    }
}

struct Vignette: View {
    let chemin: String
    var hauteur: CGFloat = 420
    var legende = "Image créée par l'équipe"
    @State private var image: NSImage?
    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().scaledToFit().background { if Detourage.estTransparente(chemin) { Damier() } }.clipShape(RoundedRectangle(cornerRadius: 10)).frame(maxWidth: 520, maxHeight: hauteur, alignment: .leading)
                    .onTapGesture { NSWorkspace.shared.open(URL(fileURLWithPath: chemin)) }.help("Ouvrir l'image")
                    .accessibilityLabel(legende)
            } else { Label("Image introuvable", systemImage: "photo").foregroundStyle(.secondary) }
        }.onAppear { image = NSImage(contentsOfFile: chemin) }
    }
}

/// Un fichier joint : icône, nom, et une croix tant qu'il n'est pas envoyé.
struct Etiquette: View {
    let url: URL
    var aide = "Ouvrir"
    var ouvrir: (() -> Void)?
    var retirer: (() -> Void)?
    var body: some View {
        HStack(spacing: 8) {
            Button { if let ouvrir { ouvrir() } else { NSWorkspace.shared.open(url) } } label: {
                HStack(spacing: 8) { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 20, height: 20); Text(url.lastPathComponent).font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle).frame(maxWidth: 220) }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("\(aide) \(url.lastPathComponent)")
            if let retirer { Button(action: retirer) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).help("Retirer").accessibilityLabel("Retirer \(url.lastPathComponent)") }
        }
        .padding(.horizontal, 10).padding(.vertical, 7).background(Console.creux, in: RoundedRectangle(cornerRadius: 8)).overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Console.trait) }.fixedSize()
    }
}

struct EnTrain: View {
    let membre: Membre, activite: Activite, pause: Bool
    var body: some View {
        HStack(spacing: 16) {
            Logo(carte: membre.carte)
            Voyant(couleur: membre.teinte.couleur, allume: !pause)
            Text(texte).font(.system(size: 14)).foregroundStyle(.secondary)
        }
    }
    private var texte: String {
        if pause { return "\(membre.nom) est en pause" }
        if case .travaille(let t, _) = activite { return "\(membre.nom) travaille : \(t)" }
        return "\(membre.nom) réfléchit"
    }
}

struct Panneau: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    let id: UUID
    var montrer: (String) -> Void
    var relire: () -> Void = {}
    @State private var ouvert: UUID?
    @State private var retour: Retour?
    var body: some View {
        let taches = m.projet(id)?.taches ?? []
        let e = m.equipeComplete(id), l = e.membres, chef = m.equipe(id).chef?.id, marche = m.enMarche.contains(id)
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: l.count <= 4 ? max(1, l.count) : l.count <= 6 ? 3 : 4)
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Picker("Équipe", selection: .init(get: { e.id }, set: { m.changerEquipe($0, id) })) {
                    ForEach(m.equipes) { Text($0.nom).tag($0.id) }
                    if !m.equipes.contains(where: { $0.id == e.id }) { Text(e.nom).tag(e.id) }
                }
                    .disabled(m.enMarche.contains(id)).help(m.enMarche.contains(id) ? "Attends la fin du travail pour changer d'équipe" : "L'équipe de ce salon")
                LazyVGrid(columns: cols, spacing: 8) {
                    ForEach(l) { a in
                        Button { ouvert = a.id } label: { Tranche(membre: a, chef: a.id == chef, activite: m.activite(a.id, id), limite: a.limite(cat.limites), pause: m.enPause.contains(id), hauteur: l.count > 4 ? 96 : 190, repos: m.auRepos(a.id, id), souci: cat.souci(a, m.reglages.services)) }
                            .buttonStyle(.plain)
                            .popover(isPresented: .init(get: { ouvert == a.id }, set: { if !$0, ouvert == a.id { ouvert = nil } }), arrowEdge: .leading) { ReglageMembre(id: id, membre: a.id).environmentObject(m).environmentObject(cat) }
                    }
                }
                LimitesCourtes(limites: cat.limites.filter { x in l.contains { $0.limite(cat.limites) == x } }, alerte: m.reglages.alerteSession)
                HStack {
                    Menu {
                        let l = Detection.manquantes(cat.trouvees, dans: e).filter { $0.souci == nil }
                        if !l.isEmpty { Section("Trouvées sur ce Mac") { ForEach(l) { t in Button(t.titre) { ouvert = m.inviter(t.membre, id) } } } }
                        Button("Autre…", action: inviter)
                    } label: { Label("Ajouter une IA", systemImage: "plus") }.fixedSize().disabled(marche || l.count >= Equipe.membresMax)
                    Spacer()
                    if m.projet(id)?.surMesure != nil || m.projet(id)?.repos != nil { Button("Revenir à l'équipe d'origine") { ouvert = nil; m.revenirEquipe(id) }.buttonStyle(.link).disabled(marche).help("Annule les changements faits dans ce salon") }
                }
                Text(marche ? "Interromps ou attends la fin pour changer les IA." : "Clique sur un membre pour changer son IA dans ce salon.").font(.system(size: 11)).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text("Tâches").font(.system(size: 14, weight: .semibold)); Spacer()
                        if !taches.isEmpty { Text("\(taches.filter { $0.etat == .finie }.count) sur \(taches.count)").monospacedDigit().foregroundStyle(.secondary) } }
                    if taches.isEmpty { Text("\(e.chef?.nom ?? "Le chef") les ajoutera ici.").foregroundStyle(.secondary) }
                    ForEach(taches.reversed()) { ligne($0) }
                }
                if let p = m.projet(id), let s = p.source {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Dossier du projet").font(.system(size: 14, weight: .semibold))
                        Text((s as NSString).abbreviatingWithTildeInPath).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle).help(s)
                        let n = m.changements[id]?.count ?? 0
                        Button(n == 0 ? "Aucun changement à relire" : "Relire \(n) fichier\(n > 1 ? "s" : "")", action: relire).disabled(n == 0)
                        if let a = p.applications?.last { Button("Annuler les \(a.faits.count) derniers fichiers appliqués") { m.annulerApplication(id) }.disabled(marche).help("Remet ton dossier comme il était avant") }
                    }
                }
                if let l = m.projet(id)?.retours, !l.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Revenir en arrière").font(.system(size: 14, weight: .semibold))
                        ForEach(l.reversed()) { r in
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: 1) { Text(r.commande).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.tail); Text(r.date.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "fr_FR")))).font(.system(size: 11)).foregroundStyle(.secondary) }.help(r.commande)
                                Spacer()
                                Button("Avant") { retour = r }.disabled(marche).help("Remet le dossier comme il était avant cette commande")
                            }
                        }
                    }
                    .confirmationDialog("Remettre le dossier comme avant « \(String(retour?.commande.prefix(80) ?? "")) » ?", isPresented: .init(get: { retour != nil }, set: { if !$0 { retour = nil } })) {
                        Button("Revenir en arrière", role: .destructive) { if let r = retour { m.revenir(r.id, id) } }
                    } message: { Text("Tout ce qui a changé depuis dans ce dossier est retiré, même tes propres modifications. L'état actuel est gardé dans cette liste. Ce qui est en ligne ne change pas.") }
                }
                let f = m.projet(id)?.source == nil ? m.fichiers(id) : []
                if !f.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Fichiers").font(.system(size: 14, weight: .semibold))
                        ForEach(f.prefix(30), id: \.self) { x in
                            Button { montrer(x) } label: {
                                HStack(spacing: 8) { Image(nsImage: NSWorkspace.shared.icon(forFile: (m.projet(id)?.dossier ?? "") + "/" + x)).resizable().frame(width: 16, height: 16); Text(x).font(.system(size: 12)).lineLimit(1).truncationMode(.middle); Spacer(minLength: 0) }.contentShape(Rectangle())
                            }.buttonStyle(.plain).help("Aperçu de \(x)")
                        }
                        if f.count > 30 { Text("et \(f.count - 30) autres dans le dossier du projet").font(.system(size: 11)).foregroundStyle(.secondary) }
                    }
                }
                if m.projet(id)?.testsAcceptes == true {
                    HStack { Text("Les tests se lancent sans te demander.").font(.system(size: 11)).foregroundStyle(.secondary); Spacer(); Button("Me redemander") { m.nePlusAccepterTests(id) }.buttonStyle(.link).font(.system(size: 11)) }
                }
            }.padding(16)
        }.background(Console.rail)
    }
    private func inviter() {
        var x = Membre(nom: "Claude", role: "Tu aides l'équipe selon tes forces.", ia: .claude, modele: "sonnet", teinte: .gris, talents: [.texte, .avis])
        if !cat.claude, let l = Equipe.modeleLocal(cat.ollama ?? []) { x.ia = .ollama; x.modele = l; x.nom = Membre.nomIA(.ollama, l) }
        ouvert = m.inviter(x, id)
    }
    private func ligne(_ t: Tache) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(t.responsable.teinte.couleur).frame(width: 4, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(t.titre).font(.system(size: 13)).lineLimit(2)
                Text(t.responsable.nom).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Label(t.etat.titre, systemImage: t.etat.icone).font(.system(size: 11, weight: .medium)).foregroundStyle(t.etat.couleur)
            if t.etat == .echec { Button { m.refaire(t.id, id, remarque: "") } label: { Image(systemName: "arrow.clockwise") }.buttonStyle(.borderless).disabled(m.enMarche.contains(id)).help("Relancer") }
        }
        .contentShape(Rectangle()).help(t.resultat.coupe(400))
        .contextMenu { if let f = t.fichier { Button("Montrer le fichier") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f)]) } } }
    }
}

/// Les réglages d'un membre pour ce salon seulement.
struct ReglageMembre: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    let id: UUID, membre: UUID
    var body: some View {
        if let x = m.equipeComplete(id).membre(membre) {
            let marche = m.enMarche.contains(id), chef = m.equipe(id).chef?.id == membre, seul = m.equipe(id).membres.allSatisfy { $0.id == membre }
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) { Logo(carte: x.carte, taille: 26); Text(x.nom).font(.system(size: 16, weight: .semibold)); if chef { Couronne() } }
                if let s = cat.souci(x, m.reglages.services) { Label(s, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(EtatTache.echec.couleur) }
                Toggle("Participe à ce salon", isOn: .init(get: { !m.auRepos(membre, id) }, set: { m.reposer(membre, !$0, id) })).toggleStyle(.switch).disabled(seul).help(seul ? "Il faut garder au moins un membre" : "")
                ChoixIA(membre: .init(get: { m.equipeComplete(id).membre(membre) ?? x }, set: { m.regler($0, id) }))
                Toggle("Peut créer des images", isOn: .init(get: { x.sait(.images) }, set: { on in var n = x; if on { n.talents.insert(.images) } else { n.talents.remove(.images) }; m.regler(n, id) }))
                    .toggleStyle(.switch).disabled(!x.ia.dessine).help(x.ia.dessine ? "" : "Seulement Gemini dans Chrome ou Antigravity")
                HStack {
                    Button("Nommer chef") { m.nommerChef(membre, id) }.disabled(chef)
                    Spacer()
                    Button("Retirer du salon", role: .destructive) { m.retirer(membre, id) }.disabled(seul)
                }
                Text("Ces choix ne changent que ce salon. Le rôle et le reste se règlent dans Équipes.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(18).frame(width: 320).disabled(marche)
        }
    }
}

extension EtatTache {
    var icone: String {
        switch self {
        case .aFaire: "circle"; case .enCours: "circle.dotted"; case .relecture: "eye"; case .aValider: "hand.raised.fill"; case .finie: "checkmark.circle.fill"; case .echec: "exclamationmark.triangle.fill"
        }
    }
    var couleur: Color {
        switch self { case .finie: Teinte.vert.couleur; case .echec: teinte(0xC0281F, 0xFF6B60); case .aValider: Teinte.ambre.couleur; case .enCours, .relecture: Teinte.bleu.couleur; case .aFaire: .secondary }
    }
}

/// Toujours visible tant que les commandes partent sans demander.
struct BandeauCommandes: View {
    var redemander: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Label("Les commandes du chef partent sans te demander, jusqu'à la fermeture d'Orboros.", systemImage: "terminal.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(Teinte.ambre.couleur)
            Spacer(minLength: 8)
            Button("Me redemander", action: redemander).controlSize(.small)
        }.padding(.horizontal, 16).padding(.vertical, 8).background(Teinte.ambre.surface)
    }
}
