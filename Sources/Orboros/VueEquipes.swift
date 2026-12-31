import SwiftUI
import OrborosCore

/// Les IA réellement disponibles sur ce Mac.
@MainActor
final class Catalogue: ObservableObject {
    @Published var claude = false
    @Published var chrome = false
    @Published var geminiCLI = false
    /// nil si Ollama ne répond pas.
    @Published var ollama: [String]?
    @Published var services: [UUID: [String]] = [:]
    @Published var erreurs: [UUID: String] = [:]
    @Published var mac = Detection.Resultat()
    /// nil tant qu'on n'a pas vérifié.
    @Published var connexions: Set<Connexion>?
    @Published var claudeConnecte: Bool?
    /// Ce que les abonnements annoncent eux-mêmes.
    @Published var limites: [Limite] = []
    private var limitesLe = Date.distantPast
    func lireLimites() async {
        guard Date().timeIntervalSince(limitesLe) > 30 else { return }
        limitesLe = Date()
        let l = await Limites.lire()
        // Un compteur illisible un instant ne doit pas faire disparaître le dernier connu.
        limites = l + limites.filter { x in !l.contains { $0.source == x.source } && (x.finSession ?? .distantPast) > Date() }
    }
    func verifierClaude() async { claudeConnecte = claude ? await GitHub.claudeConnecte() : nil }
    private var verifieLe = Date.distantPast
    func verifier() async {
        guard Date().timeIntervalSince(verifieLe) > 120 else { return }
        verifieLe = Date(); connexions = await GitHub.connexions()
    }
    @Published private var vues = Set(UserDefaults.standard.stringArray(forKey: "iaVues") ?? [])
    private var derniere = Date.distantPast
    static let modelesClaude = ["haiku", "sonnet", "opus", "fable"]

    func actualiser(_ l: [Service]) async {
        claude = Outils.chemin("claude") != nil
        chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") != nil
        geminiCLI = Outils.chemin("gemini") != nil && VraiesIA.geminiConnecte
        ollama = await VraiesIA.modelesOllama()
        await detecter()
        for s in l { await tester(s) }
    }
    func detecter() async { derniere = Date(); mac = await Detection.chercher() }
    /// Au retour dans l'app : une IA a pu être installée entre-temps.
    func revenir() async {
        guard Date().timeIntervalSince(derniere) > 60 else { return }
        derniere = Date()
        claude = Outils.chemin("claude") != nil; ollama = await VraiesIA.modelesOllama()
        await detecter()
    }
    /// Tout ce que ce Mac sait faire tourner.
    var trouvees: [Trouvee] {
        var l: [Trouvee] = claude ? [Trouvee(.claude, titre: "Claude")] : []
        if claude && chrome { l.append(Trouvee(.gemini, titre: "Gemini, dans Chrome")) }
        if geminiCLI { l.append(Trouvee(.geminiCLI, titre: "Gemini, ligne de commande")) }
        l += [mac.antigravity, mac.codex].compactMap { $0 }
        return l + (ollama ?? []).filter { !$0.contains("embed") }.map { Trouvee(.ollama, $0, titre: $0) }
    }
    /// Prêtes, dans aucune équipe, et jamais montrées au patron.
    func nouvelles(_ e: [Equipe]) -> Int { trouvees.filter { t in t.souci == nil && !vues.contains(t.id) && e.allSatisfy { !Detection.manquantes([t], dans: $0).isEmpty } }.count }
    func marquerVues() {
        let v = vues.union(trouvees.filter { $0.souci == nil }.map(\.id))
        if v != vues { vues = v; UserDefaults.standard.set(Array(v), forKey: "iaVues") }
    }
    func tester(_ s: Service) async {
        do { services[s.id] = try await VraiesIA.modeles(s); erreurs[s.id] = nil }
        catch { services[s.id] = nil; erreurs[s.id] = error.localizedDescription }
    }
    /// Ce qui empêche ce membre de travailler, en clair.
    func souci(_ m: Membre, _ l: [Service]) -> String? {
        switch m.ia {
        case .claude: return claude ? nil : "Claude Code n'est pas installé sur ce Mac."
        case .gemini: return !chrome ? "Google Chrome n'est pas installé." : claude ? nil : "Il faut Claude Code pour conduire Chrome."
        case .antigravity: return mac.antigravity.map(\.souci) ?? (Outils.chemin("agy") == nil ? "Antigravity (agy) n'est pas installé sur ce Mac." : nil)
        case .codex: return mac.codex.map(\.souci) ?? (Outils.chemin("codex") == nil ? "Codex n'est pas installé sur ce Mac." : nil)
        case .geminiCLI: return geminiCLI ? nil : "Lance « gemini » une fois dans le Terminal pour le connecter."
        case .ollama:
            guard let o = ollama else { return "Ollama n'est pas lancé." }
            return m.modele.isEmpty ? "Choisis un modèle." : o.contains(m.modele) ? nil : "« \(m.modele) » n'est pas installé dans Ollama."
        case .service:
            guard let s = l.first(where: { $0.id == m.service }) else { return "Choisis un service, ou ajoutes-en un dans les Réglages." }
            return erreurs[s.id] ?? (m.modele.isEmpty ? "Choisis un modèle." : nil)
        }
    }
}

struct VueEquipes: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    @State private var choisie: UUID?
    @State private var membre: UUID?
    @State private var aSupprimer = false
    @State private var creation = false

    private var i: Int { m.equipes.firstIndex { $0.id == choisie } ?? 0 }
    private var e: Equipe { m.equipes[i] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                tete
                tranches
                trouvees
                if let k = e.membres.firstIndex(where: { $0.id == (membre ?? e.chef?.id) }) {
                    Fiche(membre: lien(e.membres[k].id), equipe: e, chef: { m.equipes[i].chefID = e.membres[k].id }, retirer: { retirer(e.membres[k].id) }).id(e.membres[k].id)
                }
            }.padding(28).frame(maxWidth: 1080, alignment: .leading).frame(maxWidth: .infinity)
        }
        .background(Console.fond).navigationTitle("Équipes")
        // Sans ça, macOS sélectionne le nom de l'équipe dès l'ouverture.
        .onAppear { DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) } }
        .onDisappear { cat.marquerVues() }
        .sheet(isPresented: $creation) { NouveauMembre(type: nouveau, ajouter: brancher) }
        .toolbar { Button { Task { await cat.actualiser(m.reglages.services) } } label: { Label("Actualiser", systemImage: "arrow.clockwise") }.help("Chercher à nouveau les IA disponibles") }
        .confirmationDialog("Supprimer l'équipe « \(e.nom) » ?", isPresented: $aSupprimer) {
            Button("Supprimer", role: .destructive) { let x = i; choisie = nil; membre = nil; m.equipes.remove(at: x) }
        } message: { Text("Ses salons passeront à la première équipe de la liste.") }
    }

    private var tete: some View {
        HStack(spacing: 12) {
            TextField("Nom de l'équipe", text: .init(get: { e.nom }, set: { m.equipes[i].nom = $0 })).textFieldStyle(.plain).font(.system(size: 26, weight: .bold))
            Spacer()
            if m.equipes.count > 1 {
                Picker("Équipe", selection: .init(get: { e.id }, set: { choisie = $0; membre = nil })) { ForEach(m.equipes) { Text($0.nom.isEmpty ? "Sans nom" : $0.nom).tag($0.id) } }.labelsHidden().fixedSize()
            }
            Menu {
                Button("Polyvalente") { ajouter(.polyvalente(ollama: cat.ollama ?? [])) }
                Button("Développement") { ajouter(.developpement()) }
                if let l = Equipe.locale(ollama: cat.ollama ?? []) { Button("100 % local") { ajouter(l) } }
                Button("À partir de zéro") { ajouter(Equipe(nom: "Nouvelle équipe", membres: [nouveau(pour: nil)])) }
                Divider()
                Button("Copier « \(e.nom) »") { ajouter(e.copie()) }
            } label: { Label("Nouvelle équipe", systemImage: "plus") }.fixedSize()
            Button { aSupprimer = true } label: { Image(systemName: "trash") }.disabled(m.equipes.count < 2).help(m.equipes.count < 2 ? "Il faut garder au moins une équipe" : "Supprimer cette équipe")
        }
    }

    private var tranches: some View {
        let l = e.membres, max = l.count >= Equipe.membresMax
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: l.count + (max ? 0 : 1) > 6 ? 5 : Swift.max(4, l.count + 1)), spacing: 12) {
            ForEach(l) { x in
                Button { membre = x.id } label: { tranche(x) }.buttonStyle(.plain)
                    .contextMenu {
                        Button("Nommer chef d'équipe") { m.equipes[i].chefID = x.id }
                        Button("Retirer de l'équipe") { retirer(x.id) }.disabled(l.count < 2)
                    }
            }
            if !max {
                Button { creation = true } label: {
                    VStack(spacing: 10) { Image(systemName: "plus").font(.system(size: 24, weight: .medium)); Text("Ajouter un membre").font(.system(size: 13, weight: .medium)) }
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity).frame(height: 190).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])) }
            }
        }
    }

    /// Ce qui est installé sur le Mac et que cette équipe n'a pas encore.
    @ViewBuilder private var trouvees: some View {
        let l = Detection.manquantes(cat.trouvees, dans: e), plein = e.membres.count >= Equipe.membresMax
        if !l.isEmpty || !cat.mac.autres.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Trouvées sur ce Mac").font(.system(size: 16, weight: .semibold))
                ForEach(l) { t in
                    HStack(spacing: 12) {
                        Logo(carte: t.membre.carte, taille: 22).opacity(t.souci == nil ? 1 : 0.5)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.titre).font(.system(size: 14, weight: .medium))
                            if let s = t.souci { Text(s).font(.system(size: 12)).foregroundStyle(EtatTache.echec.couleur).textSelection(.enabled) }
                            else if t.ia == .ollama { Text("Tourne sur ton Mac, avec Ollama").font(.system(size: 12)).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if t.souci == nil { Button("Ajouter à l'équipe") { brancher(t.membre) }.disabled(plein).help(plein ? "\(Equipe.membresMax) membres maximum" : "").accessibilityLabel("Ajouter \(t.titre) à l'équipe") }
                    }
                }
                if !cat.mac.autres.isEmpty { Text("Aussi installées, mais Orboros ne sait pas encore leur parler : \(cat.mac.autres.joined(separator: ", ")).").font(.system(size: 12)).foregroundStyle(.secondary) }
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Console.rail, in: RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Console.trait) }
        }
    }

    private func tranche(_ x: Membre) -> some View {
        let on = x.id == (membre ?? e.chef?.id), souci = cat.souci(x, m.reglages.services)
        return VStack(spacing: 0) {
            x.teinte.couleur.frame(height: 6)
            VStack(spacing: 9) {
                Logo(carte: x.carte, taille: 38).padding(.top, 20)
                Text(x.nom).font(.system(size: 14, weight: .semibold)).foregroundStyle(x.teinte.couleur).lineLimit(2).multilineTextAlignment(.center).frame(height: 36)
                HStack(spacing: 5) {
                    if x.symbole != nil, let g = x.carte.logo.flatMap(Logos.image) { Image(nsImage: g).resizable().scaledToFit().frame(width: 11, height: 11) }
                    Text(x.nomModele).lineLimit(1).truncationMode(.middle)
                }.font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Group {
                    if souci != nil { Label("Indisponible", systemImage: "exclamationmark.triangle.fill").foregroundStyle(EtatTache.echec.couleur) }
                    else if x.id == e.chef?.id { Label("Chef d'équipe", systemImage: "crown.fill").foregroundStyle(Teinte.ambre.couleur) }
                    else { Text(" ") }
                }.font(.system(size: 11, weight: .medium)).padding(.bottom, 12)
            }.padding(.horizontal, 8).frame(maxWidth: .infinity)
        }
        .frame(height: 190).background(x.teinte.surface).clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(x.teinte.couleur.opacity(on ? 1 : 0.35), lineWidth: on ? 2.5 : 1.5) }
        .contentShape(Rectangle()).help(souci ?? x.role).accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Retrouve le membre à chaque accès : la liste peut avoir changé entre-temps.
    private func lien(_ id: UUID) -> Binding<Membre> {
        .init(get: { e.membre(id) ?? Membre(nom: "", role: "", ia: .claude, teinte: .gris, talents: []) },
              set: { v in if let k = m.equipes[i].membres.firstIndex(where: { $0.id == id }) { m.equipes[i].membres[k] = v } })
    }
    private func ajouter(_ x: Equipe) {
        var x = x, n = 2; let base = x.nom
        while m.equipes.contains(where: { $0.nom == x.nom }) { x.nom = "\(base) \(n)"; n += 1 }
        m.equipes.append(x); choisie = x.id; membre = nil
    }
    private func nouveau(pour r: RoleType?) -> Membre {
        var x = Membre(nom: r?.nom ?? "Nouveau", role: r?.role ?? "", ia: .claude, modele: "sonnet", teinte: .terracotta, symbole: r?.symbole, talents: r?.talents ?? [.texte])
        if !cat.claude, let l = Equipe.modeleLocal(cat.ollama ?? []) { x.ia = .ollama; x.modele = l }
        return x
    }
    private func brancher(_ x: Membre) {
        var x = x; x.nom = e.nomLibre(x.nom); x.teinte = e.teinteLibre()
        m.equipes[i].membres.append(x); membre = x.id
    }
    private func retirer(_ id: UUID) {
        guard e.membres.count > 1 else { return }
        membre = nil
        m.equipes[i].membres.removeAll { $0.id == id }
        if e.chefID == id { m.equipes[i].chefID = e.membres.first?.id }
    }
}

struct Fiche: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    @Binding var membre: Membre
    let equipe: Equipe
    var chef: () -> Void, retirer: () -> Void
    @State private var nom = ""
    @FocusState private var ecritNom: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            membre.teinte.couleur.frame(height: 5)
            VStack(alignment: .leading, spacing: 20) {
                if let s = cat.souci(membre, m.reglages.services) { Label(s, systemImage: "exclamationmark.triangle.fill").foregroundStyle(EtatTache.echec.couleur) }
                HStack(alignment: .top, spacing: 36) {
                    VStack(alignment: .leading, spacing: 16) {
                        champ("Nom") { TextField("Nom", text: $nom).textFieldStyle(.roundedBorder).labelsHidden().focused($ecritNom).onSubmit(garderNom) }
                        ChoixIA(membre: $membre)
                        champ("Couleur") {
                            HStack(spacing: 9) {
                                ForEach(Teinte.allCases, id: \.self) { t in
                                    Button { membre.teinte = t } label: {
                                        Circle().fill(t.couleur).frame(width: 20, height: 20).padding(4).overlay { Circle().strokeBorder(t.couleur, lineWidth: membre.teinte == t ? 2 : 0) }.contentShape(Circle())
                                    }.buttonStyle(.plain).help(t.titre).accessibilityLabel(t.titre).accessibilityAddTraits(membre.teinte == t ? .isSelected : [])
                                }
                            }
                        }
                        champ("Symbole") {
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 6), count: 8), alignment: .leading, spacing: 6) {
                                symbole(nil)
                                ForEach(Membre.symboles, id: \.self) { symbole($0) }
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 16) {
                        champ("Rôle, écrit comme si tu lui parlais") {
                            TextEditor(text: $membre.role).font(.system(size: 13)).scrollContentBackground(.hidden).padding(8).frame(height: 160)
                                .background(Console.creux, in: RoundedRectangle(cornerRadius: 8)).accessibilityLabel("Rôle")
                        }
                        HStack {
                        Menu("Reprendre un rôle") {
                            if !m.roles.isEmpty { Section("Mes rôles") { ForEach(m.roles) { r in Button(r.nom) { membre.role = r.role; membre.talents = r.talents; membre.symbole = r.symbole; membre.connexions = r.connexions } } } }
                            Section("Prêts à l'emploi") { ForEach(RoleType.tous) { r in Button { membre.role = r.role; membre.talents = r.talents; membre.symbole = r.symbole } label: { Label(r.nom, systemImage: r.symbole) } } }
                        }.fixedSize()
                            let garde = m.roles.contains { $0.nom == membre.nom && $0.role == membre.role && $0.talents == membre.talents && $0.ia == membre.ia && $0.modele == membre.modele && $0.connexions == membre.connexions }
                            Button(garde ? "Gardé dans mes rôles" : "Garder dans mes rôles") { m.garderRole(membre) }.disabled(garde || membre.role.isEmpty).help("Pour le réutiliser dans une autre équipe")
                        }
                        champ("Dans l'équipe, ce membre peut") {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(Talent.allCases, id: \.self) { t in
                                    let non = t == .images && !membre.ia.dessine
                                    Toggle(isOn: .init(get: { membre.sait(t) }, set: { if $0 { membre.talents.insert(t) } else { membre.talents.remove(t) } })) {
                                        (Text(t.titre) + Text(non ? " (seulement Gemini dans Chrome ou Antigravity)" : "").foregroundStyle(.secondary)).frame(maxWidth: .infinity, alignment: .leading)
                                    }.toggleStyle(.switch).controlSize(.small).tint(membre.teinte.couleur).disabled(non)
                                }
                            }
                        }
                        champ("Il peut consulter") { ChoixConnexions(membre: $membre) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    if equipe.chef?.id == membre.id { Label("Mène l'équipe : répartit les tâches et te fait le bilan.", systemImage: "crown.fill").font(.callout).foregroundStyle(.secondary) }
                    else { Button(action: chef) { Label("Nommer chef d'équipe", systemImage: "crown") } }
                    Spacer()
                    Button(role: .destructive, action: retirer) { Label("Retirer de l'équipe", systemImage: "minus.circle") }.disabled(equipe.membres.count < 2)
                }
            }.padding(22)
        }
        .background(Console.rail).clipShape(RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Console.trait) }
        .onAppear { nom = membre.nom }.onDisappear(perform: garderNom)
        .onChange(of: ecritNom) { if !ecritNom { garderNom() } }
        .onChange(of: membre.nom) { nom = membre.nom }
    }

    private func garderNom() {
        // Le membre a pu être retiré juste avant.
        guard equipe.membre(membre.id) != nil else { return }
        let n = equipe.nomLibre(nom, pour: membre.id); nom = n
        if membre.nom != n { membre.nom = n }
    }
    private func symbole(_ s: String?) -> some View {
        let on = membre.symbole == s
        return Button { membre.symbole = s } label: {
            Group {
                if let s { Image(systemName: s) }
                else { var c = membre.carte; let _ = (c.symbole = nil); Logo(carte: c, taille: 15) }
            }
            .foregroundStyle(on ? membre.teinte.couleur : .secondary).frame(width: 30, height: 28)
            .background(on ? membre.teinte.surface : .clear, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
        }.buttonStyle(.plain).help(s == nil ? "Logo de l'IA" : "Symbole").accessibilityLabel(s ?? "Logo de l'IA").accessibilityAddTraits(on ? .isSelected : [])
    }
}

func champ<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View {
    VStack(alignment: .leading, spacing: 6) { Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary); v() }
}

extension Membre {
    var nomModele: String { ia == .gemini ? "Chrome" : ia == .geminiCLI ? "Terminal" : modele.isEmpty && (ia == .antigravity || ia == .codex) ? "Modèle par défaut" : modele.isEmpty ? "Aucun modèle" : ia == .claude ? modele.capitalized : modele }
}

/// L'IA et le modèle d'un membre, parmi ce qui est disponible.
struct ChoixIA: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    @Binding var membre: Membre
    var installer = true
    var body: some View {
        champ("IA") { choixIA }
        champ("Modèle") { choixModele }
    }

    private enum Source: Hashable { case ia(IA), service(UUID) }
    private var choixIA: some View {
        Picker("IA", selection: .init(get: { membre.ia == .service ? membre.service.map(Source.service) ?? .ia(.service) : .ia(membre.ia) }, set: changer)) {
            ForEach([IA.claude, .gemini, .geminiCLI, .antigravity, .codex, .ollama], id: \.self) { Text($0.nom).tag(Source.ia($0)) }
            if !m.reglages.services.isEmpty { Divider(); ForEach(m.reglages.services) { Text($0.nom).tag(Source.service($0.id)) } }
            if membre.ia == .service, !m.reglages.services.contains(where: { $0.id == membre.service }) { Text("Service retiré").tag(membre.service.map(Source.service) ?? .ia(.service)) }
        }.labelsHidden()
    }
    private func changer(_ s: Source) {
        var n = membre
        defer { n.accorder(depuis: membre); membre = n }
        switch s {
        case .ia(let x):
            n.ia = x; n.service = nil
            n.modele = x == .claude ? "sonnet" : x == .ollama ? Equipe.modeleLocal(cat.ollama ?? []) ?? "" : ""
        case .service(let id): n.ia = .service; n.service = id; n.modele = ""
        }
    }
    @ViewBuilder private var choixModele: some View {
        switch membre.ia {
        case .claude: liste(Catalogue.modelesClaude) { $0.capitalized }
        case .gemini: Text("Celui de ton compte Gemini").foregroundStyle(.secondary)
        case .geminiCLI: Text("Celui réglé dans gemini").foregroundStyle(.secondary)
        case .ollama:
            VStack(alignment: .leading, spacing: 8) {
                liste(cat.ollama ?? []) { $0 }
                if installer {
                    if !membre.modele.isEmpty, !(cat.ollama ?? []).contains(membre.modele) { Installation(modele: membre.modele) }
                    MenuModeles { v in var n = membre; n.modele = v; n.accorder(depuis: membre); membre = n }
                }
            }
        case .codex: Text("Celui réglé dans Codex").foregroundStyle(.secondary)
        case .antigravity:
            let noms = Dictionary(cat.mac.modelesAntigravity.map { ($0.id, $0.nom) }, uniquingKeysWith: { a, _ in a })
            liste([""] + cat.mac.modelesAntigravity.map(\.id)) { $0.isEmpty ? "Celui réglé dans Antigravity" : noms[$0] ?? $0 }
        case .service:
            // Certains services proposent des centaines de modèles : on peut écrire son nom ou le choisir.
            HStack {
                TextField("Nom du modèle", text: $membre.modele).textFieldStyle(.roundedBorder).labelsHidden()
                let l = (membre.service.flatMap { cat.services[$0] } ?? []).filter { membre.modele.isEmpty || $0.localizedCaseInsensitiveContains(membre.modele) }
                Menu("Choisir") { ForEach(l.prefix(60), id: \.self) { x in Button(x) { membre.modele = x } } }.fixedSize().disabled(l.isEmpty)
            }
        }
    }
    private func liste(_ l: [String], _ titre: @escaping (String) -> String) -> some View {
        Picker("Modèle", selection: .init(get: { membre.modele }, set: { v in var n = membre; n.modele = v; n.accorder(depuis: membre); membre = n })) {
            ForEach(l, id: \.self) { Text(titre($0)).tag($0) }
            if !l.contains(membre.modele) { Text(membre.modele.isEmpty ? "Choisis un modèle" : "\(membre.modele) (pas installé)").tag(membre.modele) }
        }.labelsHidden()
    }
}
