import Foundation

/// Le résultat d'un test lancé par l'app.
public struct Essai: Sendable {
    public var code: Int32, sortie: String, tropLong = false
    public var ok: Bool { code == 0 && !tropLong }
    public init(code: Int32, sortie: String, tropLong: Bool = false) { self.code = code; self.sortie = sortie; self.tropLong = tropLong }
}

/// Lance une commande sur une copie du projet, sans internet et sans accès au reste du Mac.
public enum BacASable {
    /// Tout est interdit par défaut ; seuls les outils du système sont lisibles, et seule la copie est modifiable.
    static let profil = """
    (version 1)
    (deny default)
    (import "system.sb")
    (allow process-fork)
    (allow process-exec)
    (deny process-exec (literal "/usr/bin/open") (literal "/usr/bin/osascript") (literal "/bin/launchctl") (literal "/usr/bin/security") (literal "/usr/bin/sudo"))
    (deny appleevent-send)
    (deny network*)
    (allow signal (target same-sandbox))
    (allow sysctl-read)
    (allow file-read-metadata)
    (allow file-read* (literal "/") (subpath "/usr") (subpath "/bin") (subpath "/sbin") (subpath "/System") (subpath "/Library/Developer") (subpath "/Library/Frameworks") (subpath "/opt/homebrew") (subpath "/private/etc") (subpath "/private/var/select") (subpath "/private/var/db/xcode_select_link") (subpath "/Applications/Xcode.app") (subpath "/dev") (subpath (param "NODE")) (subpath (param "RUST")) (subpath (param "BAC")))
    (allow file-write* (subpath (param "BAC")) (literal "/dev/null") (literal "/dev/tty"))
    """
    private static let xcode = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link")) ?? "/Library/Developer/CommandLineTools"
    static var chemins: [String] {
        // Les vrais outils d'Apple d'abord : ceux de /usr/bin cherchent Xcode à chaque appel et écrivent hors de la copie.
        Outils.dossiers.filter { $0.contains("/.nvm/") } + ["/opt/homebrew/bin", "\(xcode)/Toolchains/XcodeDefault.xctoolchain/usr/bin", "\(xcode)/usr/bin", "/usr/local/bin", "/usr/bin", "/bin"]
    }
    /// Ce qu'une IA peut utiliser dans sa commande de test.
    public static var outils: [String] {
        ["node", "npm", "python3", "swift", "swiftc", "clang", "ruby", "go", "cargo", "php", "java", "lua", "lune", "deno", "bun"].filter { n in chemins.contains { FileManager.default.isExecutableFile(atPath: "\($0)/\(n)") } }
    }
    public static func lancable(_ f: String) -> Bool { ["js", "mjs", "cjs", "ts", "py", "swift", "rb", "go", "rs", "c", "cpp", "java", "sh", "php"].contains((f as NSString).pathExtension.lowercased()) }

    public static func lancer(_ commande: String, dossier: String, delai: Double = 60) async throws -> Essai {
        let f = FileManager.default
        let bac = f.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("orboros-test-\(UUID().uuidString)")
        // Le vrai chemin : /var est un lien vers /private/var, et le bac compare les chemins réels.
        let reel = bac.path.hasPrefix("/var/") ? "/private" + bac.path : bac.path
        defer { try? f.removeItem(at: bac) }
        try f.createDirectory(at: bac, withIntermediateDirectories: true)
        try f.copyItem(at: URL(fileURLWithPath: dossier), to: bac.appendingPathComponent("projet"))
        for d in ["maison", "tmp"] { try f.createDirectory(at: bac.appendingPathComponent(d), withIntermediateDirectories: true) }
        let journal = bac.appendingPathComponent("sortie.txt"); f.createFile(atPath: journal.path, contents: nil)
        let h = try FileHandle(forWritingTo: journal); defer { try? h.close() }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Un programme fou est arrêté : temps de calcul et taille de fichier limités.
        p.arguments = ["-c", "ulimit -t 120; ulimit -f 409600; exec /usr/bin/sandbox-exec \"$@\"", "sh", "-D", "BAC=\(reel)", "-D", "NODE=\(Outils.maison)/.nvm/versions", "-D", "RUST=\(Outils.maison)/.rustup/toolchains", "-p", profil, "/bin/sh", "-c", commande]
        let sdk = ["\(xcode)/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk", "\(xcode)/SDKs/MacOSX.sdk"].first { f.fileExists(atPath: $0) }
        // Rien de l'environnement de l'app : il peut contenir des clés.
        p.environment = ["HOME": reel + "/maison", "TMPDIR": reel + "/tmp", "PATH": chemins.joined(separator: ":"), "LANG": "fr_FR.UTF-8", "CI": "1", "PYTHONDONTWRITEBYTECODE": "1", "DEVELOPER_DIR": xcode, "SDKROOT": sdk ?? ""]
        p.currentDirectoryURL = URL(fileURLWithPath: reel + "/projet")
        p.standardInput = FileHandle.nullDevice; p.standardOutput = h; p.standardError = h

        let tropLong = Drapeau()
        try Task.checkCancellation()
        let code: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Int32, Error>) in
                p.terminationHandler = { c.resume(returning: $0.terminationStatus) }
                do { try p.run() } catch { p.terminationHandler = nil; c.resume(throwing: error); return }
                DispatchQueue.global().asyncAfter(deadline: .now() + delai) { if p.isRunning { tropLong.lever(); tuer(p) } }
            }
        } onCancel: { tuer(p) }
        // Ce que la commande aurait laissé tourner derrière elle.
        tuer(p)
        try Task.checkCancellation()
        try? h.synchronize()
        let r = try FileHandle(forReadingFrom: journal); defer { try? r.close() }
        let taille = try r.seekToEnd(); try r.seek(toOffset: taille > 6000 ? taille - 6000 : 0)
        let sortie = String(decoding: try r.readToEnd() ?? Data(), as: UTF8.self).replacingOccurrences(of: reel + "/projet/", with: "").replacingOccurrences(of: reel, with: "")
        return Essai(code: code, sortie: sortie.trimmingCharacters(in: .whitespacesAndNewlines), tropLong: tropLong.leve)
    }
    /// Process met chaque programme dans son propre groupe : on arrête aussi ses enfants.
    private static func tuer(_ p: Process) {
        let pid = p.processIdentifier
        guard pid > 1 else { return }
        if p.isRunning, getpgid(pid) != pid { kill(pid, SIGKILL) } else { kill(-pid, SIGKILL) }
    }
}

private final class Drapeau: @unchecked Sendable {
    private let v = NSLock(); private var x = false
    func lever() { v.withLock { x = true } }
    var leve: Bool { v.withLock { x } }
}
