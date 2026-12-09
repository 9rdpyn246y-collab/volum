// RealColors — « Reprendre les vraies couleurs » : Claude regarde les photos de la pièce
// et donne la couleur des murs, le type et la couleur du sol, et la couleur de chaque meuble du plan.
import Cocoa

enum RealColors {
    static var tool: [String: Any] {
        let hex: [String: Any] = ["type": "string", "description": "#RRGGBB"]
        return ["name": "couleurs_reelles",
                "description": "Donne les vraies couleurs de la pièce vues sur les photos.",
                "input_schema": ["type": "object", "properties": [
                    "murs": hex,
                    "sol_type": ["type": "string", "enum": Materials.floors.map(\.id), "description": "Le revêtement de sol le plus proche."],
                    "sol_couleur": hex,
                    "meubles": ["type": "array", "items": ["type": "object", "properties": ["id": ["type": "string"], "couleur": hex], "required": ["id", "couleur"]]],
                    "remarques": ["type": "string"],
                ] as [String: Any], "required": ["remarques"]]]
    }

    /// Les couleurs sont estimées en tenant compte de la lumière de la photo (on veut la vraie teinte, pas l'ombre).
    static func run(photos: [URL], done: @escaping (String?) -> Void) {
        let ed = Editor.shared
        guard let plan = ed.plan else { return done("Aucun plan ouvert.") }
        guard let key = APIKeyStore.key else { return done("Ajoute d'abord ta clé API : ouvre « Demander à Claude » (⌘K), puis « Clé API ».") }
        let planID = plan.id
        var content: [[String: Any]] = []
        for u in photos.prefix(10) {
            if let b64 = ClaudeSession.jpegBase64(u) { content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]]) }
        }
        guard !content.isEmpty else { return done("Je n'arrive pas à lire ces photos.") }
        let list = plan.furniture.map { "\(String($0.id.uuidString.prefix(8)).lowercased()) : \($0.name), \(safeInt($0.width)) × \(safeInt($0.depth)) × \(safeInt($0.height)) cm" }
        content.append(["type": "text", "text": """
            Relève les vraies couleurs de cette pièce avec l'outil couleurs_reelles : la couleur des murs, le revêtement et la couleur du sol,
            et la couleur de chaque meuble ci-dessous que tu reconnais sur les photos (id = 8 premiers caractères).
            Corrige la lumière et les ombres : donne la teinte réelle de la matière, comme sur un nuancier.
            Meubles du plan :
            \(list.isEmpty ? "(aucun)" : list.joined(separator: "\n"))
            """])
        let body: [String: Any] = [
            "model": ClaudeSession.model, "max_tokens": 4000,
            "system": "Tu es l'assistant de Volum, une app Mac de plans et de 3D. Tu relèves les couleurs réelles d'une pièce sur des photos. Tu parles français.",
            "tools": [tool], "tool_choice": ["type": "tool", "name": "couleurs_reelles"],
            "messages": [["role": "user", "content": content]],
            "output_config": ["effort": "medium"], "fallbacks": "default",
        ]
        ClaudeSession.call(key: key, body: body) { result in
            switch result {
            case .failure(let msg): done(msg)
            case .success(let resp):
                guard let use = ((resp["content"] as? [[String: Any]]) ?? []).first(where: { ($0["type"] as? String) == "tool_use" }),
                      let inp = use["input"] as? [String: Any] else { return done("Claude n'a pas pu relever les couleurs.") }
                guard ed.plan?.id == planID else { return done("Le plan a changé pendant l'analyse : relance la commande.") }
                done(apply(inp))
            }
        }
    }

    static func valid(_ v: Any?) -> String? {
        guard let s = (v as? String)?.uppercased(), Materials.hex(s) != nil else { return nil }
        return s
    }

    /// Applique les couleurs au plan ouvert (annulable avec ⌘Z) et rend le résumé.
    static func apply(_ inp: [String: Any], undoable: Bool = true) -> String {
        var changed: [String] = []
        Editor.shared.edit(undoable: undoable) { p in
            if let w = valid(inp["murs"]) {
                p.wallColor = w
                for k in p.walls.indices { p.walls[k].color = nil }
                changed.append("murs")
            }
            let base = (inp["sol_type"] as? String).flatMap { t in Materials.floors.first { $0.id == t }?.id } ?? String(p.floor.split(separator: "#").first ?? "")
            if let c = valid(inp["sol_couleur"]) { p.floor = base + c; changed.append("sol") }
            else if inp["sol_type"] != nil { p.floor = base; changed.append("sol") }
            var n = 0
            for m in (inp["meubles"] as? [[String: Any]]) ?? [] {
                guard let id = (m["id"] as? String)?.lowercased(), let c = valid(m["couleur"]),
                      let k = p.furniture.firstIndex(where: { $0.id.uuidString.lowercased().hasPrefix(id) }) else { continue }
                p.furniture[k].color = c; n += 1
            }
            if n > 0 { changed.append("\(n) meuble\(n > 1 ? "s" : "")") }
        }
        let r = (inp["remarques"] as? String) ?? ""
        return changed.isEmpty ? "Aucune couleur n'a pu être relevée. " + r
            : "Couleurs reprises : " + changed.joined(separator: ", ") + ". " + r + "\nTu peux annuler avec ⌘Z."
    }

    /// Depuis le menu : trois façons de reprendre les couleurs.
    static func start(in window: NSWindow?) {
        guard Editor.shared.plan != nil else { return }
        let a = NSAlert()
        a.messageText = "Reprendre les vraies couleurs"
        a.informativeText = """
        • Depuis le scan iPhone : choisis le zip « All Data » de ce plan. Volum relève lui-même les couleurs sur les photos du scan (gratuit, automatique).
        • Avec Claude : Claude regarde tes photos de la pièce. \(APIKeyStore.key == nil ? "Sans clé API, ça passe par claude.ai avec ton abonnement : tu y glisses les photos, puis tu recolles la réponse." : "Avec ta clé API, c'est direct.")
        """
        a.addButton(withTitle: "Depuis le zip du scan…")
        a.addButton(withTitle: "Avec Claude…")
        a.addButton(withTitle: "Annuler")
        switch a.runModal() {
        case .alertFirstButtonReturn: fromScanZip(in: window)
        case .alertSecondButtonReturn:
            if APIKeyStore.key == nil { (NSApp.delegate as? AppDelegate)?.main.askColorsOnWeb() } else { startWithKey(in: window) }
        default: break
        }
    }

    /// Couleurs relevées dans le zip du scan, recollées sur le plan ouvert : chaque mur et chaque meuble prend la couleur
    /// de l'élément du scan le plus proche (le plan importé et le plan ouvert ont le même repère).
    static func fromScanZip(in window: NSWindow?) {
        let p = NSOpenPanel()
        p.title = "Choisis le zip « All Data » du scan de cette pièce"
        p.allowedContentTypes = [.zip]
        guard p.runModal() == .OK, let url = p.url else { return }
        let wait = WaitPanel(text: "Volum relève les couleurs sur les photos du scan…", hint: "Quelques secondes.")
        window?.beginSheet(wait)
        DispatchQueue.main.async {
            let (scan, _) = ScanImport.importFile(url)
            window?.endSheet(wait)
            guard let s = scan, s.walls.contains(where: { $0.color != nil }) else {
                MarcUpdater.showAlert("Vraies couleurs", "Je ne trouve pas les photos du scan dans ce zip. Exporte « All Data » depuis 3D Scanner App.")
                return
            }
            var msg = ""
            Editor.shared.acting(as: Editor.volumAuthor) { msg = RealColors.transfer(from: s) }
            // les photos du scan : gardées si le plan n'en a pas encore, sinon effacées
            if Editor.shared.plan?.photos.isEmpty == true { Editor.shared.edit(undoable: false) { $0.photos = s.photos } }
            else { for n in s.photos { try? FileManager.default.removeItem(at: Store.photosDir.appendingPathComponent(n)) } }
            MarcUpdater.showAlert("Vraies couleurs", msg)
        }
    }

    static func transfer(from s: Plan) -> String {
        var nw = 0, nf = 0, floor = false
        Editor.shared.edit { p in
            for k in p.walls.indices {
                let mid = (p.walls[k].a + p.walls[k].b) * 0.5
                if let w = s.walls.min(by: { (($0.a + $0.b) * 0.5).dist(mid) < (($1.a + $1.b) * 0.5).dist(mid) }),
                   ((w.a + w.b) * 0.5).dist(mid) < 60, let c = w.color { p.walls[k].color = c; nw += 1 }
            }
            for k in p.furniture.indices {
                if let f = s.furniture.min(by: { $0.pos.dist(p.furniture[k].pos) < $1.pos.dist(p.furniture[k].pos) }),
                   f.pos.dist(p.furniture[k].pos) < 60, f.color.hasPrefix("#") { p.furniture[k].color = f.color; nf += 1 }
            }
            if s.floor.contains("#") {
                p.floor = String(p.floor.split(separator: "#").first ?? Substring(Materials.floors[0].id)) + "#" + (s.floor.split(separator: "#").last ?? "")
                if p.floor.hasPrefix("#") { p.floor = Materials.floors[0].id + p.floor }
                floor = true
            }
            p.wallColor = s.wallColor
        }
        if nw == 0 && nf == 0 && !floor { return "Ce scan ne correspond pas à ce plan : aucun mur ni meuble ne tombe au même endroit. Importe plutôt le zip comme un nouveau plan." }
        return "Couleurs reprises du scan : \(nw) murs\(floor ? ", le sol" : "")\(nf > 0 ? ", \(nf) meubles" : ""). Tu peux annuler avec ⌘Z."
    }

    /// Avec la clé API : photos du plan (ou nouvelles photos), puis Claude.
    static func startWithKey(in window: NSWindow?) {
        let ed = Editor.shared
        guard let plan = ed.plan else { return }
        var urls = plan.photos.map { Store.photosDir.appendingPathComponent($0) }
        let a = NSAlert()
        a.messageText = "Reprendre les vraies couleurs"
        a.informativeText = urls.isEmpty
            ? "Choisis des photos de la pièce : Claude relève la couleur des murs, du sol et des meubles."
            : "Claude va utiliser les \(urls.count) photos de ce plan. Tu peux aussi en choisir d'autres."
        a.addButton(withTitle: urls.isEmpty ? "Choisir des photos…" : "Utiliser les photos du plan")
        if !urls.isEmpty { a.addButton(withTitle: "Choisir d'autres photos…") }
        a.addButton(withTitle: "Annuler")
        let r = a.runModal()
        let choose = urls.isEmpty ? r == .alertFirstButtonReturn : r == .alertSecondButtonReturn
        if urls.isEmpty && !choose { return }
        if !urls.isEmpty && r != .alertFirstButtonReturn && !choose { return }
        if choose {
            let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.allowsMultipleSelection = true
            guard p.runModal() == .OK, !p.urls.isEmpty else { return }
            urls = p.urls
            // on garde ces photos avec le plan
            var names: [String] = []
            for u in urls {
                let name = UUID().uuidString + "." + (u.pathExtension.isEmpty ? "jpg" : u.pathExtension.lowercased())
                if (try? FileManager.default.copyItem(at: u, to: Store.photosDir.appendingPathComponent(name))) != nil { names.append(name) }
            }
            if !names.isEmpty { ed.edit(undoable: false) { $0.photos += names } }
        }
        runWithWait(in: window, photos: urls)
    }

    static func runWithWait(in window: NSWindow?, photos urls: [URL]) {
        let wait = WaitPanel(text: "Claude relève les couleurs de la pièce…")
        window?.beginSheet(wait)
        run(photos: urls) { msg in
            if wait.cancelled { return }
            window?.endSheet(wait)
            MarcUpdater.showAlert("Vraies couleurs", msg ?? "")
        }
    }
}
