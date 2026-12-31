import SwiftUI
import OrborosCore

/// Créer un membre : le décrire en une phrase, reprendre un rôle gardé, ou partir d'un rôle type.
struct NouveauMembre: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    @Environment(\.dismiss) private var fermer
    var type: (RoleType?) -> Membre
    var ajouter: (Membre) -> Void
    @State private var besoin = ""
    @State private var travail: Task<Void, Never>?
    @State private var souci: String?
    @FocusState private var ecrit: Bool
    private var vide: Bool { besoin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("De qui as-tu besoin ?").font(.system(size: 20, weight: .bold))
                        TextField("Par exemple : quelqu'un qui équilibre les combats de mon RPG et repère les niveaux trop durs", text: $besoin, axis: .vertical)
                            .textFieldStyle(.plain).lineLimit(3...6).font(.system(size: 14)).focused($ecrit).disabled(travail != nil)
                            .padding(12).background(Console.creux, in: RoundedRectangle(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(ecrit ? Teinte.bleu.couleur : Console.trait) }
                        HStack(spacing: 12) {
                            Button("Écrire ce rôle", action: rediger).buttonStyle(Touche(couleur: Teinte.bleu.couleur)).disabled(vide || travail != nil)
                            if travail != nil { ProgressView().controlSize(.small); Text("Le rôle s'écrit et l'IA la plus adaptée est choisie.").font(.system(size: 12)).foregroundStyle(.secondary) }
                            else { Text("Tu pourras tout modifier ensuite.").font(.system(size: 12)).foregroundStyle(.secondary) }
                        }
                        if let souci { Label(souci, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(EtatTache.echec.couleur).fixedSize(horizontal: false, vertical: true) }
                    }
                    if !m.roles.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Mes rôles").font(.system(size: 14, weight: .semibold))
                            ForEach(m.roles) { r in
                                HStack {
                                    rang(r.nom, r.role, r.symbole ?? "person.fill", r.teinte) { var x = r; x.id = UUID(); prendre(x) }
                                    Button { m.roles.removeAll { $0.id == r.id } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("Retirer de mes rôles").accessibilityLabel("Retirer \(r.nom) de mes rôles")
                                }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Rôles prêts à l'emploi").font(.system(size: 14, weight: .semibold))
                        ForEach(RoleType.tous) { r in rang(r.nom, r.role, r.symbole, .bleu) { prendre(type(r)) } }
                    }
                }.padding(24)
            }
            Rectangle().fill(Console.trait).frame(height: 1)
            HStack {
                Button("Partir d'une fiche vide") { prendre(type(nil)) }.buttonStyle(.link)
                Spacer()
                Button("Annuler") { fermer() }.keyboardShortcut(.cancelAction)
            }.padding(16).background(Console.rail)
        }
        .frame(width: 560, height: 640).background(Console.fond)
        .onAppear { ecrit = true }.onDisappear { travail?.cancel() }
    }
    private func rang(_ nom: String, _ role: String, _ symbole: String, _ t: Teinte, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbole).font(.system(size: 15)).foregroundStyle(t.couleur).frame(width: 24, height: 20)
                VStack(alignment: .leading, spacing: 2) { Text(nom).font(.system(size: 14, weight: .medium)); Text(role).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading) }
                Spacer(minLength: 0)
            }.padding(.vertical, 8).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(travail != nil)
    }
    private func prendre(_ x: Membre) { ajouter(x); fermer() }
    private func rediger() {
        souci = nil
        travail = Task {
            defer { travail = nil }
            do { let r = try await m.redigerRole(besoin); if !Task.isCancelled { prendre(r.membre) } }
            catch { if !Task.isCancelled { souci = error.localizedDescription } }
        }
    }
}

/// Installer un modèle Ollama : taille annoncée avant, progression et arrêt pendant.
struct Installation: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    let modele: String
    @State private var go: Double?
    @State private var souci: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let a = m.installations[modele] { ProgresModele(modele: modele, avance: a) }
            else if cat.ollama == nil { Text("Pour installer « \(modele) », ouvre d'abord l'app Ollama (gratuite, sur ollama.com).").font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            else {
                if let go {
                    if let o = Ollama.obstacle(go) { Text("« \(modele) » est \(o).").font(.system(size: 12)).foregroundStyle(EtatTache.echec.couleur).fixedSize(horizontal: false, vertical: true) }
                    else {
                        Button("Installer \(modele) (\(enGo(go)))") { Task { do { souci = nil; try await m.installer(modele) } catch is CancellationError {} catch { souci = error.localizedDescription } } }
                        Text("Téléchargé depuis la bibliothèque d'Ollama. Gratuit, il tourne ensuite sur ton Mac.").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let souci { Text(souci).font(.system(size: 12)).foregroundStyle(EtatTache.echec.couleur).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .task(id: modele) {
            go = nil; souci = nil
            do { go = try await Ollama.taille(modele); if go == nil, !Task.isCancelled { souci = "« \(modele) » n'existe pas dans la bibliothèque d'Ollama." } }
            catch { if !Task.isCancelled { souci = "La bibliothèque d'Ollama ne répond pas. Vérifie ta connexion." } }
        }
    }
}
struct ProgresModele: View {
    @EnvironmentObject var m: Moteur
    let modele: String, avance: Double
    var body: some View {
        HStack(spacing: 12) {
            ProgressView(value: min(1, max(0, avance))) { Text("Installation de \(modele), \(Int(avance * 100)) %").font(.system(size: 12)).monospacedDigit() }
            Button("Arrêter") { m.arreterInstallation(modele) }
        }
    }
}
func enGo(_ x: Double) -> String { x.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "fr_FR"))) + " Go" }

/// Le choix d'un modèle à installer, parmi ceux qui tiennent sur ce Mac ou par son nom.
struct MenuModeles: View {
    @EnvironmentObject var cat: Catalogue
    var choisir: (String) -> Void
    @State private var autre = false
    @State private var nom = ""
    var body: some View {
        Menu("Installer un modèle…") {
            ForEach(Ollama.conseils.filter { c in c.go <= Ollama.maximum && !(cat.ollama ?? []).contains(c.id) }) { c in Button("\(c.usage) : \(c.id) (\(enGo(c.go)))") { choisir(c.id) } }
            Divider()
            Button("Autre modèle…") { nom = ""; autre = true }
        }.fixedSize()
        .alert("Quel modèle ?", isPresented: $autre) {
            TextField("Par exemple phi4:14b", text: $nom)
            Button("Continuer") { let n = nom.trimmingCharacters(in: .whitespaces).lowercased(); if Ollama.valide(n) { choisir(n) } }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Son nom exact dans la bibliothèque d'Ollama. Rien n'est téléchargé avant que tu cliques sur Installer.") }
    }
}

/// Le chef voudrait quelqu'un de plus : le patron choisit l'IA et décide.
struct CarteRecrue: View {
    @EnvironmentObject var cat: Catalogue
    let candidat: Candidat, chef: String
    var decider: (Candidat.Decision, Membre) -> Void
    @State private var x: Membre
    @State private var details = false
    init(candidat: Candidat, chef: String, decider: @escaping (Candidat.Decision, Membre) -> Void) { self.candidat = candidat; self.chef = chef; self.decider = decider; _x = State(initialValue: candidat.membre) }
    private var installe: Bool { x.ia == .ollama && x.modele == candidat.installer }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("\(chef) propose de recruter", systemImage: "person.badge.plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Teinte.violet.couleur)
            HStack(alignment: .top, spacing: 12) {
                Logo(carte: x.carte, taille: 30)
                VStack(alignment: .leading, spacing: 3) { Text(x.nom).font(.system(size: 16, weight: .semibold)); Text(candidat.raison).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true) }
            }
            DisclosureGroup("Son rôle", isExpanded: $details) { Text(x.role).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6) }.font(.system(size: 12))
            HStack(alignment: .top, spacing: 16) { ChoixIA(membre: $x, installer: false) }
            if installe, let go = candidat.go { Label("Accepter télécharge d'abord \(x.modele) (\(enGo(go))) depuis la bibliothèque d'Ollama.", systemImage: "arrow.down.circle").font(.system(size: 12)).fixedSize(horizontal: false, vertical: true) }
            HStack(spacing: 12) {
                Button(installe ? "Installer et recruter" : "Recruter pour ce salon") { decider(.salon, x) }.buttonStyle(Touche(couleur: teinte(0x1E7F53, 0x26895A)))
                Button(installe ? "Installer et ajouter à l'équipe" : "Ajouter à l'équipe") { decider(.equipe, x) }
                Button("Refuser") { decider(.refuser, x) }
            }.disabled(x.ia == .ollama && x.modele.isEmpty)
        }.padding(16).background(Teinte.violet.surface, in: RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Teinte.violet.couleur.opacity(0.6), lineWidth: 1.5) }
    }
}

/// Ce que ce membre peut consulter hors du projet.
struct ChoixConnexions: View {
    @EnvironmentObject var cat: Catalogue
    @Binding var membre: Membre
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Connexion.allCases, id: \.self) { c in
                let non = !c.possible(membre.ia), on = membre.acces.contains(c)
                VStack(alignment: .leading, spacing: 3) {
                    Toggle(isOn: .init(get: { on }, set: { v in
                        var l = membre.connexions ?? []; if v { l.insert(c) } else { l.remove(c) }
                        membre.connexions = l.isEmpty ? nil : l
                        if v { Task { await cat.verifier() } }
                    })) { (Text(c.nom) + Text(non ? " (seulement avec Claude)" : "").foregroundStyle(.secondary)).frame(maxWidth: .infinity, alignment: .leading) }
                        .toggleStyle(.switch).controlSize(.small).tint(membre.teinte.couleur).disabled(non)
                    if c.ecritPossible {
                        Toggle(isOn: .init(get: { membre.peutEcrire(c) }, set: { v in var l = membre.ecritures ?? []; if v { l.insert(c) } else { l.remove(c) }; membre.ecritures = l.isEmpty ? nil : l })) {
                            Text(c == .github ? "Proposer d'y écrire (issues, commentaires, fichiers)" : "Proposer d'y copier des fichiers").foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                        }.toggleStyle(.switch).controlSize(.small).tint(membre.teinte.couleur).padding(.leading, 16)
                        if c == .drive, membre.peutEcrire(c), !Connexion.drivePret { Text("Installe l'app Google Drive pour Mac et connecte-toi.").font(.system(size: 11)).foregroundStyle(EtatTache.echec.couleur).padding(.leading, 16) }
                    }
                    if on, let l = cat.connexions, !l.contains(c) {
                        Text(c == .github ? "Pas connecté. Lance « gh auth login » dans le Terminal." : "Pas connecté. Ajoute \(c.nom) dans les connecteurs de ton compte, sur claude.ai.").font(.system(size: 11)).foregroundStyle(EtatTache.echec.couleur).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text("Il lit sans rien pouvoir modifier. Pour écrire, il te montre d'abord l'envoi exact, et rien ne part sans ton accord. Ce qu'il lit est transmis à son IA et peut être cité dans le salon.").font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.task { if !membre.acces.isEmpty { await cat.verifier() } }
    }
}
