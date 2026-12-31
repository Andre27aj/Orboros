import SwiftUI
import OrborosCore

struct OrborosApp: App {
    @StateObject private var m = Moteur()
    @StateObject private var cat = Catalogue()
    @StateObject private var maj = Majeur()
    var body: some Scene {
        Window("Orboros", id: "principale") {
            Racine().environmentObject(m).environmentObject(cat).environmentObject(maj).frame(minWidth: 980, minHeight: 560)
                .task { await maj.surveiller() }
                // Essai de bout en bout : redémarre dès qu'une version est prête.
                .onChange(of: maj.etat) { if maj.etat.redemarrable, Majeur.essai != nil { maj.redemarrer(m) } }
        }
        .defaultSize(width: 1320, height: 820)
        .commands { CommandGroup(replacing: .newItem) { Button("Nouveau salon") { NotificationCenter.default.post(name: .nouveauSalon, object: nil) }.keyboardShortcut("n"); Button("Renommer le salon…") { NotificationCenter.default.post(name: .renommerSalon, object: nil) }.keyboardShortcut("r") } }
        Settings { VueReglages().environmentObject(m).environmentObject(cat).environmentObject(maj) }
    }
}

extension Notification.Name { static let ouvrirSalon = Notification.Name("ouvrirSalon"); static let renommerSalon = Notification.Name("renommerSalon"); static let nouveauSalon = Notification.Name("nouveauSalon"); static let miseEnRoute = Notification.Name("miseEnRoute") }

enum Ecran: Hashable { case dashboard, equipes, memoire, salon(UUID) }

struct Racine: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    @State private var ecran: Ecran?
    @State private var equipe: UUID?
    @State private var creation = false
    @State private var guide = false
    @State private var nom = ""
    @State private var erreur: String?
    @State private var source: URL?
    @State private var copie = false
    @State private var aOublier: Projet?
    @State private var aRenommer: UUID?
    @State private var nouveauNom = ""

    var body: some View {
        base
            .onChange(of: cat.limites) { m.limites = cat.limites }
    }
    private var base: some View {
        NavigationSplitView {
            List(selection: $ecran) {
                Label("Dashboard", systemImage: "chart.bar.fill").tag(Ecran.dashboard)
                Label("Équipes", systemImage: "slider.vertical.3").badge(cat.nouvelles(m.equipes)).tag(Ecran.equipes)
                Label("Mémoire", systemImage: "bookmark.fill").tag(Ecran.memoire)
                Section("Salons") {
                    ForEach(m.projets) { p in
                        HStack {
                            Label(p.nom, systemImage: "number").lineLimit(1)
                            Spacer()
                            if m.enPause.contains(p.id) { Image(systemName: "pause.fill").foregroundStyle(.secondary) }
                            else { ForEach(m.equipe(p.id).membres.filter { m.activite($0.id, p.id).actif }) { Voyant(couleur: $0.teinte.couleur, allume: true) } }
                            if m.accords.contains(where: { $0.projet == p.id }) || m.candidats.contains(where: { $0.projet == p.id }) || m.envois.contains(where: { $0.projet == p.id }) { Image(systemName: "hand.raised.fill").font(.caption).foregroundStyle(Teinte.ambre.couleur).help("Ton accord est demandé") }
                            if !m.enMarche.contains(p.id), p.taches.contains(where: { $0.etat == .aValider }) { Image(systemName: "hand.raised.fill").font(.caption).foregroundStyle(Teinte.ambre.couleur).help("Quelque chose à valider") }
                        }
                        .tag(Ecran.salon(p.id))
                        .contextMenu {
                            Button("Renommer…") { NotificationCenter.default.post(name: .renommerSalon, object: p.id) }
                            Button("Ouvrir le dossier") { NSWorkspace.shared.open(URL(fileURLWithPath: p.source ?? p.dossier)) }
                            Button("Retirer le salon…") { aOublier = p }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(Console.rail)
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    BandeauMaj()
                    Button { creation = true } label: { Label("Nouveau salon", systemImage: "plus").frame(maxWidth: .infinity) }.controlSize(.large)
                }.padding(12)
            }
        } detail: {
            if m.premierDepart && !m.reglages.guideVu || guide { MiseEnRoute { guide = false } } else {
            switch ecran {
            case .dashboard: Dashboard()
            case .equipes: VueEquipes()
            case .memoire: VueMemoire()
            case .salon(let id): if m.projet(id) != nil { Salon(id: id).id(id) } else { Accueil { creation = true } }
            case nil: Accueil { creation = true }
            }
            }
        }
        .onChange(of: cat.trouvees, initial: true) { m.disponibles = cat.trouvees.filter { $0.souci == nil } }
        .task {
            m.modeleInstalle = { cat.ollama = await VraiesIA.modelesOllama() }
            await cat.actualiser(m.reglages.services)
            m.premierLancement(ollama: cat.ollama ?? [])
            // Gemini passe par Chrome : autant qu'il soit déjà prêt, si une équipe s'en sert.
            if m.equipes.contains(where: { $0.membres.contains { $0.ia == .gemini } }) { try? await VraiesIA.preparerChrome() }
        }
        .task { await suivreLimites() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)) { _ in m.reveil() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await cat.lireLimites(); await cat.revenir() } }
        .onReceive(NotificationCenter.default.publisher(for: .ouvrirSalon)) { n in if let id = n.object as? UUID, m.projet(id) != nil { ecran = .salon(id) } }
        .onChange(of: m.enMarche.count) { Task { await cat.lireLimites() } }
        .onChange(of: m.enMarche.isEmpty) { if !m.enMarche.isEmpty { Notifieur.seul.demander() } }
        .onAppear {
            Notifieur.seul.preparer()
            m.prevenir = { [weak m] id, titre, texte in Notifieur.seul.prevenir(id, m?.projet(id)?.nom ?? "", titre, texte) }
        }
        .onAppear { if ecran == nil, let p = m.projets.first { ecran = .salon(p.id) } }
        .onReceive(NotificationCenter.default.publisher(for: .nouveauSalon)) { _ in creation = true }
        .onReceive(NotificationCenter.default.publisher(for: .miseEnRoute)) { _ in guide = true }
        .onChange(of: ecran) { guide = false }
        .onReceive(NotificationCenter.default.publisher(for: .renommerSalon)) { n in
            let id = n.object as? UUID ?? { if case .salon(let x) = ecran { x } else { nil } }()
            if let p = m.projet(id) { nouveauNom = p.nom; aRenommer = p.id }
        }
        .alert("Renommer le salon", isPresented: .init(get: { aRenommer != nil }, set: { if !$0 { aRenommer = nil } })) {
            TextField("Nom", text: $nouveauNom)
            Button("Renommer") { if let id = aRenommer { m.renommer(id, nouveauNom) } }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Le dossier du projet garde son nom.") }
        .sheet(isPresented: $creation, onDismiss: { nom = ""; source = nil }) { nouveau }
        .alert("Création impossible", isPresented: .init(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) { Button("OK") {} } message: { Text(erreur ?? "") }
        .alert("Retirer « \(aOublier?.nom ?? "") » ?", isPresented: .init(get: { aOublier != nil }, set: { if !$0 { aOublier = nil } })) {
            Button("Retirer", role: .destructive) { if let p = aOublier { m.oublier(p.id) } }
            Button("Annuler", role: .cancel) {}
        } message: { Text(aOublier?.source == nil ? "La discussion va à la corbeille. Le dossier du projet reste sur ton Mac." : "La discussion et la copie de travail vont à la corbeille, avec les changements pas encore appliqués. Ton vrai dossier reste tel quel.") }
    }

    private func suivreLimites() async {
        while !Task.isCancelled {
            if NSApp.isActive || !m.enMarche.isEmpty || cat.limites.isEmpty { await cat.lireLimites() }
            let pause: Double = m.enMarche.isEmpty ? 180 : 75
            try? await Task.sleep(for: .seconds(pause))
        }
    }
    private var nouveau: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Nouveau salon").font(.system(size: 20, weight: .bold))
            Form {
                TextField("Projet", text: $nom).onSubmit(creer)
                LabeledContent("Dossier") {
                    HStack {
                        Text(source.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "Nouveau dossier").lineLimit(1).truncationMode(.middle)
                        if source != nil { Button { source = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).help("Revenir à un nouveau dossier").accessibilityLabel("Revenir à un nouveau dossier") }
                        Button("Projet existant…", action: choisir)
                    }
                }
                Picker("Équipe", selection: .init(get: { equipe ?? m.equipes.first?.id }, set: { equipe = $0 })) { ForEach(m.equipes) { Text($0.nom).tag(UUID?.some($0.id)) } }
            }
            if let e = m.equipes.first(where: { $0.id == equipe }) ?? m.equipes.first {
                HStack(spacing: 14) { ForEach(e.membres) { x in HStack(spacing: 6) { Logo(carte: x.carte, taille: 16); Text(x.nom).font(.callout).lineLimit(1) } } }
            }
            Text(source == nil ? "Un salon correspond à un projet, avec son dossier dans \(m.reglages.dossierProjets)." : "L'équipe travaille sur une copie. Ton dossier ne change que quand tu appliques ses changements, et tu peux annuler. Les fichiers cachés et les clés reconnues à leur nom ne sont pas copiés, mais les IA de l'équipe peuvent lire le reste.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack { if copie { ProgressView().controlSize(.small); Text("Copie du dossier").font(.callout).foregroundStyle(.secondary) }; Spacer(); Button("Annuler", role: .cancel) { creation = false }.keyboardShortcut(.cancelAction).disabled(copie); Button("Créer", action: creer).keyboardShortcut(.defaultAction).disabled(copie || nom.trimmingCharacters(in: .whitespaces).isEmpty) }
        }.padding(24).frame(width: 460)
    }
    private func choisir() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Choisir"
        guard p.runModal() == .OK, let u = p.url else { return }
        source = u; if nom.trimmingCharacters(in: .whitespaces).isEmpty { nom = u.lastPathComponent }
    }
    private func creer() {
        let n = nom.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !copie else { return }
        if let s = source {
            copie = true
            Task {
                defer { copie = false; creation = false }
                do { ecran = .salon(try await m.creerDepuis(s, n, equipe: equipe)) } catch { erreur = error.localizedDescription }
            }
            return
        }
        creation = false
        do { ecran = .salon(try m.creer(n, equipe: equipe)) } catch { erreur = error.localizedDescription }
    }
}

struct Accueil: View {
    @EnvironmentObject var m: Moteur
    var creer: () -> Void
    var body: some View {
        VStack(spacing: 30) {
            HStack(spacing: 10) {
                ForEach(Array((m.equipes.first?.membres ?? []).prefix(6).enumerated()), id: \.element.id) { i, a in
                    VStack(spacing: 0) {
                        a.teinte.couleur.frame(height: 6)
                        VStack(spacing: 14) { Logo(carte: a.carte, taille: 36); Jauge(niveau: [0.75, 0.4, 0.9, 0.55, 0.7, 0.35][i], couleur: a.teinte.couleur, segments: 14).frame(width: 42, height: 130) }.padding(.vertical, 18).frame(width: 92)
                    }.background(a.teinte.surface).clipShape(RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(a.teinte.couleur.opacity(0.6), lineWidth: 1.5) }.fixedSize()
                }
            }
            VStack(spacing: 8) {
                Text("Ton équipe est prête").font(.system(size: 28, weight: .bold))
                Text("Crée un salon et décris ce que tu veux. Ils en discutent, se partagent le travail et te livrent.").font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)
            }
            Button("Créer un salon", action: creer).buttonStyle(Touche(couleur: Teinte.bleu.couleur))
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Console.fond)
    }
}

struct VueReglages: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    var body: some View {
        Form {
            Section {
                ForEach($m.reglages.services) { $s in LigneService(service: $s) { retirer(s) } }
                Menu("Ajouter un service") {
                    ForEach(Service.connus) { c in Button(c.nom) { m.reglages.services.append(Service(nom: c.nom, adresse: c.adresse)) } }
                    Divider()
                    Button("Autre…") { m.reglages.services.append(Service(nom: "Mon service", adresse: "https://")) }
                }.fixedSize()
            } header: { Text("Services en ligne") } footer: {
                Text("N'importe quel service au format OpenAI. Tes clés restent dans le trousseau de ton Mac. Attention : ces services facturent chaque appel sur ton compte.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            SectionMaj()
            Section("Aide") { LabeledContent("Quelles IA sont prêtes sur ce Mac ?") { Button("Revoir la mise en route") { NotificationCenter.default.post(name: .miseEnRoute, object: nil) } } }
            Section("Projets") {
                LabeledContent("Dossier des nouveaux projets") { HStack { Text(m.reglages.dossierProjets).lineLimit(1).truncationMode(.middle); Button("Choisir…", action: choisir) } }
            }
            Section {
                Toggle("Aller vite pour les petites demandes", isOn: $m.reglages.modeRapide)
                Toggle("Le chef peut proposer de recruter", isOn: $m.reglages.recrutement)
            } header: { Text("Travail") } footer: { Text("Une image ou un texte court se fait sans débat ni bilan. Les vrais projets passent toujours par toute l'équipe. Une recrue n'arrive jamais sans ton accord.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }
            Section {
                Toggle("Proposer de tester le code produit", isOn: $m.reglages.proposerTests)
                Toggle("Le chef peut proposer des commandes", isOn: $m.reglages.commandes)
            } header: { Text("Code") } footer: { Text("Compiler, installer, publier… Seul le chef d'équipe peut le faire. Chaque commande s'affiche en entier et attend ton accord.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading) }
            Section("Limites") {
                Stepper("Appels maximum par demande : \(m.reglages.appelsMax)", value: $m.reglages.appelsMax, in: 10...200, step: 10)
                Picker("Session presque pleine", selection: $m.reglages.relais) { Text("Une autre IA prend le relais").tag(Reglages.Relais.autre); Text("Attendre qu'elle reparte").tag(Reglages.Relais.attendre); Text("Continuer quand même").tag(Reglages.Relais.rien) }
                if m.reglages.relais != .rien {
                    Stepper("À partir de \(m.reglages.seuilRelais) %", value: $m.reglages.seuilRelais, in: 60...99, step: 5)
                    Text("Le relais vient d'une IA déjà dans le salon ou d'un modèle Ollama. S'il n'y en a pas, l'équipe attend.").font(.caption).foregroundStyle(.secondary)
                }
                Stepper("Alerte quand une session dépasse \(m.reglages.alerteSession) %", value: $m.reglages.alerteSession, in: 50...95, step: 5)
            }
        }.formStyle(.grouped).frame(width: 560, height: 540)
    }
    private func retirer(_ s: Service) { Trousseau.ecrire("", s.id); m.reglages.services.removeAll { $0.id == s.id } }
    private func choisir() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
        if p.runModal() == .OK, let u = p.url { m.reglages.dossierProjets = (u.path as NSString).abbreviatingWithTildeInPath }
    }
}

struct LigneService: View {
    @EnvironmentObject var cat: Catalogue
    @Binding var service: Service
    var retirer: () -> Void
    @State private var cle = ""
    @State private var enregistree = false
    @State private var sur = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { TextField("Nom", text: $service.nom).labelsHidden().fontWeight(.semibold); Button(role: .destructive) { sur = true } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("Retirer ce service") }
            TextField("Adresse", text: $service.adresse)
            HStack {
                SecureField("Clé", text: $cle, prompt: Text(enregistree ? "Clé enregistrée" : service.local ? "Facultative sur ce Mac" : "Colle ta clé ici"))
                Button("Enregistrer et tester") {
                    if !cle.isEmpty { enregistree = Trousseau.ecrire(cle, service.id); cle = "" }
                    Task { await cat.tester(service) }
                }
            }
            if let e = cat.erreurs[service.id] { Label(e, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(EtatTache.echec.couleur) }
            else if let n = cat.services[service.id]?.count { Label("Connecté, \(n) modèles disponibles", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(Teinte.vert.couleur) }
        }
        .onAppear { enregistree = Trousseau.lire(service.id) != nil }
        .confirmationDialog("Retirer « \(service.nom) » et sa clé ?", isPresented: $sur) { Button("Retirer", role: .destructive, action: retirer) } message: { Text("Les membres qui l'utilisent devront changer d'IA.") }
    }
}

func court(_ n: Int) -> String {
    let f = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR"))
    if n >= 999_950 { return (Double(n) / 1_000_000).formatted(f) + " M" }
    if n >= 1000 { return (Double(n) / 1000).formatted(f) + " k" }
    return "\(n)"
}
