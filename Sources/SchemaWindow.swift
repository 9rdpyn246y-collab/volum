// SchemaWindow — le schéma électrique unifilaire (v1.30) : tout le tableau, de l'arrivée ENEDIS (câble de branchement,
// compteur, disjoncteur de branchement, terre, parafoudre) jusqu'à chaque prise, lampe et interrupteur, avec son éditeur.
// C'est le même code que le site : web/js/symbols.js + web/js/schema.js, copiés dans l'app par build-app.sh et chargés
// dans un WKWebView. La page envoie le plan modifié ; Volum l'applique (annulable avec ⌘Z) et renvoie le plan à jour.
import Cocoa
import WebKit
import UniformTypeIdentifiers

final class SchemaWindow: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    static var shared: SchemaWindow?
    let window: NSWindow
    private(set) var web: WKWebView!
    private(set) var loaded = false
    private var lastSent = ""
    private var printer: WKWebView?
    private var printHTML = ""

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 860), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = "Schéma électrique"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 900, height: 560)
        let conf = WKWebViewConfiguration()
        conf.userContentController.add(self, name: "volum")
        web = WKWebView(frame: .zero, configuration: conf)
        web.navigationDelegate = self
        web.uiDelegate = self
        window.contentView = web
        window.center()
        Editor.shared.observers.append { [weak self] _ in
            guard let self = self, self.window.isVisible, self.loaded else { return }
            self.push()
        }
    }

    // MARK: la page

    /// Le code du site sans ses lignes import / export, pour tenir dans une seule balise <script>.
    static func script(_ name: String) -> String? {
        let url = Bundle.main.url(forResource: name, withExtension: "js")
            ?? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("../../../web/js/\(name).js").standardized
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return text.components(separatedBy: "\n").filter { !$0.hasPrefix("import ") }.map { line in
            line.hasPrefix("export ") ? String(line.dropFirst(7)) : line
        }.joined(separator: "\n")
    }

    static func html() -> String? {
        guard let sym = script("symbols"), let sch = script("schema"), let pro = script("elecpro") else { return nil }
        let boot = """
        let plan = null, ui = null;
        const post = (m) => window.webkit.messageHandlers.volum.postMessage(m);
        function volumLoad(json, info) {
          plan = JSON.parse(json);
          const rcds = (plan.panel && plan.panel.rcds) || [];
          if ((plan.circuits || []).length && (!plan.panel || plan.circuits.some((c) => !rcds.some((r) => r.id === c.rcd)))) {
            ensurePanel(plan); post({ plan: JSON.stringify(plan) });
          }
          if (!ui) ui = mountSchema(document.getElementById('root'), {
            plan, info,
            edit: (fn) => { fn(plan); post({ plan: JSON.stringify(plan) }); },
            getPlan: () => plan,
            onPropose: () => post({ propose: true }),
            onPrint: (html) => post({ print: html }),
            onSave: (name, text) => post({ save: name, text }),
          });
          else ui.refresh(plan);
          return document.querySelectorAll('.vs-page').length;
        }
        """
        return """
        <!doctype html><html lang="fr"><head><meta charset="utf-8">
        <style>html,body{margin:0;height:100%;overflow:hidden}#root{height:100vh}</style></head>
        <body><div id="root"></div><script>
        \(sym)
        \(sch)
        \(pro)
        \(boot)
        </script></body></html>
        """
    }

    func load() {
        loaded = false
        guard let h = SchemaWindow.html() else {
            web.loadHTMLString("<p style='font:14px -apple-system;padding:20px'>Les fichiers du schéma électrique manquent dans l'app. Réinstalle Volum.</p>", baseURL: nil)
            return
        }
        web.loadHTMLString(h, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView === printer { runPrint(); return }
        loaded = true
        lastSent = ""
        push()
    }

    /// Le plan ouvert (et le cartouche) vers la page, s'il a changé.
    func push() {
        guard let plan = Editor.shared.plan, let data = try? JSONEncoder().encode(plan), let json = String(data: data, encoding: .utf8) else { return }
        guard json != lastSent else { return }
        lastSent = json
        let pr = Editor.shared.project
        var info: [String: String] = ["titre": pr.info?.titre ?? Store.projectName]
        if let i = pr.info {
            for (k, v) in [("client", i.client), ("adresse", i.adresse ?? UserDefaults.standard.string(forKey: "VolumAdresse")), ("auteur", i.auteur), ("indice", i.indice), ("modification", i.modification)] {
                if let v = v, !v.isEmpty { info[k] = v }
            }
        }
        let infoJSON = (try? JSONSerialization.data(withJSONObject: info)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        let lit = (try? JSONSerialization.data(withJSONObject: [json])).flatMap { String(data: $0, encoding: .utf8) } ?? "[\"{}\"]"
        web.evaluateJavaScript("volumLoad(\(lit)[0], \(infoJSON))", completionHandler: nil)
    }

    // MARK: messages de la page

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any] else { return }
        if let json = m["plan"] as? String { apply(json) }
        if m["propose"] != nil {
            Editor.shared.acting(as: Editor.volumAuthor) { Editor.shared.edit { _ = Electric.propose(&$0) } }
        }
        if let html = m["print"] as? String { printSchema(html) }
        if let name = m["save"] as? String, let text = m["text"] as? String { save(name, text) }
    }

    /// Le plan modifié par la page : on reprend circuits, tableau, et pour chaque élément son circuit, son symbole et son repère.
    func apply(_ json: String) {
        guard let data = json.data(using: .utf8), let new = try? JSONDecoder().decode(Plan.self, from: data) else { return }
        guard let cur = Editor.shared.plan else { return }
        var next = cur
        next.circuits = new.circuits
        next.panel = new.panel
        for k in next.items.indices {
            guard let n = new.items.first(where: { $0.id == next.items[k].id }) else { continue }
            next.items[k].circuit = n.circuit
            next.items[k].symbol = n.symbol
            next.items[k].label = n.label
            next.items[k].controls = n.controls
        }
        guard next != cur else { return }
        // la page a déjà ce plan : pas besoin de le lui renvoyer
        if let d = try? JSONEncoder().encode(next), let s = String(data: d, encoding: .utf8) { lastSent = s }
        Editor.shared.edit { $0 = next }
    }

    /// Nomenclature et devis en CSV (v1.33) : on demande où l'enregistrer.
    func save(_ name: String, _ text: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.beginSheetModal(for: window) { r in
            guard r == .OK, let url = panel.url else { return }
            do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { NSSound.beep() }
        }
    }

    // MARK: impression / PDF (A3 paysage)

    func printSchema(_ html: String) {
        printHTML = html
        let pv = WKWebView(frame: NSRect(x: 0, y: 0, width: 1190, height: 842))
        pv.navigationDelegate = self
        printer = pv
        pv.loadHTMLString(html, baseURL: nil)
    }
    private func runPrint() {
        guard let pv = printer else { return }
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.paperSize = NSSize(width: 1190.55, height: 841.89)
        info.orientation = .landscape
        info.topMargin = 0; info.bottomMargin = 0; info.leftMargin = 0; info.rightMargin = 0
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.jobDisposition = .spool
        let op = pv.printOperation(with: info)
        op.jobTitle = "Schéma électrique — " + Store.projectName
        op.view?.frame = pv.bounds
        op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    // MARK: alertes de la page

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        MarcUpdater.showAlert("Schéma électrique", message)
        completionHandler()
    }

    static func show() {
        if shared == nil { shared = SchemaWindow() }
        guard let s = shared else { return }
        if !s.loaded { s.load() } else { s.push() }
        s.window.makeKeyAndOrderFront(nil)
    }

    /// Test anti-plantage : la page se charge et affiche au moins une page de schéma.
    func evaluate(_ js: String, _ done: @escaping (Any?) -> Void) {
        web.evaluateJavaScript(js) { r, _ in done(r) }
    }
}
