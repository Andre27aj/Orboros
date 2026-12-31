import SwiftUI
import Charts
import EquipeCore

struct Dashboard: View {
    @EnvironmentObject var m: Moteur
    @State private var jours = 7
    @State private var salon: UUID?

    private struct Barre: Identifiable { let id = UUID(); let jour: Date, agent: Agent, tokens: Int }

    var body: some View {
        let debut = jours == 0 ? Date.distantPast : Calendar.current.startOfDay(for: Date()).addingTimeInterval(-Double(jours - 1) * 86400)
        let l = m.usages.filter { $0.date >= debut && (salon == nil || $0.projet == salon) }
        let r = Resume(l)
        let auj = m.usages.filter { Calendar.current.isDateInToday($0.date) }.reduce(0) { $0 + $1.total }
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack {
                    Picker("Période", selection: $jours) { Text("Aujourd'hui").tag(1); Text("7 jours").tag(7); Text("30 jours").tag(30); Text("Tout").tag(0) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    Spacer()
                    Picker("Salon", selection: $salon) { Text("Tous les salons").tag(UUID?.none); ForEach(m.projets) { Text($0.nom).tag(UUID?.some($0.id)) } }.labelsHidden().fixedSize()
                }
                if auj > m.reglages.alerteTokensJour {
                    Label("\(court(auj)) tokens aujourd'hui : tu dépasses ton alerte de \(court(m.reglages.alerteTokensJour)).", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                HStack(alignment: .firstTextBaseline, spacing: 34) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(court(r.total)).font(.system(size: 54, weight: .bold)).monospacedDigit()
                        Text(r.estime ? "tokens environ" : "tokens").font(.system(size: 16)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    chiffre(r.cout.formatted(.currency(code: "USD").locale(Locale(identifier: "fr_FR"))), "estimés au tarif API")
                    chiffre("\(r.appels)", "appels")
                    chiffre("\(r.images)", "images")
                    chiffre("\(r.echecs)", "échecs")
                }
                if l.isEmpty {
                    ContentUnavailableView("Rien sur cette période", systemImage: "slider.vertical.3", description: Text("Les chiffres arrivent dès que l'équipe travaille."))
                } else {
                    vumetres(l)
                    HStack(alignment: .top, spacing: 40) {
                        bloc("Tokens par jour") { parJour(l) }
                        bloc("À quoi ça sert") { motifs(l) }.frame(width: 300)
                    }
                    bloc("Détail par IA") { detail(l) }
                    if salon == nil { bloc("Par salon") { salons(l) } }
                }
                bloc("Tâches") { taches }
                Text("Le coût est une estimation au tarif API, pas ce que tu paies avec ton abonnement. Les tokens de Gemini sur son site sont estimés d'après la longueur des textes. Les images ne sont pas converties en tokens. Le pilotage de Chrome est compté chez Claude.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(28).frame(maxWidth: 1000).frame(maxWidth: .infinity)
        }.background(Console.fond).navigationTitle("Dashboard")
    }

    private func chiffre(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(v).font(.system(size: 20, weight: .semibold)).monospacedDigit(); Text(t).font(.callout).foregroundStyle(.secondary) }
    }
    private func bloc<V: View>(_ t: String, @ViewBuilder _ v: () -> V) -> some View { VStack(alignment: .leading, spacing: 12) { Text(t).font(.headline); v() } }

    /// Quatre grands vu-mètres : la part réelle de chacun dans le total.
    private func vumetres(_ l: [Usage]) -> some View {
        let c = Agent.allCases.map { a in (a, l.filter { $0.agent == a }.reduce(0) { $0 + $1.total }) }.sorted { $0.1 > $1.1 }
        let total = max(1, c.reduce(0) { $0 + $1.1 })
        return HStack(spacing: 12) {
            ForEach(c, id: \.0) { a, n in
                VStack(spacing: 0) {
                    a.couleur.frame(height: 6)
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Logo(agent: a, taille: 34).padding(.bottom, 6)
                            Text(a.nom).font(.system(size: 13, weight: .semibold)).foregroundStyle(a.couleur).fixedSize(horizontal: false, vertical: true)
                            Text(court(n)).font(.system(size: 24, weight: .bold)).monospacedDigit()
                            Text(part(n, total)).font(.system(size: 12)).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        Spacer(minLength: 0)
                        Jauge(niveau: Double(n) / Double(total), couleur: a.couleur).frame(width: 44)
                    }.padding(14).frame(height: 214)
                }
                .background(a.surface).clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(a.couleur.opacity(0.6), lineWidth: 1.5) }
                .accessibilityElement(children: .combine)
            }
        }
    }
    private func part(_ n: Int, _ total: Int) -> String {
        let x = Double(n) / Double(total)
        return n > 0 && x < 0.01 ? "moins de 1 %" : x.formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: "fr_FR"))) + " du total"
    }
    private func parJour(_ l: [Usage]) -> some View {
        var d: [Date: [Agent: Int]] = [:]
        for u in l { d[Calendar.current.startOfDay(for: u.date), default: [:]][u.agent, default: 0] += u.total }
        let b = d.flatMap { j, x in x.map { Barre(jour: j, agent: $0.key, tokens: $0.value) } }
        return Chart(b) { BarMark(x: .value("Jour", $0.jour, unit: .day), y: .value("Tokens", $0.tokens), width: .automatic).foregroundStyle(by: .value("IA", $0.agent.nom)) }
            .chartForegroundStyleScale(domain: Agent.allCases.map(\.nom), range: Agent.allCases.map(\.couleur))
            .chartXScale(domain: (d.keys.min() ?? Date()).addingTimeInterval(-3 * 86400)...Calendar.current.startOfDay(for: Date()).addingTimeInterval(86400))
            .chartXAxis { AxisMarks(values: .stride(by: .day, count: max(1, Int(Date().timeIntervalSince(d.keys.min() ?? Date()) / 86400 + 4) / 7))) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(Locale(identifier: "fr_FR"))) } }
            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { Text(court(v.as(Int.self) ?? 0)) } } }
            .frame(height: 200)
    }
    private func detail(_ l: [Usage]) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 9) {
            GridRow { Text("IA").gridColumnAlignment(.leading); Text("Lus"); Text("Écrits"); Text("Cache"); Text("Appels"); Text("Durée moy."); Text("Vitesse"); Text("Équiv. API") }.font(.caption).foregroundStyle(.secondary)
            Divider()
            ForEach(Agent.allCases) { a in
                let r = Resume(l.filter { $0.agent == a })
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
        VStack(spacing: 7) { ForEach(x, id: \.0) { n, t in HStack { Text(n).lineLimit(1); Spacer(); Text(court(t)).monospacedDigit().foregroundStyle(.secondary) } } }.frame(maxWidth: 420)
    }
    private func motifs(_ l: [Usage]) -> some View { lignes(Dictionary(grouping: l, by: \.motif).map { ($0.key, $0.value.reduce(0) { $0 + $1.total }) }.sorted { $0.1 > $1.1 }.prefix(8).map { $0 }) }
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
