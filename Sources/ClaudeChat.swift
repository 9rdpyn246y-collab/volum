// ClaudeChat — « Demander à Claude » : une conversation qui connaît le plan (et les photos de la pièce),
// et qui peut modifier le plan elle-même (meubles, murs, éléments, matières). Appels directs à l'API Claude.
import Cocoa
import UniformTypeIdentifiers

// MARK: - Clé API (gardée sur ce Mac, dans un fichier lisible seulement par toi)

enum APIKeyStore {
    private static var url: URL { Store.supportDir.appendingPathComponent(".cle-api") }
    static var key: String? {
        get {
            guard let s = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let k = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return k.isEmpty ? nil : k
        }
        set {
            if let v = newValue, !v.isEmpty {
                try? v.write(to: url, atomically: true, encoding: .utf8)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}

// MARK: - Le lien avec l'API

final class ClaudeSession {
    static let model = "claude-opus-5-5"
    private let editor = Editor.shared
    /// Les messages tels qu'envoyés à l'API (le contenu des réponses est renvoyé tel quel).
    private(set) var messages: [[String: Any]] = []
    private var sentPhotos = Set<String>()
    var planID: UUID?
    var busy = false
    /// Nom noté dans le journal pour les changements faits par `run`.
    var author = Editor.aiAuthor("Claude")

    func reset() { messages = []; sentPhotos = []; planID = editor.plan?.id; others.values.forEach { $0.reset() } }
    /// ChatGPT et Gemini par clé API (v1.29).
    private var others: [AIChoice: AIKeyChat] = [:]

    static let system = """
    Tu es l'assistant de Volum, une app Mac de plans et de 3D. Tu parles français, simplement, et tu tutoies.
    Tu aides à aménager la pièce : conseils, dimensions, circulation, et tu modifies le plan avec tes outils quand c'est utile.

    """ + rules + """

    Après avoir modifié le plan, dis en une ou deux phrases ce que tu as fait. Reste bref : l'utilisateur lit dans un petit panneau.
    S'il y a des photos de la pièce, sers-t'en pour repérer les meubles existants, les fenêtres, les prises et les dimensions probables, et propose de les ajouter au plan.
    """ + "\n" + ScanGuide.text

    /// Les règles du repère du plan, partagées avec le mode claude.ai (ClaudeWeb).
    static let rules = """
    Repère du plan : unités en centimètres ; x vers la droite, y vers le bas (comme sur une feuille vue de dessus).
    Les murs vont d'un point a à un point b, avec une épaisseur centrée sur ce trait. L'intérieur d'une pièce est donc à une demi-épaisseur de l'axe des murs.
    Meubles : pos = centre ; width le long de x et depth le long de y quand rotation = 0 ; rotation en degrés, sens des aiguilles d'une montre.
    À rotation 0 : la tête du lit, le dossier d'un canapé ou d'une chaise et le dos d'une armoire sont du côté −y (en haut) ; l'avant regarde vers +y (en bas).
    Donc pour plaquer un meuble contre le mur du bas, tourne-le de 180°. Contre le mur de gauche : rotation 270 ; de droite : 90.
    Laisse au moins 60 à 70 cm de passage devant les armoires, autour du lit et devant le bureau. Ne bloque pas les portes (regarde leur largeur et leur ouverture) ni les fenêtres avec des meubles hauts.
    Éléments sur les murs : wall_id + t = distance en cm depuis le point a du mur jusqu'au centre de l'élément.
    Les identifiants courts (8 caractères) suffisent.
    Longueurs estimées : quand tu dessines des murs d'après des photos, une vidéo ou un croquis sans cotes, leurs longueurs sont des estimations. Volum les marque « à vérifier » (cote en ambre, « ≈ ») jusqu'à ce que l'utilisateur les confirme ou tape la vraie mesure. Dis-le clairement dans ta réponse : « J'ai estimé les longueurs : vérifie-les au mètre, elles sont en ambre sur le plan (ligne « Cotes à vérifier »). » Mets estime = false seulement pour un mur dont l'utilisateur t'a donné la vraie longueur. Dans le plan (JSON), a_verifier = true marque les murs pas encore vérifiés.
    """

    static var tools: [[String: Any]] {
        func obj(_ props: [String: Any], _ req: [String]) -> [String: Any] {
            ["type": "object", "properties": props, "required": req]
        }
        let num: [String: Any] = ["type": "number"]
        let str: [String: Any] = ["type": "string"]
        let catalogIDs = Catalog.models.map(\.id)
        let colorIDs = Materials.colors.map(\.id)
        return [
            ["name": "ajouter_meuble",
             "description": "Ajoute un meuble du catalogue au plan. Dimensions facultatives (sinon celles du catalogue).",
             "input_schema": obj(["modele": ["type": "string", "enum": catalogIDs], "x": num, "y": num, "rotation": num,
                                  "largeur": num, "profondeur": num, "hauteur": num, "couleur": ["type": "string", "enum": colorIDs],
                                  "nom": str], ["modele", "x", "y"])],
            ["name": "modifier_meuble",
             "description": "Déplace, tourne, redimensionne ou recolore un meuble existant.",
             "input_schema": obj(["id": str, "x": num, "y": num, "rotation": num, "largeur": num, "profondeur": num, "hauteur": num,
                                  "couleur": ["type": "string", "enum": colorIDs], "nom": str], ["id"])],
            ["name": "supprimer",
             "description": "Supprime un meuble, un mur ou un élément (porte, fenêtre, prise, interrupteur, lampe) par son id.",
             "input_schema": obj(["id": str], ["id"])],
            ["name": "ajouter_mur",
             "description": "Ajoute un mur de (x1, y1) à (x2, y2). Par défaut sa longueur est marquée « estimée, à vérifier » ; estime = false si l'utilisateur a donné la vraie mesure.",
             "input_schema": obj(["x1": num, "y1": num, "x2": num, "y2": num, "epaisseur": num, "hauteur": num, "estime": ["type": "boolean"]], ["x1", "y1", "x2", "y2"])],
            ["name": "ajouter_element",
             "description": "Ajoute une porte, une fenêtre, une prise ou un interrupteur sur un mur (wall_id, t), ou une lampe / un spot encastré au plafond (x, y) ; modele_porte : \(Doors.types.map(\.id).joined(separator: ", ")) ; modele_fenetre : battante (2 vantaux), \(Windows.types.map(\.id).filter { !$0.isEmpty }.joined(separator: ", ")) ; modele_lampe : suspension, \(Lights.types.map(\.id).filter { !$0.isEmpty }.joined(separator: ", ")) (applique, liseuse, balisage et hublot : x, y près d'un mur ; lampadaire et borne : posés au sol) ; modele_prise : le type d'une prise ou d'un interrupteur (prise-double, usb, variateur…). Suis la norme NF C 15-100 (prises à 30 cm du sol, interrupteurs à 110 cm près des portes, pas de prise à moins de 60 cm de la douche ou de la baignoire).",
             "input_schema": obj(["type": ["type": "string", "enum": ["porte", "fenetre", "prise", "interrupteur", "lampe", "spot"]],
                                  "wall_id": str, "t": num, "x": num, "y": num, "largeur": num, "hauteur": num, "hauteur_du_sol": num,
                                  "modele_porte": ["type": "string", "enum": Doors.types.map(\.id)],
                                  "modele_fenetre": ["type": "string", "enum": ["battante"] + Windows.types.map(\.id).filter { !$0.isEmpty }],
                                  "modele_lampe": ["type": "string", "enum": ["suspension"] + Lights.types.map(\.id).filter { !$0.isEmpty }],
                                  "modele_prise": ["type": "string", "enum": ElecSymbols.all.filter { ($0.itemKind == .outlet || $0.itemKind == .lightSwitch) && $0.id != "telerupteur" }.map(\.id)]],
                                 ["type"])],
            ["name": "changer_matieres",
             "description": "Change la matière du sol et/ou la couleur des murs du plan.",
             "input_schema": obj(["sol": ["type": "string", "enum": Materials.floors.map(\.id)],
                                  "murs": ["type": "string", "enum": Materials.walls.map(\.id)]], [])],
        ]
    }

    private func short(_ id: UUID) -> String { String(id.uuidString.prefix(8)).lowercased() }
    private func r(_ v: Double) -> Double { (v * 10).rounded() / 10 }

    /// Le plan en JSON compact, joint à chaque message.
    func planContext() -> String {
        guard let plan = editor.plan else { return "Aucun plan ouvert." }
        var d: [String: Any] = ["nom": plan.name, "type": plan.type.label, "sol": plan.floor, "couleur_murs": plan.wallColor]
        d["murs"] = plan.walls.map { w -> [String: Any] in
            var m: [String: Any] = ["id": short(w.id), "a": [r(w.a.x), r(w.a.y)], "b": [r(w.b.x), r(w.b.y)], "longueur": r(w.length),
                                    "epaisseur": r(w.thickness), "hauteur": r(w.height)]
            if w.estimated == true { m["a_verifier"] = true }   // longueur estimée, pas encore vérifiée (v1.40)
            return m
        }
        d["elements"] = plan.items.map { i -> [String: Any] in
            var e: [String: Any] = ["id": short(i.id), "type": i.kind.label, "largeur": r(i.width), "hauteur": r(i.height), "hauteur_du_sol": r(i.elevation)]
            if i.kind == .door, let st = i.style { e["modele_porte"] = st }
            if i.kind == .lamp, let st = i.style { e["modele_lampe"] = st }   // v1.59
            if i.kind == .window, let st = i.style { e["modele_fenetre"] = st }   // v1.59
            if let w = i.wallID { e["wall_id"] = short(w); e["t"] = r(i.t) } else { e["x"] = r(i.pos.x); e["y"] = r(i.pos.y) }
            return e
        }
        d["meubles"] = plan.furniture.map { f -> [String: Any] in
            ["id": short(f.id), "modele": f.model, "nom": f.name, "x": r(f.pos.x), "y": r(f.pos.y), "rotation": r(f.rotation),
             "largeur": r(f.width), "profondeur": r(f.depth), "hauteur": r(f.height), "couleur": f.color]
        }
        d["pieces"] = Rooms.find(in: plan).map { rm -> [String: Any] in
            ["surface_m2": r(rm.area), "perimetre_m": r(rm.perimeter), "contour_interieur": rm.inner.map { [r($0.x), r($0.y)] }]
        }
        d["catalogue"] = Catalog.models.map { "\($0.id): \($0.name) \(Int($0.width))×\(Int($0.depth))×\(Int($0.height))" }
        let data = (try? JSONSerialization.data(withJSONObject: d, options: [.sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func jpegBase64(_ url: URL) -> String? {
        guard let img = NSImage(contentsOf: url) else { return nil }
        var size = img.size
        let maxSide: CGFloat = 1568
        if max(size.width, size.height) > maxSide { let k = maxSide / max(size.width, size.height); size = NSSize(width: size.width * k, height: size.height * k) }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])?.base64EncodedString()
    }

    /// Envoie un message. `onUpdate` est appelé avec chaque texte de Claude, `onChanges` avec le nombre de modifications faites.
    func send(_ text: String, onText: @escaping (String) -> Void, onChanges: @escaping (Int) -> Void, onDone: @escaping (String?) -> Void) {
        if planID != editor.plan?.id { reset() }
        let ai = AIChoice.current
        if ai != .claude {
            guard let k = AIKeys.key(ai) else { onDone("Ajoute d'abord ta clé API \(ai.name) (bouton clé)."); return }
            let chat = others[ai] ?? AIKeyChat(ai, session: self)
            others[ai] = chat
            author = Editor.aiAuthor(ai.name)
            busy = true
            editor.snapshot()
            chat.send(text, key: k, onText: onText, onChanges: onChanges) { [weak self] err in self?.busy = false; onDone(err) }
            return
        }
        author = Editor.aiAuthor("Claude")
        guard let key = APIKeyStore.key else { onDone("Ajoute d'abord ta clé API (bouton « Clé API »)."); return }
        var content: [[String: Any]] = []
        if let plan = editor.plan {
            for name in plan.photos where !sentPhotos.contains(name) {
                if let b64 = ClaudeSession.jpegBase64(Store.photosDir.appendingPathComponent(name)) {
                    content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]])
                    sentPhotos.insert(name)
                }
            }
        }
        content.append(["type": "text", "text": "Plan actuel (JSON) :\n" + planContext()])
        content.append(["type": "text", "text": text])
        messages.append(["role": "user", "content": content])
        busy = true
        editor.snapshot()
        loop(key: key, turns: 0, changes: 0, onText: onText, onChanges: onChanges, onDone: onDone)
    }

    private func loop(key: String, turns: Int, changes: Int, onText: @escaping (String) -> Void,
                      onChanges: @escaping (Int) -> Void, onDone: @escaping (String?) -> Void) {
        var total = changes
        request(key: key) { [weak self] result in
            guard let self = self else { return }
            switch result {
            case .failure(let msg):
                // on retire le message pour pouvoir réessayer proprement
                if let last = self.messages.last, (last["role"] as? String) == "user", turns == 0 { self.messages.removeLast() }
                self.busy = false
                onDone(msg)
            case .success(let resp):
                let content = (resp["content"] as? [[String: Any]]) ?? []
                let stop = resp["stop_reason"] as? String ?? ""
                self.messages.append(["role": "assistant", "content": content])
                for b in content where (b["type"] as? String) == "text" {
                    if let t = b["text"] as? String, !t.isEmpty { onText(t) }
                }
                if stop == "refusal" {
                    self.busy = false
                    onDone("Claude n'a pas pu répondre à cette demande.")
                    return
                }
                let uses = content.filter { ($0["type"] as? String) == "tool_use" }
                if stop == "tool_use", !uses.isEmpty, turns < 10 {
                    var results: [[String: Any]] = []
                    for u in uses {
                        let id = u["id"] as? String ?? ""
                        let name = u["name"] as? String ?? ""
                        let input = u["input"] as? [String: Any] ?? [:]
                        let (ok, msg) = self.run(name, input)
                        if ok { total += 1 }
                        var r: [String: Any] = ["type": "tool_result", "tool_use_id": id, "content": msg]
                        if !ok { r["is_error"] = true }
                        results.append(r)
                    }
                    onChanges(total)
                    self.messages.append(["role": "user", "content": results])
                    self.loop(key: key, turns: turns + 1, changes: total, onText: onText, onChanges: onChanges, onDone: onDone)
                } else {
                    self.busy = false
                    onDone(stop == "max_tokens" ? "La réponse a été coupée (trop longue)." : nil)
                }
            }
        }
    }

    enum Result { case success([String: Any]); case failure(String) }

    private func request(key: String, done: @escaping (Result) -> Void) {
        let body: [String: Any] = [
            "model": AIKeys.model(.claude),
            "max_tokens": 16000,
            "system": ClaudeSession.system,
            "tools": ClaudeSession.tools,
            "messages": messages,
            "output_config": ["effort": "medium"],
            "fallbacks": "default",
        ]
        ClaudeSession.call(key: key, body: body, done: done)
    }

    /// Un appel à l'API Claude (Messages), avec des messages d'erreur en français.
    static func call(key: String, body: [String: Any], done: @escaping (Result) -> Void) {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 600
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { data, response, error in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let result: Result
            if let error = error {
                result = .failure("Pas de connexion à Claude : \(error.localizedDescription)")
            } else if code == 200, let j = json {
                result = .success(j)
            } else {
                let apiMsg = ((json?["error"] as? [String: Any])?["message"] as? String) ?? ""
                switch code {
                case 401: result = .failure("Ta clé API est refusée. Vérifie-la (bouton « Clé API »).")
                case 402, 403: result = .failure("Le compte de ta clé API n'a pas accès ou n'a plus de crédit. \(apiMsg)")
                case 429: result = .failure("Trop de demandes d'un coup. Réessaie dans un instant.")
                case 529, 500...599: result = .failure("Claude est surchargé. Réessaie dans un instant.")
                default: result = .failure("Erreur \(code). \(apiMsg)")
                }
            }
            DispatchQueue.main.async { done(result) }
        }.resume()
    }

    // MARK: outils : appliquer les changements au plan

    private func findID<T>(_ list: [T], _ id: String, _ get: (T) -> UUID) -> Int? {
        let k = id.lowercased()
        return list.firstIndex { get($0).uuidString.lowercased().hasPrefix(k) }
    }
    private func dbl(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap(Double.init) }

    func run(_ name: String, _ inp: [String: Any]) -> (Bool, String) {
        guard editor.plan != nil else { return (false, "Aucun plan ouvert.") }
        editor.flushJournal()
        defer { editor.flushJournal(author) }
        var msg = "ok"
        var ok = true
        editor.edit(undoable: false) { plan in
            switch name {
            case "ajouter_meuble":
                guard let mid = inp["modele"] as? String, let m = Catalog.model(mid), let x = dbl(inp["x"]), let y = dbl(inp["y"]) else {
                    ok = false; msg = "Modèle ou position manquants."; return
                }
                var f = Furniture(from: m, at: Pt(x: x, y: y))
                if let v = dbl(inp["rotation"]) { f.rotation = v }
                if let v = dbl(inp["largeur"]), v > 0 { f.width = v }
                if let v = dbl(inp["profondeur"]), v > 0 { f.depth = v }
                if let v = dbl(inp["hauteur"]), v > 0 { f.height = v }
                if let v = inp["couleur"] as? String { f.color = v }
                if let v = inp["nom"] as? String, !v.isEmpty { f.name = v }
                plan.furniture.append(f)
                msg = "Meuble ajouté, id \(short(f.id))."
            case "modifier_meuble":
                guard let id = inp["id"] as? String, let k = findID(plan.furniture, id, { $0.id }) else { ok = false; msg = "Meuble introuvable."; return }
                if let x = dbl(inp["x"]) { plan.furniture[k].pos.x = x }
                if let y = dbl(inp["y"]) { plan.furniture[k].pos.y = y }
                if let v = dbl(inp["rotation"]) { plan.furniture[k].rotation = v }
                if let v = dbl(inp["largeur"]), v > 0 { plan.furniture[k].width = v }
                if let v = dbl(inp["profondeur"]), v > 0 { plan.furniture[k].depth = v }
                if let v = dbl(inp["hauteur"]), v > 0 { plan.furniture[k].height = v }
                if let v = inp["couleur"] as? String { plan.furniture[k].color = v }
                if let v = inp["nom"] as? String, !v.isEmpty { plan.furniture[k].name = v }
            case "supprimer":
                guard let id = inp["id"] as? String else { ok = false; msg = "id manquant."; return }
                if let k = findID(plan.furniture, id, { $0.id }) { plan.furniture.remove(at: k) }
                else if let k = findID(plan.items, id, { $0.id }) { plan.items.remove(at: k) }
                else if let k = findID(plan.walls, id, { $0.id }) {
                    let wid = plan.walls[k].id
                    plan.walls.remove(at: k); plan.items.removeAll { $0.wallID == wid }
                } else { ok = false; msg = "Rien trouvé avec cet id." }
            case "ajouter_mur":
                guard let x1 = dbl(inp["x1"]), let y1 = dbl(inp["y1"]), let x2 = dbl(inp["x2"]), let y2 = dbl(inp["y2"]) else {
                    ok = false; msg = "Coordonnées manquantes."; return
                }
                var w = Wall(a: Pt(x: x1, y: y1), b: Pt(x: x2, y: y2),
                             thickness: dbl(inp["epaisseur"]) ?? plan.type.defaultThickness, height: dbl(inp["hauteur"]) ?? plan.wallHeight)
                // v1.40 : longueur estimée, à vérifier par l'utilisateur (sauf estime = false)
                let est = !((inp["estime"] as? Bool) == false || (inp["estime"] as? String) == "false")
                if est { w.estimated = true }
                plan.walls.append(w)
                msg = "Mur ajouté, id \(short(w.id))" + (est ? " (longueur marquée « à vérifier » sur le plan)." : ".")
            case "ajouter_element":
                let kinds: [String: ItemKind] = ["porte": .door, "fenetre": .window, "prise": .outlet, "interrupteur": .lightSwitch, "lampe": .lamp, "spot": .lamp]
                guard let t = inp["type"] as? String, let kind = kinds[t] else { ok = false; msg = "Type inconnu."; return }
                var it = Item.make(kind)
                if kind == .lamp {   // type de lampe (v1.59)
                    let ml = t == "spot" ? "spot" : (inp["modele_lampe"] as? String ?? "")
                    let known = Lights.types.contains(where: { $0.id == ml })
                    Lights.setType(&it, known ? ml : "", top: plan.wallHeight, remember: false)
                }
                if kind == .door, let mp = inp["modele_porte"] as? String { Doors.setType(&it, mp, remember: false) }   // v1.50
                if kind == .outlet || kind == .lightSwitch, let mp = inp["modele_prise"] as? String,
                   ElecSymbols.all.contains(where: { $0.id == mp && $0.itemKind == kind && $0.id != "telerupteur" }) { it.symbol = mp }   // v1.60
                if kind == .window, let mf = inp["modele_fenetre"] as? String { Windows.setType(&it, mf == "battante" ? "" : mf, remember: false) }   // v1.59
                if let v = dbl(inp["largeur"]), v > 0 { it.width = v }
                if let v = dbl(inp["hauteur"]), v > 0 { it.height = v }
                if let v = dbl(inp["hauteur_du_sol"]) { it.elevation = v }
                if kind.onWall {
                    guard let wid = inp["wall_id"] as? String, let k = findID(plan.walls, wid, { $0.id }) else { ok = false; msg = "Mur introuvable."; return }
                    let w = plan.walls[k]
                    it.wallID = w.id
                    let half = kind.isOpening ? it.width / 2 : 0
                    it.t = min(max(dbl(inp["t"]) ?? w.length / 2, half), max(w.length - half, half))
                } else {
                    guard let x = dbl(inp["x"]), let y = dbl(inp["y"]) else { ok = false; msg = "Position manquante."; return }
                    it.pos = Pt(x: x, y: y)
                    if dbl(inp["hauteur_du_sol"]) == nil && kind != .lamp { it.elevation = max(plan.wallHeight - 20, 10) }
                }
                plan.items.append(it)
                msg = "Élément ajouté, id \(short(it.id))."
            case "changer_matieres":
                if let v = inp["sol"] as? String { plan.floor = v }
                if let v = inp["murs"] as? String { plan.wallColor = v }
            default:
                ok = false; msg = "Outil inconnu."
            }
        }
        return (ok, msg)
    }
}

// MARK: - Le panneau

final class ClaudePanel: NSView, NSTextFieldDelegate {
    private let editor = Editor.shared
    private let session = ClaudeSession()
    private let transcript = NSTextView()
    private let input = NSTextField()
    private let sendButton = NSButton()
    private let status = NSTextField(labelWithString: "")
    private let photos = NSStackView()
    private var undoButton: NSButton!
    private var applyButton: NSButton!
    private var keyButton: NSButton!
    /// Vrai : on passe par claude.ai (abonnement, sans clé API). Faux : réponse directe ici (clé API).
    private var webMode: Bool { AIKeys.key(AIChoice.current) == nil || forceWeb }
    private let titleLabel = NSTextField(labelWithString: "Demander à Claude")
    private var forceWeb = UserDefaults.standard.bool(forKey: "VolumClaudeWeb")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = cg(Palette.panel)

        let title = titleLabel
        title.font = .systemFont(ofSize: 15, weight: .bold); title.textColor = Palette.ink
        keyButton = ActionButton("", symbol: "key") { [weak self] in self?.askKey() }
        keyButton.toolTip = "Clé API (facultatif) : réponse directe ici, payée à l'usage"
        keyButton.controlSize = .small
        let newButton = ActionButton("", symbol: "square.and.pencil") { [weak self] in self?.newConversation() }
        newButton.toolTip = "Nouvelle conversation"; newButton.controlSize = .small
        let linkButton = ActionButton("", symbol: "link") { VolumMCP.connectFromMenu() }
        linkButton.toolTip = "Brancher Volum à l'app Claude : Claude voit et modifie ton plan en direct, avec ton compte"
        linkButton.controlSize = .small
        let header = NSStackView(views: [title, NSView(), linkButton, newButton, keyButton!])

        let photoTitle = NSTextField(labelWithString: "Photos de la pièce")
        photoTitle.font = .systemFont(ofSize: 11, weight: .semibold); photoTitle.textColor = Palette.dim
        let addPhoto = ActionButton("Ajouter", symbol: "photo.badge.plus") { [weak self] in self?.addPhotos() }
        addPhoto.controlSize = .small
        let photoHeader = NSStackView(views: [photoTitle, NSView(), addPhoto])
        photos.spacing = 6
        let photoScroll = NSScrollView()
        photoScroll.documentView = photos
        photoScroll.hasHorizontalScroller = true
        photoScroll.drawsBackground = false
        photos.translatesAutoresizingMaskIntoConstraints = false

        transcript.isEditable = false
        transcript.drawsBackground = false
        transcript.textContainerInset = NSSize(width: 4, height: 8)
        transcript.isVerticallyResizable = true
        transcript.autoresizingMask = [.width]
        let scroll = NSScrollView()
        scroll.documentView = transcript
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Palette.sheet

        undoButton = ActionButton("Annuler les changements de Claude", symbol: "arrow.uturn.backward") { [weak self] in
            Editor.shared.undo(); self?.undoButton.isHidden = true
        }
        undoButton.controlSize = .small
        undoButton.isHidden = true
        applyButton = ActionButton("Appliquer la réponse de Claude", symbol: "doc.on.clipboard") { [weak self] in self?.applyReply() }
        applyButton.toolTip = "Copie la réponse de Claude dans claude.ai, puis clique ici : Volum lit le bloc « volum » et modifie le plan"
        applyButton.controlSize = .small
        let actionRow = NSStackView(views: [applyButton!, undoButton!])
        actionRow.orientation = .vertical
        actionRow.alignment = .leading
        actionRow.spacing = 4

        input.placeholderString = "Ex. : place un bureau sous la fenêtre"
        input.delegate = self
        input.target = self
        input.action = #selector(send)
        input.font = .systemFont(ofSize: 13)
        input.bezelStyle = .roundedBezel
        sendButton.image = NSImage(systemSymbolName: "arrow.up.circle.fill", accessibilityDescription: "Envoyer")
        sendButton.isBordered = false
        sendButton.contentTintColor = Palette.accent
        sendButton.target = self
        sendButton.action = #selector(send)
        let inputRow = NSStackView(views: [input, sendButton])
        status.font = .systemFont(ofSize: 11); status.textColor = Palette.dim

        for v in [header, photoHeader, photoScroll, scroll, actionRow, status, inputRow] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            photoHeader.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 12),
            photoHeader.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            photoHeader.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            photoScroll.topAnchor.constraint(equalTo: photoHeader.bottomAnchor, constant: 6),
            photoScroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            photoScroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            photoScroll.heightAnchor.constraint(equalToConstant: 64),
            photos.topAnchor.constraint(equalTo: photoScroll.contentView.topAnchor),
            photos.leadingAnchor.constraint(equalTo: photoScroll.contentView.leadingAnchor),
            photos.heightAnchor.constraint(equalToConstant: 56),
            scroll.topAnchor.constraint(equalTo: photoScroll.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            actionRow.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),
            actionRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            status.topAnchor.constraint(equalTo: actionRow.bottomAnchor, constant: 4),
            status.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            status.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            inputRow.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 6),
            inputRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            inputRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            inputRow.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
        reloadPhotos()
        showWelcome()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); layer?.backgroundColor = cg(Palette.panel) }

    private func showWelcome() {
        transcript.string = ""
        applyButton.isHidden = !webMode
        keyButton.contentTintColor = AIKeys.key(AIChoice.current) == nil ? nil : Palette.accent
        let ai = AIChoice.current
        titleLabel.stringValue = "Demander à " + ai.name
        applyButton.title = "Appliquer la réponse de " + ai.name
        input.placeholderString = webMode ? "Ta question (s'ouvre dans \(ai.site))" : "Ex. : place un bureau sous la fenêtre"
        if webMode {
            append(ai.name, """
            Je marche avec ton compte \(ai.name), sans clé API.
            1. Écris ta question en bas et envoie : j'ouvre \(ai.name) (dans une fenêtre à côté) avec ta question et tout le plan (cotes, murs, meubles, prises). Connecte-toi la première fois avec ton compte.\(ai == .gemini ? " Colle la question (⌘V) : elle est copiée." : "")
            2. Quand \(ai.name) a répondu, clique « Appliquer au plan » en haut de la fenêtre : le plan se met à jour (et ça s'annule en un clic).
            """ + (ai == .claude ? """

            Encore plus simple avec l'app Claude pour Mac : bouton 🔗 en haut (« Brancher Volum à l'app Claude »), et Claude voit et modifie ton plan en direct.
            Tu as une clé API Claude ? Bouton clé en haut : je répondrai directement ici.
            Pour faire le plan avec ton iPhone (scan LiDAR, vidéo ou photos), demande : « Comment je fais un plan avec mon iPhone ? ». Claude te donne l'appli et les étapes.
            """ : "\nTu as une clé API \(ai.name) ? Bouton clé en haut : \(ai.name) répondra directement ici.\nPour changer d'IA : menu Volum → Choisir mon IA."))
        } else {
            append(ai.name, "Salut ! Je vois ton plan. Demande-moi par exemple : « aménage la chambre avec un lit 140, un bureau et une armoire », ou ajoute des photos de la pièce pour que je les compare au plan.\nPour faire le plan avec ton iPhone (scan LiDAR, vidéo ou photos), demande-moi : « Comment je fais un plan avec mon iPhone ? »")
        }
    }

    /// Montre dans le panneau ce que l'IA a vraiment changé (liste + éléments entourés sur le plan), avec Annuler.
    func report(_ who: String, from before: Plan?) {
        guard let a = before, let b = editor.plan, a.id == b.id else { return }
        let d = PlanDiff.describe(a, b)
        guard !d.lines.isEmpty else { return }
        append("Ce que \(who) a changé", PlanDiff.text(d.lines))
        undoButton.isHidden = false
        (NSApp.delegate as? AppDelegate)?.main.canvas.highlightIDs(d.changed)
    }

    private func append(_ who: String, _ text: String) {
        let s = NSMutableAttributedString()
        if !transcript.string.isEmpty { s.append(NSAttributedString(string: "\n\n")) }
        s.append(NSAttributedString(string: who + "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 11, weight: .bold),
            .foregroundColor: who == "Toi" ? Palette.accentLight : Palette.electric]))
        s.append(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: Palette.text]))
        transcript.textStorage?.append(s)
        transcript.scrollToEndOfDocument(nil)
    }

    func planChanged() {
        if session.planID != nil && session.planID != editor.plan?.id && !session.busy {
            session.reset(); showWelcome(); undoButton.isHidden = true
        }
        reloadPhotos()
    }

    private func newConversation() {
        guard !session.busy else { return }
        session.reset(); undoButton.isHidden = true; showWelcome()
    }

    @objc func send() {
        let text = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !session.busy else { return }
        guard editor.plan != nil else { status.stringValue = "Ouvre ou crée d'abord un plan."; return }
        if webMode { askOnWeb(text); return }
        input.stringValue = ""
        append("Toi", text)
        let who = AIChoice.current.name
        status.stringValue = "\(who) réfléchit…"
        sendButton.isEnabled = false
        undoButton.isHidden = true
        let before = editor.plan
        session.send(text, onText: { [weak self] t in
            self?.append(who, t)
        }, onChanges: { [weak self] n in
            self?.status.stringValue = "\(who) modifie le plan… (\(n))"
            if n > 0 { self?.undoButton.isHidden = false }
        }, onDone: { [weak self] err in
            guard let self = self else { return }
            self.sendButton.isEnabled = true
            self.status.stringValue = ""
            self.report(who, from: before)
            if let e = err { self.append("Volum", e) }
        })
    }

    /// Sans clé API : copie la question + le plan et ouvre claude.ai.
    func askOnWeb(_ text: String) {
        let n = editor.plan?.photos.count ?? 0
        guard ClaudeWeb.confirmSteps(ClaudeWeb.askSteps(session, question: text, photos: n)) else { return }   // v1.51
        input.stringValue = ""
        append("Toi", text)
        let prefilled = ClaudeWeb.ask(session, question: text, photos: n)
        let ai = AIChoice.current
        var msg = prefilled
            ? "J'ai ouvert \(ai.name) avec ta question et le plan. Envoie-la là-bas."
            : "J'ai ouvert \(ai.name) et copié ta question avec le plan. Colle-la (⌘V) et envoie."
        if n > 0 {
            msg += " Ajoute aussi tes photos dans la conversation (je viens d'ouvrir leur dossier)."
            if ProcessInfo.processInfo.environment["VOLUM_SMOKE"] == nil, let plan = editor.plan {
                NSWorkspace.shared.activateFileViewerSelecting(plan.photos.map { Store.photosDir.appendingPathComponent($0) })
            }
        }
        msg += "\nQuand \(ai.name) a répondu, clique « Appliquer au plan » en haut de sa fenêtre (ou copie sa réponse et clique « Appliquer la réponse de \(ai.name) » ici)."
        append("Volum", msg)
        applyButton.isHidden = false
    }

    /// Vraies couleurs sans clé API : demande copiée, claude.ai ouvert, photos montrées dans le Finder.
    func askColorsOnWeb() {
        let n = editor.plan?.photos.count ?? 0
        guard ClaudeWeb.confirmSteps(ClaudeWeb.askSteps(session, question: "", photos: n, colors: true)) else { return }   // v1.51
        let prefilled = ClaudeWeb.askColors()
        let ai = AIChoice.current
        append("Volum", (prefilled ? "J'ai ouvert \(ai.name) avec la demande des couleurs." : "J'ai ouvert \(ai.name) et copié la demande des couleurs : colle-la (⌘V).")
            + (n > 0 ? " Glisse les photos de la pièce (fenêtre du Finder que je viens d'ouvrir) dans la conversation, puis envoie." : " Glisse quelques photos de ta pièce dans la conversation, puis envoie.")
            + "\nQuand \(ai.name) a répondu, clique « Appliquer au plan » en haut de sa fenêtre (ou copie sa réponse et clique « Appliquer la réponse » ici).")
        applyButton.isHidden = false
    }

    /// Lit la réponse de Claude copiée (presse-papiers) et applique ses actions au plan.
    @objc func applyReply() {
        guard editor.plan != nil else { status.stringValue = "Ouvre ou crée d'abord un plan."; return }
        let clip = NSPasteboard.general.string(forType: .string) ?? ""
        // d'abord la réponse affichée dans la fenêtre Claude de Volum, sinon ce qui a été copié
        if ClaudeWindow.shared.web != nil {
            ClaudeWindow.shared.lastVolumBlock { [weak self] t in
                if let t = t, ClaudeWeb.actions(in: t) != nil { self?.applyText(t) } else { self?.applyText(clip) }
            }
        } else { applyText(clip) }
    }

    private func applyText(_ text: String) {
        if let d = NSApp.delegate as? AppDelegate, !d.main.showingClaude { d.main.toggleClaude() }
        guard let list = ClaudeWeb.actions(in: text) else {
            append("Volum", "Je ne trouve pas de changements à faire dans la réponse. Copie toute la réponse de l'IA (elle doit finir par un bloc « volum »), puis réessaie. Si elle n'a rien proposé, demande-lui : « donne-moi le bloc volum ».")
            return
        }
        let before = editor.plan
        let r = ClaudeWeb.apply(list, with: session)
        var msg = r.done == 0 ? "Aucun changement n'a pu être appliqué." :
            "\(r.done) changement\(r.done > 1 ? "s" : "") appliqué\(r.done > 1 ? "s" : "") au plan (⌘Z ou « Annuler » pour revenir en arrière)."
        let nEst = r.done == 0 ? 0 : (editor.plan?.walls ?? []).filter { w in w.estimated == true && !(before?.walls.contains { $0.id == w.id } ?? false) }.count
        if nEst > 0 { msg += "\n\(nEst) longueur\(nEst > 1 ? "s" : "") estimée\(nEst > 1 ? "s" : "") : vérifie-les au mètre (en ambre sur le plan, ligne « Cotes à vérifier »)." }
        if !r.errors.isEmpty { msg += "\nPas fait : " + r.errors.joined(separator: " ; ") }
        append("Volum", msg)
        undoButton.isHidden = r.done == 0
        if r.done == 0 { editor.undo() } else { report(AIChoice.current.name, from: before) }
    }

    /// Test anti-plantage du mode claude.ai.
    func webSelfTest() -> Bool { ClaudeWeb.selfTest(session) }

    /// Après un changement d'IA (premier lancement, menu).
    func aiChanged() { if !session.busy { showWelcome() } }

    func askKey() {
        let ai = AIChoice.current
        let a = NSAlert()
        a.messageText = "Ta clé API \(ai.name)"
        a.informativeText = "Facultatif : sans clé, Volum passe par \(ai.site) avec ton abonnement. Avec une clé (\(AIKeys.consoleHint(ai))), \(ai.name) répond et modifie le plan directement ici ; l'usage est payé à la demande sur ton compte \(ai.company). La clé reste sur ce Mac, dans un fichier que toi seul peux lire. Pour une autre IA : menu Volum → Choisir mon IA."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = AIKeys.key(ai) == nil ? AIKeys.placeholder(ai) : "(clé enregistrée : laisse vide pour la garder)"
        let model = NSTextField(string: AIKeys.model(ai))
        model.placeholderString = AIKeys.defaultModel(ai)
        let g = NSGridView(views: [[NSTextField(labelWithString: "Clé"), field], [NSTextField(labelWithString: "Modèle"), model]])
        g.rowSpacing = 7; g.column(at: 0).xPlacement = .trailing
        g.frame = NSRect(x: 0, y: 0, width: 360, height: 58)
        a.accessoryView = g
        a.addButton(withTitle: "Enregistrer")
        a.addButton(withTitle: "Annuler")
        if AIKeys.key(ai) != nil { a.addButton(withTitle: "Effacer la clé") }
        a.window.initialFirstResponder = field
        switch a.runModal() {
        case .alertFirstButtonReturn:
            let k = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !k.isEmpty { AIKeys.setKey(ai, k) }
            AIKeys.setModel(ai, model.stringValue)
            session.reset(); showWelcome()
        case .alertThirdButtonReturn:
            AIKeys.setKey(ai, nil); session.reset(); showWelcome()
        default: break
        }
    }

    private func addPhotos() {
        guard editor.plan != nil else { return }
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image, .movie]
        p.allowsMultipleSelection = true
        p.message = "Photos de la pièce, ou une vidéo : Volum en tire 8 images."
        guard p.runModal() == .OK else { return }
        var names: [String] = []
        for u in VideoFrames.expand(p.urls) {   // v1.40 : une vidéo devient 8 images
            let name = UUID().uuidString + "." + (u.pathExtension.isEmpty ? "jpg" : u.pathExtension.lowercased())
            if (try? FileManager.default.copyItem(at: u, to: Store.photosDir.appendingPathComponent(name))) != nil { names.append(name) }
        }
        editor.edit { $0.photos += names }
        reloadPhotos()
    }

    /// Photos affichées (dossier + noms) : v1.48, on ne relit plus les photos du disque à chaque modification du plan.
    private var shownPhotos: [String]?
    private static var thumbCache: [String: NSImage] = [:]
    private static func thumbnail(_ im: NSImage) -> NSImage {
        let w: CGFloat = 148, h: CGFloat = 112
        let k = max(w / max(im.size.width, 1), h / max(im.size.height, 1))
        guard k < 1 else { return im }
        let pw = Int(im.size.width * k * 2), ph = Int(im.size.height * k * 2)   // 2× pour l'écran Retina
        guard let cg = im.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return im }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: pw, height: ph))
        guard let small = ctx.makeImage() else { return im }
        return NSImage(cgImage: small, size: NSSize(width: CGFloat(pw) / 2, height: CGFloat(ph) / 2))
    }
    private func reloadPhotos() {
        let names = editor.plan?.photos ?? []
        let dir = Store.photosDir
        let key = [dir.path] + names
        guard key != shownPhotos else { return }
        shownPhotos = key
        photos.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for name in names {
            let iv = NSImageView()
            let path = dir.appendingPathComponent(name).path
            if let im = ClaudePanel.thumbCache[path] { iv.image = im } else {
                // petite vignette fabriquée une fois (les photos d'iPhone font plusieurs Mo)
                let im = NSImage(contentsOfFile: path).map { ClaudePanel.thumbnail($0) }
                if let im = im { ClaudePanel.thumbCache[path] = im }
                iv.image = im
            }
            iv.imageScaling = .scaleProportionallyUpOrDown
            iv.wantsLayer = true
            iv.layer?.cornerRadius = 6
            iv.layer?.masksToBounds = true
            iv.translatesAutoresizingMaskIntoConstraints = false
            iv.widthAnchor.constraint(equalToConstant: 74).isActive = true
            iv.heightAnchor.constraint(equalToConstant: 56).isActive = true
            let menu = NSMenu()
            let rm = NSMenuItem(title: "Retirer cette photo", action: #selector(removePhoto(_:)), keyEquivalent: "")
            rm.representedObject = name; rm.target = self
            menu.addItem(rm)
            iv.menu = menu
            iv.toolTip = "Clic droit pour retirer"
            photos.addArrangedSubview(iv)
        }
        if photos.arrangedSubviews.isEmpty {
            let l = NSTextField(labelWithString: "Aucune photo pour ce plan.")
            l.font = .systemFont(ofSize: 11); l.textColor = Palette.dim
            photos.addArrangedSubview(l)
        }
    }

    @objc private func removePhoto(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        editor.edit { $0.photos.removeAll { $0 == name } }
        try? FileManager.default.removeItem(at: Store.photosDir.appendingPathComponent(name))
        reloadPhotos()
    }
}
