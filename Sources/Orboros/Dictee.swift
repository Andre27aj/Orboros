import SwiftUI
import AVFoundation
import Speech

/// Écrit ce que tu dis dans le champ du message. Rien n'est envoyé à l'équipe tant que tu n'as pas cliqué sur Envoyer.
@MainActor
final class Dictee: ObservableObject {
    @Published private(set) var active = false
    @Published var erreur: String?
    private var moteur: AVAudioEngine?
    private var demande: SFSpeechAudioBufferRecognitionRequest?
    private var tache: SFSpeechRecognitionTask?
    private var passage = 0

    func basculer(_ texte: Binding<String>) { if active { arreter() } else { Task { await demarrer(texte) } } }
    func arreter() {
        guard active else { return }
        active = false
        moteur?.stop(); moteur?.inputNode.removeTap(onBus: 0); moteur = nil
        // Les derniers mots arrivent encore après l'arrêt du micro.
        demande?.endAudio(); demande = nil
    }
    private func demarrer(_ texte: Binding<String>) async {
        guard await Self.micro() else { erreur = "Autorise le micro pour Orboros dans Réglages Système › Confidentialité et sécurité › Microphone."; return }
        guard await Self.parole() else { erreur = "Autorise Orboros dans Réglages Système › Confidentialité et sécurité › Reconnaissance vocale."; return }
        guard !active else { return }
        guard let r = SFSpeechRecognizer(locale: Locale(identifier: "fr_FR")), r.isAvailable else { erreur = "La dictée en français n'est pas disponible. Active la Dictée dans Réglages Système › Clavier."; return }
        let d = SFSpeechAudioBufferRecognitionRequest(), m = AVAudioEngine()
        d.shouldReportPartialResults = true; d.addsPunctuation = true
        // Sur le Mac quand c'est possible : la voix ne part pas chez Apple.
        d.requiresOnDeviceRecognition = r.supportsOnDeviceRecognition
        let format = m.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { erreur = "Aucun micro trouvé."; return }
        Self.brancher(m, format, d)
        do { m.prepare(); try m.start() } catch { m.inputNode.removeTap(onBus: 0); erreur = "Le micro ne démarre pas : \(error.localizedDescription)"; return }
        passage += 1
        let n = passage, avant = texte.wrappedValue.isEmpty ? "" : texte.wrappedValue + " "
        moteur = m; demande = d; active = true
        tache = Self.ecouter(r, d) { [weak self] dit, souci in
            guard let self, self.passage == n else { return }
            // Une fois le message envoyé, un mot en retard ne doit pas revenir dans le champ vide.
            if let dit, !dit.isEmpty, self.active || texte.wrappedValue.hasPrefix(avant), self.active || !texte.wrappedValue.isEmpty { texte.wrappedValue = avant + dit }
            if let souci { let marchait = self.active; self.arreter(); if marchait { self.erreur = "La dictée s'est arrêtée : \(souci)" } }
        }
    }
    /// Hors de l'acteur principal : le son et les réponses arrivent sur d'autres files.
    nonisolated private static func brancher(_ m: AVAudioEngine, _ f: AVAudioFormat, _ d: SFSpeechAudioBufferRecognitionRequest) {
        m.inputNode.installTap(onBus: 0, bufferSize: 1024, format: f) { @Sendable b, _ in d.append(b) }
    }
    nonisolated private static func ecouter(_ r: SFSpeechRecognizer, _ d: SFSpeechAudioBufferRecognitionRequest, _ f: @escaping @MainActor @Sendable (String?, String?) -> Void) -> SFSpeechRecognitionTask {
        r.recognitionTask(with: d) { @Sendable x, e in
            let t = x?.bestTranscription.formattedString, s = e?.localizedDescription
            Task { @MainActor in f(t, s) }
        }
    }
    nonisolated private static func micro() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }
    nonisolated private static func parole() async -> Bool { await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { @Sendable s in c.resume(returning: s == .authorized) } } }
}
