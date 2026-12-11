// VolumMCP — brancher Volum à l'app Claude (Claude Desktop) comme « connecteur » (serveur MCP local).
// Claude Desktop lance « Volum --mcp » : ce petit processus parle à Claude (JSON-RPC sur l'entrée/sortie standard)
// et transmet chaque demande à l'app Volum ouverte, par une connexion locale (127.0.0.1, avec un jeton secret).
// Chacun utilise ainsi son propre compte Claude, sans clé API, et Claude voit et modifie le plan ouvert en direct.
import Cocoa
import Network

enum VolumMCP {
    static let protocolVersion = "2025-06-18"
    /// Où l'app écrit son port et son jeton (lisible par le seul utilisateur).
    static var linkFile: URL { Store.supportDir.appendingPathComponent(".connecteur.json") }

    static let instructions = """
    Volum est une app Mac de plans et de 3D. Commence par lire_plan pour voir le plan ouvert (murs, portes, fenêtres, prises, meubles, pièces).
    Parle français, simplement, et tutoie. Après chaque modification, dis en une phrase ce que tu as fait : l'utilisateur la voit tout de suite dans Volum (et peut annuler avec ⌘Z ou l'outil annuler).
    Pour les vraies couleurs ou matières, regarde les photos de la pièce avec voir_photos puis utilise couleurs_reelles.
    Si on te demande comment faire un plan à partir d'un scan iPhone (LiDAR), d'une vidéo ou de photos, appelle guide_scan et guide la personne pas à pas, avec le nom et le lien de l'appli à installer.
    """

    // MARK: les outils proposés à Claude

    static var tools: [[String: Any]] {
        func obj(_ props: [String: Any], _ req: [String]) -> [String: Any] { ["type": "object", "properties": props, "required": req] }
        var list: [[String: Any]] = [
            ["name": "lire_plan",
             "description": "Lit le plan ouvert dans Volum, en JSON (cm, x à droite, y vers le bas), avec les règles du repère et le catalogue de meubles. À appeler avant toute modification.",
             "inputSchema": obj([:], [])],
            ["name": "voir_photos",
             "description": "Montre les photos de la pièce gardées avec le plan (par exemple celles du scan iPhone), pour repérer meubles, couleurs et matières.",
             "inputSchema": obj(["nombre": ["type": "number", "description": "Nombre de photos (1 à 6, 4 par défaut)."]], [])],
            ["name": "lister_plans",
             "description": "Liste les plans du projet ouvert dans Volum.",
             "inputSchema": obj([:], [])],
            ["name": "ouvrir_plan",
             "description": "Ouvre un autre plan du projet, par son numéro (voir lister_plans).",
             "inputSchema": obj(["numero": ["type": "number"]], ["numero"])],
            ["name": "guide_scan",
             "description": "Le guide pour faire un plan avec un iPhone : quelle appli installer (nom + lien App Store), comment scanner une pièce au LiDAR, quoi exporter, comment l'importer dans Volum, et que faire sans LiDAR ou avec une vidéo. À appeler dès qu'on demande comment faire un plan à partir d'un scan, d'une vidéo ou de photos.",
             "inputSchema": obj([:], [])],
            ["name": "annuler",
             "description": "Annule la dernière modification du plan (comme ⌘Z).",
             "inputSchema": obj([:], [])],
        ]
        for t in ClaudeSession.tools + [RealColors.tool] {
            var m = t
            m["inputSchema"] = m.removeValue(forKey: "input_schema")
            if m["name"] as? String == "couleurs_reelles" {
                m["description"] = "Applique les vraies couleurs vues sur les photos : couleur des murs, type et couleur du sol, couleur de chaque meuble (id = 8 premiers caractères). Donne la teinte réelle de la matière (corrige ombres et lumière)."
            }
            list.append(m)
        }
        return list
    }

    // MARK: JSON-RPC (commun au processus --mcp et au test)

    /// Rend la réponse à une requête, ou nil pour une notification. `call` exécute un outil (dans l'app).
    static func handle(_ req: [String: Any], call: (String, [String: Any]) -> [String: Any]) -> [String: Any]? {
        let id = req["id"]
        let method = req["method"] as? String ?? ""
        guard let rid = id, !(rid is NSNull) else { return nil }
        func ok(_ r: [String: Any]) -> [String: Any] { ["jsonrpc": "2.0", "id": rid, "result": r] }
        switch method {
        case "initialize":
            let asked = (req["params"] as? [String: Any])?["protocolVersion"] as? String
            return ok(["protocolVersion": asked ?? protocolVersion,
                       "capabilities": ["tools": ["listChanged": false], "prompts": ["listChanged": false]],
                       "serverInfo": ["name": "volum", "title": "Volum", "version": currentVersion],
                       "instructions": instructions])
        case "ping": return ok([:])
        case "tools/list": return ok(["tools": tools])
        case "tools/call":
            let p = req["params"] as? [String: Any] ?? [:]
            let name = p["name"] as? String ?? ""
            if name == "guide_scan" { return ok(text(ScanGuide.text)) }   // pas besoin de l'app ouverte
            return ok(call(name, p["arguments"] as? [String: Any] ?? [:]))
        case "resources/list": return ok(["resources": []])
        case "prompts/list": return ok(["prompts": [scanPrompt]])
        case "prompts/get":
            guard ((req["params"] as? [String: Any])?["name"] as? String) == "plan_depuis_scan" else {
                return ["jsonrpc": "2.0", "id": rid, "error": ["code": -32602, "message": "Invite inconnue."]]
            }
            return ok(["description": scanPrompt["description"] ?? "",
                       "messages": [["role": "user", "content": ["type": "text", "text":
                           "Je veux faire le plan de ma pièce avec mon iPhone (scan LiDAR, vidéo ou photos). Guide-moi pas à pas, une étape à la fois, et donne-moi l'appli à installer.\n\n" + ScanGuide.text]]]])
        default:
            return ["jsonrpc": "2.0", "id": rid, "error": ["code": -32601, "message": "Méthode inconnue : \(method)"]]
        }
    }

    /// L'invite proposée dans l'app Claude (bouton « + » → Volum).
    static let scanPrompt: [String: Any] = ["name": "plan_depuis_scan", "title": "Faire un plan avec mon iPhone",
        "description": "Scan LiDAR, vidéo ou photos : l'appli à installer et les étapes jusqu'au plan dans Volum."]

    static func text(_ s: String, error: Bool = false) -> [String: Any] {
        ["content": [["type": "text", "text": s]], "isError": error]
    }

    // MARK: le processus lancé par Claude Desktop (Volum --mcp)

    static func runStdio() -> Never {
        let out = FileHandle.standardOutput
        while let line = readLine(strippingNewline: true) {
            guard !line.trimmingCharacters(in: .whitespaces).isEmpty,
                  let d = line.data(using: .utf8), let req = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { continue }
            guard let resp = handle(req, call: forward) else { continue }
            if var data = try? JSONSerialization.data(withJSONObject: resp) {
                data.append(0x0A)
                out.write(data)
            }
        }
        exit(0)
    }

    /// Transmet l'appel d'outil à l'app ouverte ; l'ouvre si besoin.
    static func forward(_ name: String, _ args: [String: Any]) -> [String: Any] {
        if let r = post(name, args) { return r }
        // l'app n'est pas ouverte : on la lance et on attend qu'elle réponde
        let bundle = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = bundle.pathExtension == "app" ? ["-g", bundle.path] : ["-g", "-b", "local.volum.app"]
        try? p.run()
        for _ in 0..<40 {
            Thread.sleep(forTimeInterval: 0.5)
            if let r = post(name, args) { return r }
        }
        return text("Volum ne répond pas. Ouvre l'app Volum sur ce Mac, puis réessaie.", error: true)
    }

    static func post(_ name: String, _ args: [String: Any]) -> [String: Any]? {
        guard let d = try? Data(contentsOf: linkFile), let link = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let port = (link["port"] as? NSNumber)?.intValue, let token = link["token"] as? String,
              let url = URL(string: "http://127.0.0.1:\(port)/outil"),
              let body = try? JSONSerialization.data(withJSONObject: ["outil": name, "arguments": args]) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(token, forHTTPHeaderField: "X-Volum-Jeton")
        let sem = DispatchSemaphore(value: 0)
        var result: [String: Any]?
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200, let data = data {
                result = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 65)
        return result
    }

    // MARK: brancher à Claude Desktop

    static var claudeConfig: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
    }
    static var claudeApp: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") }

    /// Ajoute Volum dans la configuration de Claude Desktop (les autres connecteurs sont gardés). Rend une erreur ou nil.
    static func install(executable: String = Bundle.main.executablePath ?? "/Applications/Volum.app/Contents/MacOS/Volum", config: URL? = nil) -> String? {
        let url = config ?? claudeConfig
        var root: [String: Any] = [:]
        if let d = try? Data(contentsOf: url), !d.isEmpty {
            guard let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
                return "Le fichier de réglages de Claude (\(url.path)) est illisible : je préfère ne pas y toucher."
            }
            root = j
        }
        var servers = root["mcpServers"] as? [String: Any] ?? [:]
        servers["volum"] = ["command": executable, "args": ["--mcp"]]
        root["mcpServers"] = servers
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let d = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url.appendingPathExtension("avant-volum"))
                try? FileManager.default.copyItem(at: url, to: url.appendingPathExtension("avant-volum"))
            }
            try d.write(to: url, options: .atomic)
        } catch { return "Je n'arrive pas à écrire les réglages de Claude : \(error.localizedDescription)" }
        return nil
    }

    /// Depuis le menu : explique, branche, et propose d'ouvrir (ou d'installer) l'app Claude.
    static func connectFromMenu() {
        let a = NSAlert()
        a.messageText = "Brancher Volum à l'app Claude"
        a.informativeText = """
        Claude pourra lire ton plan ouvert et le modifier en direct (meubles, murs, prises, couleurs, photos), avec ton propre compte Claude : pas de clé API, rien à payer en plus de ton abonnement.

        Il faut l'app Claude pour Mac (claude.ai/download). Volum s'ajoute dans ses réglages ; ensuite quitte et rouvre Claude, et demande-lui par exemple : « Regarde mon plan Volum et place un bureau sous la fenêtre ».
        """
        a.addButton(withTitle: "Brancher")
        a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if let err = install() { MarcUpdater.showAlert("Brancher à Claude", err); return }
        let done = NSAlert()
        done.messageText = "Volum est branché à Claude"
        if let app = claudeApp {
            done.informativeText = "Quitte complètement l'app Claude (⌘Q) puis rouvre-la. Dans une conversation, le connecteur « volum » apparaît dans le menu des outils (bouton +). Laisse Volum ouvert pendant que tu parles à Claude."
            done.addButton(withTitle: "Rouvrir Claude")
            done.addButton(withTitle: "OK")
            if done.runModal() == .alertFirstButtonReturn { relaunch(app) }
        } else {
            done.informativeText = "L'app Claude n'est pas installée sur ce Mac. Télécharge-la, connecte-toi avec ton compte : Volum y sera déjà branché."
            done.addButton(withTitle: "Télécharger Claude")
            done.addButton(withTitle: "Plus tard")
            if done.runModal() == .alertFirstButtonReturn, let u = URL(string: "https://claude.ai/download") { NSWorkspace.shared.open(u) }
        }
    }

    static func relaunch(_ app: URL) {
        for r in NSRunningApplication.runningApplications(withBundleIdentifier: "com.anthropic.claudefordesktop") { r.terminate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

// MARK: - Côté app : la connexion locale qui reçoit les demandes de Claude

final class VolumBridge {
    static let shared = VolumBridge()
    private var listener: NWListener?
    private let token = UUID().uuidString + UUID().uuidString
    private let session = ClaudeSession()
    private(set) var port: Int = 0

    func start() {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        params.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: params) else { return }
        l.stateUpdateHandler = { [weak self, weak l] st in
            guard let self = self, case .ready = st, let p = l?.port?.rawValue else { return }
            self.port = Int(p)
            let link: [String: Any] = ["port": Int(p), "jeton": self.token, "token": self.token, "pid": Int(ProcessInfo.processInfo.processIdentifier)]
            if let d = try? JSONSerialization.data(withJSONObject: link) {
                try? d.write(to: VolumMCP.linkFile, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: VolumMCP.linkFile.path)
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.start(queue: .global(qos: .userInitiated))
        listener = l
    }

    private func accept(_ c: NWConnection) {
        c.start(queue: .global(qos: .userInitiated))
        receive(c, buffer: Data())
    }

    private func receive(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, complete, err in
            guard let self = self else { c.cancel(); return }
            var buf = buffer
            if let d = data { buf.append(d) }
            if let (head, body) = Self.split(buf) {
                let len = Self.contentLength(head)
                if body.count >= len {
                    self.reply(c, head: head, body: body.prefix(len))
                    return
                }
            }
            if complete || err != nil || buf.count > 8 << 20 { c.cancel(); return }
            self.receive(c, buffer: buf)
        }
    }

    static func split(_ d: Data) -> (String, Data)? {
        guard let r = d.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        return (String(decoding: d[..<r.lowerBound], as: UTF8.self), d[r.upperBound...])
    }
    static func contentLength(_ head: String) -> Int {
        for l in head.components(separatedBy: "\r\n") where l.lowercased().hasPrefix("content-length:") {
            return Int(l.dropFirst(15).trimmingCharacters(in: .whitespaces)) ?? 0
        }
        return 0
    }

    private func reply(_ c: NWConnection, head: String, body: Data) {
        let tokenOK = head.components(separatedBy: "\r\n").contains { $0.lowercased().hasPrefix("x-volum-jeton:") &&
            $0.dropFirst(14).trimmingCharacters(in: .whitespaces) == token }
        var status = "200 OK"
        var out: [String: Any] = VolumMCP.text("Demande refusée.", error: true)
        if !tokenOK || !head.hasPrefix("POST /outil ") {
            status = "403 Forbidden"
        } else if let j = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any], let name = j["outil"] as? String {
            let args = j["arguments"] as? [String: Any] ?? [:]
            out = DispatchQueue.main.sync { self.perform(name, args) }
        }
        let data = (try? JSONSerialization.data(withJSONObject: out)) ?? Data()
        var resp = Data("HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n".utf8)
        resp.append(data)
        c.send(content: resp, completion: .contentProcessed { _ in c.cancel() })
    }

    /// Exécute un outil dans l'app (fil principal).
    func perform(_ name: String, _ args: [String: Any]) -> [String: Any] {
        let ed = Editor.shared
        switch name {
        case "lister_plans":
            let names = ed.project.plans.enumerated().map { "\($0.offset + 1). \($0.element.name) (\($0.element.type.label))\($0.offset == ed.currentIndex ? " ← ouvert" : "")" }
            return VolumMCP.text(names.isEmpty ? "Aucun plan dans ce projet." : "Projet « \(Store.projectName) » :\n" + names.joined(separator: "\n"))
        case "ouvrir_plan":
            let n = ((args["numero"] as? NSNumber)?.intValue ?? 0) - 1
            guard ed.project.plans.indices.contains(n) else { return VolumMCP.text("Pas de plan numéro \(n + 1).", error: true) }
            ed.currentIndex = n
            return VolumMCP.text("Plan « \(ed.project.plans[n].name) » ouvert.")
        case "annuler":
            ed.undo()
            return VolumMCP.text("Dernière modification annulée.")
        default: break
        }
        guard let plan = ed.plan else { return VolumMCP.text("Aucun plan ouvert dans Volum : ouvre ou crée un plan.", error: true) }
        switch name {
        case "lire_plan":
            var s = "Plan « \(plan.name) »"
            if let v = plan.versionName { s += " (version « \(v) »)" }
            s += "\n\nRègles :\n" + ClaudeSession.rules + "\n\nPlan (JSON) :\n" + session.planContext()
            if !plan.photos.isEmpty { s += "\n\n\(plan.photos.count) photos de la pièce sont disponibles (voir_photos)." }
            return VolumMCP.text(s)
        case "voir_photos":
            let n = min(max((args["nombre"] as? NSNumber)?.intValue ?? 4, 1), 6)
            guard !plan.photos.isEmpty else { return VolumMCP.text("Ce plan n'a pas de photos. Ajoute-en dans Volum (panneau Claude → Photos).") }
            let step = max(1, plan.photos.count / n)
            var content: [[String: Any]] = []
            for name in stride(from: 0, to: plan.photos.count, by: step).prefix(n).map({ plan.photos[$0] }) {
                if let b64 = ClaudeSession.jpegBase64(Store.photosDir.appendingPathComponent(name)) {
                    content.append(["type": "image", "data": b64, "mimeType": "image/jpeg"])
                }
            }
            content.append(["type": "text", "text": "\(content.count) photo(s) de la pièce."])
            return ["content": content, "isError": false]
        case "couleurs_reelles":
            var msg = ""
            ed.acting(as: Editor.aiAuthor("Claude")) { msg = RealColors.apply(args) }
            VolumBridge.show(from: plan)
            return VolumMCP.text(msg)
        default:
            ed.snapshot()
            let (ok, msg) = session.run(name, args)
            if !ok { ed.undo() } else { VolumBridge.show(from: plan) }
            return VolumMCP.text(msg, error: !ok)
        }
    }

    /// Ce que l'app Claude vient de changer s'affiche dans le panneau Claude de Volum (ouvert au besoin).
    static func show(from before: Plan) {
        guard let d = NSApp.delegate as? AppDelegate else { return }
        if !d.main.showingClaude && !d.main.showing3D { d.main.toggleClaude() }
        d.main.claudePanel.report("l'app Claude", from: before)
    }

    // MARK: test anti-plantage

    private var testResult: String?
    /// Lance une vraie demande par la connexion locale (réponse lue plus tard par selfTestResult).
    func selfTestStart() {
        testResult = nil
        DispatchQueue.global().async {
            let r = VolumMCP.post("lire_plan", [:])
            let t = ((r?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? "rien"
            DispatchQueue.main.async { self.testResult = t }
        }
    }
    var selfTestResult: String? { testResult }
}
