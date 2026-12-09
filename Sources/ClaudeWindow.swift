// ClaudeWindow — le site de l'IA choisie (claude.ai, chatgpt.com, gemini.google.com) ouvert dans une fenêtre de Volum (à côté du plan), avec le compte Claude de chacun.
// La connexion reste gardée d'une ouverture à l'autre. Les fenêtres de connexion (Google, Apple) s'ouvrent dans une petite fenêtre.
import Cocoa
import WebKit

final class ClaudeWindow: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    static let shared = ClaudeWindow()
    /// Safari : certains services refusent de se connecter dans une app quand ils ne reconnaissent pas le navigateur.
    static let safariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private var window: NSWindow?
    private(set) var web: WKWebView?
    private var popups: [NSWindow] = []

    var isOpen: Bool { window?.isVisible == true }

    private func make() -> NSWindow {
        if let w = window { return w }
        let conf = WKWebViewConfiguration()
        conf.websiteDataStore = .default()   // la connexion est gardée
        let wv = WKWebView(frame: .zero, configuration: conf)
        wv.customUserAgent = Self.safariUA
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true

        let bar = NSStackView()
        bar.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        let apply = ActionButton("Appliquer au plan", symbol: "square.and.arrow.down.on.square") {
            (NSApp.delegate as? AppDelegate)?.main.claudePanel.applyReply()
        }
        apply.toolTip = "Lit le dernier bloc « volum » de la réponse de l'IA et modifie le plan"
        let newChat = ActionButton("", symbol: "square.and.pencil") { [weak self] in self?.load(AIChoice.current.home) }
        newChat.toolTip = "Nouvelle conversation"
        let browser = ActionButton("", symbol: "safari") { [weak self] in
            if let u = self?.web?.url { NSWorkspace.shared.open(u) }
        }
        browser.toolTip = "Ouvrir dans le navigateur"
        for b in [apply, newChat, browser] { b.controlSize = .small }
        bar.addArrangedSubview(apply); bar.addArrangedSubview(NSView()); bar.addArrangedSubview(newChat); bar.addArrangedSubview(browser)

        let root = NSView()
        for v in [bar, wv] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.topAnchor),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            wv.topAnchor.constraint(equalTo: bar.bottomAnchor),
            wv.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            wv.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 820), styleMask: [.titled, .closable, .resizable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.title = "Claude"
        w.contentView = root
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.setFrameAutosaveName("VolumClaudeWindow")
        if let main = NSApp.mainWindow, w.frame.origin == .zero || !NSScreen.screens.contains(where: { $0.frame.intersects(w.frame) }) {
            let f = main.frame
            w.setFrame(NSRect(x: min(f.maxX + 8, (main.screen?.visibleFrame.maxX ?? f.maxX) - 520), y: f.minY, width: 520, height: f.height), display: false)
        }
        window = w; web = wv
        return w
    }

    /// Ouvre la fenêtre sur cette adresse (claude.ai par défaut).
    func load(_ url: URL? = nil) {
        let w = make()
        w.title = AIChoice.current.name
        let url = url ?? AIChoice.current.home
        web?.load(URLRequest(url: url))
        if ProcessInfo.processInfo.environment["VOLUM_SMOKE"] == nil { w.makeKeyAndOrderFront(nil) }
    }

    /// Le dernier bloc de code de la page qui contient des actions Volum (sans passer par « Copier »).
    func lastVolumBlock(_ done: @escaping (String?) -> Void) {
        guard let wv = web else { return done(nil) }
        let js = """
        (() => { const b = [...document.querySelectorAll('pre, code')].map(e => e.innerText).filter(t => t.includes('"action"'));
                 return b.length ? b[b.length - 1] : null; })()
        """
        wv.evaluateJavaScript(js) { r, _ in done(r as? String) }
    }

    // fenêtres de connexion (Google, Apple…) : une petite fenêtre qui se ferme toute seule
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let wv = WKWebView(frame: .zero, configuration: configuration)
        wv.customUserAgent = Self.safariUA
        wv.uiDelegate = self
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 640), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = "Connexion"
        w.contentView = wv
        w.isReleasedWhenClosed = false
        w.center()
        w.makeKeyAndOrderFront(nil)
        popups.append(w)
        return wv
    }

    func webViewDidClose(_ webView: WKWebView) {
        if let w = popups.first(where: { $0.contentView === webView }) { w.close(); popups.removeAll { $0 === w } }
    }

    // liens externes (aide, conditions…) : dans le navigateur
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if navigationAction.navigationType == .linkActivated, let u = navigationAction.request.url, let host = u.host,
           !(["claude.ai", "anthropic.com", "google.com", "apple.com", "chatgpt.com", "openai.com", "microsoft.com", "live.com"].contains { host.hasSuffix($0) }) {
            NSWorkspace.shared.open(u); decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        // pour glisser ou choisir les photos de la pièce dans la conversation
        let p = NSOpenPanel()
        p.allowsMultipleSelection = parameters.allowsMultipleSelection
        p.directoryURL = Store.photosDir
        p.begin { completionHandler($0 == .OK ? p.urls : nil) }
    }
}
