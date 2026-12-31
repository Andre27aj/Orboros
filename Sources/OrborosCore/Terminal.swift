import Foundation

/// Les commandes que le chef lance dans le vrai dossier, une par une, après l'accord du patron.
public enum Terminal {
    static let max = 10, longueur = 1500
    /// Ce qui rend une commande impossible à accepter : ce que le patron lit doit être exactement ce qui part.
    static func refus(_ c: String) -> String? {
        if c.count > longueur { return "Trop longue pour être lue d'un coup d'œil." }
        if c.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format || $0.properties.generalCategory == .lineSeparator || $0.properties.generalCategory == .paragraphSeparator }) { return "Elle doit tenir sur une seule ligne, sans caractère invisible." }
        if c.range(of: #"(^|[\s;&|(`])(sudo|su|doas)(\s|$)"#, options: .regularExpression) != nil { return "Elle demande les droits d'administrateur : le patron doit la lancer lui-même dans le Terminal." }
        return nil
    }
    /// Ce qu'il faut savoir avant d'accepter. Une aide à la lecture, pas une protection.
    public static func alertes(_ c: String) -> [String] {
        func a(_ r: String) -> Bool { c.range(of: r, options: [.regularExpression, .caseInsensitive]) != nil }
        var l: [String] = []
        if a(#"git\s+(\S+\s+)*push|gh\s+(release|pr|issue|repo|gist)\s+(create|edit|upload|merge|comment)|gh\s+api|(npm|yarn|pnpm|cargo)\s+publish|\bdeploy\b"#) { l.append("Elle peut publier en ligne, sous ton nom.") }
        if a(#"\brm\b|\brmdir\b|\bdelete\b|-delete\b|git\s+(\S+\s+)*(clean|reset|restore|checkout)|\btruncate\b|\bdd\b"#) { l.append("Elle peut effacer des fichiers ou des changements, sans corbeille.") }
        if a(#"(curl|wget)\b"#) { l.append("Elle peut télécharger ou envoyer des données.") }
        if a(#"--install\b|/Applications|\b(killall|pkill|kill|osascript|launchctl|defaults)\b"#) { l.append("Elle peut remplacer, fermer ou régler une app.") }
        if a(#"\.(sh|zsh|bash|command|py|js|rb)\b|\bmake\b|npm\s+run"#) { l.append("Elle lance un script : tout ce qu'il contient sera exécuté.") }
        return l
    }
    public typealias Resultat = (code: Int32, sortie: String, tropLong: Bool)
    static func lancer(_ c: String, _ dossier: String) async throws -> Resultat {
        do {
            // La sortie d'erreur est mêlée à l'autre, dans l'ordre. Le groupe permet d'arrêter aussi les sous-programmes.
            let r = try await Processus.lancer("zsh", ["-lc", "exec 2>&1; " + c], entree: "", dossier: dossier, delai: 1200, groupe: true)
            return (r.code, String(decoding: r.sortie.suffix(200_000), as: UTF8.self).replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines), false)
        } catch Erreur.delai { return (-1, "", true) }
    }
}
