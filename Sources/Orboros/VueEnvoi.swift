import SwiftUI
import OrborosCore

/// Montre exactement ce qui partira, avant que ça parte.
struct CarteEnvoi: View {
    let envoi: Envoi, projet: String
    var decider: (Bool) -> Void
    private var action: String {
        switch envoi.sorte {
        case .issue: "Créer l'issue"
        case .commentaire: "Publier le commentaire"
        case .fichiers: "Créer la pull request"
        case .drive: "Copier dans Drive"
        }
    }
    private var titre: String {
        switch envoi.sorte {
        case .issue: "Créer une issue sur \(envoi.depot) ?"
        case .commentaire: "Commenter le n° \(envoi.numero) de \(envoi.depot) ?"
        case .fichiers: "Proposer \(envoi.fichiers.count) fichier\(envoi.fichiers.count > 1 ? "s" : "") à \(envoi.depot) ?"
        case .drive: "Copier \(envoi.fichiers.count) fichier\(envoi.fichiers.count > 1 ? "s" : "") dans Google Drive ?"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(titre, systemImage: "paperplane.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Teinte.ambre.couleur)
            if !envoi.titre.isEmpty, envoi.sorte != .drive, envoi.sorte != .commentaire { Text(envoi.titre).font(.system(size: 14, weight: .medium)).textSelection(.enabled) }
            if !envoi.corps.isEmpty, envoi.sorte != .drive {
                ScrollView { Text(envoi.corps).font(.system(size: 13)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(10) }
                    .frame(height: min(220, CGFloat(40 + envoi.corps.count / 4))).background(Console.creux, in: RoundedRectangle(cornerRadius: 7))
            }
            if !envoi.fichiers.isEmpty { Text(envoi.fichiers.joined(separator: "\n")).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            Text(note).font(.system(size: 12)).foregroundStyle(envoi.visible ? AnyShellStyle.alerte : AnyShellStyle.calme).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button(action) { decider(true) }.buttonStyle(Touche(couleur: teinte(0x1E7F53, 0x26895A)))
                Button("Ne rien envoyer") { decider(false) }
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Teinte.ambre.surface, in: RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Teinte.ambre.couleur.opacity(0.6), lineWidth: 1.5) }
    }
    private var note: String {
        if envoi.sorte == .drive { return "Dans ton Drive, dossier Orboros › \(projet). Aucun fichier existant n'est remplacé." }
        return (envoi.visible ? "Ce dépôt est public : tout le monde pourra le lire, sous ton nom. " : "Ce dépôt est privé. L'envoi se fait sous ton nom. ") + (envoi.sorte == .fichiers ? "Les fichiers vont sur une branche à part : rien ne change tant que tu ne fusionnes pas." : "")
    }
}
private enum AnyShellStyle { static let alerte = AnyShapeStyle(EtatTache.echec.couleur), calme = AnyShapeStyle(HierarchicalShapeStyle.secondary) }

/// Le départ : ce qui marche déjà sur ce Mac, ce qui manque, et quoi faire.
struct MiseEnRoute: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    var fini: () -> Void
    @State private var cherche = false
    private var pretes: [Trouvee] { cat.trouvees.filter { $0.souci == nil } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Avec qui veux-tu travailler ?").font(.system(size: 26, weight: .bold))
                    Text("Orboros fait travailler ensemble les IA de ton Mac. Une seule suffit pour commencer.").font(.system(size: 14)).foregroundStyle(.secondary)
                }
                VStack(spacing: 0) {
                    ligne("claude", "Claude Code", "Le plus complet : il mène l'équipe, code et relit. Il faut un compte Claude payant.", ok: cat.claude && cat.claudeConnecte != false,
                          souci: !cat.claude ? nil : cat.claudeConnecte == false ? "Installé, mais pas connecté. Lance « claude » dans le Terminal, puis reviens ici." : nil) {
                        if !cat.claude { lien("Installer Claude Code", "https://code.claude.com/docs/en/setup") }
                    }
                    ligne("ollama", "Ollama", "Gratuit et privé : les IA tournent sur ton Mac, plus lentement.", ok: !(cat.ollama ?? []).isEmpty,
                          souci: cat.ollama?.isEmpty == true ? "Il est lancé, mais n'a encore aucun modèle." : nil) {
                        if cat.ollama == nil { lien("Télécharger Ollama", "https://ollama.com/download") }
                        else if cat.ollama?.isEmpty == true, let c = Ollama.depart { Installation(modele: c.id) }
                    }
                    ligne("googlegemini", "Antigravity", "L'IA de Google : des idées et des images, avec ton compte Google.", ok: cat.mac.antigravity.map { $0.souci == nil } ?? false, souci: cat.mac.antigravity?.souci) {
                        if cat.mac.antigravity == nil { lien("Voir Antigravity", "https://antigravity.google") }
                    }
                    if let c = cat.mac.codex { ligne("openai", "Codex", "L'IA de code d'OpenAI.", ok: c.souci == nil, souci: c.souci) { EmptyView() } }
                }.background(Console.rail, in: RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Console.trait) }
                HStack(spacing: 14) {
                    if m.premierDepart {
                        Button("Composer mon équipe") { if let e = m.equipeAdaptee() { m.equipes = [e] }; terminer() }.buttonStyle(Touche(couleur: Teinte.bleu.couleur)).disabled(pretes.isEmpty)
                    } else { Button("Terminer", action: terminer).buttonStyle(Touche(couleur: Teinte.bleu.couleur)) }
                    Button { chercher() } label: { Label("Vérifier à nouveau", systemImage: "arrow.clockwise") }.disabled(cherche)
                    if cherche { ProgressView().controlSize(.small) }
                    Spacer()
                    if m.premierDepart { Button("Plus tard", action: terminer).buttonStyle(.link) }
                }
                Text(pretes.isEmpty ? "Aucune IA prête pour l'instant. Installe l'une d'elles, puis clique sur Vérifier à nouveau." : m.premierDepart ? "L'équipe utilisera seulement ce qui est prêt. Tu pourras tout changer dans Équipes." : "Pour ajouter une de ces IA à ton équipe, va dans Équipes.")
                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(32).frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
        }.background(Console.fond).navigationTitle("Mise en route")
        .task { await cat.verifierClaude() }
    }
    private func terminer() { m.reglages.guideVu = true; fini() }
    private func chercher() { cherche = true; Task { await cat.actualiser(m.reglages.services); await cat.verifierClaude(); cherche = false } }
    private func lien(_ t: String, _ u: String) -> some View { Link(t, destination: URL(string: u)!) }
    private func ligne<V: View>(_ logo: String, _ nom: String, _ texte: String, ok: Bool, souci: String?, @ViewBuilder _ action: () -> V) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                if let i = Logos.image(logo) { Image(nsImage: i).resizable().scaledToFit().frame(width: 24, height: 24).opacity(ok ? 1 : 0.55) }
                VStack(alignment: .leading, spacing: 5) {
                    Text(nom).font(.system(size: 15, weight: .semibold))
                    Text(texte).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let souci { Text(souci).font(.system(size: 12)).foregroundStyle(EtatTache.echec.couleur).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                    if !ok { action() }
                }
                Spacer(minLength: 8)
                if ok { Label("Prêt", systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .medium)).foregroundStyle(Teinte.vert.couleur) }
                else { Text("À installer").font(.system(size: 13)).foregroundStyle(.secondary).opacity(souci == nil ? 1 : 0) }
            }.padding(18)
            Rectangle().fill(Console.trait).frame(height: 1)
        }.accessibilityElement(children: .contain)
    }
}
