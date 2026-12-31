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
    private var annule = false, tropLong = false, groupe = false

    static func lancer(_ nom: String, _ args: [String], entree: String, dossier: String, delai: Double, variables: [String: String] = [:], groupe: Bool = false) async throws -> (code: Int32, sortie: Data, erreurs: String) {
        guard let chemin = Outils.chemin(nom) else { throw Erreur.introuvable(nom) }
        try Task.checkCancellation()
        let moi = Processus(); moi.groupe = groupe
        return try await withTaskCancellationHandler {
            try await moi.executer(nom, chemin, args, entree, dossier, delai, variables)
        } onCancel: { moi.stop(annulation: true) }
    }

    private func stop(annulation: Bool) {
        verrou.lock(); defer { verrou.unlock() }
        if annulation { annule = true } else { tropLong = true }
        guard p.isRunning else { return }
        let pid = p.processIdentifier
        // Chaque programme a son propre groupe : on arrête aussi ce qu'il a lancé.
        if groupe, pid > 1, getpgid(pid) == pid {
            kill(-pid, SIGTERM)
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { kill(-pid, SIGKILL) }
            return
        }
        p.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [p] in if p.isRunning { kill(pid, SIGKILL) } }
    }

    private func executer(_ nom: String, _ chemin: String, _ args: [String], _ entree: String, _ dossier: String, _ delai: Double, _ variables: [String: String]) async throws -> (code: Int32, sortie: Data, erreurs: String) {
        // La sortie va dans des fichiers : un tuyau resterait ouvert tant qu'un sous-programme oublié le tient.
        let f = FileManager.default, d = f.temporaryDirectory.appendingPathComponent("orboros-sortie-\(UUID().uuidString)")
        try f.createDirectory(at: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? f.removeItem(at: d) }
        let fo = d.appendingPathComponent("o"), fe = d.appendingPathComponent("e")
        for u in [fo, fe] { f.createFile(atPath: u.path, contents: nil) }
        let e = Pipe(), s = try FileHandle(forWritingTo: fo), err = try FileHandle(forWritingTo: fe)
        defer { try? s.close(); try? err.close() }
        p.executableURL = URL(fileURLWithPath: chemin)
        p.arguments = args
        p.environment = Outils.environnement.merging(variables) { $1 }
        p.currentDirectoryURL = URL(fileURLWithPath: dossier)
        p.standardInput = e; p.standardOutput = s; p.standardError = err
        // Écrire à un programme déjà fermé ne doit pas tuer l'app.
        _ = fcntl(e.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let minuterie = DispatchWorkItem { [weak self] in self?.stop(annulation: false) }
        // terminationHandler, posé avant le départ : waitUntilExit rate parfois la fin d'un programme et attend pour toujours.
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            p.terminationHandler = { _ in c.resume() }
            do {
                try verrou.withLock { if annule { throw CancellationError() }; try p.run() }
            } catch { p.terminationHandler = nil; c.resume(throwing: error); return }
            DispatchQueue.global().asyncAfter(deadline: .now() + delai, execute: minuterie)
            DispatchQueue.global().async {
                try? e.fileHandleForWriting.write(contentsOf: Data(entree.utf8))
                try? e.fileHandleForWriting.close()
            }
        }
        minuterie.cancel()
        let (a, t) = verrou.withLock { (annule, tropLong) }
        if a { throw CancellationError() }
        if t { throw Erreur.delai(nom.capitalized) }
        let o = (try? Data(contentsOf: fo)) ?? Data(), x = (try? Data(contentsOf: fe)) ?? Data()
        return (p.terminationStatus, o, String(decoding: x, as: UTF8.self))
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
