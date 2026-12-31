import Foundation

public enum Outils {
    static let maison = FileManager.default.homeDirectoryForCurrentUser.path
    /// Une app lancée depuis le Finder n'a pas le PATH du Terminal : on cherche nous-mêmes.
    static var dossiers: [String] {
        let nvm = maison + "/.nvm/versions/node"
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(nvm)/\($0)/bin" }
        return [maison + "/.local/bin"] + versions + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"] + ["/.bun/bin", "/.volta/bin", "/.npm-global/bin", "/.cargo/bin", "/.opencode/bin"].map { maison + $0 }
    }
    public static func chemin(_ nom: String) -> String? {
        dossiers.map { "\($0)/\(nom)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    static var environnement: [String: String] {
        var e = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") }
        e["PATH"] = dossiers.joined(separator: ":")
        return e
    }
}

/// Lance un programme, lui donne `entree`, et rend sa sortie. S'arrête si la tâche est annulée ou trop longue.
final class Processus: @unchecked Sendable {
    private let p = Process()
    private let verrou = NSLock()
    private var annule = false, tropLong = false

    static func lancer(_ nom: String, _ args: [String], entree: String, dossier: String, delai: Double) async throws -> (code: Int32, sortie: Data, erreurs: String) {
        guard let chemin = Outils.chemin(nom) else { throw Erreur.introuvable(nom) }
        try Task.checkCancellation()
        let moi = Processus()
        return try await withTaskCancellationHandler {
            try await moi.executer(nom, chemin, args, entree, dossier, delai)
        } onCancel: { moi.stop(annulation: true) }
    }

    private func stop(annulation: Bool) {
        verrou.lock(); defer { verrou.unlock() }
        if annulation { annule = true } else { tropLong = true }
        guard p.isRunning else { return }
        p.terminate()
        let pid = p.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [p] in if p.isRunning { kill(pid, SIGKILL) } }
    }

    private func executer(_ nom: String, _ chemin: String, _ args: [String], _ entree: String, _ dossier: String, _ delai: Double) async throws -> (code: Int32, sortie: Data, erreurs: String) {
        let e = Pipe(), s = Pipe(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: chemin)
        p.arguments = args
        p.environment = Outils.environnement
        p.currentDirectoryURL = URL(fileURLWithPath: dossier)
        p.standardInput = e; p.standardOutput = s; p.standardError = err
        // Écrire à un programme déjà fermé ne doit pas tuer l'app.
        _ = fcntl(e.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try verrou.withLock {
            if annule { throw CancellationError() }
            try p.run()
        }
        let minuterie = DispatchWorkItem { [weak self] in self?.stop(annulation: false) }
        DispatchQueue.global().asyncAfter(deadline: .now() + delai, execute: minuterie)
        DispatchQueue.global().async {
            try? e.fileHandleForWriting.write(contentsOf: Data(entree.utf8))
            try? e.fileHandleForWriting.close()
        }
        async let sortie = Self.lire(s)
        async let erreurs = Self.lire(err)
        let (o, x) = await (sortie, erreurs)
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async { self.p.waitUntilExit(); c.resume() }
        }
        minuterie.cancel()
        let (a, t) = verrou.withLock { (annule, tropLong) }
        if a { throw CancellationError() }
        if t { throw Erreur.delai(nom.capitalized) }
        return (p.terminationStatus, o, String(decoding: x, as: UTF8.self))
    }

    private static func lire(_ t: Pipe) async -> Data {
        await withCheckedContinuation { c in
            DispatchQueue.global().async { c.resume(returning: (try? t.fileHandleForReading.readToEnd()) ?? Data()) }
        }
    }
}

/// Une seule personne à la fois (Chrome, Mistral).
actor Verrou {
    private var pris = false
    private var file: [CheckedContinuation<Void, Never>] = []
    private func prendre() async {
        if !pris { pris = true; return }
        await withCheckedContinuation { file.append($0) }
    }
    private func rendre() { if file.isEmpty { pris = false } else { file.removeFirst().resume() } }
    nonisolated func seul<T: Sendable>(_ f: @Sendable () async throws -> T) async throws -> T {
        await prendre()
        do {
            try Task.checkCancellation()
            let r = try await f(); await rendre(); return r
        } catch { await rendre(); throw error }
    }
}
