import CryptoKit
import Foundation
import Security

/// Cherche, vérifie et installe une nouvelle version publiée sur GitHub.
public struct MiseAJour: Sendable {
    public static let source = URL(string: "https://api.github.com/repos/Andre27aj/Orboros/releases/latest")!
    /// La clé privée reste sur le Mac de l'auteur : sans elle, personne ne peut fabriquer une mise à jour acceptée.
    public static let clePublique = "8ZnLKae3XOXbWv0E7MkMwfuyIZRmgwVXsgHhpU4a8aA="

    public struct Prete: Sendable { public var version: String; public var app: URL; public var dossier: URL }

    /// L'app à remplacer.
    let app: URL
    let source: URL, cle: String
    public init(app: URL, source: URL = MiseAJour.source, cle: String = MiseAJour.clePublique) { self.app = app; self.source = source; self.cle = cle }

    private struct Version: Decodable {
        struct Fichier: Decodable { var name: String; var browser_download_url: URL }
        var tag_name: String; var assets: [Fichier]
    }

    public static func plusRecente(_ a: String, que b: String) -> Bool {
        func n(_ s: String) -> [Int]? {
            let l = s.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
            return l.isEmpty || l.contains(nil) ? nil : l.compactMap { $0 }
        }
        guard var x = n(a), var y = n(b) else { return false }
        while x.count < y.count { x.append(0) }
        while y.count < x.count { y.append(0) }
        return y.lexicographicallyPrecedes(x)
    }

    /// Ce qui empêche de remplacer l'app, en clair.
    public var obstacle: String? {
        if app.path.contains("/AppTranslocation/") { return "Pour recevoir les mises à jour, glisse Orboros dans Applications puis rouvre-la." }
        if !FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) { return "Orboros n'a pas le droit de se remplacer dans ce dossier." }
        return nil
    }

    /// nil si l'app est à jour. Rien n'est ouvert ni installé avant que la signature soit vérifiée.
    /// deja : la version déjà téléchargée, inutile de la reprendre à chaque vérification.
    public func chercher(deja: String? = nil) async throws -> Prete? {
        guard let ici = Self.info(app) else { throw Erreur.appel("Version actuelle illisible.") }
        var q = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        q.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let v = try JSONDecoder().decode(Version.self, from: try await Self.lire(q))
        let numero = v.tag_name.hasPrefix("v") ? String(v.tag_name.dropFirst()) : v.tag_name
        guard Self.plusRecente(numero, que: ici.version), numero != deja else { return nil }
        if let o = obstacle { throw Erreur.appel("La version \(numero) est sortie. " + o) }
        guard let zip = v.assets.first(where: { $0.name == "Orboros.zip" }), let sig = v.assets.first(where: { $0.name == "Orboros.zip.sig" }) else { throw Erreur.appel("La version \(numero) n'est pas encore complète. Réessaie plus tard.") }

        let signature = try await Self.lire(URLRequest(url: sig.browser_download_url, timeoutInterval: 30))
        let paquet = try await Self.lire(URLRequest(url: zip.browser_download_url, timeoutInterval: 300))
        guard let k = Data(base64Encoded: cle), let publique = try? Curve25519.Signing.PublicKey(rawRepresentation: k),
              let s = Data(base64Encoded: String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)), publique.isValidSignature(s, for: paquet)
        else { throw Erreur.appel("La mise à jour \(numero) a été refusée : sa signature n'est pas la bonne.") }

        // Sur le même disque que l'app : le remplacement se fait d'un coup.
        let d = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        do {
            let f = d.appendingPathComponent("Orboros.zip"); try paquet.write(to: f)
            try await Self.ouvrir(f, dans: d.appendingPathComponent("contenu"))
            let neuve = d.appendingPathComponent("contenu/Orboros.app")
            // La version vient du paquet signé : une ancienne version rejouée est refusée.
            guard let i = Self.info(neuve), i.id == ici.id, i.version == numero, Self.intacte(neuve) else { throw Erreur.appel("La mise à jour \(numero) est abîmée ou n'est pas la bonne.") }
            return Prete(version: numero, app: neuve, dossier: d)
        } catch { try? FileManager.default.removeItem(at: d); throw error }
    }

    /// Remplace l'app. En cas d'échec, l'ancienne reste en place.
    public func installer(_ p: Prete) throws {
        defer { try? FileManager.default.removeItem(at: p.dossier) }
        guard Self.intacte(p.app) else { throw Erreur.appel("La mise à jour a été modifiée depuis son téléchargement.") }
        _ = try FileManager.default.replaceItemAt(app, withItemAt: p.app, options: .usingNewMetadataOnly)
    }
    public static func jeter(_ p: Prete) { try? FileManager.default.removeItem(at: p.dossier) }

    /// Change dès que l'app est remplacée sur le disque.
    public var empreinte: String? {
        guard let i = Self.info(app), let a = try? FileManager.default.attributesOfItem(atPath: app.appendingPathComponent("Contents/MacOS/Orboros").path) else { return nil }
        return "\(i.version) \(a[.systemFileNumber] ?? "") \((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    }
    /// Une autre copie complète et valide a pris la place de celle qui tourne.
    public func remplacee(depuis e: String?) -> Bool {
        guard let e, let n = empreinte, n != e else { return false }
        return Self.intacte(app)
    }

    /// Rouvre l'app dès que celle-ci sera fermée.
    public func rouvrirApresFermeture() {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        var ouvrir = ["/usr/bin/open", "-n"]
        // Pour les essais avec un dossier personnel vide.
        if let m = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] { ouvrir += ["--env", "CFFIXED_USER_HOME=\(m)"] }
        p.arguments = ["-c", #"i=0; while kill -0 "$0" 2>/dev/null && [ $i -lt 150 ]; do sleep 0.2; i=$((i+1)); done; exec "$@""#, "\(ProcessInfo.processInfo.processIdentifier)"] + ouvrir + [app.path]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    // MARK: Outils

    private static func lire(_ q: URLRequest) async throws -> Data {
        let (d, r) = try await URLSession.shared.data(for: q)
        if let h = r as? HTTPURLResponse, h.statusCode != 200 { throw Erreur.appel("GitHub ne répond pas comme prévu (erreur \(h.statusCode)).") }
        return d
    }
    /// Lu sur le disque, sans le cache de Bundle.
    static func info(_ app: URL) -> (id: String, version: String)? {
        guard let d = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")), let j = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
              let id = j["CFBundleIdentifier"] as? String, let v = j["CFBundleShortVersionString"] as? String else { return nil }
        return (id, v)
    }
    static func intacte(_ app: URL) -> Bool {
        var c: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &c) == errSecSuccess, let c else { return false }
        return SecStaticCodeCheckValidity(c, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), nil) == errSecSuccess
    }
    private static func ouvrir(_ zip: URL, dans d: URL) async throws {
        try await Task.detached {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = ["-x", "-k", zip.path, d.path]
            p.standardError = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            guard p.terminationStatus == 0 else { throw Erreur.appel("La mise à jour n'a pas pu être ouverte.") }
        }.value
    }
}
