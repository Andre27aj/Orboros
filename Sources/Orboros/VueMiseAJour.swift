import SwiftUI
import OrborosCore

/// Télécharge les nouvelles versions en arrière-plan et les installe à la fermeture de l'app.
@MainActor
final class Majeur: ObservableObject {
    enum Etat: Equatable { case repos, cherche, aJour, prete(String), remplacee, souci(String)
        var redemarrable: Bool { if case .prete = self { true } else { self == .remplacee } }
    }
    @Published private(set) var etat = Etat.repos
    /// Le redémarrage est demandé, mais l'équipe travaille encore.
    @Published private(set) var attend = false
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    /// Essai de bout en bout avec une autre adresse. La signature reste vérifiée avec la vraie clé.
    static let essai = ProcessInfo.processInfo.environment["ORBOROS_ESSAI_MAJ"].flatMap(URL.init(string:))
    private let maj = MiseAJour(app: Bundle.main.bundleURL, source: essai ?? MiseAJour.source)
    private var prete: MiseAJour.Prete?
    private var rouvrir = false, lancee = false
    private let depart: String?

    init() {
        depart = maj.empreinte
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.fermeture() } }
    }
    /// Au lancement, puis toutes les heures. Rien hors d'une vraie app (essais, captures).
    func surveiller() async {
        guard !lancee, Bundle.main.bundleURL.pathExtension == "app" else { return }
        lancee = true
        Task { await surveillerDisque() }
        if let e = UserDefaults.standard.string(forKey: "echecMiseAJour") { UserDefaults.standard.removeObject(forKey: "echecMiseAJour"); etat = .souci(e); return }
        while !Task.isCancelled, etat != .remplacee {
            await chercher(discret: true)
            try? await Task.sleep(for: .seconds(3600))
        }
    }
    /// Une version construite ou copiée sur ce Mac : elle est déjà en place, il suffit de redémarrer.
    private func surveillerDisque() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            if maj.remplacee(depuis: depart) { etat = .remplacee; return }
        }
    }
    func chercher(discret: Bool = false) async {
        guard etat != .cherche, etat != .remplacee else { return }
        let avant = etat
        if !discret { etat = .cherche }
        do {
            let p = try await maj.chercher(deja: prete?.version)
            if etat == .remplacee { p.map(MiseAJour.jeter); return }
            if let p {
                if let x = prete { MiseAJour.jeter(x) }
                prete = p; etat = .prete(p.version)
            } else if let p = prete { etat = .prete(p.version) } else { etat = .aJour }
        } catch where etat == .remplacee {}
        catch let e as Erreur { etat = prete.map { .prete($0.version) } ?? .souci(e.localizedDescription) }
        catch { etat = prete.map { .prete($0.version) } ?? (discret ? avant : .souci("Impossible de chercher les mises à jour : \(error.localizedDescription)")) }
    }
    func redemarrer(_ m: Moteur) {
        guard etat.redemarrable, !attend else { return }
        attend = true
        Task {
            while !m.enMarche.isEmpty { try? await Task.sleep(for: .milliseconds(500)); if !attend { return } }
            rouvrir = true; NSApp.terminate(nil)
        }
    }
    func annuler() { attend = false }
    private func fermeture() {
        defer { if rouvrir { maj.rouvrirApresFermeture() } }
        guard let p = prete else { return }
        prete = nil
        // Ne pas écraser la version qui vient d'être posée à la main.
        if maj.remplacee(depuis: depart) { MiseAJour.jeter(p); return }
        do { try maj.installer(p) } catch { UserDefaults.standard.set("La version \(p.version) n'a pas pu s'installer : \(error.localizedDescription)", forKey: "echecMiseAJour") }
    }
}

/// En bas de la barre latérale, seulement quand une version est prête.
struct BandeauMaj: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var maj: Majeur
    var body: some View {
        if maj.etat.redemarrable {
            VStack(alignment: .leading, spacing: 8) {
                Label(titre, systemImage: "arrow.down.circle.fill").font(.system(size: 13, weight: .semibold))
                if maj.attend {
                    Text("Redémarrage dès que l'équipe a fini.").font(.system(size: 11)).foregroundStyle(.secondary)
                    Button("Annuler") { maj.annuler() }
                } else {
                    Text(maj.etat == .remplacee ? "Elle est déjà installée sur ce Mac." : "Sinon, elle s'installera quand tu quitteras.").font(.system(size: 11)).foregroundStyle(.secondary)
                    Button("Redémarrer") { maj.redemarrer(m) }.buttonStyle(.borderedProminent).tint(Teinte.bleu.couleur)
                }
            }.fixedSize(horizontal: false, vertical: true).padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Console.creux, in: RoundedRectangle(cornerRadius: 10))
        }
    }
    private var titre: String { if case .prete(let v) = maj.etat { "Version \(v) prête" } else { "Nouvelle version prête" } }
}

struct SectionMaj: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var maj: Majeur
    var body: some View {
        Section("Mises à jour") {
            LabeledContent("Version \(Majeur.version)") {
                if maj.etat.redemarrable { Button("Redémarrer") { maj.redemarrer(m) }.disabled(maj.attend) }
                else { Button("Vérifier maintenant") { Task { await maj.chercher() } }.disabled(maj.etat == .cherche) }
            }
            switch maj.etat {
            case .repos: EmptyView()
            case .cherche: Text("Recherche en cours…").font(.caption).foregroundStyle(.secondary)
            case .aJour: Label("Orboros est à jour", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(Teinte.vert.couleur)
            case .prete(let v): Text(maj.attend ? "Redémarrage dès que l'équipe a fini." : "La version \(v) est téléchargée et vérifiée.").font(.caption).foregroundStyle(.secondary)
            case .remplacee: Text(maj.attend ? "Redémarrage dès que l'équipe a fini." : "Une nouvelle version est installée sur ce Mac.").font(.caption).foregroundStyle(.secondary)
            case .souci(let s): Label(s, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(EtatTache.echec.couleur)
            }
        }
    }
}
