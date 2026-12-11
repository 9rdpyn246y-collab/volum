// PhotoPlan — « Nouveau plan depuis des photos » : Claude regarde les photos de la pièce
// (ou la photo d'un plan papier / d'un croquis) et dessine un plan de départ, que l'on ajuste ensuite.
import Cocoa
import UniformTypeIdentifiers

enum PhotoPlan {
    enum Source: Int { case room = 0, paper = 1 }
    enum Reference: Int { case none = 0, longestWall = 1, doorWidth = 2 }

    struct Request {
        var urls: [URL]
        var name: String
        var type: PlanType
        var source: Source
        var reference: Reference
        var referenceValue: Double?
        var ceiling: Double
        var notes: String
    }

    // MARK: fenêtre de départ

    /// Demande les photos, puis les réglages. Rend nil si on annule.
    static func ask() -> Request? {
        let open = NSOpenPanel()
        open.title = "Choisis les photos ou une vidéo de la pièce, ou la photo d'un plan papier"
        open.message = "Une vidéo ? Volum en tire 8 images (filme lentement le tour de la pièce)."
        open.prompt = "Choisir"
        open.allowedContentTypes = [.image, .movie]
        open.allowsMultipleSelection = true
        guard open.runModal() == .OK, !open.urls.isEmpty else { return nil }
        // v1.40 : une vidéo devient 8 images (les IA ne lisent pas les vidéos)
        let urls = Array(VideoFrames.expand(open.urls).prefix(12))
        guard !urls.isEmpty else { MarcUpdater.showAlert("Plan depuis des photos", "Je n'arrive pas à lire cette vidéo. Essaie une vidéo .mov ou .mp4, ou des photos."); return nil }

        let a = NSAlert()
        a.messageText = "Nouveau plan depuis \(urls.count == 1 ? "une photo" : "\(urls.count) photos")"
        a.informativeText = "Claude regarde les photos et dessine un plan de départ : murs, portes, fenêtres, prises, lampes et meubles. Les longueurs sont estimées : elles seront marquées « à vérifier » (en ambre) et tu les valides une par une.\nUne mesure que tu connais rend le plan bien plus juste."
        let name = NSTextField(string: ""); name.placeholderString = "ex. Ma chambre"
        let typePop = NSPopUpButton(frame: .zero, pullsDown: false)
        typePop.addItems(withTitles: PlanType.allCases.map(\.label))
        let sourcePop = NSPopUpButton(frame: .zero, pullsDown: false)
        sourcePop.addItems(withTitles: ["Photos de la pièce", "Photo d'un plan papier ou d'un croquis"])
        let refPop = NSPopUpButton(frame: .zero, pullsDown: false)
        refPop.addItems(withTitles: ["Je ne connais aucune mesure", "Longueur du mur le plus long", "Largeur de la porte d'entrée"])
        refPop.selectItem(at: 1)
        let refField = NSTextField(string: ""); refField.placeholderString = "en cm, ex. 380"
        let ceiling = NSTextField(string: "250")
        let notes = NSTextField(string: ""); notes.placeholderString = "facultatif, ex. la porte est à gauche du lit"
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Nom"), name],
            [NSTextField(labelWithString: "Type"), typePop],
            [NSTextField(labelWithString: "Les photos"), sourcePop],
            [NSTextField(labelWithString: "Mesure connue"), refPop],
            [NSTextField(labelWithString: "Valeur (cm)"), refField],
            [NSTextField(labelWithString: "Hauteur sous plafond (cm)"), ceiling],
            [NSTextField(labelWithString: "Précisions"), notes],
        ])
        grid.rowSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        for f in [name, notes] { f.translatesAutoresizingMaskIntoConstraints = false; f.widthAnchor.constraint(equalToConstant: 280).isActive = true }
        for f in [refField, ceiling] { f.translatesAutoresizingMaskIntoConstraints = false; f.widthAnchor.constraint(equalToConstant: 90).isActive = true }
        grid.frame = NSRect(x: 0, y: 0, width: 470, height: 240)
        a.accessoryView = grid
        a.addButton(withTitle: "Dessiner le plan")
        a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = name
        guard a.runModal() == .alertFirstButtonReturn else { return nil }

        func num(_ f: NSTextField) -> Double? {
            Double(f.stringValue.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)).flatMap { $0 > 1 ? $0 : nil }
        }
        let type = PlanType.allCases[max(typePop.indexOfSelectedItem, 0)]
        var ref = Reference(rawValue: refPop.indexOfSelectedItem) ?? .none
        let refValue = num(refField)
        if refValue == nil { ref = .none }
        let n = name.stringValue.trimmingCharacters(in: .whitespaces)
        return Request(urls: urls, name: n.isEmpty ? Editor.shared.nextName(for: type) : n, type: type,
                       source: Source(rawValue: sourcePop.indexOfSelectedItem) ?? .room,
                       reference: ref, referenceValue: refValue, ceiling: num(ceiling) ?? type.defaultHeight,
                       notes: notes.stringValue.trimmingCharacters(in: .whitespaces))
    }

    // MARK: la demande à Claude

    static var tool: [String: Any] {
        let num: [String: Any] = ["type": "number"]
        let point: [String: Any] = ["type": "array", "items": num, "minItems": 2, "maxItems": 2]
        let element: [String: Any] = ["type": "object", "properties": [
            "type": ["type": "string", "enum": ["porte", "fenetre", "prise", "interrupteur", "lampe"]],
            "mur": ["type": "integer", "description": "Index du mur : le mur i va du coin i au coin i+1 (le dernier revient au coin 0)."],
            "position": ["type": "number", "description": "Distance en cm depuis le coin i jusqu'au centre de l'élément, le long du mur."],
            "largeur": num, "hauteur": num, "hauteur_du_sol": num,
            "x": num, "y": num,
        ] as [String: Any], "required": ["type"]]
        let meuble: [String: Any] = ["type": "object", "properties": [
            "modele": ["type": "string", "enum": Catalog.models.map(\.id)],
            "x": num, "y": num, "rotation": num, "largeur": num, "profondeur": num, "hauteur": num,
            "couleur": ["type": "string", "description": "Vraie couleur du meuble, #RRGGBB."],
            "nom": ["type": "string"],
        ] as [String: Any], "required": ["modele", "x", "y"]]
        return ["name": "dessiner_plan",
                "description": "Dessine le plan de la pièce vue de dessus, à partir des photos.",
                "input_schema": ["type": "object", "properties": [
                    "coins": ["type": "array", "items": point, "minItems": 3,
                              "description": "Coins de la pièce sur l'axe des murs, en cm, dans le sens des aiguilles d'une montre vu de dessus. Le premier coin est en haut à gauche, à (0, 0)."],
                    "epaisseur_murs": num,
                    "hauteur_plafond": num,
                    "elements": ["type": "array", "items": element],
                    "meubles": ["type": "array", "items": meuble],
                    "sol": ["type": "string", "enum": Materials.floors.map(\.id)],
                    "sol_couleur": ["type": "string", "description": "Vraie couleur du sol, #RRGGBB."],
                    "couleur_murs": ["type": "string", "description": "Vraie couleur des murs, #RRGGBB (teinte réelle, corrigée de la lumière)."],
                    "remarques": ["type": "string", "description": "En français, 1 à 3 phrases courtes : ce qui est estimé ou incertain, à vérifier au mètre."],
                ] as [String: Any], "required": ["coins", "remarques"]]]
    }

    static func prompt(_ r: Request) -> String {
        var t = """
        Dessine le plan vu de dessus de cette \(r.type == .exterieur ? "zone extérieure" : r.type == .maison ? "maison" : "pièce") avec l'outil dessiner_plan.

        Repère : centimètres, x vers la droite, y vers le bas. Premier coin en haut à gauche, à (0, 0). Coins dans le sens des aiguilles d'une montre.
        Les coins sont sur l'axe des murs (milieu de l'épaisseur). Le mur i va du coin i au coin i+1, le dernier revient au coin 0.
        Éléments sur les murs (porte, fenêtre, prise, interrupteur) : « mur » = index du mur et « position » = distance en cm depuis le coin i jusqu'au centre.
        Lampes au plafond : x, y. Hauteur du sol : prise ~30, interrupteur ~110, allège de fenêtre ~95.
        Meubles : pos = centre ; à rotation 0, largeur sur x et profondeur sur y, le dos (tête de lit, dossier, dos d'armoire) côté haut (−y). Contre le mur du bas : 180 ; de gauche : 270 ; de droite : 90.
        Prends les meubles du catalogue qui ressemblent le plus, avec leurs vraies dimensions estimées.
        Relève aussi les vraies couleurs (murs, sol, chaque meuble) en #RRGGBB, corrigées de la lumière et des ombres.
        Hauteur sous plafond : \(Int(r.ceiling)) cm.
        """
        switch r.source {
        case .room:
            t += "\nLes photos (parfois des images tirées d'une vidéo, dans l'ordre du tour de la pièce) montrent la pièce sous plusieurs angles. Croise-les pour retrouver la forme, les ouvertures et le mobilier. Sers-toi des objets de taille connue (portes ~83 cm de large et ~204 cm de haut, prises, lits, plans de travail ~90 cm de haut) pour estimer l'échelle."
        case .paper:
            t += "\nLa photo montre un plan papier ou un croquis. Recopie fidèlement la forme et les cotes écrites dessus. Si des cotes sont lisibles, elles priment sur tout le reste. Ignore la perspective de la photo."
        }
        if let v = r.referenceValue {
            switch r.reference {
            case .longestWall: t += "\nMesure connue : le mur le plus long fait \(Int(v)) cm."
            case .doorWidth: t += "\nMesure connue : la porte d'entrée fait \(Int(v)) cm de large."
            case .none: break
            }
        }
        if !r.notes.isEmpty { t += "\nPrécisions de l'utilisateur : \(r.notes)" }
        return t
    }

    /// Envoie les photos à Claude et rend le plan dessiné (ou un message d'erreur).
    static func run(_ r: Request, done: @escaping (Plan?, String?, String?) -> Void) {
        guard let key = APIKeyStore.key else { done(nil, nil, "Ajoute d'abord ta clé API : ouvre « Demander à Claude » (⌘K), puis « Clé API »."); return }
        DispatchQueue.global(qos: .userInitiated).async {
            var content: [[String: Any]] = []
            for u in r.urls {
                if let b64 = ClaudeSession.jpegBase64(u) {
                    content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]])
                }
            }
            content.append(["type": "text", "text": prompt(r)])
            let body: [String: Any] = [
                "model": ClaudeSession.model,
                "max_tokens": 16000,
                "system": "Tu es l'assistant de Volum, une app Mac de plans et de 3D. Tu relèves des plans précis à partir de photos. Tu parles français et tu tutoies.",
                "tools": [tool],
                "tool_choice": ["type": "tool", "name": "dessiner_plan"],
                "messages": [["role": "user", "content": content]],
                "output_config": ["effort": "high"],
                "fallbacks": "default",
            ]
            DispatchQueue.main.async {
                if content.count <= 1 { done(nil, nil, "Je n'arrive pas à lire ces images."); return }
                ClaudeSession.call(key: key, body: body) { result in
                    switch result {
                    case .failure(let msg): done(nil, nil, msg)
                    case .success(let resp):
                        let blocks = (resp["content"] as? [[String: Any]]) ?? []
                        guard let use = blocks.first(where: { ($0["type"] as? String) == "tool_use" }),
                              let input = use["input"] as? [String: Any] else {
                            done(nil, nil, (resp["stop_reason"] as? String) == "refusal" ? "Claude n'a pas pu traiter ces photos." : "Claude n'a pas rendu de plan. Réessaie, avec une mesure connue si possible.")
                            return
                        }
                        let (plan, notes, err) = build(input, r)
                        done(plan, notes, err)
                    }
                }
            }
        }
    }

    // MARK: construire le plan

    private static func dbl(_ v: Any?) -> Double? {
        let d = (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap(Double.init)
        return d.flatMap { $0.isFinite ? $0 : nil }
    }

    static func build(_ input: [String: Any], _ r: Request) -> (Plan?, String?, String?) {
        var pts: [Pt] = ((input["coins"] as? [Any]) ?? []).compactMap { c in
            guard let a = c as? [Any], a.count >= 2, let x = dbl(a[0]), let y = dbl(a[1]) else { return nil }
            return Pt(x: x, y: y)
        }
        // on retire un dernier coin identique au premier
        if pts.count > 3, let f = pts.first, let l = pts.last, f.dist(l) < 1 { pts.removeLast() }
        guard pts.count >= 3 else { return (nil, nil, "Claude n'a pas trouvé la forme de la pièce. Essaie avec d'autres photos ou une mesure connue.") }

        var elements = (input["elements"] as? [[String: Any]]) ?? []
        var meubles = (input["meubles"] as? [[String: Any]]) ?? []

        // Mise à l'échelle exacte avec la mesure connue.
        var k = 1.0
        func wallLen(_ i: Int) -> Double { pts[i].dist(pts[(i + 1) % pts.count]) }
        if let v = r.referenceValue {
            switch r.reference {
            case .longestWall:
                let longest = pts.indices.map(wallLen).max() ?? 0
                if longest > 1 { k = v / longest }
            case .doorWidth:
                if let d = elements.first(where: { ($0["type"] as? String) == "porte" }), let w = dbl(d["largeur"]), w > 1 { k = v / w }
            case .none: break
            }
        }
        if !(0.2...5).contains(k) { k = 1 }
        if k != 1 {
            pts = pts.map { $0 * k }
            elements = elements.map { e in
                var e = e
                for key in ["position", "x", "y"] { if let v = dbl(e[key]) { e[key] = v * k } }
                if (e["type"] as? String) == "porte", r.reference == .doorWidth { e["largeur"] = r.referenceValue }
                return e
            }
            meubles = meubles.map { m in
                var m = m
                for key in ["x", "y"] { if let v = dbl(m[key]) { m[key] = v * k } }
                return m
            }
        }
        // Le plan commence en (0, 0).
        let minX = pts.map(\.x).min() ?? 0, minY = pts.map(\.y).min() ?? 0
        let shift = Pt(x: -minX, y: -minY)
        pts = pts.map { $0 + shift }

        var plan = Plan(name: r.name, type: r.type)
        let height = r.ceiling
        let thick = dbl(input["epaisseur_murs"]).map { min(max($0, 5), 40) } ?? r.type.defaultThickness
        plan.addPolygon(pts, height: height, thickness: thick)
        // v1.40 : longueurs estimées sur les photos → « à vérifier » ; le mur le plus long est juste s'il a servi d'échelle
        let longestID = r.reference == .longestWall && r.referenceValue != nil ? plan.walls.max(by: { $0.length < $1.length })?.id : nil
        for i in plan.walls.indices where plan.walls[i].id != longestID { plan.walls[i].estimated = true }
        if let s = input["sol"] as? String, Materials.floors.contains(where: { $0.id == s }) { plan.floor = s }
        if let s = RealColors.valid(input["couleur_murs"]) { plan.wallColor = s }
        if let s = RealColors.valid(input["sol_couleur"]) { plan.floor = String(plan.floor.split(separator: "#").first ?? "") + s }

        let kinds: [String: ItemKind] = ["porte": .door, "fenetre": .window, "prise": .outlet, "interrupteur": .lightSwitch, "lampe": .lamp]
        for e in elements {
            guard let t = e["type"] as? String, let kind = kinds[t] else { continue }
            var it = Item.make(kind)
            if let v = dbl(e["largeur"]), v > 1 { it.width = v }
            if let v = dbl(e["hauteur"]), v > 1 { it.height = v }
            if let v = dbl(e["hauteur_du_sol"]), v >= 0 { it.elevation = v }
            if kind.onWall {
                guard let i = (e["mur"] as? NSNumber)?.intValue, plan.walls.indices.contains(i) else { continue }
                let w = plan.walls[i]
                it.wallID = w.id
                if kind.isOpening { it.width = min(it.width, max(w.length - 10, 20)) }
                let half = kind.isOpening ? it.width / 2 : 0
                it.t = min(max(dbl(e["position"]) ?? w.length / 2, half), max(w.length - half, half))
                if !kind.isOpening { it.side = -1 }   // côté intérieur (sens horaire)
            } else {
                guard let x = dbl(e["x"]), let y = dbl(e["y"]) else { continue }
                it.pos = Pt(x: x, y: y) + shift
                if dbl(e["hauteur_du_sol"]) == nil { it.elevation = max(height - 20, 10) }
            }
            plan.items.append(it)
        }
        for m in meubles {
            guard let id = m["modele"] as? String, let model = Catalog.model(id), let x = dbl(m["x"]), let y = dbl(m["y"]) else { continue }
            var f = Furniture(from: model, at: Pt(x: x, y: y) + shift)
            if let v = dbl(m["rotation"]) { f.rotation = v }
            if let v = dbl(m["largeur"]), v > 1 { f.width = v }
            if let v = dbl(m["profondeur"]), v > 1 { f.depth = v }
            if let v = dbl(m["hauteur"]), v > 1 { f.height = v }
            if let v = RealColors.valid(m["couleur"]) { f.color = v }
            if let v = m["nom"] as? String, !v.isEmpty { f.name = v }
            plan.furniture.append(f)
        }
        // Les photos de la pièce restent jointes au plan (Claude s'en sert ensuite dans la conversation).
        if r.source == .room || r.source == .paper {
            for u in r.urls {
                let name = UUID().uuidString + "." + (u.pathExtension.isEmpty ? "jpg" : u.pathExtension.lowercased())
                if (try? FileManager.default.copyItem(at: u, to: Store.photosDir.appendingPathComponent(name))) != nil { plan.photos.append(name) }
            }
        }
        var notes = (input["remarques"] as? String) ?? ""
        if k != 1 { notes += (notes.isEmpty ? "" : "\n") + "Échelle calée sur ta mesure de \(safeInt(r.referenceValue ?? 0)) cm." }
        return (plan, notes, nil)
    }

    // MARK: tout le parcours, depuis le menu

    static func start(in window: NSWindow?, onPlan: @escaping (Plan) -> Void) {
        guard let req = ask() else { return }
        let wait = WaitPanel(text: "Claude regarde \(req.urls.count == 1 ? "ta photo" : "tes \(req.urls.count) photos") et dessine le plan…")
        window?.beginSheet(wait)
        run(req) { plan, notes, err in
            if wait.cancelled { return }
            window?.endSheet(wait)
            if let plan = plan {
                onPlan(plan)
                let a = NSAlert()
                a.messageText = "Plan dessiné : « \(plan.name) »"
                let nEst = plan.walls.filter { $0.estimated == true }.count
                a.informativeText = "C'est un plan de départ : j'ai estimé les longueurs. Les \(nEst) cotes en ambre (« ≈ … ? ») sont à vérifier au mètre : dans le panneau de droite, « Cotes à vérifier » les montre une par une ; confirme-les ou tape la vraie mesure.\n\n" + (notes ?? "")
                a.runModal()
            } else {
                MarcUpdater.showAlert("Plan depuis des photos", err ?? "Ça n'a pas marché.")
            }
        }
    }
}

/// Petite fenêtre d'attente pendant que Claude travaille.
final class WaitPanel: NSPanel {
    var cancelled = false
    init(text: String, hint: String = "Ça prend en général 30 secondes à 2 minutes.") {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 380, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        let spin = NSProgressIndicator(); spin.style = .spinning; spin.controlSize = .regular; spin.startAnimation(nil)
        let label = NSTextField(wrappingLabelWithString: text + "\n" + hint)
        let cancel = NSButton(title: "Annuler", target: nil, action: nil)
        cancel.target = self; cancel.action = #selector(stop)
        let row = NSStackView(views: [spin, label]); row.spacing = 14; row.alignment = .centerY
        let v = NSStackView(views: [row, cancel]); v.orientation = .vertical; v.alignment = .trailing; v.spacing = 12
        v.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 14, right: 18)
        contentView = v
    }
    @objc private func stop() { cancelled = true; sheetParent?.endSheet(self) }
}
