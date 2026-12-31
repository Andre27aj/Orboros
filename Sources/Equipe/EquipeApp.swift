import SwiftUI
import EquipeCore

struct EquipeApp: App {
    @StateObject private var m = Moteur()
    var body: some Scene {
        Window("Équipe", id: "principale") {
            Racine().environmentObject(m).frame(minWidth: 980, minHeight: 560)
        }
        .defaultSize(width: 1320, height: 820)
        .commands { CommandGroup(replacing: .newItem) { Button("Nouveau salon") { NotificationCenter.default.post(name: .nouveauSalon, object: nil) }.keyboardShortcut("n") } }
        Settings { VueReglages().environmentObject(m) }
    }
}

extension Notification.Name { static let nouveauSalon = Notification.Name("nouveauSalon") }

enum Ecran: Hashable { case dashboard, salon(UUID) }

struct Racine: View {
    @EnvironmentObject var m: Moteur
    @State private var ecran: Ecran?
    @State private var creation = false
    @State private var nom = ""
    @State private var erreur: String?
    @State private var aOublier: Projet?

    var body: some View {
        NavigationSplitView {
            List(selection: $ecran) {
                Label("Dashboard", systemImage: "chart.bar.fill").tag(Ecran.dashboard)
                Section("Salons") {
                    ForEach(m.projets) { p in
                        HStack {
                            Label(p.nom, systemImage: "number").lineLimit(1)
                            Spacer()
                            if m.enPause.contains(p.id) { Image(systemName: "pause.fill").foregroundStyle(.secondary) }
                            else { ForEach(Agent.allCases.filter { m.activite($0, p.id).actif }) { Voyant(couleur: $0.couleur, allume: true) } }
                            if !m.enMarche.contains(p.id), p.taches.contains(where: { $0.etat == .aValider }) { Image(systemName: "hand.raised.fill").font(.caption).foregroundStyle(Agent.mistral.couleur).help("Quelque chose à valider") }
                        }
                        .tag(Ecran.salon(p.id))
                        .contextMenu {
                            Button("Ouvrir le dossier") { NSWorkspace.shared.open(URL(fileURLWithPath: p.dossier)) }
                            Button("Retirer le salon…") { aOublier = p }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden).background(Console.rail)
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
            .safeAreaInset(edge: .bottom) {
                Button { creation = true } label: { Label("Nouveau salon", systemImage: "plus").frame(maxWidth: .infinity) }.controlSize(.large).padding(12)
            }
        } detail: {
            switch ecran {
            case .dashboard: Dashboard()
            case .salon(let id): if m.projet(id) != nil { Salon(id: id).id(id) } else { Accueil { creation = true } }
            case nil: Accueil { creation = true }
            }
        }
        // Les images et Gemini passent par Chrome : autant qu'il soit déjà prêt.
        .task { try? await VraiesIA.preparerChrome() }
        .onAppear { if ecran == nil, let p = m.projets.first { ecran = .salon(p.id) } }
        .onReceive(NotificationCenter.default.publisher(for: .nouveauSalon)) { _ in creation = true }
        .alert("Nouveau salon", isPresented: $creation) {
            TextField("Nom du projet", text: $nom)
            Button("Créer") {
                let n = nom.trimmingCharacters(in: .whitespaces); nom = ""
                guard !n.isEmpty else { return }
                do { ecran = .salon(try m.creer(n)) } catch { erreur = error.localizedDescription }
            }
            Button("Annuler", role: .cancel) { nom = "" }
        } message: { Text("Un salon correspond à un projet, avec son dossier dans Perso/Code/Equipe-projets.") }
        .alert("Création impossible", isPresented: .init(get: { erreur != nil }, set: { if !$0 { erreur = nil } })) { Button("OK") {} } message: { Text(erreur ?? "") }
        .alert("Retirer « \(aOublier?.nom ?? "") » ?", isPresented: .init(get: { aOublier != nil }, set: { if !$0 { aOublier = nil } })) {
            Button("Retirer", role: .destructive) { if let p = aOublier { m.oublier(p.id) } }
            Button("Annuler", role: .cancel) {}
        } message: { Text("La discussion va à la corbeille. Le dossier du projet reste sur ton Mac.") }
    }
}

struct Accueil: View {
    var creer: () -> Void
    var body: some View {
        VStack(spacing: 30) {
            HStack(spacing: 10) {
                ForEach(Array(zip(Agent.allCases, [0.75, 0.4, 0.9, 0.55])), id: \.0) { a, n in
                    VStack(spacing: 0) {
                        a.couleur.frame(height: 6)
                        VStack(spacing: 14) { Logo(agent: a, taille: 36); Jauge(niveau: n, couleur: a.couleur, segments: 14).frame(width: 42, height: 130) }.padding(.vertical, 18).frame(width: 92)
                    }.background(a.surface).clipShape(RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(a.couleur.opacity(0.6), lineWidth: 1.5) }.fixedSize()
                }
            }
            VStack(spacing: 8) {
                Text("Ton équipe est prête").font(.system(size: 28, weight: .bold))
                Text("Crée un salon et décris ce que tu veux. Ils en discutent, se partagent le travail et te livrent.").font(.system(size: 14)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)
            }
            Button("Créer un salon", action: creer).buttonStyle(Touche(couleur: Agent.gemini.couleur))
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Console.fond)
    }
}

struct VueReglages: View {
    @EnvironmentObject var m: Moteur
    private let modeles = ["haiku", "sonnet", "opus"]
    var body: some View {
        Form {
            Section("Modèles") {
                Picker("Claude, chef d'équipe", selection: $m.reglages.modeleChef) { ForEach(modeles, id: \.self) { Text($0.capitalized) } }
                Picker("Directeur artistique", selection: $m.reglages.modeleArtiste) { ForEach(modeles, id: \.self) { Text($0.capitalized) } }
                TextField("Mistral (nom dans Ollama)", text: $m.reglages.modeleMistral)
            }
            Section {
                Picker("Gemini répond par", selection: $m.reglages.geminiParChrome) { Text("Chrome").tag(true); Text("Ligne de commande").tag(false) }
            } footer: { Text("Les images passent toujours par Chrome. La ligne de commande est plus rapide pour le texte et donne les vrais tokens, mais il faut d'abord connecter « gemini » dans le Terminal.").font(.caption).foregroundStyle(.secondary) }
            Section("Limites") {
                Stepper("Appels maximum par demande : \(m.reglages.appelsMax)", value: $m.reglages.appelsMax, in: 10...200, step: 10)
                Stepper("Alerte au-delà de \(court(m.reglages.alerteTokensJour)) tokens par jour", value: $m.reglages.alerteTokensJour, in: 1_000_000...100_000_000, step: 1_000_000)
            }
        }.formStyle(.grouped).frame(width: 480).fixedSize(horizontal: false, vertical: true)
    }
}

func court(_ n: Int) -> String {
    let f = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR"))
    if n >= 999_950 { return (Double(n) / 1_000_000).formatted(f) + " M" }
    if n >= 1000 { return (Double(n) / 1000).formatted(f) + " k" }
    return "\(n)"
}
