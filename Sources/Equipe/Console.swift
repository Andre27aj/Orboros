import SwiftUI
import EquipeCore

// Le style « console » conçu avec Gemini (design/maquette-*.jpeg) : une conversation calme, et quatre tranches de table de mixage.

func teinte(_ clair: UInt, _ sombre: UInt) -> Color {
    func c(_ h: UInt) -> NSColor { NSColor(srgbRed: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255, alpha: 1) }
    return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? c(sombre) : c(clair) })
}

enum Console {
    static let fond = teinte(0xF6F6F8, 0x1F1F25)
    static let rail = teinte(0xE9E9ED, 0x17171B)
    static let creux = teinte(0xDCDCE2, 0x101013)
    static let trait = teinte(0xD2D2D9, 0x34343C)
}

extension Agent {
    var couleur: Color {
        switch self {
        case .claude: teinte(0xC4502F, 0xE2664A)
        case .gemini: teinte(0x1F63DB, 0x3B86FF)
        case .mistral: teinte(0xB87300, 0xF5A20B)
        case .artiste: teinte(0x1E7F53, 0x33A871)
        }
    }
    /// Surface de sa tranche.
    var surface: Color {
        switch self {
        case .claude: teinte(0xF7DFD7, 0x46271F)
        case .gemini: teinte(0xDBE7FC, 0x182C4D)
        case .mistral: teinte(0xFBEACB, 0x45310F)
        case .artiste: teinte(0xD6EFE1, 0x18382A)
        }
    }
    var court: String { self == .artiste ? "Artiste" : nom }
    private static var logos: [Agent: NSImage] = {
        let noms: [Agent: String] = [.claude: "claude", .gemini: "googlegemini", .mistral: "mistralai"]
        return noms.compactMapValues { n in
            let i = Bundle.main.url(forResource: n, withExtension: "svg").flatMap { NSImage(contentsOf: $0) }
            i?.isTemplate = true
            return i
        }
    }()
    var logo: NSImage? { Self.logos[self] }
}

struct Logo: View {
    var agent: Agent
    var taille: CGFloat = 32
    var body: some View {
        Group {
            if let l = agent.logo { Image(nsImage: l).resizable().scaledToFit() }
            else { Image(systemName: "paintpalette.fill").resizable().scaledToFit() }
        }
        .foregroundStyle(agent.couleur).frame(width: taille, height: taille).accessibilityLabel(agent.nom)
    }
}

struct Voyant: View {
    var couleur: Color, allume: Bool
    var body: some View {
        Circle().fill(allume ? couleur : couleur.opacity(0.25)).frame(width: 8, height: 8)
            .shadow(color: allume ? couleur.opacity(0.9) : .clear, radius: 5)
    }
}

/// Jauge à segments. Niveau = vraie part, entre 0 et 1. Quand l'IA travaille, un segment clair remonte la jauge.
struct Jauge: View {
    var niveau: Double, couleur: Color, active = false, segments = 20
    @Environment(\.accessibilityReduceMotion) private var calme
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.07, paused: !active || calme)) { c in
            let allumes = niveau <= 0 ? 0 : max(1, Int((min(1, niveau) * Double(segments)).rounded()))
            let tete = active && !calme ? Int(c.date.timeIntervalSinceReferenceDate / 0.07) % (segments + 6) : -1
            VStack(spacing: 3) {
                ForEach((0..<segments).reversed(), id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(couleur.opacity(i < allumes ? 1 : 0.2))
                        .overlay { if i == tete || i == tete - 1 { RoundedRectangle(cornerRadius: 2).fill(couleur).brightness(0.25) } }
                }
            }
            .padding(7).background(Console.creux, in: RoundedRectangle(cornerRadius: 8))
        }.accessibilityHidden(true)
    }
}

/// Une touche qui s'enfonce.
struct Touche: ButtonStyle {
    var couleur: Color
    @Environment(\.isEnabled) private var actif
    func makeBody(configuration c: Configuration) -> some View {
        c.label.fontWeight(.semibold).foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 9)
            .background(couleur, in: RoundedRectangle(cornerRadius: 8))
            .offset(y: c.isPressed ? 3 : 0)
            // Le chant de la touche, plus sombre, qui disparaît quand on appuie.
            .background { ZStack { RoundedRectangle(cornerRadius: 8).fill(couleur); RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.35)) }.offset(y: 3) }
            .compositingGroup().brightness(c.isPressed ? -0.05 : 0).opacity(actif ? 1 : 0.45)
            .padding(.bottom, 3).contentShape(Rectangle())
            .animation(.easeOut(duration: 0.08), value: c.isPressed)
    }
}

/// La signature de l'app : une tranche par IA.
struct Tranche: View {
    var agent: Agent, activite: Activite, tokens: Int, part: Double, pause: Bool
    var body: some View {
        VStack(spacing: 0) {
            agent.couleur.frame(height: 6)
            VStack(spacing: 10) {
                Logo(agent: agent, taille: 34).padding(.top, 14)
                Text(agent.court).font(.system(size: 13, weight: .semibold)).foregroundStyle(agent.couleur)
                TimelineView(.periodic(from: .now, by: 1)) { c in
                    VStack(spacing: 5) {
                        Voyant(couleur: agent.couleur, allume: activite.actif && !pause)
                        Text(etat).font(.system(size: 11, weight: .medium))
                        Text(depuis(c.date)).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Jauge(niveau: part, couleur: agent.couleur, active: activite.actif && !pause).frame(width: 42, height: 190)
                Text(court(tokens)).font(.system(size: 13, weight: .semibold)).monospacedDigit().padding(.bottom, 12)
            }.frame(maxWidth: .infinity)
        }
        .background(agent.surface).clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(agent.couleur.opacity(activite.actif ? 1 : 0.45), lineWidth: 1.5) }
        .help(aide).accessibilityElement(children: .ignore).accessibilityLabel("\(agent.nom), \(etat), \(court(tokens)) tokens")
    }
    private var etat: String {
        if pause && activite.actif { return "En pause" }
        switch activite { case .attend: return "Attend"; case .reflechit: return "Réfléchit"; case .travaille: return "Travaille" }
    }
    private func depuis(_ d: Date) -> String {
        switch activite { case .attend: " "; case .reflechit(let x), .travaille(_, let x): duree(d.timeIntervalSince(x)) }
    }
    private var aide: String { if case .travaille(let t, _) = activite { return "\(agent.nom) : \(t)" }; return "\(agent.nom) : \(agent.role)" }
}

func duree(_ s: TimeInterval) -> String { let n = max(0, Int(s)); return n < 60 ? "\(n) s" : "\(n / 60) min \(n % 60)" }
