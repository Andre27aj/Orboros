import SwiftUI
import OrborosCore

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

extension Teinte {
    var couleur: Color {
        switch self {
        case .terracotta: teinte(0xC4502F, 0xE2664A); case .vert: teinte(0x1E7F53, 0x33A871); case .bleu: teinte(0x1F63DB, 0x3B86FF); case .ambre: teinte(0xB87300, 0xF5A20B)
        case .violet: teinte(0x7A45D6, 0xA87BFF); case .rose: teinte(0xC2347B, 0xF2639F); case .turquoise: teinte(0x0B7C86, 0x2BB8C4); case .gris: teinte(0x5B6270, 0x9AA1AE)
        }
    }
    /// Surface de sa tranche.
    var surface: Color {
        switch self {
        case .terracotta: teinte(0xF7DFD7, 0x46271F); case .vert: teinte(0xD6EFE1, 0x18382A); case .bleu: teinte(0xDBE7FC, 0x182C4D); case .ambre: teinte(0xFBEACB, 0x45310F)
        case .violet: teinte(0xE9DFFB, 0x32254F); case .rose: teinte(0xF9DCE9, 0x4A1F35); case .turquoise: teinte(0xD2EFF1, 0x123A3E); case .gris: teinte(0xE1E3E8, 0x2B2E35)
        }
    }
    var titre: String { rawValue.capitalized }
}

enum Logos {
    private static var caches: [String: NSImage] = [:]
    static func image(_ n: String) -> NSImage? {
        if let i = caches[n] { return i }
        let i = Bundle.main.url(forResource: n, withExtension: "svg").flatMap { NSImage(contentsOf: $0) }
        i?.isTemplate = true
        caches[n] = i
        return i
    }
}

/// Le symbole choisi pour le membre, sinon le logo de son IA.
struct Logo: View {
    var carte: Carte
    var taille: CGFloat = 32
    var body: some View {
        Group {
            if let s = carte.symbole { Image(systemName: s).resizable().scaledToFit() }
            else if let l = carte.logo.flatMap(Logos.image) { Image(nsImage: l).resizable().scaledToFit() }
            else { Image(systemName: "cloud.fill").resizable().scaledToFit() }
        }
        .foregroundStyle(carte.teinte.couleur).frame(width: taille, height: taille).accessibilityLabel(carte.nom)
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
    var membre: Membre, chef = false, activite: Activite, limite: Limite?, pause: Bool, hauteur: CGFloat = 190, repos = false, souci: String?
    var body: some View {
        VStack(spacing: 0) {
            membre.teinte.couleur.frame(height: 6)
            VStack(spacing: 8) {
                Logo(carte: membre.carte, taille: 34).padding(.top, 14)
                Text(membre.nom).font(.system(size: 13, weight: .semibold)).foregroundStyle(membre.teinte.couleur).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8).frame(height: 32).padding(.horizontal, 4)
                HStack(spacing: 3) {
                    if souci != nil { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(EtatTache.echec.couleur) }
                    Text(membre.nomModele).lineLimit(1).truncationMode(.middle)
                }.font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 5)
                TimelineView(.periodic(from: .now, by: 1)) { c in
                    VStack(spacing: 5) {
                        Voyant(couleur: membre.teinte.couleur, allume: activite.actif && !pause)
                        Text(etat).font(.system(size: 11, weight: .medium))
                        Text(depuis(c.date)).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Jauge(niveau: Double(limite?.session ?? 0) / 100, couleur: membre.teinte.couleur, active: activite.actif && !pause).frame(width: 42, height: hauteur)
                VStack(spacing: 1) {
                    Text(limite?.session.map { "\($0) %" } ?? (membre.ia == .ollama ? "Illimité" : "–")).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    Text(limite?.session == nil ? (membre.ia == .ollama ? "sur ton Mac" : "non connu") : "de session").font(.system(size: 10)).foregroundStyle(.secondary)
                }.padding(.bottom, 12)
            }.frame(maxWidth: .infinity)
        }
        .background(membre.teinte.surface).clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(membre.teinte.couleur.opacity(activite.actif ? 1 : 0.45), lineWidth: 1.5) }
        .overlay(alignment: .topTrailing) { if chef { Couronne().padding(.top, 11).padding(.trailing, 6) } }
        .opacity(repos ? 0.45 : 1)
        .help(souci ?? aide).accessibilityElement(children: .ignore).accessibilityLabel("\(membre.nom), \(membre.nomModele), \(etat), \(limite?.session.map { "\($0) % de la session utilisés" } ?? "limite non connue")")
    }
    private var etat: String {
        if repos { return "Au repos" }
        if pause && activite.actif { return "En pause" }
        switch activite { case .attend: return "Attend"; case .reflechit: return "Réfléchit"; case .travaille: return "Travaille" }
    }
    private func depuis(_ d: Date) -> String {
        switch activite { case .attend: " "; case .reflechit(let x), .travaille(_, let x): duree(d.timeIntervalSince(x)) }
    }
    private var aide: String { if case .travaille(let t, _) = activite { return "\(membre.nom) : \(t)" }; return "\(membre.nom) : \(membre.role)" }
}

func duree(_ s: TimeInterval) -> String { let n = max(0, Int(s)); return n < 60 ? "\(n) s" : "\(n / 60) min \(n % 60)" }

struct Couronne: View { var body: some View { Image(systemName: "crown.fill").font(.system(size: 10)).foregroundStyle(Teinte.ambre.couleur).help("Chef d'équipe").accessibilityLabel("Chef d'équipe") } }
