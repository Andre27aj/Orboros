import Foundation

/// Ce qui est déjà utilisé d'un abonnement, tel que le service l'annonce lui-même.
public struct Limite: Equatable, Sendable, Identifiable {
    public enum Source: String, Sendable { case claude, gemini, autres }
    public var source: Source
    /// De 0 à 100.
    public var session: Int?, semaine: Int?
    public var finSession: Date?, finSemaine: Date?
    public var id: String { source.rawValue }
    public var nom: String { switch source { case .claude: "Claude"; case .gemini: "Antigravity"; case .autres: "Antigravity (Claude et GPT)" } }
    public init(_ s: Source, session: Int? = nil, semaine: Int? = nil, finSession: Date? = nil, finSemaine: Date? = nil) { source = s; self.session = session; self.semaine = semaine; self.finSession = finSession; self.finSemaine = finSemaine }
}

public enum Limites {
    /// Ne consomme aucun token : les deux programmes lisent seulement le compteur du compte.
    public static func lire() async -> [Limite] {
        async let c = claude(), a = antigravity()
        return await [c].compactMap { $0 } + a
    }
    private static func claude() async -> Limite? {
        guard Outils.chemin("claude") != nil, let r = try? await Processus.lancer("claude", ["-p", "/usage", "--output-format", "json", "--setting-sources", "", "--strict-mcp-config", "--no-session-persistence"], entree: "", dossier: NSTemporaryDirectory(), delai: 30),
              let t = (try? JSONSerialization.jsonObject(with: r.sortie) as? [String: Any])?["result"] as? String else { return nil }
        return claude(t)
    }
    private static func antigravity() async -> [Limite] {
        guard Outils.chemin("agy") != nil, let r = try? await Processus.lancer("agy", ["usage"], entree: "", dossier: NSTemporaryDirectory(), delai: 30), r.code == 0 else { return [] }
        return antigravity(String(decoding: r.sortie, as: UTF8.self))
    }
    static func claude(_ t: String) -> Limite? {
        var l = Limite(.claude)
        for x in t.split(whereSeparator: \.isNewline).map(String.init) {
            guard let m = x.firstMatch(of: #/^Current (session|week \(all models\)): (\d+)% used/#), let n = Int(m.2) else { continue }
            let f = x.firstMatch(of: #/resets (.+?) \(([A-Za-z_/+-]+)\)/#).flatMap { date(String($0.1), String($0.2)) }
            if m.1 == "session" { l.session = min(100, n); l.finSession = f } else { l.semaine = min(100, n); l.finSemaine = f }
        }
        return l.session == nil && l.semaine == nil ? nil : l
    }
    private static func date(_ s: String, _ zone: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: zone); f.amSymbol = "am"; f.pmSymbol = "pm"
        for m in ["MMM d, yyyy 'at' h:mma", "MMM d, yyyy 'at' ha"] { f.dateFormat = m; if let d = f.date(from: s) { return d } }
        return nil
    }
    /// Antigravity annonce ce qui reste ; on montre ce qui est utilisé, comme pour Claude.
    static func antigravity(_ t: String) -> [Limite] {
        var d: [Limite.Source: Limite] = [:]
        for x in t.split(whereSeparator: \.isNewline) {
            let c = x.split(separator: "\t", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard c.count >= 3, let reste = Int(c[2].dropLast()), c[2].hasSuffix("%"), (0...100).contains(reste) else { continue }
            let s: Limite.Source = c[0].hasPrefix("Gemini") ? .gemini : .autres, fin = c.count > 3 ? try? Date(c[3], strategy: .iso8601) : nil
            var l = d[s] ?? Limite(s)
            if c[1].hasPrefix("Five Hour") { l.session = 100 - reste; l.finSession = fin } else if c[1].hasPrefix("Weekly") { l.semaine = 100 - reste; l.finSemaine = fin }
            d[s] = l
        }
        return [.gemini, .autres].compactMap { d[$0] }
    }
}
public extension Limite {
    /// Trop entamée pour lancer un nouvel appel. Une date de retour déjà passée ne bloque plus.
    func pleine(_ seuil: Int, _ d: Date = Date()) -> Bool { (session ?? 0) >= seuil && (finSession ?? .distantPast) > d || (semaine ?? 0) >= 99 && (finSemaine ?? .distantPast) > d }
}
public extension Membre {
    /// L'abonnement que ce membre utilise ; nil s'il n'en a pas ou qu'on ne peut pas le lire.
    func limite(_ l: [Limite]) -> Limite? {
        switch ia {
        case .claude: l.first { $0.source == .claude }
        case .antigravity: l.first { $0.source == (modele.range(of: "claude|gpt", options: [.regularExpression, .caseInsensitive]) == nil ? .gemini : .autres) }
        default: nil
        }
    }
}
