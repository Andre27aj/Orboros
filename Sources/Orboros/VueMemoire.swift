import SwiftUI
import UserNotifications
import OrborosCore

struct VueMemoire: View {
    @EnvironmentObject var m: Moteur
    @State private var nouveau = ""
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Mémoire").font(.system(size: 26, weight: .bold))
                    Text("Tes goûts et tes règles, valables dans tous les salons. Le chef d'équipe en ajoute quand tu en donnes une ; corrige ou supprime ce qui est faux.").font(.system(size: 14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    TextField("Par exemple : toujours en français, style simple et coloré", text: $nouveau).textFieldStyle(.plain).font(.system(size: 14)).onSubmit(ajouter)
                        .padding(.horizontal, 14).padding(.vertical, 11).background(Console.creux, in: RoundedRectangle(cornerRadius: 9)).overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Console.trait) }
                    Button("Ajouter", action: ajouter).buttonStyle(Touche(couleur: Teinte.bleu.couleur)).disabled(nouveau.trimmingCharacters(in: .whitespaces).isEmpty || m.souvenirs.count >= 100)
                }
                if m.souvenirs.isEmpty { Text("Rien pour l'instant.").foregroundStyle(.secondary) }
                VStack(spacing: 0) {
                    ForEach(m.souvenirs.reversed()) { s in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                TextField("Souvenir", text: lien(s.id), axis: .vertical).textFieldStyle(.plain).font(.system(size: 14))
                                Text((s.salon.map { "Retenu dans « \($0) »" } ?? "Écrit par toi") + ", " + s.date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "fr_FR")))).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            Button { m.souvenirs.removeAll { $0.id == s.id } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("Oublier").accessibilityLabel("Oublier « \(s.texte) »")
                        }.padding(.vertical, 12)
                        Rectangle().fill(Console.trait).frame(height: 1)
                    }
                }
                Text("Ces lignes sont envoyées à toutes les IA de tes équipes, y compris en ligne. N'y mets ni mot de passe ni clé.").font(.caption).foregroundStyle(.secondary)
            }.padding(28).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
        }.background(Console.fond).navigationTitle("Mémoire")
    }
    private func lien(_ id: UUID) -> Binding<String> {
        .init(get: { m.souvenirs.first { $0.id == id }?.texte ?? "" }, set: { v in if let i = m.souvenirs.firstIndex(where: { $0.id == id }) { m.souvenirs[i].texte = v } })
    }
    private func ajouter() {
        let t = nouveau.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, m.souvenirs.count < 100 else { return }
        m.souvenirs.append(Souvenir(t)); nouveau = ""
    }
}

/// Rien n'est lancé sans cette carte, sauf si le patron a choisi « Toujours dans ce salon ».
struct CarteAccord: View {
    let accord: Accord
    var repondre: (Bool, Bool) -> Void
    var body: some View { if let d = accord.dossier { vraie(d) } else { test } }
    /// Une vraie commande : l'accord vaut une fois, ou jusqu'à la fermeture de l'app.
    private func vraie(_ dossier: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Autoriser \(accord.titre) à lancer cette commande ?", systemImage: "terminal.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Teinte.ambre.couleur)
            Text(accord.commande).font(.system(size: 13, design: .monospaced)).textSelection(.enabled).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Console.creux, in: RoundedRectangle(cornerRadius: 7))
            if !accord.raison.isEmpty { Text(accord.raison).font(.system(size: 13)) }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Terminal.alertes(accord.commande) + (accord.enAttente > 0 ? ["\(accord.enAttente) changement\(accord.enAttente > 1 ? "s" : "") de l'équipe \(accord.enAttente > 1 ? "ne sont" : "n'est") pas encore dans ce dossier."] : []), id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(EtatTache.echec.couleur) }
            }
            Text("Elle tourne pour de vrai sur ton Mac, dans \((dossier as NSString).abbreviatingWithTildeInPath), avec tes droits. Son résultat est envoyé à \(accord.titre). \(accord.retour ? "Une copie du dossier est gardée juste avant : tu pourras revenir en arrière, sauf pour ce qui part en ligne ou s'installe ailleurs." : "Ce dossier est trop gros ou trop général pour en garder une copie : pas de retour en arrière possible.")").font(.system(size: 11)).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Autoriser cette fois") { repondre(true, false) }.buttonStyle(Touche(couleur: teinte(0x1E7F53, 0x26895A)))
                Button("Refuser") { repondre(false, false) }
                Button("Tout accepter pour la session") { repondre(true, true) }.buttonStyle(.link)
                    .help("Les prochaines commandes du chef dans ce salon partent sans te demander, même pour publier ou effacer, jusqu'à la fermeture d'Orboros.")
            }
        }.fixedSize(horizontal: false, vertical: true).padding(16).background(Teinte.ambre.surface, in: RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Teinte.ambre.couleur.opacity(0.6), lineWidth: 1.5) }
    }
    private var test: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Lancer ce test pour « \(accord.titre) » ?", systemImage: "hand.raised.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Teinte.ambre.couleur)
            Text(accord.commande).font(.system(size: 13, design: .monospaced)).textSelection(.enabled).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Console.creux, in: RoundedRectangle(cornerRadius: 7))
            Text(accord.raison).font(.system(size: 13))
            Text("Il tourne sur une copie du projet, sans internet et sans accès à tes autres fichiers. Ton accord vaut aussi pour les relances après correction.").font(.system(size: 11)).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Lancer le test") { repondre(true, false) }.buttonStyle(Touche(couleur: teinte(0x1E7F53, 0x26895A)))
                Button("Passer") { repondre(false, false) }
                Button("Toujours dans ce salon") { repondre(true, true) }.buttonStyle(.link)
            }
        }.fixedSize(horizontal: false, vertical: true).padding(16).background(Teinte.ambre.surface, in: RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Teinte.ambre.couleur.opacity(0.6), lineWidth: 1.5) }
    }
}

/// Prévient quand l'app n'est pas devant ; un clic ouvre le salon.
@MainActor
final class Notifieur: NSObject, UNUserNotificationCenterDelegate {
    static let seul = Notifieur()
    private var centre: UNUserNotificationCenter? { Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil }
    func preparer() { centre?.delegate = self }
    /// Demandé au premier travail lancé, quand on comprend à quoi ça sert.
    func demander() { centre?.requestAuthorization(options: [.alert, .sound]) { @Sendable _, _ in } }
    func prevenir(_ salon: UUID, _ nom: String, _ titre: String, _ texte: String) {
        guard !NSApp.isActive, let centre else { return }
        let c = UNMutableNotificationContent()
        c.title = titre; c.subtitle = nom; c.body = texte.coupe(180); c.sound = .default; c.threadIdentifier = salon.uuidString; c.userInfo = ["salon": salon.uuidString]
        centre.add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let id = (r.notification.request.content.userInfo["salon"] as? String).flatMap(UUID.init(uuidString:))
        await MainActor.run { NSApp.activate(ignoringOtherApps: true); if let id { NotificationCenter.default.post(name: .ouvrirSalon, object: id) } }
    }
}
