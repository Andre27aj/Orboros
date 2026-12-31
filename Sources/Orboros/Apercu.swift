import SwiftUI
import QuickLookUI
import WebKit
import OrborosCore

struct Livre: Identifiable, Equatable { let url: URL; let dossier: URL; var id: String { url.path } }

/// Montre un fichier du projet sans quitter le salon.
struct Apercu: View {
    let livre: Livre
    @Environment(\.dismiss) private var fermer
    @State private var version = 0
    private enum Sorte { case page, texte(String), autre, absent }
    private var sorte: Sorte {
        guard FileManager.default.fileExists(atPath: livre.url.path) else { return .absent }
        let ext = livre.url.pathExtension.lowercased()
        if ["html", "htm"].contains(ext) { return .page }
        if ["pdf", "doc", "docx", "rtf", "odt"].contains(ext) { return .autre }
        if let t = Jointes.texte(livre.url) { return .texte(t.count > 200_000 ? String(t.prefix(200_000)) + "\n\n(La suite est trop longue pour l'aperçu.)" : t) }
        return .autre
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: livre.url.path)).resizable().frame(width: 22, height: 22)
                Text(livre.url.lastPathComponent).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button { version += 1 } label: { Image(systemName: "arrow.clockwise") }.help("Relire le fichier").accessibilityLabel("Relire le fichier")
                Button("Ouvrir") { NSWorkspace.shared.open(livre.url) }.help("Ouvrir dans l'app habituelle")
                Button("Montrer dans le Finder") { NSWorkspace.shared.activateFileViewerSelecting([livre.url]) }
                Button("Fermer") { fermer() }.keyboardShortcut(.cancelAction)
            }.padding(14).background(Console.rail)
            Rectangle().fill(Console.trait).frame(height: 1)
            Group {
                switch sorte {
                case .page: PageWeb(livre: livre)
                case .texte(let t):
                    let md = livre.url.pathExtension.lowercased() == "md"
                    ScrollView(md ? .vertical : [.vertical, .horizontal]) {
                        Group { if md { Text(Self.markdown(t)).font(.system(size: 14)).lineSpacing(4).frame(maxWidth: 680, alignment: .leading) } else { Text(t).font(.system(size: 12, design: .monospaced)).lineSpacing(3).fixedSize() } }
                            .textSelection(.enabled).padding(24).frame(maxWidth: .infinity, alignment: md ? .center : .leading)
                    }.background(Console.fond)
                case .autre: CoupDOeil(url: livre.url)
                case .absent: ContentUnavailableView("Fichier introuvable", systemImage: "doc.questionmark", description: Text("Il a été déplacé ou supprimé."))
                }
            }.id(version).frame(maxWidth: .infinity, maxHeight: .infinity)
        }.frame(minWidth: 860, idealWidth: 980, minHeight: 560, idealHeight: 700)
    }
    /// Les titres et les listes restent lisibles, ligne par ligne.
    static func markdown(_ s: String) -> AttributedString {
        var r = AttributedString()
        for l in s.components(separatedBy: "\n") {
            let n = l.prefix { $0 == "#" }.count
            var x = Ligne.riche(n > 0 && n < 7 ? String(l.dropFirst(n)).trimmingCharacters(in: .whitespaces) : l.hasPrefix("- ") || l.hasPrefix("* ") ? "•  " + l.dropFirst(2) : l)
            if n > 0 && n < 7 { x.font = .system(size: n == 1 ? 24 : n == 2 ? 19 : 16, weight: .bold) }
            r += x; r += AttributedString("\n")
        }
        return r
    }
}

/// La page tourne sans garder de données ; ses liens s'ouvrent dans le navigateur.
private struct PageWeb: NSViewRepresentable {
    let livre: Livre
    func makeCoordinator() -> Garde { Garde() }
    func makeNSView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent()
        let v = WKWebView(frame: .zero, configuration: c); v.navigationDelegate = context.coordinator
        v.loadFileURL(livre.url, allowingReadAccessTo: livre.dossier)
        return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {}
    final class Garde: NSObject, WKNavigationDelegate {
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let u = a.request.url, a.targetFrame?.isMainFrame != false, !u.isFileURL, u.scheme != "about" else { return .allow }
            if a.navigationType == .linkActivated, ["http", "https"].contains(u.scheme) { NSWorkspace.shared.open(u) }
            return .cancel
        }
    }
}

private struct CoupDOeil: NSViewRepresentable {
    let url: URL
    func makeNSView(context: Context) -> QLPreviewView { let v = QLPreviewView(frame: .zero, style: .normal)!; v.previewItem = url as NSURL; return v }
    func updateNSView(_ v: QLPreviewView, context: Context) {}
    static func dismantleNSView(_ v: QLPreviewView, coordinator: ()) { v.close() }
}
