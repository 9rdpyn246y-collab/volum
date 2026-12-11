import Cocoa
import WebKit

/// « À propos de Volum » (v1.49) : Nouveautés, À venir, Notre histoire.
/// Même code que le site (web/js/about.js, copié dans l'app par build-app.sh) et mêmes textes :
/// CHANGELOG.md, la partie « À venir » d'A-FAIRE.md (A-VENIR.md) et HISTOIRE.md, relus à chaque ouverture.
final class AboutWindow: NSObject, WKNavigationDelegate {
    static var shared: AboutWindow?
    let window: NSWindow
    private(set) var web: WKWebView!

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 700), styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = "À propos de Volum"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 480)
        web = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        window.contentView = web
        window.center()
    }

    /// Un texte livré avec l'app, sinon (app lancée depuis le dépôt) le fichier à la racine du dépôt.
    static func text(_ name: String, _ ext: String) -> String {
        let url = Bundle.main.url(forResource: name, withExtension: ext)
            ?? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("../../../\(name).\(ext)").standardized
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }

    static func html(page: String = "home") -> String? {
        guard let js = SchemaWindow.script("about") else { return nil }
        var roadmap = text("A-VENIR", "md")
        if roadmap.isEmpty { roadmap = text("A-FAIRE", "md") }
        var icon = ""
        if let tiff = NSApp.applicationIconImage?.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let small = NSImage(size: NSSize(width: 192, height: 192), flipped: false, drawingHandler: { r in rep.draw(in: r); return true }).tiffRepresentation,
           let png = NSBitmapImageRep(data: small)?.representation(using: .png, properties: [:]) {
            icon = "data:image/png;base64," + png.base64EncodedString()
        }
        let data: [String: String] = ["version": version, "icon": icon, "changelog": text("CHANGELOG", "md"),
                                      "roadmap": roadmap, "story": text("HISTOIRE", "md"), "page": page, "inApp": "1"]
        guard let json = (try? JSONSerialization.data(withJSONObject: data)).flatMap({ String(data: $0, encoding: .utf8) }) else { return nil }
        return """
        <!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <style>html,body{margin:0;height:100%;overflow:hidden}#root{height:100vh;padding-top:18px;box-sizing:border-box}</style></head>
        <body><div id="root"></div><script>
        \(js)
        window.volumAbout = mountAbout(document.getElementById('root'), \(json.replacingOccurrences(of: "</", with: "<\\/")));
        </script></body></html>
        """
    }

    func load(page: String = "home") {
        guard let h = AboutWindow.html(page: page) else {
            web.loadHTMLString("<p style='font:14px -apple-system;padding:20px'>Les fichiers d'« À propos » manquent dans l'app. Réinstalle Volum.</p>", baseURL: nil)
            return
        }
        web.loadHTMLString(h, baseURL: nil)
    }

    /// Les liens s'ouvrent dans le navigateur.
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
            NSWorkspace.shared.open(url); decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }

    static func show(page: String = "home") {
        if shared == nil { shared = AboutWindow() }
        guard let s = shared else { return }
        s.load(page: page)
        s.window.makeKeyAndOrderFront(nil)
    }
}
