import SwiftUI
import Charts
import OrborosCore

struct Dashboard: View {
    @EnvironmentObject var m: Moteur
    @EnvironmentObject var cat: Catalogue
    @State private var jours = 7
    @State private var salon: UUID?

    private struct Barre: Identifiable { let id = UUID(); let jour: Date, qui: Carte, appels: Int }

    var body: some View {
        let debut = jours == 0 ? Date.distantPast : Calendar.current.startOfDay(for: Date()).addingTimeInterval(-Double(jours - 1) * 86400)
        let l = m.usages.filter { $0.date >= debut && (salon == nil || $0.projet == salon) }
        let r = Resume(l)
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                bloc("Tes limites") {
                    if cat.limites.isEmpty { Text("Lecture en cours. Claude Code et Antigravity donnent cette information ; les autres services ne la partagent pas.").foregroundStyle(.secondary) }
                    else { HStack(alignment: .top, spacing: 12) { ForEach(cat.limites) { CarteLimite(limite: $0, alerte: m.reglages.alerteSession) } } }
                }
                HStack {
                    Picker("Période", selection: $jours) { Text("Aujourd'hui").tag(1); Text("7 jours").tag(7); Text("30 jours").tag(30); Text("Tout").tag(0) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    Spacer()
                    Picker("Salon", selection: $salon) { Text("Tous les salons").tag(UUID?.none); ForEach(m.projets) { Text($0.nom).tag(UUID?.some($0.id)) } }.labelsHidden().fixedSize()
                }
                HStack(alignment: .firstTextBaseline, spacing: 34) {
                    chiffre("\(r.appels)", "appels")
                    chiffre("\(r.images)", "images")
                    chiffre("\(r.echecs)", "échecs")
                }
                if l.isEmpty {
                    ContentUnavailableView("Rien sur cette période", systemImage: "slider.vertical.3", description: Text("Les chiffres arrivent dès que l'équipe travaille."))
                } else {
                    vumetres(l)
                    HStack(alignment: .top, spacing: 40) {
                        bloc("Appels par jour") { parJour(l) }
                        bloc("À quoi ça sert") { motifs(l) }.frame(width: 300)
                    }
                    HStack(alignment: .top, spacing: 40) {
                        bloc("Par modèle") { modeles(l) }.frame(maxWidth: .infinity, alignment: .leading)
                        if salon == nil { bloc("Par salon") { salons(l) }.frame(maxWidth: .infinity, alignment: .leading) }
                    }
                }
                bloc("Tâches") { taches }
                if !l.isEmpty { DisclosureGroup("Détails techniques, en tokens") { detail(l).padding(.top, 10) } }
                Text("Les limites viennent de tes comptes Claude et Antigravity : elles comptent aussi ce que tu fais en dehors d'Orboros. Les parts sont calculées d'après les tokens. Le coût est une estimation au tarif API, pas ce que tu paies avec ton abonnement. Les tokens de Gemini sur son site sont estimés d'après la longueur des textes. Les images ne sont pas converties en tokens. Le pilotage de Chrome est fait par Claude et compté à part. Le prix des services en ligne n'est pas connu ici : regarde ta facture chez eux.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(28).frame(maxWidth: 1000).frame(maxWidth: .infinity)
        }.background(Console.fond).navigationTitle("Dashboard")
    }

    private func chiffre(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(v).font(.system(size: 20, weight: .semibold)).monospacedDigit(); Text(t).font(.callout).foregroundStyle(.secondary) }
    }
    private func bloc<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View { VStack(alignment: .leading, spacing: 12) { Text(t).font(.headline); v() } }

    /// Une carte par membre, avec son nom et sa couleur les plus récents.
    private func cartes(_ l: [Usage]) -> [Carte] {
        var d: [UUID: Carte] = [:]
        for u in l { d[u.qui.id] = u.qui }
        for x in m.equipes.flatMap(\.membres) where d[x.id] != nil { d[x.id] = x.carte }
        return d.values.sorted { $0.nom < $1.nom }
    }
    /// De grands vu-mètres : la part réelle de chacun dans le total.
    private func vumetres(_ l: [Usage]) -> some View {
        let c = cartes(l).map { a in (a, l.filter { $0.qui.id == a.id }.reduce(0) { $0 + $1.total }) }.sorted { $0.1 > $1.1 }.prefix(8)
        let total = max(1, c.reduce(0) { $0 + $1.1 })
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: c.count == 5 ? 5 : min(4, max(1, c.count))), spacing: 12) {
            ForEach(Array(c), id: \.0.id) { a, n in
                VStack(spacing: 0) {
                    a.teinte.couleur.frame(height: 6)
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Logo(carte: a, taille: 34).padding(.bottom, 6)
                            Text(a.nom).font(.system(size: 13, weight: .semibold)).foregroundStyle(a.teinte.couleur).fixedSize(horizontal: false, vertical: true)
                            Text(part(n, total)).font(.system(size: 24, weight: .bold)).monospacedDigit()
                            Text("du travail").font(.system(size: 12)).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        Spacer(minLength: 0)
                        Jauge(niveau: Double(n) / Double(total), couleur: a.teinte.couleur).frame(width: 44)
                    }.padding(14).frame(height: 214)
                }
                .background(a.teinte.surface).clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(a.teinte.couleur.opacity(0.6), lineWidth: 1.5) }
                .accessibilityElement(children: .combine)
            }
        }
    }
    /// Le même nom peut exister dans deux équipes : on les distingue dans la légende.
    private func nomsUniques(_ l: [Carte]) -> [UUID: String] {
        var d: [UUID: String] = [:], vus: [String: Int] = [:]
        for c in l { vus[c.nom, default: 0] += 1; d[c.id] = vus[c.nom] == 1 ? c.nom : "\(c.nom) (\(vus[c.nom]!))" }
        return d
    }
    private func part(_ n: Int, _ total: Int) -> String {
        let x = Double(n) / Double(total)
        return n > 0 && x < 0.01 ? "< 1 %" : x.formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: "fr_FR")))
    }
    private func parJour(_ l: [Usage]) -> some View {
        var d: [Date: [UUID: Int]] = [:]
        let g = cartes(l), noms = nomsUniques(g)
        for u in l { d[Calendar.current.startOfDay(for: u.date), default: [:]][u.qui.id, default: 0] += 1 }
        let b = d.flatMap { j, x in x.compactMap { k, n in g.first { $0.id == k }.map { Barre(jour: j, qui: $0, appels: n) } } }
        return Chart(b) { BarMark(x: .value("Jour", $0.jour, unit: .day), y: .value("Appels", $0.appels), width: .automatic).foregroundStyle(by: .value("IA", noms[$0.qui.id] ?? "")) }
            .chartForegroundStyleScale(domain: g.map { noms[$0.id] ?? "" }, range: g.map(\.teinte.couleur))
            .chartXScale(domain: (d.keys.min() ?? Date()).addingTimeInterval(-3 * 86400)...Calendar.current.startOfDay(for: Date()).addingTimeInterval(86400))
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: max(1, Int(Date().timeIntervalSince(d.keys.min() ?? Date()) / 86400 + 4) / 7))) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Locale(identifier: "fr_FR"))) } }
            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { Text(court(v.as(Int.self) ?? 0)) } } }
            .frame(height: 200)
    }
    private func detail(_ l: [Usage]) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 9) {
            GridRow { Text("Membre").gridColumnAlignment(.leading); Text("Lus"); Text("Écrits"); Text("Cache"); Text("Appels"); Text("Durée moy."); Text("Vitesse"); Text("Équiv. API") }.font(.caption).foregroundStyle(.secondary)
            Divider()
            ForEach(cartes(l)) { a in
                let r = Resume(l.filter { $0.qui.id == a.id })
                GridRow {
                    Text(a.nom); Text(court(r.entree)); Text(court(r.sortie)); Text(court(r.cacheLu + r.cacheEcrit)); Text("\(r.appels)")
                    Text(r.appels == 0 ? "–" : (r.duree / Double(r.appels)).formatted(.number.precision(.fractionLength(0))) + " s")
                    Text(r.vitesse.map { $0.formatted(.number.precision(.fractionLength(0))) + " tok/s" } ?? "–")
                    Text(r.cout == 0 ? "–" : r.cout.formatted(.currency(code: "USD").locale(Locale(identifier: "fr_FR"))))
                }.monospacedDigit()
            }
        }
    }
    private func lignes(_ x: [(String, Int)]) -> some View {
        let total = max(1, x.reduce(0) { $0 + $1.1 })
        return VStack(spacing: 7) { ForEach(x, id: \.0) { n, t in HStack { Text(n).lineLimit(1); Spacer(); Text(part(t, total)).monospacedDigit().foregroundStyle(.secondary) } } }.frame(maxWidth: 420)
    }
    private func motifs(_ l: [Usage]) -> some View { lignes(Dictionary(grouping: l, by: \.motif).map { ($0.key, $0.value.reduce(0) { $0 + $1.total }) }.sorted { $0.1 > $1.1 }.prefix(8).map { $0 }) }
    private func modeles(_ l: [Usage]) -> some View { lignes(Dictionary(grouping: l.filter(\.ok), by: \.modele).map { ($0.key, $0.value.reduce(0) { $0 + $1.total }) }.sorted { $0.1 > $1.1 }.prefix(8).map { $0 }) }
    private func salons(_ l: [Usage]) -> some View {
        let g = Dictionary(grouping: l) { u in m.projet(u.projet)?.nom ?? "Salons retirés" }
        return lignes(g.map { ($0.key, $0.value.reduce(0) { $0 + $1.total }) }.sorted { $0.1 > $1.1 })
    }
    private var taches: some View {
        let t = m.projets.filter { salon == nil || $0.id == salon }.flatMap(\.taches)
        return HStack(spacing: 24) {
            ForEach(EtatTache.allCases, id: \.self) { e in Label("\(t.filter { $0.etat == e }.count) \(e.titre.lowercased())", systemImage: e.icone).foregroundStyle(e == .aFaire ? .secondary : .primary) }
        }.font(.callout)
    }
}

/// Quand la limite repart, dit simplement.
private func retour(_ d: Date?) -> String? {
    guard let d, d > Date() else { return nil }
    let f = Date.FormatStyle(locale: Locale(identifier: "fr_FR"))
    let n = Int(d.timeIntervalSince(Date()) / 60)
    if n < 24 * 60 { return "repart à \(d.formatted(f.hour().minute())), dans \(n >= 60 ? "\(n / 60) h \(String(format: "%02d", n % 60))" : "\(max(1, n)) min")" }
    return "repart \(d.formatted(f.weekday(.wide).hour().minute()))"
}
private func couleur(_ n: Int, _ alerte: Int) -> Color { n >= 95 ? EtatTache.echec.couleur : n >= alerte ? Teinte.ambre.couleur : Teinte.bleu.couleur }

struct CarteLimite: View {
    let limite: Limite, alerte: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(limite.nom).font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            if let s = limite.session {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(s) %").font(.system(size: 38, weight: .bold)).monospacedDigit()
                    Text("de la session").foregroundStyle(.secondary)
                }
                Barre(part: s, couleur: couleur(s, alerte), haut: 10)
                Text(retour(limite.finSession) ?? "Pas encore entamée").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            if let s = limite.semaine {
                HStack { Text("Semaine"); Spacer(); Text("\(s) %").monospacedDigit() }.font(.system(size: 13))
                Barre(part: s, couleur: couleur(s, alerte), haut: 5)
                if let r = retour(limite.finSemaine) { Text(r).font(.system(size: 12)).foregroundStyle(.secondary) }
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Console.rail, in: RoundedRectangle(cornerRadius: 10)).overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Console.trait) }
            .accessibilityElement(children: .combine)
    }
    struct Barre: View {
        let part: Int, couleur: Color, haut: CGFloat
        var body: some View { GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Console.creux); Capsule().fill(couleur).frame(width: part == 0 ? 0 : max(haut, g.size.width * CGFloat(part) / 100)) } }.frame(height: haut).accessibilityHidden(true) }
    }
}
/// La même chose en une ligne, à côté du salon.
struct LimitesCourtes: View {
    let limites: [Limite], alerte: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(limites) { l in
                if let s = l.session {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text("Session \(l.nom)").lineLimit(1); Spacer(); Text("\(s) %").monospacedDigit().fontWeight(.semibold) }.font(.system(size: 12))
                        CarteLimite.Barre(part: s, couleur: couleur(s, alerte), haut: 5)
                        if let r = retour(l.finSession) { Text(r).font(.system(size: 11)).foregroundStyle(.secondary) }
                    }.accessibilityElement(children: .combine)
                }
            }
        }
    }
}
