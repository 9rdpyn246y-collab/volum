// Library — « Mes objets » : les meubles perso (image + dimensions, remplis à la main ou par Claude depuis un lien produit),
// gardés dans ~/Library/Application Support/Volum/Bibliotheque, exportables en .volumobjet,
// et le format de projet .volum (plans + photos + objets embarqués).
import Cocoa
import UniformTypeIdentifiers

struct CustomObject: Codable, Equatable {
    var id: String
    var name: String
    var shape: FurnitureShape
    var width: Double
    var depth: Double
    var height: Double
    /// Couleur dominante (#RRGGBB).
    var color: String
    var price: String?
    var url: String?
    var notes: String?

    var model: FurnitureModel {
        FurnitureModel(id: id, name: name, category: Library.category, shape: shape, width: width, depth: depth, height: height, color: color)
    }
}

/// Un objet dans un fichier : ses infos + son image (base64), pour l'export et les projets .volum.
struct CustomObjectFile: Codable {
    var format = "volum-objet"
    var version = 1
    var object: CustomObject
    var image: String?
}

enum Library {
    static let category = "Mes objets"
    static let fm = FileManager.default

    static var dir: URL {
        let d = Store.supportDir.appendingPathComponent("Bibliotheque", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private static func folder(_ id: String) -> URL { dir.appendingPathComponent(id, isDirectory: true) }
    static func imageURL(_ id: String) -> URL { folder(id).appendingPathComponent("image.png") }

    private static var cache: [CustomObject]?
    static var objects: [CustomObject] {
        if let c = cache { return c }
        let list = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).compactMap { u -> CustomObject? in
            guard let d = try? Data(contentsOf: u.appendingPathComponent("objet.json")) else { return nil }
            return try? JSONDecoder().decode(CustomObject.self, from: d)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        cache = list
        return list
    }
    static func object(_ id: String) -> CustomObject? { objects.first { $0.id == id } }
    static func model(_ id: String) -> FurnitureModel? { object(id)?.model }
    static func isCustom(_ id: String) -> Bool { id.hasPrefix("perso-") }

    private static var imageCache: [String: NSImage] = [:]
    static func image(_ id: String) -> NSImage? {
        if let i = imageCache[id] { return i }
        guard let i = NSImage(contentsOf: imageURL(id)) else { return nil }
        imageCache[id] = i
        return i
    }

    static func newID() -> String { "perso-" + UUID().uuidString.prefix(8).lowercased() }

    static func save(_ o: CustomObject, image: NSImage?) {
        let f = folder(o.id)
        try? fm.createDirectory(at: f, withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? e.encode(o) { try? d.write(to: f.appendingPathComponent("objet.json"), options: .atomic) }
        if let img = image, let png = pngData(img, maxSide: 1024) { try? png.write(to: imageURL(o.id), options: .atomic) }
        cache = nil; imageCache[o.id] = nil
        NotificationCenter.default.post(name: .volumLibraryChanged, object: nil)
    }

    static func remove(_ id: String) {
        try? fm.removeItem(at: folder(id))
        cache = nil; imageCache[id] = nil
        NotificationCenter.default.post(name: .volumLibraryChanged, object: nil)
    }

    // MARK: images

    static func pngData(_ img: NSImage, maxSide: CGFloat) -> Data? {
        var size = img.size
        guard size.width > 0, size.height > 0 else { return nil }
        if max(size.width, size.height) > maxSide { let k = maxSide / max(size.width, size.height); size = NSSize(width: size.width * k, height: size.height * k) }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: max(Int(size.width), 1), pixelsHigh: max(Int(size.height), 1),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    /// Couleur moyenne de l'image (sans le fond blanc ou transparent des photos produit), en #RRGGBB.
    static func averageColor(_ img: NSImage) -> String {
        guard let data = pngData(img, maxSide: 48), let rep = NSBitmapImageRep(data: data) else { return "#8E9196" }
        var r = 0.0, g = 0.0, b = 0.0, n = 0.0
        for x in 0..<rep.pixelsWide { for y in 0..<rep.pixelsHigh {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.alphaComponent > 0.5 else { continue }
            if c.redComponent > 0.93 && c.greenComponent > 0.93 && c.blueComponent > 0.93 { continue }
            r += Double(c.redComponent); g += Double(c.greenComponent); b += Double(c.blueComponent); n += 1
        } }
        guard n > 0 else { return "#F1F0EC" }
        return String(format: "#%02X%02X%02X", Int(r / n * 255), Int(g / n * 255), Int(b / n * 255))
    }

    // MARK: fichiers .volumobjet

    static func fileData(_ o: CustomObject) -> CustomObjectFile {
        CustomObjectFile(object: o, image: (try? Data(contentsOf: imageURL(o.id)))?.base64EncodedString())
    }

    /// Installe un objet venu d'un fichier (remplace celui qui a le même id).
    static func install(_ f: CustomObjectFile) {
        let img = f.image.flatMap { Data(base64Encoded: $0) }.flatMap { NSImage(data: $0) }
        save(f.object, image: img)
    }

    static func exportObject(_ o: CustomObject) {
        let p = NSSavePanel()
        p.allowedContentTypes = [UTType(filenameExtension: "volumobjet") ?? .json]
        p.nameFieldStringValue = o.name + ".volumobjet"
        guard p.runModal() == .OK, let url = p.url else { return }
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        do { try e.encode(fileData(o)).write(to: url, options: .atomic) }
        catch { MarcUpdater.showAlert("Export impossible", error.localizedDescription) }
    }

    /// Importe une bibliothèque : tous les objets Volum (.volumobjet) d'un dossier et de ses sous-dossiers.
    static func importFolder(_ folder: URL? = nil, quiet: Bool = false) -> Int {
        var dir = folder
        if dir == nil {
            let p = NSOpenPanel()
            p.canChooseFiles = false; p.canChooseDirectories = true
            p.prompt = "Importer"
            p.title = "Choisis le dossier de ta bibliothèque d'objets"
            guard p.runModal() == .OK, let u = p.url else { return 0 }
            dir = u
        }
        guard let root = dir, let en = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return 0 }
        var names: [String] = []
        for case let u as URL in en where u.pathExtension.lowercased() == "volumobjet" {
            if let d = try? Data(contentsOf: u), let f = try? JSONDecoder().decode(CustomObjectFile.self, from: d), f.format == "volum-objet" {
                install(f); names.append(f.object.name)
            }
        }
        if !quiet {
            if names.isEmpty { MarcUpdater.showAlert("Bibliothèque", "Je ne trouve aucun objet Volum (.volumobjet) dans ce dossier.") }
            else { MarcUpdater.showAlert("\(names.count) objet\(names.count > 1 ? "s" : "") ajouté\(names.count > 1 ? "s" : "") à « Mes objets »", names.prefix(20).joined(separator: "\n")) }
        }
        Editor.shared.notify()
        return names.count
    }

    static func importObjects() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [UTType(filenameExtension: "volumobjet") ?? .json, .json]
        p.allowsMultipleSelection = true
        guard p.runModal() == .OK else { return }
        var names: [String] = []
        for u in p.urls {
            if let d = try? Data(contentsOf: u), let f = try? JSONDecoder().decode(CustomObjectFile.self, from: d), f.format == "volum-objet" {
                install(f); names.append(f.object.name)
            }
        }
        if names.isEmpty { MarcUpdater.showAlert("Import impossible", "Ces fichiers ne sont pas des objets Volum (.volumobjet).") }
        else { MarcUpdater.showAlert("Objets ajoutés à « Mes objets »", names.joined(separator: "\n")) }
        Editor.shared.notify()
    }

    /// Choisir un objet de la bibliothèque dans une liste (pour l'exporter ou le supprimer).
    static func pick(_ title: String, button: String) -> CustomObject? {
        let list = objects
        guard !list.isEmpty else { MarcUpdater.showAlert(title, "« Mes objets » est vide pour l'instant."); return nil }
        let a = NSAlert()
        a.messageText = title
        let pop = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26), pullsDown: false)
        pop.addItems(withTitles: list.map { "\($0.name)  —  \(safeInt($0.width)) × \(safeInt($0.depth)) × \(safeInt($0.height)) cm" })
        a.accessoryView = pop
        a.addButton(withTitle: button); a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        return list[max(pop.indexOfSelectedItem, 0)]
    }
}

extension Notification.Name {
    static let volumLibraryChanged = Notification.Name("VolumLibraryChanged")
}

/// Le sous-menu « Mes objets », refait à chaque ouverture.
final class LibraryMenu: NSObject, NSMenuDelegate {
    weak var target: AnyObject?
    let action: Selector
    private static var keep: [LibraryMenu] = []

    init(target: AnyObject?, action: Selector) { self.target = target; self.action = action }

    static func make(target: AnyObject?, action: Selector) -> NSMenuItem {
        let filler = LibraryMenu(target: target, action: action)
        keep.append(filler)
        let menu = NSMenu(title: Library.category)
        menu.delegate = filler
        filler.menuNeedsUpdate(menu)
        let head = NSMenuItem(title: Library.category, action: nil, keyEquivalent: "")
        head.submenu = menu
        return head
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for o in Library.objects {
            let it = NSMenuItem(title: "\(o.name)  —  \(safeInt(o.width)) × \(safeInt(o.depth)) cm", action: action, keyEquivalent: "")
            it.representedObject = o.id
            it.target = target
            if let img = Library.image(o.id) {
                let thumb = NSImage(size: NSSize(width: 22, height: 22))
                thumb.lockFocus(); img.draw(in: NSRect(x: 0, y: 0, width: 22, height: 22)); thumb.unlockFocus()
                it.image = thumb
            }
            menu.addItem(it)
        }
        if Library.objects.isEmpty {
            let it = NSMenuItem(title: "Aucun objet pour l'instant", action: nil, keyEquivalent: ""); it.isEnabled = false
            menu.addItem(it)
        }
        menu.addItem(.separator())
        for (title, sel) in [("Nouvel objet perso (image, lien produit)…", #selector(AppDelegate.newCustomObject)),
                             ("Importer un objet (.volumobjet)…", #selector(AppDelegate.importCustomObject)),
                             ("Exporter un objet…", #selector(AppDelegate.exportCustomObject)),
                             ("Supprimer un objet de la bibliothèque…", #selector(AppDelegate.deleteCustomObject))] {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            it.target = NSApp.delegate
            menu.addItem(it)
        }
    }
}

// MARK: - Créer un objet perso (image + lien, Claude remplit)

enum CustomObjectMaker {
    struct Draft {
        var name = ""
        var url = ""
        var width: Double?
        var depth: Double?
        var height: Double?
        var shape: FurnitureShape = .cabinet
        var price = ""
        var image: NSImage?
        var color: String?
        var notes = ""
    }

    static let shapes: [(FurnitureShape, String)] = [
        (.cabinet, "Armoire / meuble fermé"), (.shelf, "Étagère / bibliothèque"), (.nightstand, "Petit meuble / commode"),
        (.table, "Table"), (.desk, "Bureau"), (.chair, "Chaise"), (.armchair, "Fauteuil"), (.sofa, "Canapé"),
        (.bed, "Lit"), (.rug, "Tapis"), (.fridge, "Électroménager"), (.sink, "Lavabo / évier"),
        (.bathtub, "Baignoire"), (.shower, "Douche"), (.toilet, "WC"), (.tree, "Plante / arbre"),
    ]

    /// Fenêtre de saisie. `auto` = case « Laisser Claude compléter ». Rend nil si on annule.
    static func form(_ d: Draft, title: String, info: String, showAuto: Bool) -> (Draft, Bool)? {
        var draft = d
        let a = NSAlert()
        a.messageText = title
        a.informativeText = info
        let preview = NSImageView(); preview.imageScaling = .scaleProportionallyUpOrDown; preview.image = d.image
        preview.translatesAutoresizingMaskIntoConstraints = false
        preview.widthAnchor.constraint(equalToConstant: 90).isActive = true
        preview.heightAnchor.constraint(equalToConstant: 90).isActive = true
        preview.wantsLayer = true; preview.layer?.borderWidth = 1; preview.layer?.borderColor = NSColor.separatorColor.cgColor
        let choose = ActionButton("Choisir une image…", symbol: "photo") {
            let p = NSOpenPanel(); p.allowedContentTypes = [.image]
            if p.runModal() == .OK, let u = p.url, let img = NSImage(contentsOf: u) { preview.image = img }
        }
        let name = NSTextField(string: d.name); name.placeholderString = "ex. Armoire PAX blanche"
        let link = NSTextField(string: d.url); link.placeholderString = "https://… (page du produit, facultatif)"
        func f(_ v: Double?) -> NSTextField { let t = NSTextField(string: v.map { "\(safeInt($0))" } ?? ""); t.placeholderString = "cm"; return t }
        let wf = f(d.width), df = f(d.depth), hf = f(d.height)
        let shape = NSPopUpButton(frame: .zero, pullsDown: false)
        shape.addItems(withTitles: shapes.map(\.1))
        shape.selectItem(at: shapes.firstIndex { $0.0 == d.shape } ?? 0)
        let price = NSTextField(string: d.price); price.placeholderString = "facultatif"
        let auto = NSButton(checkboxWithTitle: "Laisser Claude compléter avec le lien et l'image", target: nil, action: nil)
        auto.state = APIKeyStore.key == nil ? .off : .on
        let dims = NSStackView(views: [wf, NSTextField(labelWithString: "×"), df, NSTextField(labelWithString: "×"), hf, NSTextField(labelWithString: "cm")])
        dims.spacing = 4
        for t in [wf, df, hf] { t.translatesAutoresizingMaskIntoConstraints = false; t.widthAnchor.constraint(equalToConstant: 60).isActive = true }
        for t in [name, link] { t.translatesAutoresizingMaskIntoConstraints = false; t.widthAnchor.constraint(equalToConstant: 300).isActive = true }
        var rows: [[NSView]] = [
            [preview, choose],
            [NSTextField(labelWithString: "Nom"), name],
            [NSTextField(labelWithString: "Lien produit"), link],
            [NSTextField(labelWithString: "L × P × H"), dims],
            [NSTextField(labelWithString: "Forme 3D"), shape],
            [NSTextField(labelWithString: "Prix"), price],
        ]
        if showAuto { rows.append([NSGridCell.emptyContentView, auto]) }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.frame = NSRect(x: 0, y: 0, width: 440, height: showAuto ? 300 : 270)
        a.accessoryView = grid
        a.addButton(withTitle: showAuto ? "Continuer" : "Ajouter à « Mes objets »")
        a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = showAuto ? link : name
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        func num(_ t: NSTextField) -> Double? { Double(t.stringValue.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 ? $0 : nil } }
        draft.image = preview.image
        draft.name = name.stringValue.trimmingCharacters(in: .whitespaces)
        draft.url = link.stringValue.trimmingCharacters(in: .whitespaces)
        draft.width = num(wf); draft.depth = num(df); draft.height = num(hf)
        draft.shape = shapes[max(shape.indexOfSelectedItem, 0)].0
        draft.price = price.stringValue.trimmingCharacters(in: .whitespaces)
        return (draft, showAuto && auto.state == .on)
    }

    /// Tout le parcours : saisie → (Claude complète) → vérification → bibliothèque → posé sur le plan.
    static func start(in window: NSWindow?, onCreated: @escaping (CustomObject) -> Void) {
        guard let (d0, auto) = form(Draft(), title: "Nouvel objet perso",
                                     info: "Mets une image (photo produit, PNG…) et/ou le lien de la page du produit. Claude peut retrouver le nom, les dimensions et la forme. Sinon, remplis à la main.",
                                     showAuto: true) else { return }
        func finish(_ d: Draft, _ note: String?) {
            guard let (d2, _) = form(d, title: "Vérifie l'objet", info: note ?? "Corrige si besoin, puis ajoute-le.", showAuto: false) else { return }
            guard let w = d2.width, let dp = d2.depth, let h = d2.height else {
                MarcUpdater.showAlert("Il manque des dimensions", "Indique la largeur, la profondeur et la hauteur en cm.")
                return finish(d2, nil)
            }
            let o = CustomObject(id: Library.newID(), name: d2.name.isEmpty ? "Objet perso" : d2.name, shape: d2.shape,
                                 width: w, depth: dp, height: h,
                                 color: d2.color ?? d2.image.map(Library.averageColor) ?? "#B88B5E",
                                 price: d2.price.isEmpty ? nil : d2.price, url: d2.url.isEmpty ? nil : d2.url,
                                 notes: d2.notes.isEmpty ? nil : d2.notes)
            Library.save(o, image: d2.image)
            onCreated(o)
        }
        guard auto, d0.image != nil || !d0.url.isEmpty else { return finish(d0, nil) }
        let wait = WaitPanel(text: d0.url.isEmpty ? "Claude regarde l'image…" : "Claude lit la page du produit…")
        window?.beginSheet(wait)
        fill(d0) { d, note in
            if wait.cancelled { return }
            window?.endSheet(wait)
            finish(d, note)
        }
    }

    // MARK: Claude remplit la fiche

    static var tool: [String: Any] {
        let num: [String: Any] = ["type": "number"]
        return ["name": "fiche_objet",
                "description": "Remplit la fiche du meuble ou de l'objet.",
                "input_schema": ["type": "object", "properties": [
                    "nom": ["type": "string", "description": "Nom court en français, avec la marque et la gamme si connues."],
                    "largeur": num, "profondeur": num, "hauteur": num,
                    "forme": ["type": "string", "enum": shapes.map(\.0.rawValue)],
                    "couleur": ["type": "string", "description": "Couleur dominante en #RRGGBB."],
                    "prix": ["type": "string"],
                    "image_url": ["type": "string", "description": "Adresse de la meilleure photo du produit trouvée dans la page, si l'utilisateur n'a pas fourni d'image."],
                    "remarques": ["type": "string", "description": "1 phrase : ce qui est sûr (lu sur la page) et ce qui est estimé."],
                ] as [String: Any], "required": ["nom", "largeur", "profondeur", "hauteur", "forme", "remarques"]]]
    }

    /// Texte lisible d'une page web (sans scripts ni balises), et ses images principales.
    static func pageText(_ html: String) -> (String, [String]) {
        var images: [String] = []
        let metaPattern = "<meta[^>]+(?:property|name)=[\"'](?:og:image|twitter:image)[\"'][^>]*content=[\"']([^\"']+)[\"']"
        if let re = try? NSRegularExpression(pattern: metaPattern, options: [.caseInsensitive]) {
            for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                if let r = Range(m.range(at: 1), in: html) { images.append(String(html[r])) }
            }
        }
        // Les données produit structurées (JSON-LD) contiennent souvent les dimensions.
        var ld = ""
        if let re = try? NSRegularExpression(pattern: "<script[^>]*application/ld\\+json[^>]*>(.*?)</script>", options: [.caseInsensitive, .dotMatchesLineSeparators]) {
            for m in re.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                if let r = Range(m.range(at: 1), in: html) { ld += String(html[r]).prefix(15000) + "\n" }
            }
        }
        var t = html
        for p in ["<script[^>]*>.*?</script>", "<style[^>]*>.*?</style>", "<svg[^>]*>.*?</svg>", "<[^>]+>", "&nbsp;", "[ \\t]+", "\\n\\s*\\n+"] {
            let rep = p == "&nbsp;" ? " " : p == "[ \\t]+" ? " " : p == "\\n\\s*\\n+" ? "\n" : " "
            t = t.replacingOccurrences(of: p, with: rep, options: [.regularExpression, .caseInsensitive])
        }
        return (String((ld + "\n" + t).prefix(60000)), images)
    }

    static func fill(_ d: Draft, done: @escaping (Draft, String?) -> Void) {
        guard let key = APIKeyStore.key else { return done(d, "Pas de clé API : remplis la fiche à la main.") }
        func ask(page: String?, images: [String]) {
            var content: [[String: Any]] = []
            if let img = d.image, let png = Library.pngData(img, maxSide: 1568) {
                content.append(["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": png.base64EncodedString()]])
            }
            var text = "Remplis la fiche de ce meuble pour l'app Volum avec l'outil fiche_objet. Dimensions en cm : largeur (de face), profondeur, hauteur. Choisis la forme 3D la plus proche."
            if !d.url.isEmpty { text += "\nLien du produit : \(d.url)" }
            if !d.name.isEmpty { text += "\nNom donné par l'utilisateur : \(d.name)" }
            if let page = page { text += "\n\nContenu de la page (texte extrait) :\n" + page }
            if !images.isEmpty { text += "\n\nImages de la page : " + images.prefix(5).joined(separator: " ") }
            if page == nil && !d.url.isEmpty { text += "\n(La page n'a pas pu être lue : déduis ce que tu peux du lien et de l'image, et dis ce qui est estimé.)" }
            content.append(["type": "text", "text": text])
            let body: [String: Any] = [
                "model": ClaudeSession.model, "max_tokens": 4000,
                "system": "Tu es l'assistant de Volum, une app Mac de plans et de 3D. Tu relèves les dimensions exactes des meubles. Tu parles français.",
                "tools": [tool], "tool_choice": ["type": "tool", "name": "fiche_objet"],
                "messages": [["role": "user", "content": content]],
                "output_config": ["effort": "medium"], "fallbacks": "default",
            ]
            ClaudeSession.call(key: key, body: body) { result in
                guard case .success(let resp) = result,
                      let use = ((resp["content"] as? [[String: Any]]) ?? []).first(where: { ($0["type"] as? String) == "tool_use" }),
                      let inp = use["input"] as? [String: Any] else {
                    if case .failure(let msg) = result { return done(d, msg + " Remplis la fiche à la main.") }
                    return done(d, "Claude n'a pas pu remplir la fiche : complète-la à la main.")
                }
                var r = d
                func n(_ k: String) -> Double? { guard let v = (inp[k] as? NSNumber)?.doubleValue, v > 0, v.isFinite else { return nil }; return v }
                if r.name.isEmpty, let s = inp["nom"] as? String { r.name = s }
                r.width = r.width ?? n("largeur"); r.depth = r.depth ?? n("profondeur"); r.height = r.height ?? n("hauteur")
                if let s = inp["forme"] as? String, let sh = FurnitureShape(rawValue: s) { r.shape = sh }
                if let s = inp["couleur"] as? String, s.hasPrefix("#"), s.count == 7 { r.color = s.uppercased() }
                if r.price.isEmpty, let s = inp["prix"] as? String { r.price = s }
                let note = (inp["remarques"] as? String) ?? ""
                r.notes = note
                // Pas d'image fournie : on prend celle de la page.
                if r.image == nil, let s = (inp["image_url"] as? String) ?? images.first, let u = URL(string: s, relativeTo: URL(string: d.url)) {
                    URLSession.shared.dataTask(with: u) { data, _, _ in
                        DispatchQueue.main.async {
                            r.image = data.flatMap { NSImage(data: $0) }
                            done(r, note)
                        }
                    }.resume()
                } else {
                    done(r, note)
                }
            }
        }
        guard let url = URL(string: d.url), url.scheme?.hasPrefix("http") == true else { return ask(page: nil, images: []) }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("fr-FR,fr;q=0.9", forHTTPHeaderField: "Accept-Language")
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            let ok = ((resp as? HTTPURLResponse)?.statusCode ?? 0) == 200
            let html = ok ? data.flatMap { String(data: $0, encoding: .utf8) ?? String(data: $0, encoding: .isoLatin1) } : nil
            DispatchQueue.main.async {
                if let h = html { let (t, imgs) = pageText(h); ask(page: t, images: imgs) } else { ask(page: nil, images: []) }
            }
        }.resume()
    }
}

// MARK: - Le format de projet .volum

struct VolumFile: Codable {
    var format = "volum-projet"
    var version = 1
    var name: String
    var project: Project
    /// Photos des pièces : nom de fichier → contenu (base64).
    var photos: [String: String] = [:]
    /// Objets perso utilisés par le projet (si on a choisi de les embarquer).
    var objects: [CustomObjectFile] = []
}

enum VolumFormat {
    static var type: UTType { UTType(filenameExtension: "volum") ?? .json }

    static func usedCustomIDs(_ p: Project) -> Set<String> {
        Set(p.plans.flatMap { $0.furniture.map(\.model) }.filter(Library.isCustom))
    }

    static func save(_ project: Project, name: String, to url: URL, embedObjects: Bool) throws {
        try data(project, name: name, photosDir: Store.photosDir, embedObjects: embedObjects).write(to: url, options: .atomic)
    }

    /// Le contenu d'un fichier .volum (v1.53 : aussi envoyé tel quel dans le cloud, pour n'importe quel projet du dossier).
    static func data(_ project: Project, name: String, photosDir: URL, embedObjects: Bool) throws -> Data {
        var f = VolumFile(name: name, project: project)
        for plan in project.plans {
            for ph in plan.photos where f.photos[ph] == nil {
                if let d = try? Data(contentsOf: photosDir.appendingPathComponent(ph)) { f.photos[ph] = d.base64EncodedString() }
            }
        }
        if embedObjects { f.objects = usedCustomIDs(project).compactMap(Library.object).map(Library.fileData) }
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]   // toujours le même texte pour le même projet (le cloud ne renvoie pas un projet inchangé)
        return try e.encode(f)
    }

    static func exportCurrent() {
        let ed = Editor.shared
        if Editor.autoSave { ed.saveNow() }
        let p = NSSavePanel()
        p.allowedContentTypes = [type]
        p.nameFieldStringValue = Store.projectName + ".volum"
        let embed = NSButton(checkboxWithTitle: "Embarquer mes objets perso (le fichier s'ouvre partout, complet)", target: nil, action: nil)
        embed.state = .on
        p.accessoryView = embed
        guard p.runModal() == .OK, let url = p.url else { return }
        do { try save(ed.project, name: Store.projectName, to: url, embedObjects: embed.state == .on) }
        catch { MarcUpdater.showAlert("Enregistrement impossible", error.localizedDescription) }
    }

    /// Ouvre un fichier .volum : crée un projet dans Documents/Volum, installe les objets embarqués,
    /// et prévient s'il manque des objets (ils s'affichent alors en mode dégradé : une boîte grise aux bonnes dimensions).
    /// v1.53 : `name` = nom du projet à créer (projet venu du cloud) ; rend le dossier du projet créé.
    @discardableResult
    static func open(_ url: URL, as name: String? = nil) -> URL? {
        guard let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(VolumFile.self, from: d), f.format == "volum-projet" else {
            MarcUpdater.showAlert("Ouverture impossible", "Ce fichier n'est pas un projet Volum (.volum).")
            return nil
        }
        for o in f.objects where Library.object(o.object.id) == nil { Library.install(o) }
        let ed = Editor.shared
        guard ed.resolveUnsaved() else { return nil }
        let dir = Store.createProject(named: name ?? (f.name.isEmpty ? url.deletingPathExtension().lastPathComponent : f.name))
        let photos = dir.appendingPathComponent("Photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
        for (name, b64) in f.photos { if let data = Data(base64Encoded: b64) { try? data.write(to: photos.appendingPathComponent(name)) } }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(f.project).write(to: dir.appendingPathComponent("projet.json"), options: .atomic)
        ed.openProject(dir)
        (NSApp.delegate as? AppDelegate)?.main?.showOpenedProject()
        let missing = missingObjects(f.project)
        if !missing.isEmpty {
            MarcUpdater.showAlert("Il manque \(missing.count == 1 ? "un objet" : "\(missing.count) objets")",
                                  "Ces objets perso ne sont pas dans ta bibliothèque :\n• " + missing.joined(separator: "\n• ") +
                                  "\n\nIls s'affichent en mode dégradé (boîte grise aux bonnes dimensions). Importe leur fichier .volumobjet (Meubles → Mes objets → Importer) pour les relier : ils reprendront leur vrai aspect.")
        }
        return dir
    }

    static func missingObjects(_ p: Project) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for plan in p.plans { for f in plan.furniture where Library.isCustom(f.model) && Library.object(f.model) == nil && !seen.contains(f.model) {
            seen.insert(f.model); out.append(f.name)
        } }
        return out
    }

    static func openPanel() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [type]
        guard p.runModal() == .OK, let url = p.url else { return }
        open(url)
    }
}
