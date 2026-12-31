import SwiftUI
import OrborosCore

/// Relire ce que l'équipe a préparé, avant que ça touche le vrai dossier.
struct VueChangements: View {
    @EnvironmentObject var m: Moteur
    @Environment(\.dismiss) private var fermer
    let id: UUID
    @State private var choisi: String?
    @State private var coches: Set<String>
    @State private var ecarter = false
    @State private var supprimer = false

    init(id: UUID, _ l: [Changement]) { self.id = id; _coches = State(initialValue: Set(l.filter(\.propose).map(\.chemin))); _choisi = State(initialValue: (l.first(where: \.propose) ?? l.first)?.chemin) }
    private var l: [Changement] { m.changements[id] ?? [] }
    private var retenus: [String] { l.map(\.chemin).filter(coches.contains) }
    private var perdus: [String] { l.filter { $0.suppression && coches.contains($0.chemin) }.map(\.chemin) }
    private func appliquer() { m.appliquer(retenus, id); fermer() }

    var body: some View {
        let p = m.projet(id), marche = m.enMarche.contains(id)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Changements à relire").font(.system(size: 17, weight: .bold))
                    Text(((p?.source ?? "") as NSString).abbreviatingWithTildeInPath).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button("Fermer") { fermer() }.keyboardShortcut(.cancelAction)
            }.padding(16).background(Console.rail)
            Rectangle().fill(Console.trait).frame(height: 1)
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) { ForEach(l) { ligne($0) } }.padding(10)
                }.frame(width: 300).background(Console.rail)
                Rectangle().fill(Console.trait).frame(width: 1)
                Group {
                    if let c = l.first(where: { $0.chemin == choisi }), let p, let s = p.source { Comparaison(changement: c, source: s, copie: p.dossier).id(c.chemin) }
                    else { ContentUnavailableView("Rien à relire", systemImage: "checkmark.circle", description: Text("Ton dossier et le travail de l'équipe sont identiques.")) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Console.fond)
            }
            Rectangle().fill(Console.trait).frame(height: 1)
            HStack(spacing: 14) {
                Text(marche ? "Attends la fin du travail en cours." : "Tes fichiers d'avant sont sauvegardés : tu pourras annuler.").font(.system(size: 12)).foregroundStyle(.secondary)
                Spacer()
                Button("Écarter la sélection…") { ecarter = true }.disabled(retenus.isEmpty || marche)
                Button("Appliquer \(retenus.count) fichier\(retenus.count > 1 ? "s" : "")") { if perdus.isEmpty { appliquer() } else { supprimer = true } }.buttonStyle(Touche(couleur: teinte(0x1E7F53, 0x26895A))).disabled(retenus.isEmpty || marche)
            }.padding(16).background(Console.rail)
        }
        .frame(minWidth: 900, idealWidth: 1040, minHeight: 560, idealHeight: 700)
        .confirmationDialog(perdus.count == 1 ? "Supprimer « \(perdus[0]) » ?" : "Supprimer \(perdus.count) fichiers ?", isPresented: $supprimer) {
            Button(retenus.count > perdus.count ? "Supprimer et appliquer le reste" : "Supprimer", role: .destructive, action: appliquer)
        } message: { Text((perdus.count > 1 ? perdus.prefix(8).joined(separator: "\n") + (perdus.count > 8 ? "\net \(perdus.count - 8) autres" : "") + "\n\n" : "") + "Direction la corbeille de ton Mac. Tu pourras annuler depuis le salon.") }
        .confirmationDialog("Écarter \(retenus.count) changement\(retenus.count > 1 ? "s" : "") ?", isPresented: $ecarter) {
            Button("Écarter", role: .destructive) { m.rejeter(retenus, id); fermer() }
        } message: { Text("Le travail de l'équipe sur ces fichiers est perdu. Ton dossier ne change pas.") }
    }
    private func ligne(_ c: Changement) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Toggle("Garder \(c.chemin)", isOn: .init(get: { coches.contains(c.chemin) }, set: { if $0 { coches.insert(c.chemin) } else { coches.remove(c.chemin) } })).labelsHidden().toggleStyle(.checkbox)
            Button { choisi = c.chemin } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text((c.chemin as NSString).lastPathComponent).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Text(c.conflit ? (c.suppression ? "À supprimer, mais tu l'as modifié" : "Tu l'as aussi modifié") : c.suppression ? "À supprimer" : c.ajout ? "Nouveau" : "Modifié").font(.system(size: 11)).foregroundStyle(c.conflit || c.suppression ? EtatTache.echec.couleur : .secondary)
                    let d = (c.chemin as NSString).deletingLastPathComponent
                    if !d.isEmpty { Text(d).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head) }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(c.chemin)
        }.padding(8).background(choisi == c.chemin ? Teinte.bleu.surface : .clear, in: RoundedRectangle(cornerRadius: 7))
    }
}

/// Avant et après, pour un seul fichier.
struct Comparaison: View {
    let changement: Changement, source: String, copie: String
    private enum Vue { case images, lignes([Differences.Ligne]), message(String) }
    @State private var vue: Vue?
    private var avant: URL { URL(fileURLWithPath: source).appendingPathComponent(changement.chemin) }
    private var apres: URL { URL(fileURLWithPath: copie).appendingPathComponent(changement.chemin) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if changement.conflit {
                Label("Ce fichier a changé dans ton dossier depuis que l'équipe l'a copié. \(changement.suppression ? "Le supprimer perdrait aussi tes changements." : "L'appliquer remplacerait ta version par celle de l'équipe.")", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).foregroundStyle(EtatTache.echec.couleur).fixedSize(horizontal: false, vertical: true).padding(16)
            }
            if changement.suppression {
                Label("L'équipe propose de supprimer ce fichier, ou elle l'a rangé ailleurs. Une suppression n'est jamais cochée d'avance.", systemImage: "trash").font(.system(size: 12)).foregroundStyle(EtatTache.echec.couleur).fixedSize(horizontal: false, vertical: true).padding(16)
            }
            switch vue {
            case .images:
                HStack(alignment: .top, spacing: 20) {
                    if !changement.ajout { image("Avant", avant) }
                    if !changement.suppression { image(changement.ajout ? "Nouvelle image" : "Après", apres) }
                }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            case .lignes(let l):
                ScrollView([.vertical, .horizontal]) { LazyVStack(alignment: .leading, spacing: 0) { ForEach(l) { rang($0) } }.padding(.vertical, 12).frame(minWidth: 740, alignment: .leading).textSelection(.enabled) }
            case .message(let t): Text(t).foregroundStyle(.secondary).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            case nil: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            if Jointes.estImage(apres) { vue = .images; return }
            let a = avant, b = apres, neuf = changement.ajout, parti = changement.suppression
            vue = await Task.detached { () -> Vue in
                guard let y = parti ? "" : Jointes.texte(b), let x = neuf ? "" : Jointes.texte(a) else { return .message("Ce fichier n'a pas d'aperçu texte. Ouvre-le pour le vérifier avant de l'appliquer.") }
                guard let l = Differences.lignes(x, y) else { return .message("Ce fichier est trop long pour montrer ses différences.") }
                return l.isEmpty ? .message("Seuls des détails invisibles ont changé, comme les fins de ligne.") : .lignes(l)
            }.value
        }
    }
    private func image(_ titre: String, _ u: URL) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(titre).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary); Vignette(chemin: u.path, hauteur: 380, legende: titre) }
    }
    @ViewBuilder private func rang(_ l: Differences.Ligne) -> some View {
        if l.sorte == .saut { Text("⋯").font(.system(size: 12)).foregroundStyle(.secondary).padding(.horizontal, 16).padding(.vertical, 6) }
        else {
            HStack(spacing: 10) {
                Text(l.sorte == .plus ? "+" : l.sorte == .moins ? "−" : " ").foregroundStyle(l.sorte == .plus ? Teinte.vert.couleur : EtatTache.echec.couleur).frame(width: 12)
                Text(l.texte.isEmpty ? " " : l.texte.coupe(600)).fixedSize()
            }.font(.system(size: 12, design: .monospaced)).padding(.horizontal, 16).padding(.vertical, 1.5).frame(maxWidth: .infinity, alignment: .leading)
                .background(l.sorte == .plus ? Teinte.vert.couleur.opacity(0.14) : l.sorte == .moins ? EtatTache.echec.couleur.opacity(0.13) : .clear)
        }
    }
}

/// Une décision attendue du patron, au bas de la conversation.
struct CarteChoix<B: View>: View {
    let titre: String, icone: String, texte: String, t: Teinte
    @ViewBuilder var boutons: B
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(titre, systemImage: icone).font(.system(size: 14, weight: .semibold)).foregroundStyle(t.couleur)
            Text(texte).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) { boutons }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(t.surface, in: RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(t.couleur.opacity(0.6), lineWidth: 1.5) }
    }
}
