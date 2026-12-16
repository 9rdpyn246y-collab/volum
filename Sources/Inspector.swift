// Inspector — le panneau de droite : les mesures de ce qui est sélectionné, à taper au clavier.
import Cocoa

/// Un champ numérique qui appelle une fonction quand on valide (Entrée ou en quittant le champ).
final class NumberField: NSTextField, NSTextFieldDelegate {
    var onCommit: ((Double) -> Void)?
    convenience init(_ value: Double, onCommit: @escaping (Double) -> Void) {
        self.init(frame: .zero)
        self.onCommit = onCommit
        stringValue = NumberField.text(value)
        alignment = .right
        font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        bezelStyle = .roundedBezel
        target = self
        action = #selector(commit)
        delegate = self
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 80).isActive = true
    }
    static func text(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(safeInt(r)) : String(format: "%.1f", r)
    }
    @objc func commit() {
        let s = stringValue.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        if let v = Double(s) { onCommit?(v) }
    }
    func controlTextDidEndEditing(_ obj: Notification) { commit() }
}

/// Bouton qui appelle une fonction.
final class ActionButton: NSButton {
    var handler: (() -> Void)?
    convenience init(_ title: String, symbol: String? = nil, _ handler: @escaping () -> Void) {
        self.init(frame: .zero)
        self.title = title
        self.handler = handler
        bezelStyle = .rounded
        if let s = symbol, let img = NSImage(systemSymbolName: s, accessibilityDescription: title) {
            image = img; imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        }
        target = self
        action = #selector(fire)
    }
    // v1.35 : un bouton-icône a le nom de sa bulle d'aide pour VoiceOver
    override var toolTip: String? { didSet { if title.isEmpty { setAccessibilityLabel(toolTip) } } }
    @objc func fire() { handler?() }
}

/// Menu déroulant qui appelle une fonction avec l'identifiant choisi.
final class ChoicePopup: NSPopUpButton {
    private var ids: [String] = []
    var onPick: ((String) -> Void)?
    /// groups (v1.60) : la famille de chaque choix ; un titre grisé est ajouté avant chaque nouvelle famille (non choisissable).
    convenience init(_ choices: [(id: String, name: String, color: NSColor?)], selected: String, groups: [String]? = nil, onPick: @escaping (String) -> Void) {
        self.init(frame: .zero, pullsDown: false)
        self.onPick = onPick
        autoenablesItems = false
        var list = Array(choices.enumerated())
        if let g = groups, g.count == choices.count {   // familles dans l'ordre de leur 1re apparition
            var order: [String] = []
            for x in g where !order.contains(x) { order.append(x) }
            list.sort { (order.firstIndex(of: g[$0.offset]) ?? 0, $0.offset) < (order.firstIndex(of: g[$1.offset]) ?? 0, $1.offset) }
        }
        var lastGroup: String?
        for (k, c) in list {
            if let g = groups, g.count == choices.count, g[k] != lastGroup {
                lastGroup = g[k]
                // menu.addItem (pas addItem(withTitle:), qui enlève un titre en double : famille « WC » et meuble « WC »)
                let head = NSMenuItem(title: g[k], action: nil, keyEquivalent: "")
                head.attributedTitle = NSAttributedString(string: g[k], attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor])
                head.isEnabled = false
                menu?.addItem(head)
                ids.append(ChoicePopup.header)
            }
            if groups != nil {
                let item = NSMenuItem(title: c.name, action: nil, keyEquivalent: "")
                item.indentationLevel = 1
                menu?.addItem(item)
            } else { addItem(withTitle: c.name) }
            ids.append(c.id)
            if let col = c.color {
                let img = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { r in
                    col.setFill(); NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3).fill()
                    NSColor(white: 0, alpha: 0.2).setStroke(); NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3).stroke()
                    return true
                }
                lastItem?.image = img
            }
        }
        if let i = ids.firstIndex(of: selected) { selectItem(at: i) }
        target = self
        action = #selector(picked)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 150).isActive = true
    }
    static let header = "\u{1}titre"   // id des titres de famille (une lampe « suspension » a l'id "")
    @objc func picked() { if indexOfSelectedItem >= 0, ids[indexOfSelectedItem] != ChoicePopup.header { onPick?(ids[indexOfSelectedItem]) } }
}

/// « Autre couleur… » (v1.32) : le nuancier du Mac ; chaque changement rend « #RRGGBB ».
final class FreeColor: NSObject {
    static let shared = FreeColor()
    private var apply: ((String) -> Void)?
    private var first = true
    func pick(_ start: String?, _ apply: @escaping (String) -> Void) {
        self.apply = apply; first = true
        let p = NSColorPanel.shared
        p.setTarget(self); p.setAction(#selector(changed(_:))); p.isContinuous = false
        if let s = start, let c = Materials.hex("#" + (s.split(separator: "#").last.map(String.init) ?? "")) { p.color = c }
        p.makeKeyAndOrderFront(nil)
    }
    @objc private func changed(_ p: NSColorPanel) {
        guard let c = p.color.usingColorSpace(.sRGB) else { return }
        let hex = String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
        apply?(hex)
    }
    /// L'entrée « Autre couleur… » d'une liste, et son nom si la couleur actuelle en est une.
    static let entry: (id: String, name: String, color: NSColor?) = (id: "*", name: "Autre couleur…", color: nil)
    static func current(_ id: String?) -> (id: String, name: String, color: NSColor?)? {
        guard let id = id, id.hasPrefix("#"), let c = Materials.hex(id) else { return nil }
        return (id: id, name: "Couleur choisie", color: c)
    }
}

/// v1.37 : une ligne de liste façon Réglages / Pages : icône, nom, valeur, chevron. Un clic ouvre la sous-page.
final class NavRow: NSView {
    private let action: () -> Void
    private var hovering = false { didSet { needsDisplay = true } }
    init(_ symbol: String, _ title: String, _ value: String = "", warn: Bool = false, chevron: Bool = true, _ action: @escaping () -> Void) {
        self.action = action
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = Palette.accentText
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 18).isActive = true
        let t = NSTextField(labelWithString: title); t.font = .systemFont(ofSize: 13); t.textColor = Palette.ink
        t.lineBreakMode = .byTruncatingTail
        t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let v = NSTextField(labelWithString: value); v.font = .systemFont(ofSize: 12); v.textColor = warn ? Palette.warnText : Palette.dim
        var views: [NSView] = [icon, t, NSView(), v]
        if chevron {
            let c = NSImageView(image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil) ?? NSImage())
            c.contentTintColor = Palette.dim
            c.symbolConfiguration = .init(pointSize: 10, weight: .semibold)
            views.append(c)
        }
        let h = NSStackView(views: views); h.spacing = 8
        h.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        h.translatesAutoresizingMaskIntoConstraints = false
        addSubview(h)
        NSLayoutConstraint.activate([h.leadingAnchor.constraint(equalTo: leadingAnchor), h.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     h.topAnchor.constraint(equalTo: topAnchor), h.bottomAnchor.constraint(equalTo: bottomAnchor),
                                     heightAnchor.constraint(equalToConstant: 30), widthAnchor.constraint(equalToConstant: 236)])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil))
        setAccessibilityElement(true); setAccessibilityRole(.button)
        setAccessibilityLabel(value.isEmpty ? title : title + ", " + value)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ r: NSRect) {
        if hovering { NSColor.quaternaryLabelColor.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill() }
    }
    override func mouseEntered(with e: NSEvent) { hovering = true }
    override func mouseExited(with e: NSEvent) { hovering = false }
    override func mouseUp(with e: NSEvent) { if bounds.contains(convert(e.locationInWindow, from: nil)) { action() } }
    override func accessibilityPerformPress() -> Bool { action(); return true }
}

final class Inspector: NSView {
    private let editor = Editor.shared
    private let stack = NSStackView()
    /// Sous-page ouverte quand rien n'est choisi (nil = la liste). Revient à la liste quand on change de plan.
    var page: String?
    private var pageKey = ""
    static var wallTab = 0   // onglets du mur : 0 Mesures, 1 Couleur

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = cg(Palette.panel)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 14, bottom: 16, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        reload()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); layer?.backgroundColor = cg(Palette.panel); reload() }

    @objc private func pickWallTab(_ s: NSSegmentedControl) { Inspector.wallTab = max(s.selectedSegment, 0); reload() }

    private func title(_ s: String) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = .systemFont(ofSize: 15, weight: .bold)
        l.textColor = Palette.ink
        return l
    }
    /// Menu d'un circuit : renommer, calibre, supprimer.
    private func circuitMenu(_ id: UUID) {
        guard let c = editor.plan?.circuits.first(where: { $0.id == id }) else { return }
        let m = NSMenu()
        m.addItem(BlockMenuItem("Renommer…") { [weak self] in
            let a = NSAlert(); a.messageText = "Nom du circuit"
            let f = NSTextField(string: c.name); f.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
            a.accessoryView = f; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Annuler")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            let name = f.stringValue.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            self?.editor.edit { p in if let k = p.circuits.firstIndex(where: { $0.id == id }) { p.circuits[k].name = name } }
        })
        m.addItem(.separator())
        for a in [10, 16, 20, 32] {
            let it = BlockMenuItem("\(a) A") { [weak self] in
                self?.editor.edit { p in if let k = p.circuits.firstIndex(where: { $0.id == id }) { p.circuits[k].amps = a } }
            }
            it.state = c.amps == a ? .on : .off
            m.addItem(it)
        }
        m.addItem(.separator())
        m.addItem(BlockMenuItem("Supprimer le circuit") { [weak self] in self?.editor.edit { Electric.remove(id, from: &$0) } })
        m.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
    private func addCircuitMenu() {
        let m = NSMenu()
        for k in ["eclairage", "prises", "specialise"] {
            m.addItem(BlockMenuItem("Circuit " + Electric.kindLabel(k).lowercased()) { [weak self] in
                self?.editor.edit { p in p.circuits.append(Electric.newCircuit(kind: k, in: p)) }
            })
        }
        m.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    // MARK: terrain (v1.26)

    // MARK: matières depuis une photo (v1.28)

    /// Côté du mur choisi dans le panneau (v1.32) : 0 = les deux, 1 = côté de la normale, -1 = l'autre.
    static var wallSide = 0.0
    /// Nom d'un côté du mur, d'après la pièce qui est de ce côté : « Côté chambre », « Côté extérieur »…
    static func wallSideName(_ plan: Plan, _ w: Wall, _ s: Double) -> String {
        let rooms = Rooms.find(in: plan), mid = w.point(at: w.length / 2)
        func roomAt(_ k: Double) -> Room? { rooms.first { Norms.pointIn(mid + w.normal * (k * (w.thickness / 2 + 15)), $0.axis) } }
        func name(_ r: Room) -> String { Norms.usage(of: r, in: plan, roomCount: rooms.count).0.short.lowercased() }
        guard let r = roomAt(s) else { return roomAt(-s) != nil ? "Côté extérieur" : (s > 0 ? "Côté 1" : "Côté 2") }
        let same = roomAt(-s).map { name($0) == name(r) } ?? false
        return "Côté " + name(r) + (same ? (s > 0 ? " 1" : " 2") : "")
    }

    static var photoChoices: [(id: String, name: String, color: NSColor?)] {
        Materials.photos.map { (id: "photo:" + $0.id, name: "Photo : " + $0.name, color: Materials.hex($0.hex)) }
            + [(id: "+", name: "Depuis une photo…", color: nil)]
    }

    /// Choisit une photo (parquet, carrelage, papier peint, pierre…), demande sa taille réelle, l'ajoute au projet.
    private func addPhotoTexture(_ apply: @escaping (String) -> Void) {
        let open = NSOpenPanel()
        open.allowedFileTypes = ["jpg", "jpeg", "png", "heic", "tiff", "webp"]
        open.message = "Choisis la photo d'une matière : parquet, carrelage, papier peint, pierre…"
        if !(editor.plan?.photos.isEmpty ?? true) { open.directoryURL = Store.photosDir }   // les photos de la pièce
        guard open.runModal() == .OK, let url = open.url, let img = NSImage(contentsOf: url) else { return }
        let a = NSAlert()
        a.messageText = "Matière depuis une photo"
        a.informativeText = "Volum garde un carré pris au centre de la photo et le répète sur la surface. Indique la largeur réelle de ce que montre la photo (par exemple 60 cm pour un carreau de 60 cm)."
        let name = NSTextField(string: String(url.deletingPathExtension().lastPathComponent.prefix(40))); name.frame.size.width = 200
        let size = NSTextField(string: "100"); size.alignment = .right; size.frame.size.width = 90
        let g = NSGridView(views: [[NSTextField(labelWithString: "Nom"), name, NSTextField(labelWithString: "")],
                                   [NSTextField(labelWithString: "Largeur réelle"), size, NSTextField(labelWithString: "cm")]])
        g.rowSpacing = 7; g.column(at: 0).xPlacement = .trailing
        g.frame = NSRect(x: 0, y: 0, width: 360, height: 64)
        a.accessoryView = g
        a.addButton(withTitle: "Ajouter"); a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let cm = Double(size.stringValue.replacingOccurrences(of: ",", with: ".")) ?? 100
        let nm = name.stringValue.trimmingCharacters(in: .whitespaces)
        guard let t = Materials.makePhotoTexture(img, name: nm.isEmpty ? "Photo" : nm, size: cm) else {
            let e = NSAlert(); e.messageText = "Je n'arrive pas à lire cette image."; e.runModal(); return
        }
        editor.editProject { $0.textures = ($0.textures ?? []) + [t] }
        apply("photo:" + t.id)
    }

    private func removePhotoTexture(_ id: String) {
        let key = "photo:" + id
        editor.editProject { p in
            for i in p.plans.indices {
                if p.plans[i].floor == key { p.plans[i].floor = "parquet-clair" }
                if p.plans[i].wallColor == key { p.plans[i].wallColor = "blanc" }
                for k in p.plans[i].walls.indices where p.plans[i].walls[k].color == key { p.plans[i].walls[k].color = nil }
            }
            p.textures?.removeAll { $0.id == id }
            if p.textures?.isEmpty == true { p.textures = nil }
        }
    }

    /// Dessin précis (v1.27) : copie parallèle du mur (ou déplacement), à la distance choisie.
    private func offsetWall(_ id: UUID) {
        guard let w = editor.plan?.wall(id) else { return }
        let a = NSAlert()
        a.messageText = "Décaler le mur"
        a.informativeText = "Crée une copie parallèle du mur, à la distance choisie (d'axe en axe). Un nombre négatif la met de l'autre côté."
        let f = NSTextField(string: NumberField.text((w.thickness + 100).rounded())); f.alignment = .right; f.frame.size.width = 90
        let mode = NSPopUpButton(); mode.addItems(withTitles: ["Le garder (copie)", "Le déplacer"])
        let g = NSGridView(views: [[NSTextField(labelWithString: "Distance"), f, NSTextField(labelWithString: "cm")],
                                   [NSTextField(labelWithString: "Le mur d'origine"), mode, NSTextField(labelWithString: "")]])
        g.rowSpacing = 7; g.column(at: 0).xPlacement = .trailing
        g.frame = NSRect(x: 0, y: 0, width: 360, height: 64)
        a.accessoryView = g
        a.addButton(withTitle: "Décaler"); a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let d = Double(f.stringValue.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard d != 0 else { return }
        let move = mode.indexOfSelectedItem == 1
        var newID: UUID?
        editor.edit { p in
            guard let k = p.walls.firstIndex(where: { $0.id == id }) else { return }
            let (na, nb) = Precise.offset(p.walls[k].a, p.walls[k].b, by: d)
            if move { p.walls[k].a = na; p.walls[k].b = nb; return }
            var c = p.walls[k]
            c.id = UUID(); c.a = na; c.b = nb
            p.walls.append(c); newID = c.id
        }
        if let n = newID { editor.selection = .wall(n) }
    }

    private func editParcel() {
        guard let plan = editor.plan else { return }
        let b = Terrains.outerBox(plan) ?? (Pt(x: 0, y: 0), Pt(x: 1000, y: 800))
        let a = NSAlert()
        a.messageText = "Parcelle"
        a.informativeText = "Une parcelle rectangulaire autour de la maison. Le recul est la distance entre la maison et la limite."
        func field(_ v: Double) -> NSTextField { let f = NSTextField(string: NumberField.text(v)); f.alignment = .right; f.frame.size.width = 90; return f }
        let w = field(((b.max.x - b.min.x + 1000) / 100).rounded() * 100), d = field(((b.max.y - b.min.y + 1500) / 100).rounded() * 100)
        let l = field(500), f = field(500), sl = field(plan.terrain?.slope ?? 0)
        let dir = NSPopUpButton(); Terrains.dirs.forEach { dir.addItem(withTitle: $0.1) }
        dir.selectItem(at: Terrains.dirs.firstIndex { $0.0 == (plan.terrain?.slopeDir ?? 180) } ?? 4)
        func L(_ s: String) -> NSTextField { NSTextField(labelWithString: s) }
        let g = NSGridView(views: [[L("Largeur (est-ouest)"), w, L("cm")], [L("Profondeur (nord-sud)"), d, L("cm")], [L("Recul à gauche (ouest)"), l, L("cm")],
                                   [L("Recul devant (sud)"), f, L("cm")], [L("Pente du terrain"), sl, L("%")], [L("Le terrain descend vers"), dir, L("")]])
        g.rowSpacing = 7; g.column(at: 0).xPlacement = .trailing
        g.frame = NSRect(x: 0, y: 0, width: 380, height: 200)
        a.accessoryView = g
        a.addButton(withTitle: "Poser la parcelle"); a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        func n(_ t: NSTextField) -> Double { Double(t.stringValue.replacingOccurrences(of: ",", with: ".")) ?? 0 }
        editor.edit { p in
            var t = Terrains.rect(p, w: max(n(w), 100), d: max(n(d), 100), left: n(l), front: n(f))
            t.slope = max(n(sl), 0); t.slopeDir = Terrains.dirs[max(dir.indexOfSelectedItem, 0)].0; t.ref = "Parcelle"
            p.terrain = t
        }
        NotificationCenter.default.post(name: Notification.Name("VolumFitPlan"), object: nil)
    }

    private func findCadastre() {
        let a = NSAlert()
        a.messageText = "Parcelle du cadastre"
        a.informativeText = "Tape l'adresse du terrain (en France). Volum cherche la parcelle cadastrale qui la contient et la pose autour de la maison ; tu pourras ensuite la décaler et la tourner."
        let f = NSTextField(string: UserDefaults.standard.string(forKey: "VolumAdresse") ?? editor.project.info?.adresse ?? "")
        f.frame = NSRect(x: 0, y: 0, width: 340, height: 24)
        a.accessoryView = f
        a.addButton(withTitle: "Chercher"); a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let address = f.stringValue.trimmingCharacters(in: .whitespaces)
        guard !address.isEmpty else { return }
        UserDefaults.standard.set(address, forKey: "VolumAdresse")
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Terrains.fromCadastre(address)
            DispatchQueue.main.async { [weak self] in
                guard let self = self, let plan = self.editor.plan else { return }
                switch r {
                case let .success((found, label)):
                    let c = Terrains.center(plan), old = plan.terrain
                    var t = found
                    t.x = c.x; t.y = c.y; t.slope = old?.slope ?? 0; t.slopeDir = old?.slopeDir ?? 0
                    self.editor.edit { $0.terrain = t }
                    NotificationCenter.default.post(name: Notification.Name("VolumFitPlan"), object: nil)
                    let area = t.area.map { " · \(NumberField.text($0)) m²" } ?? ""
                    MarcUpdater.showAlert("Parcelle trouvée", "\(t.ref ?? "Parcelle")\(area) (\(label)). Elle est posée au milieu de la maison : règle « Parcelle → est », « → sud » et « Rotation » dans le panneau pour placer la maison au bon endroit.")
                case let .failure(e):
                    MarcUpdater.showAlert("Cadastre", "Je n'ai pas trouvé la parcelle : \(e.localizedDescription). Vérifie l'adresse, ou dessine la parcelle à la main.")
                }
            }
        }
    }

    /// Cotes estimées par l'IA (v1.40) : sélectionne le prochain mur à vérifier (après `after`), onglet Mesures.
    private func nextEstimated(after: UUID?) {
        let ws = (editor.plan?.walls ?? []).filter { $0.estimated == true }
        guard !ws.isEmpty else { reload(); return }
        let k = after.flatMap { a in ws.firstIndex { $0.id == a } } ?? -1
        Inspector.wallTab = 0
        editor.selection = .wall(ws[(k + 1) % ws.count].id)
        reload()
    }

    private func note(_ s: String) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = .systemFont(ofSize: 11)
        l.textColor = Palette.dim
        l.preferredMaxLayoutWidth = 220
        return l
    }
    private func row(_ label: String, _ value: Double, unit: String = "cm", _ commit: @escaping (Double) -> Void) -> NSView {
        let l = NSTextField(labelWithString: label)
        l.textColor = Palette.text
        l.font = .systemFont(ofSize: 12)
        l.translatesAutoresizingMaskIntoConstraints = false
        l.widthAnchor.constraint(equalToConstant: 112).isActive = true
        let f = NumberField(value, onCommit: commit)
        let u = NSTextField(labelWithString: unit)
        u.textColor = Palette.dim
        u.font = .systemFont(ofSize: 11)
        let h = NSStackView(views: [l, f, u])
        h.spacing = 6
        return h
    }
    private func popupRow(_ label: String, _ popup: NSPopUpButton) -> NSView {
        let l = NSTextField(labelWithString: label)
        l.textColor = Palette.text
        l.font = .systemFont(ofSize: 12)
        l.translatesAutoresizingMaskIntoConstraints = false
        l.widthAnchor.constraint(equalToConstant: 64).isActive = true
        let h = NSStackView(views: [l, popup]); h.spacing = 6
        return h
    }
    private func subtitle(_ s: String) -> NSTextField {
        let t = NSTextField(labelWithString: s)
        t.font = .systemFont(ofSize: 12, weight: .semibold); t.textColor = Palette.ink
        return t
    }
    private func m2(_ v: Double) -> String { String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") }

    private func separator() -> NSView {
        let b = NSBox(); b.boxType = .separator
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 220).isActive = true
        return b
    }

    func reload() {
        defer { DispatchQueue.main.async { [weak self] in self?.labelIconButtons() } }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let plan = editor.plan else {
            stack.addArrangedSubview(title("Bienvenue"))
            stack.addArrangedSubview(note("Choisis un type de plan au milieu pour commencer."))
            return
        }
        if editor.tool == .wall || editor.tool == .room {
            stack.addArrangedSubview(title(editor.tool == .wall ? "Crayon" : "Pièce (forme libre)"))
            let styles = Editor.penStyles.enumerated().map { (id: "\($0.offset)", name: $0.element.name, color: Optional<NSColor>.none) }
            stack.addArrangedSubview(popupRow("Trait", ChoicePopup(styles, selected: "\(editor.penStyle)") { v in
                self.editor.penStyle = Int(v) ?? 1
            }))
            stack.addArrangedSubview(row("Épaisseur", editor.penThickness) { v in guard v > 0.5 else { return }; self.editor.penThickness = v })
            stack.addArrangedSubview(row("Hauteur", editor.effectivePenHeight) { v in guard v > 1 else { return }; self.editor.penHeight = v })
            stack.addArrangedSubview(separator())
            stack.addArrangedSubview(note(editor.tool == .wall ? """
            Clique le point de départ, puis chaque point suivant : chaque trait devient un mur.
            Tape une longueur (ex. 350) puis Entrée pour un trait exact dans la direction de la souris.
            Le trait s'aimante aux axes et aux coins (pointillés jaunes). Maj = bien droit.
            Reviens au point de départ pour fermer : ça fait une pièce.
            Entrée ou Échap pour arrêter.
            """ : """
            Clique chaque coin de la pièce (ou tape une longueur puis Entrée).
            Reclique sur le premier point, ou Entrée, pour fermer la pièce.
            """))
            return
        }
        switch editor.selection {
        case .wall(let id)?:
            guard let w = plan.wall(id) else { break }
            stack.addArrangedSubview(title("Mur"))
            // v1.37 : deux onglets, comme dans Pages : Mesures / Couleur
            let tabs = NSSegmentedControl(labels: ["Mesures", "Couleur"], trackingMode: .selectOne, target: self, action: #selector(pickWallTab(_:)))
            tabs.selectedSegment = Inspector.wallTab
            tabs.translatesAutoresizingMaskIntoConstraints = false
            tabs.widthAnchor.constraint(equalToConstant: 220).isActive = true
            stack.addArrangedSubview(tabs)
            if Inspector.wallTab == 0 {
            if w.estimated == true {
                // v1.40 : longueur estimée par l'IA (photos, vidéo) : on la confirme ou on tape la vraie mesure
                let left = plan.walls.filter { $0.estimated == true && $0.id != id }.count
                let head = NSTextField(labelWithString: "≈ Longueur estimée, à vérifier")
                head.font = .systemFont(ofSize: 12, weight: .semibold); head.textColor = Palette.warnText
                stack.addArrangedSubview(head)
                stack.addArrangedSubview(note("L'IA l'a estimée sur les photos ou la vidéo. Mesure ce mur au mètre : si c'est juste, confirme ; sinon tape la vraie longueur juste en dessous."))
                let ok = ActionButton("C'est juste", symbol: "checkmark") { [weak self] in
                    self?.editor.edit { p in if let k = p.walls.firstIndex(where: { $0.id == id }) { p.walls[k].estimated = nil } }
                    if left > 0 { self?.nextEstimated(after: id) }
                }
                var views: [NSView] = [ok]
                if left > 0 { views.append(ActionButton("Suivante (\(left))", symbol: "chevron.right") { [weak self] in self?.nextEstimated(after: id) }) }
                let r = NSStackView(views: views); r.spacing = 8
                stack.addArrangedSubview(r)
            }
            stack.addArrangedSubview(row("Longueur", w.length) { v in self.editor.setWallLength(id, v) })
            stack.addArrangedSubview(row("Hauteur", w.height) { v in
                guard v > 1 else { return }
                self.editor.edit { p in if let k = p.walls.firstIndex(where: { $0.id == id }) { p.walls[k].height = v } }
            })
            stack.addArrangedSubview(row("Épaisseur", w.thickness) { v in
                guard v > 0.5 else { return }
                self.editor.edit { p in if let k = p.walls.firstIndex(where: { $0.id == id }) { p.walls[k].thickness = v; p.walls[k].layers = nil; p.walls[k].composition = nil } }
            })
            // composition du mur (v1.23)
            let known = Structure.compositions.contains { $0.id == w.composition }
            var comps: [(id: String, name: String, color: NSColor?)] = [("", "Mur simple", nil)]
            comps += Structure.compositions.map { (id: $0.id, name: $0.name, color: Optional(Structure.color($0.layers[$0.layers.count / 2]))) }
            if w.layers?.isEmpty == false && !known { comps.append(("?", "Couches importées", nil)) }
            stack.addArrangedSubview(popupRow("Couches", ChoicePopup(comps, selected: w.layers?.isEmpty == false ? (known ? w.composition! : "?") : "") { c in
                guard c != "?" else { return }
                self.editor.edit { p in if let k = p.walls.firstIndex(where: { $0.id == id }) { Structure.setComposition(&p.walls[k], c) } }
            }))
            if let layers = w.layers, !layers.isEmpty {
                for l in layers {
                    let sw = NSView(); sw.wantsLayer = true; sw.layer?.backgroundColor = Structure.color(l).cgColor
                    sw.layer?.cornerRadius = 3; sw.layer?.borderWidth = 1; sw.layer?.borderColor = NSColor(white: 0, alpha: 0.2).cgColor
                    sw.translatesAutoresizingMaskIntoConstraints = false
                    sw.widthAnchor.constraint(equalToConstant: 12).isActive = true; sw.heightAnchor.constraint(equalToConstant: 12).isActive = true
                    let name = NSTextField(labelWithString: l.name); name.font = .systemFont(ofSize: 11); name.textColor = Palette.text
                    let th = NSTextField(labelWithString: NumberField.text(l.thickness) + " cm"); th.font = .systemFont(ofSize: 11, weight: .semibold); th.textColor = Palette.ink
                    let line = NSStackView(views: [sw, name, th]); line.spacing = 6
                    stack.addArrangedSubview(line)
                }
                stack.addArrangedSubview(ActionButton("Retourner les couches", symbol: "arrow.left.arrow.right") {
                    self.editor.edit { p in if let k = p.walls.firstIndex(where: { $0.id == id }) { p.walls[k].layers?.reverse() } }
                })
            }
            stack.addArrangedSubview(ActionButton("Décaler…", symbol: "arrow.up.and.down.and.arrow.left.and.right") { self.offsetWall(id) })
            let deg = atan2(-(w.b.y - w.a.y), w.b.x - w.a.x) * 180 / .pi
            stack.addArrangedSubview(row("Angle", (deg + 360).truncatingRemainder(dividingBy: 360), unit: "°") { v in
                self.editor.edit { p in
                    guard let k = p.walls.firstIndex(where: { $0.id == id }) else { return }
                    let r = v * .pi / 180, L = p.walls[k].length
                    p.walls[k].b = p.walls[k].a + Pt(x: cos(r) * L, y: -sin(r) * L)
                }
            })
            }
            // couleur : les deux côtés, ou un seul (ex. faïence côté salle de bain, peinture côté chambre) (v1.32)
            if Inspector.wallTab == 1 {
            let sideNames = [(0.0, "Les deux côtés"), (1.0, Inspector.wallSideName(plan, w, 1)), (-1.0, Inspector.wallSideName(plan, w, -1))]
            stack.addArrangedSubview(popupRow("Côté", ChoicePopup(sideNames.map { (id: "\($0.0)", name: $0.1, color: NSColor?.none) }, selected: "\(Inspector.wallSide)") { v in
                Inspector.wallSide = Double(v) ?? 0; self.editor.notify()
            }))
            let side = Inspector.wallSide
            let cur = side == 0 ? w.color : (side > 0 ? w.colorA : w.colorB)
            func paint(_ c: String?) {
                self.editor.edit { p in
                    guard let k = p.walls.firstIndex(where: { $0.id == id }) else { return }
                    if side == 0 { p.walls[k].color = c; p.walls[k].colorA = nil; p.walls[k].colorB = nil }
                    else if side > 0 { p.walls[k].colorA = c } else { p.walls[k].colorB = c }
                }
            }
            let wallChoices = [(id: "", name: side == 0 ? "Comme les autres" : "Comme le mur", color: Optional<NSColor>.none)] + Materials.walls.map { (id: $0.id, name: $0.name, color: Optional($0.color)) }
                + (FreeColor.current(cur).map { [$0] } ?? []) + [FreeColor.entry] + Inspector.photoChoices
            stack.addArrangedSubview(popupRow("Couleur", ChoicePopup(wallChoices, selected: cur ?? "") { c in
                if c == "+" { self.addPhotoTexture { pid in paint(pid) }; self.reload(); return }
                if c == "*" { FreeColor.shared.pick(cur) { hex in paint(hex) }; return }
                paint(c.isEmpty ? nil : c)
            }))
            stack.addArrangedSubview(note("Une partie du mur seulement : double-clic sur le mur pour y mettre un coin (ou clic droit → Ajouter un coin), puis colore chaque morceau."))
            }
            stack.addArrangedSubview(ActionButton("Hauteur pour tous les murs", symbol: "arrow.up.and.down") {
                self.editor.edit { p in for k in p.walls.indices { p.walls[k].height = w.height } }
            })
            stack.addArrangedSubview(separator())
            stack.addArrangedSubview(ActionButton("Supprimer le mur", symbol: "trash") { self.editor.deleteSelection() })
            stack.addArrangedSubview(note("Tire un bout du mur pour l'allonger, ou le milieu pour le déplacer. Les murs accrochés suivent."))

        case .item(let id)?:
            guard let it = plan.items.first(where: { $0.id == id }) else { break }
            let heading: String
            switch it.kind {
            case .lamp: heading = Lights.name(it)
            case .door: heading = Doors.label(it)
            case .window: heading = Windows.label(it)
            case .outlet, .lightSwitch: heading = Fittings.name(it)
            }
            stack.addArrangedSubview(title(heading))
            func apply(_ change: (inout Item) -> Void) {
                self.editor.edit { p in
                    guard let k = p.items.firstIndex(where: { $0.id == id }) else { return }
                    var x = p.items[k]; change(&x)
                    if let w = p.wall(x.wallID) {
                        let half = x.kind.isOpening ? x.width / 2 : 0
                        x.t = min(max(x.t, half), max(w.length - half, half))
                    }
                    p.items[k] = x
                }
            }
            switch it.kind {
            case .door, .window:
                // type de porte, sens d'ouverture et de coulissement (v1.50)
                if it.kind == .door {
                    stack.addArrangedSubview(popupRow("Type", ChoicePopup(Doors.types.map { (id: $0.id, name: $0.name, color: NSColor?.none) }, selected: Doors.type(it).id, groups: Doors.types.map { Doors.family($0.id) }) { v in
                        apply { x in Doors.setType(&x, v) }
                    }))
                }
                if it.kind == .window {   // type de fenêtre (v1.59)
                    stack.addArrangedSubview(popupRow("Type", ChoicePopup(Windows.types.map { (id: $0.id, name: $0.name, color: NSColor?.none) }, selected: Windows.type(it).id, groups: Windows.types.map { Windows.family($0.id) }) { v in
                        apply { x in Windows.setType(&x, v) }
                    }))
                }
                stack.addArrangedSubview(row("Largeur", it.width) { v in guard v > 5 else { return }; apply { $0.width = v } })
                stack.addArrangedSubview(row("Hauteur", it.height) { v in guard v > 5 else { return }; apply { $0.height = v } })
                if it.kind == .door, let w = plan.wall(it.wallID) {
                    let t = Doors.type(it)
                    if t.leaf {
                        stack.addArrangedSubview(row("Vantail principal", Doors.mainLeaf(it).rounded()) { v in
                            apply { x in x.leaf = min(max(v, 20), x.width - 20); if abs(x.leaf! - x.width / 2) < 0.5 { x.leaf = nil } }
                        })
                        stack.addArrangedSubview(note("Autre vantail : \(NumberField.text((it.width - Doors.mainLeaf(it)).rounded())) cm."))
                    }
                    let sideName: (Double) -> String = { Inspector.wallSideName(plan, w, $0).replacingOccurrences(of: "Côté", with: "côté") }
                    if Doors.hasSide(it) {
                        let lab = t.slide ? "Rail" : t.garage ? "Se range" : t.fold ? "Se replie" : "S'ouvre vers"
                        stack.addArrangedSubview(popupRow(lab, ChoicePopup([1.0, -1.0].map { (id: $0 > 0 ? "1" : "-1", name: sideName($0), color: NSColor?.none) }, selected: Doors.side(it) > 0 ? "1" : "-1") { v in
                            apply { $0.side = v == "-1" ? -1 : 1 }
                        }))
                    }
                    if Doors.hasHand(it) {
                        let opts: [(String, String)] = t.slide || t.pocket ? [("gauche", "Vers la gauche"), ("droite", "Vers la droite")]
                            : t.leaf ? [("gauche", "Grand vantail à gauche"), ("droite", "Grand vantail à droite")]
                            : t.fold || t.both ? [("gauche", "À gauche"), ("droite", "À droite")]
                            : [("gauche", "Poussant gauche"), ("droite", "Poussant droite")]
                        let lab = t.slide || t.pocket ? "Coulisse" : t.fold ? "Se replie" : t.both ? "Gonds" : "Sens"
                        stack.addArrangedSubview(popupRow(lab, ChoicePopup(opts.map { (id: $0.0, name: $0.1, color: NSColor?.none) }, selected: Doors.handOf(w, it)) { v in
                            apply { x in Doors.setHand(w, &x, v) }
                        }))
                        stack.addArrangedSubview(note(t.slide ? "Vu depuis le côté du rail (\(sideName(Doors.side(it))))."
                            : t.pocket ? "Vu depuis le \(sideName(Doors.side(it)))."
                            : t.fold ? "Vu depuis l'autre côté." : "Vu depuis le côté où l'on pousse la porte."))
                    }
                }
                if it.kind == .window {
                    stack.addArrangedSubview(row("Hauteur du sol", it.elevation) { v in apply { $0.elevation = max(v, 0) } })
                    // côté d'ouverture et gonds (v1.59)
                    if let w = plan.wall(it.wallID) {
                        if Windows.hasSide(it) {
                            let sideName: (Double) -> String = { Inspector.wallSideName(plan, w, $0).replacingOccurrences(of: "Côté", with: "côté") }
                            stack.addArrangedSubview(popupRow("S'ouvre vers", ChoicePopup([1.0, -1.0].map { (id: $0 > 0 ? "1" : "-1", name: sideName($0), color: NSColor?.none) }, selected: Windows.side(it) > 0 ? "1" : "-1") { v in
                                apply { $0.side = v == "-1" ? -1 : 1 }
                            }))
                        }
                        if Windows.hasHand(it) {
                            stack.addArrangedSubview(popupRow("Gonds", ChoicePopup([("gauche", "À gauche"), ("droite", "À droite")].map { (id: $0.0, name: $0.1, color: NSColor?.none) }, selected: Doors.handOf(w, it)) { v in
                                apply { x in Doors.setHand(w, &x, v) }
                            }))
                            stack.addArrangedSubview(note("Vu depuis le côté où elle s'ouvre."))
                        }
                    }
                }
            case .outlet, .lightSwitch:
                // type de prise / d'interrupteur = son symbole électrique (v1.59) : il change aussi l'aspect en 3D
                let syms = ElecSymbols.all.filter { $0.itemKind == it.kind && $0.id != "telerupteur" }
                let kinds: [(id: String, name: String, color: NSColor?)] = syms.map { ($0.id, $0.name, nil) }
                stack.addArrangedSubview(popupRow("Type", ChoicePopup(kinds, selected: ElecSymbols.of(it)?.id ?? "", groups: syms.map(\.group)) { v in apply { $0.symbol = v } }))
                stack.addArrangedSubview(row("Hauteur du sol", it.elevation) { v in apply { $0.elevation = max(v, 0) } })
                // finition en 3D (v1.32) : blanc, alu, laiton, noir…
                let fin = Finishes.all.map { (id: $0.id, name: $0.name, color: $0.id.isEmpty ? Optional(NSColor(white: 0.97, alpha: 1)) : Materials.hex($0.id)) }
                    + (it.color.flatMap { c in Finishes.all.contains { $0.id == c } ? nil : FreeColor.current(c) }.map { [$0] } ?? []) + [FreeColor.entry]
                stack.addArrangedSubview(popupRow("Finition", ChoicePopup(fin, selected: it.color ?? "") { c in
                    if c == "*" { FreeColor.shared.pick(it.color) { hex in apply { $0.color = hex } }; return }
                    apply { $0.color = c.isEmpty ? nil : c }
                }))
                stack.addArrangedSubview(ActionButton("La même pour toutes les prises et interrupteurs", symbol: "square.on.square") {
                    self.editor.edit { p in for k in p.items.indices where p.items[k].kind == .outlet || p.items[k].kind == .lightSwitch { p.items[k].color = it.color } }
                })
            case .lamp:
                // type de lampe et ampoule (v1.59, voir Lights)
                let t = Lights.type(it), ceiling = self.editor.plan?.wallHeight ?? 250
                stack.addArrangedSubview(note(t.place == .wall ? "Pose-la près d'un mur : elle s'y accroche." : t.place == .floor ? "Posée au sol : fais-la glisser où tu veux." : t.linear ? "Fais-la glisser ; règle sa longueur et son sens." : "Fais-la glisser au plafond."))
                stack.addArrangedSubview(popupRow("Type", ChoicePopup(Lights.types.map { (id: $0.id, name: $0.name, color: NSColor?.none) }, selected: t.id, groups: Lights.types.map { Lights.family($0.id) }) { v in
                    apply { Lights.setType(&$0, v, top: ceiling) }
                }))
                stack.addArrangedSubview(row("Hauteur du sol", it.elevation) { v in apply { $0.elevation = max(v, 20) } })
                if t.linear {
                    stack.addArrangedSubview(row("Longueur", it.width) { v in guard v >= 10 else { return }; apply { $0.width = v } })
                    let a = (Int((it.angle ?? 0).rounded()) % 180 + 180) % 180
                    let dirs: [(id: String, name: String, color: NSColor?)] = [("0", "Horizontal ↔", nil), ("90", "Vertical ↕", nil), ("45", "En biais ⤢", nil), ("135", "En biais ⤡", nil)]
                    stack.addArrangedSubview(popupRow("Sens", ChoicePopup(dirs, selected: String(a)) { v in
                        apply { $0.angle = (Double(v) ?? 0) == 0 ? nil : Double(v) }
                    }))
                } else {
                    let lab = ["spot", "spot-saillie", "hublot", "plafonnier", "boule", "lustre", "lampadaire", "borne"].contains(t.id) ? "Diamètre" : "Largeur"
                    stack.addArrangedSubview(row(lab, it.width) { v in guard v >= 3 else { return }; apply { $0.width = v } })
                }
                stack.addArrangedSubview(subtitle("Ampoule"))
                let cur = Lights.socket(it)
                let socks = (Lights.sockets.contains(cur) ? Lights.sockets : Lights.sockets + [cur]).map { (id: $0, name: $0, color: NSColor?.none) }
                stack.addArrangedSubview(popupRow("Culot", ChoicePopup(socks, selected: cur) { v in apply { $0.socket = v == t.socket ? nil : v } }))
                stack.addArrangedSubview(row("Puissance (LED)", Lights.watts(it), unit: "W") { v in
                    let w = min(max(v, 1), 200)
                    apply { $0.watts = w == t.watts ? nil : w }
                })
                stack.addArrangedSubview(popupRow("Teinte", ChoicePopup(Lights.tints.map { (id: String($0.k), name: $0.name, color: NSColor?.none) }, selected: String(Lights.kelvin(it))) { v in
                    let k = Int(v) ?? 2700
                    apply { $0.kelvin = k == 2700 ? nil : k }
                }))
                stack.addArrangedSubview(note("Environ \(Lights.lumens(it)) lumens. La teinte et la puissance se voient en 3D quand la lampe est allumée."))
                stack.addArrangedSubview(ActionButton("La même ampoule pour toutes les lampes de ce type", symbol: "square.on.square") {
                    self.editor.edit { p in
                        for k in p.items.indices where p.items[k].kind == .lamp && (p.items[k].style ?? "") == (it.style ?? "") {
                            p.items[k].socket = it.socket; p.items[k].watts = it.watts; p.items[k].kelvin = it.kelvin
                        }
                    }
                })
            }
            if it.kind == .outlet || it.kind == .lamp || it.kind == .lightSwitch {
                stack.addArrangedSubview(separator())
                stack.addArrangedSubview(subtitle("Plan électrique"))
                // symbole normalisé (v1.30)
                let syms: [(id: String, name: String, color: NSColor?)] = ElecSymbols.all.filter { $0.itemKind == it.kind }.map { ($0.id, $0.name, nil) }
                if it.kind == .lamp {
                stack.addArrangedSubview(popupRow("Symbole", ChoicePopup(syms, selected: ElecSymbols.of(it)?.id ?? "") { v in
                    let ceiling = self.editor.plan?.wallHeight ?? 250
                    apply { x in
                        if x.kind == .lamp {
                            // un symbole d'un autre type de lampe change le type (v1.59) ; sinon le symbole est gardé (ex. point d'attente DCL)
                            if let t = Lights.typeFor(symbol: v), Lights.type(x).sym != v { Lights.setType(&x, t.id, top: ceiling, remember: false) }
                            x.symbol = Lights.type(x).sym == v ? nil : v
                        } else { x.symbol = v }
                    }
                }))
                }
                stack.addArrangedSubview(ActionButton("Repère : " + ((it.label ?? "").isEmpty ? "aucun" : it.label!) + "…") {
                    let a = NSAlert(); a.messageText = "Repère sur le schéma électrique"
                    a.informativeText = "Écrit à côté du symbole (ex. « Chambre », « Plan de travail »)."
                    let f = NSTextField(string: it.label ?? ""); f.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
                    a.accessoryView = f; a.addButton(withTitle: "OK"); a.addButton(withTitle: "Annuler")
                    guard a.runModal() == .alertFirstButtonReturn else { return }
                    let t = f.stringValue.trimmingCharacters(in: .whitespaces)
                    apply { $0.label = t.isEmpty ? nil : t }
                })
                var choices: [(id: String, name: String, color: NSColor?)] = [("", "Aucun circuit", nil)]
                choices += plan.circuits.map { ($0.id.uuidString, "\($0.name) · \($0.amps) A", Materials.hex($0.color)) }
                choices.append(("+", "Nouveau circuit…", nil))
                stack.addArrangedSubview(popupRow("Circuit", ChoicePopup(choices, selected: it.circuit?.uuidString ?? "") { v in
                    if v == "+" {
                        let kind = it.kind == .outlet ? "prises" : "eclairage"
                        self.editor.edit { p in
                            let c = Electric.newCircuit(kind: kind, in: p)
                            p.circuits.append(c)
                            if let k = p.items.firstIndex(where: { $0.id == id }) { p.items[k].circuit = c.id }
                        }
                    } else { apply { $0.circuit = UUID(uuidString: v) } }
                }))
                if it.kind == .lightSwitch {
                    let lamps = plan.items.filter { $0.kind == .lamp }
                    if !lamps.isEmpty {
                        let linking = editor.linking == id
                        stack.addArrangedSubview(ActionButton(linking ? "Terminer" : "Relier à des lampes sur le plan…", symbol: "link") { [weak self] in
                            guard let self = self else { return }
                            self.editor.linking = linking ? nil : id
                            self.reload()
                        })
                        if linking { stack.addArrangedSubview(note("Clique sur le plan les lampes que cet interrupteur allume (re-clique pour enlever). Échap pour finir.")) }
                    }
                    if lamps.isEmpty {
                        stack.addArrangedSubview(note("Pose une lampe ou un spot : tu pourras dire ici quelles lampes cet interrupteur allume."))
                    } else {
                        stack.addArrangedSubview(note("Allume :"))
                        var count: [String: Int] = [:]
                        for l in lamps {
                            let kind = Lights.shortName(l)
                            count[kind, default: 0] += 1
                            let name = "\(kind) \(count[kind] ?? 1)"
                            let on = (it.controls ?? []).contains(l.id)
                            let cb = ActionButton(name) {
                                apply { x in
                                    var c = x.controls ?? []
                                    if let k = c.firstIndex(of: l.id) { c.remove(at: k) } else { c.append(l.id) }
                                    x.controls = c
                                }
                            }
                            cb.setButtonType(.switch)
                            cb.state = on ? .on : .off
                            stack.addArrangedSubview(cb)
                        }
                    }
                }
            }
            if let w = plan.wall(it.wallID) {
                let start = it.t - (it.kind.isOpening ? it.width / 2 : 0)
                stack.addArrangedSubview(row(it.kind.isOpening ? "Depuis le début du mur" : "Position sur le mur", start) { v in
                    apply { $0.t = v + ($0.kind.isOpening ? $0.width / 2 : 0) }
                })
                stack.addArrangedSubview(note("Mur de \(NumberField.text(w.length)) cm."))
                if it.kind != .door {
                    stack.addArrangedSubview(ActionButton("Changer de côté", symbol: "arrow.left.arrow.right") {
                        self.editor.edit { p in if let k = p.items.firstIndex(where: { $0.id == id }) { p.items[k].side *= -1 } }
                    })
                }
            } else {
                stack.addArrangedSubview(row("Position X", it.pos.x) { v in apply { $0.pos.x = v } })
                stack.addArrangedSubview(row("Position Y", it.pos.y) { v in apply { $0.pos.y = v } })
            }
            stack.addArrangedSubview(separator())
            stack.addArrangedSubview(ActionButton("Supprimer", symbol: "trash") { self.editor.deleteSelection() })

        case .furniture(let id)?:
            guard let f = plan.furniture.first(where: { $0.id == id }) else { break }
            stack.addArrangedSubview(title(f.name))
            func apply(_ change: (inout Furniture) -> Void) {
                self.editor.edit { p in if let k = p.furniture.firstIndex(where: { $0.id == id }) { change(&p.furniture[k]) } }
            }
            // type de meuble (v1.59) : un autre modèle de la même catégorie, à la même place
            let vars = Catalog.variants(f.model)
            if vars.count > 1 {
                stack.addArrangedSubview(popupRow("Type", ChoicePopup(vars.map { (id: $0.id, name: $0.name, color: NSColor?.none) }, selected: f.model, groups: vars.map { $0.family.isEmpty ? "Autres" : $0.family }) { v in
                    apply { Catalog.setModel(&$0, v) }
                }))
            }
            stack.addArrangedSubview(row("Largeur", f.width) { v in guard v > 1 else { return }; apply { $0.width = v } })
            stack.addArrangedSubview(row("Profondeur", f.depth) { v in guard v > 1 else { return }; apply { $0.depth = v } })
            stack.addArrangedSubview(row("Hauteur", f.height) { v in guard v > 0 else { return }; apply { $0.height = v } })
            stack.addArrangedSubview(row("Hauteur du bas", Structure.base(of: f, in: plan)) { v in apply { $0.elevation = max(v, 0) } })
            stack.addArrangedSubview(row("Rotation", f.rotation, unit: "°") { v in apply { $0.rotation = v.truncatingRemainder(dividingBy: 360) } })
            let colorChoices = Materials.colors.map { (id: $0.id, name: $0.name, color: Optional($0.color)) }
            stack.addArrangedSubview(popupRow("Couleur", ChoicePopup(colorChoices + (FreeColor.current(f.color).map { [$0] } ?? []) + [FreeColor.entry], selected: f.color) { c in
                if c == "*" { FreeColor.shared.pick(f.color) { hex in apply { $0.color = hex } }; return }
                apply { $0.color = c }
            }))
            let buttons = NSStackView(views: [
                ActionButton("Tourner", symbol: "rotate.right") { self.editor.rotateSelection() },
                ActionButton("Dupliquer", symbol: "plus.square.on.square") { self.editor.duplicateSelection() },
            ])
            stack.addArrangedSubview(buttons)
            stack.addArrangedSubview(separator())
            stack.addArrangedSubview(ActionButton("Supprimer", symbol: "trash") { self.editor.deleteSelection() })
            stack.addArrangedSubview(note("Glisse le meuble pour le déplacer. R pour le tourner de 90°, ⌘D pour le dupliquer."))

        case nil:
            let key = plan.id.uuidString
            if key != pageKey { page = nil; pageKey = key }
            if page == nil {
                // v1.37 : la page d'accueil du panneau : un résumé, puis une liste courte de sous-pages
                let roomsM = Rooms.find(in: plan)
                let area = roomsM.reduce(0) { $0 + $1.area }
                stack.addArrangedSubview(title(plan.name))
                stack.addArrangedSubview(note(plan.type.label + (roomsM.isEmpty ? "" : " · \(m2(area)) m²") + " · \(plan.walls.count) murs · \(plan.furniture.count) meubles"))
                let iss = Norms.check(plan).filter { $0.level > 0 }.count
                let nc = plan.circuits.count, ng = Precise.guides(plan).count
                let roofTxt = ["plat": "toit plat", "deux-pans": "2 pans", "quatre-pans": "4 pans"][plan.roof ?? ""] ?? ""
                let lvl = [plan.level.map { Building.levelName($0) } ?? "", roofTxt].filter { !$0.isEmpty }.joined(separator: " · ")
                let open: (String) -> () -> Void = { k in { [weak self] in self?.page = k; self?.reload() } }
                // cotes estimées par l'IA (v1.40) : une ligne en ambre tant qu'il en reste à vérifier
                let nEst = plan.walls.filter { $0.estimated == true }.count
                if nEst > 0 {
                    let l = NSStackView(views: [NavRow("ruler", "Cotes à vérifier", "\(nEst)", warn: true) { [weak self] in self?.nextEstimated(after: nil) }])
                    l.orientation = .vertical; l.spacing = 0
                    stack.addArrangedSubview(l)
                }
                var rows: [NSView] = [
                    NavRow("square.split.bottomrightquarter", "Pièces et surfaces", roomsM.isEmpty ? "" : "\(roomsM.count)", open("pieces")),
                    NavRow("paintpalette", "Murs et sols", "", open("matieres")),
                    NavRow("checkmark.shield", "Norme électrique", iss > 0 ? "\(iss) alerte\(iss > 1 ? "s" : "")" : (plan.walls.isEmpty ? "" : "OK"), warn: iss > 0, open("norme")),
                    NavRow("bolt", "Plan électrique", nc > 0 ? "\(nc) circuit\(nc > 1 ? "s" : "")" : "", open("elec")),
                    NavRow("square.stack.3d.up", "Étages et toit", lvl, open("etages")),
                    NavRow("mountain.2", "Terrain et parcelle", plan.terrain != nil ? "oui" : "", open("terrain")),
                    NavRow("square.on.square", "Versions", plan.versions.isEmpty ? "" : "\(plan.versions.count + 1)", open("version")),
                ]
                if ng > 0 { rows.append(NavRow("line.diagonal", "Lignes de construction", "\(ng)", open("guides"))) }
                rows.append(NavRow("questionmark.circle", "Aide et raccourcis", "", open("aide")))
                let list = NSStackView(views: rows); list.orientation = .vertical; list.spacing = 0
                stack.addArrangedSubview(list)
                stack.addArrangedSubview(separator())
                let acts = NSStackView(views: [
                    NavRow("building.2", "Façades et coupe…", chevron: false) { NSApp.sendAction(#selector(AppDelegate.showElevations), to: nil, from: nil) },
                    NavRow("ruler", "Métrés…", chevron: false) { NSApp.sendAction(#selector(AppDelegate.showQuantities), to: nil, from: nil) },
                    NavRow("bolt.horizontal", "Schéma électrique…", chevron: false) { SchemaWindow.show() },
                    NavRow("square.dashed", "Redresser les angles (90°)", chevron: false) { NSApp.sendAction(#selector(AppDelegate.straightenMenu), to: nil, from: nil) },
                ]); acts.orientation = .vertical; acts.spacing = 0
                stack.addArrangedSubview(acts)
                stack.addArrangedSubview(note("Clique sur un mur, une porte, une prise ou un meuble pour régler ses mesures."))
                return
            }
            let titles = ["pieces": "Pièces et surfaces", "matieres": "Murs et sols", "norme": "Norme NF C 15-100", "elec": "Plan électrique", "etages": "Étages et toit",
                          "terrain": "Terrain et parcelle", "version": "Versions", "guides": "Lignes de construction", "aide": "Aide et raccourcis"]
            let back = ActionButton(plan.name, symbol: "chevron.left") { [weak self] in self?.page = nil; self?.reload() }
            back.isBordered = false; back.contentTintColor = Palette.accentText
            back.setAccessibilityLabel("Retour à " + plan.name)
            stack.addArrangedSubview(back)
            stack.addArrangedSubview(title(titles[page ?? ""] ?? ""))
            let pg = page ?? ""

            // versions du plan (avant / après travaux)
            if pg == "version" {
            if plan.versions.isEmpty {
                stack.addArrangedSubview(note("Garde le plan actuel (ex. avant travaux) et dessine une autre version à côté."))
            } else {
                var choices: [(id: String, name: String, color: NSColor?)] = [("", plan.versionName ?? "Version 1", nil)]
                choices += plan.versions.map { ($0.id.uuidString, $0.name, nil) }
                stack.addArrangedSubview(popupRow("Affichée", ChoicePopup(choices, selected: "") { v in
                    guard let id = UUID(uuidString: v) else { return }
                    let m = NSMenuItem(); m.representedObject = id
                    NSApp.sendAction(#selector(AppDelegate.switchVersionMenu(_:)), to: nil, from: m)
                }))
            }
            stack.addArrangedSubview(ActionButton("Nouvelle version…", symbol: "square.on.square") {
                NSApp.sendAction(#selector(AppDelegate.newVersionMenu), to: nil, from: nil)
            })
            }

            // surfaces calculées
            let rooms = Rooms.find(in: plan)
            if pg == "pieces" {
            if rooms.isEmpty {
                stack.addArrangedSubview(note("Ferme une pièce avec des murs pour voir sa surface."))
            } else {
                for (k, r) in rooms.enumerated() {
                    let prefix = rooms.count > 1 ? "Zone \(k + 1) : " : ""
                    stack.addArrangedSubview(note("\(prefix)sol \(m2(r.area)) m² · périmètre \(m2(r.perimeter)) m · murs à peindre \(m2(r.wallArea)) m²"))
                }
                if rooms.count > 1 {
                    stack.addArrangedSubview(note("Total : sol \(m2(rooms.reduce(0) { $0 + $1.area })) m² · murs \(m2(rooms.reduce(0) { $0 + $1.wallArea })) m²"))
                }
            }
            }

            // normes électriques
            if pg == "norme" {
            let issues = Norms.check(plan).filter { $0.level > 0 }
            if issues.isEmpty {
                stack.addArrangedSubview(note(plan.walls.isEmpty ? "Dessine une pièce pour vérifier prises, lampes et interrupteurs." : "Le plan respecte les minimums : prises, points lumineux, interrupteurs, hauteurs."))
            } else {
                for i in issues.prefix(4) { stack.addArrangedSubview(note((i.level == 2 ? "⛔︎ " : "⚠︎ ") + i.text)) }
                if issues.count > 4 { stack.addArrangedSubview(note("… et \(issues.count - 4) autre\(issues.count > 5 ? "s" : "").")) }
                stack.addArrangedSubview(ActionButton("Compléter selon la norme", symbol: "checkmark.seal") {
                    self.editor.acting(as: Editor.volumAuthor) { self.editor.edit { _ = Norms.complete(&$0) } }
                })
            }
            }

            // plan électrique : circuits du tableau
            if pg == "elec" {
            let showEl = ActionButton("Voir les circuits sur le plan") {
                NSApp.sendAction(#selector(AppDelegate.toggleElectric(_:)), to: nil, from: nil)
            }
            showEl.setButtonType(.switch)
            // réglage lu directement : au lancement, la fenêtre principale n'existe pas encore (plantage de la 1.17)
            showEl.state = UserDefaults.standard.bool(forKey: "VolumPlanElectrique") ? .on : .off
            stack.addArrangedSubview(showEl)
            // filtre (v1.33) : un circuit, une pièce ou un type ; le reste est estompé
            let fch = Electric.filterChoices(plan)
            if !editor.elecFilter.isEmpty, !fch.contains(where: { $0.0 == editor.elecFilter }) { editor.elecFilter = "" }
            let filterList: [(id: String, name: String, color: NSColor?)] = fch.map { (id: $0.0, name: $0.1, color: nil) }
            stack.addArrangedSubview(popupRow("Filtrer", ChoicePopup(filterList, selected: editor.elecFilter) { v in
                if !v.isEmpty, !UserDefaults.standard.bool(forKey: "VolumPlanElectrique") { NSApp.sendAction(#selector(AppDelegate.toggleElectric(_:)), to: nil, from: nil) }
                self.editor.elecFilter = v
            }))
            for c in plan.circuits {
                let n = Electric.count(of: c, in: plan), mx = Electric.maxPoints(c)
                let b = ActionButton("\(c.name) · \(c.amps) A · \(n)/\(mx)") { [weak self] in self?.circuitMenu(c.id) }
                b.bezelStyle = .recessed
                if let col = Materials.hex(c.color) {
                    b.image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in col.setFill(); NSBezierPath(ovalIn: r).fill(); return true }
                    b.imagePosition = .imageLeading
                }
                if n > mx { b.contentTintColor = .systemRed }
                stack.addArrangedSubview(b)
            }
            for t in Electric.check(plan).prefix(4) { stack.addArrangedSubview(note("⚠︎ " + t)) }
            let elButtons = NSStackView(views: [
                ActionButton(plan.circuits.isEmpty ? "Proposer les circuits" : "Refaire les circuits", symbol: "bolt") {
                    self.editor.acting(as: Editor.volumAuthor) { self.editor.edit { _ = Electric.propose(&$0) } }
                    if !UserDefaults.standard.bool(forKey: "VolumPlanElectrique") {
                        NSApp.sendAction(#selector(AppDelegate.toggleElectric(_:)), to: nil, from: nil)
                    }
                },
                ActionButton("", symbol: "plus") { [weak self] in self?.addCircuitMenu() },
            ])
            stack.addArrangedSubview(elButtons)
            }

            // bâtiment : étages et toit
            if pg == "etages" {
            var lv: [(id: String, name: String, color: NSColor?)] = [("", "Plan seul (pas d'étages)", nil)]
            for l in -2...5 { lv.append(("\(l)", Building.levelName(l), nil)) }
            stack.addArrangedSubview(popupRow("Niveau", ChoicePopup(lv, selected: plan.level.map { "\($0)" } ?? "") { v in
                self.editor.edit { $0.level = Int(v) }
            }))
            stack.addArrangedSubview(NSStackView(views: [
                ActionButton("Étage au-dessus", symbol: "square.stack.3d.up") { self.editor.addLevel(up: true) },
                ActionButton("Sous-sol", symbol: "square.stack.3d.down.right") { self.editor.addLevel(up: false) },
            ]))
            let roofs: [(id: String, name: String, color: NSColor?)] = [("", "Pas de toit", nil), ("plat", "Toit plat", nil), ("deux-pans", "2 pans", nil), ("quatre-pans", "4 pans", nil)]
            stack.addArrangedSubview(popupRow("Toit", ChoicePopup(roofs, selected: plan.roof ?? "") { v in
                self.editor.edit { $0.roof = v.isEmpty ? nil : v }
            }))
            if let r = plan.roof, r != "plat" {
                stack.addArrangedSubview(row("Pente", plan.roofPitch ?? 35, unit: "°") { v in
                    self.editor.edit { $0.roofPitch = min(max(v, 5), 60) }
                })
            }
            if let l = plan.level {
                stack.addArrangedSubview(row(l == 0 ? "Dalle du RDC" : "Plancher", Structure.slab(of: plan)) { v in
                    self.editor.edit { $0.slab = min(max(v, 5), 80) }
                })
            }
            if plan.level != nil {
                stack.addArrangedSubview(note("Sol à \(NumberField.text(Building.elevation(of: plan, in: self.editor.project))) cm. Les autres niveaux s'affichent en 3D ; l'étage du dessous apparaît en gris sur le plan. Pour monter : Meubles → Bâtiment → Escalier."))
            }
            }

            // terrain et parcelle (v1.26)
            if pg == "terrain" {
            if let l = plan.level, l != 0 {
                stack.addArrangedSubview(note("Le terrain se règle sur le rez-de-chaussée."))
            } else if let t = plan.terrain {
                let area = t.area ?? Terrains.area(t.points) / 10000
                stack.addArrangedSubview(note("\(t.ref ?? "Parcelle") · \(Int(area.rounded())) m²"))
                stack.addArrangedSubview(row("Pente", t.slope, unit: "%") { v in self.editor.edit { $0.terrain?.slope = min(max(v, 0), 100) } })
                let dirs = Terrains.dirs.map { (id: String(Int($0.0)), name: $0.1, color: Optional<NSColor>.none) }
                stack.addArrangedSubview(popupRow("Descend", ChoicePopup(dirs, selected: String(Int(t.slopeDir))) { v in self.editor.edit { $0.terrain?.slopeDir = Double(v) ?? 0 } }))
                stack.addArrangedSubview(row("Parcelle → est", t.x) { v in self.editor.edit { $0.terrain?.x = v } })
                stack.addArrangedSubview(row("Parcelle → sud", t.y) { v in self.editor.edit { $0.terrain?.y = v } })
                stack.addArrangedSubview(row("Rotation", t.rot, unit: "°") { v in self.editor.edit { $0.terrain?.rot = (v.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) } })
                stack.addArrangedSubview(NSStackView(views: [
                    ActionButton("Changer…", symbol: "square.dashed") { self.editParcel() },
                    ActionButton("Cadastre…", symbol: "map") { self.findCadastre() },
                    ActionButton("", symbol: "trash") { self.editor.edit { $0.terrain = nil } },
                ]))
            } else {
                stack.addArrangedSubview(note("Pose la maison sur sa parcelle : reculs par rapport aux limites, pente du terrain, emprise au sol."))
                stack.addArrangedSubview(NSStackView(views: [
                    ActionButton("Dessiner la parcelle…", symbol: "square.dashed") { self.editParcel() },
                    ActionButton("Cadastre…", symbol: "map") { self.findCadastre() },
                ]))
            }
            }

            // lignes de construction (v1.27)
            let ng = Precise.guides(plan).count
            if pg == "guides" {
                stack.addArrangedSubview(note("\(ng) ligne\(ng > 1 ? "s" : "") (outil C). Elles ne s'impriment pas."))
                stack.addArrangedSubview(NSStackView(views: [
                    ActionButton("Retirer la dernière", symbol: "arrow.uturn.backward") {
                        self.editor.edit { p in p.guides?.removeLast(); if p.guides?.isEmpty == true { p.guides = nil } }
                    },
                    ActionButton("Tout effacer", symbol: "trash") { self.editor.edit { $0.guides = nil } },
                ]))
                stack.addArrangedSubview(separator())
            }

            // matières
            if pg == "matieres" {
            stack.addArrangedSubview(row("Hauteur des murs", plan.wallHeight) { v in
                guard v > 1 else { return }
                self.editor.edit { p in for k in p.walls.indices { p.walls[k].height = v } }
            })
            let floors = Materials.floors.map { (id: $0.id, name: $0.name, color: Optional($0.base)) } + Inspector.photoChoices
            stack.addArrangedSubview(popupRow("Sol", ChoicePopup(floors + [FreeColor.entry], selected: plan.floor) { c in
                if c == "+" { self.addPhotoTexture { pid in self.editor.edit { $0.floor = pid; $0.floors = nil } }; self.reload(); return }
                if c == "*" { let base = plan.floor.split(separator: "#").first.map(String.init) ?? "beton"; FreeColor.shared.pick(plan.floor) { hex in self.editor.edit { $0.floor = (base.hasPrefix("photo:") ? "beton" : base) + hex; $0.floors = nil } }; return }
                self.editor.edit { $0.floor = c; $0.floors = nil }
            }))
            // sol pièce par pièce (v1.32)
            let roomsF = Rooms.find(in: plan)
            if roomsF.count > 1 {
                for r in roomsF {
                    let u = Norms.usage(of: r, in: plan, roomCount: roomsF.count).0
                    let at = Rooms.centroid(r.inner)
                    let cur = plan.roomFloor(r.axis)
                    var list: [(id: String, name: String, color: NSColor?)] = floors.filter { $0.id != "+" }
                    if cur.contains("#") { list.append((id: cur, name: "Couleur choisie", color: Materials.floor(cur).base)) }
                    list.append(FreeColor.entry)
                    let label = "Sol · " + u.short + String(format: " %.0f m²", r.area)
                    stack.addArrangedSubview(popupRow(label, ChoicePopup(list, selected: cur) { c in
                        if c == "*" { let base = cur.split(separator: "#").first.map(String.init) ?? "beton"; FreeColor.shared.pick(cur) { hex in self.editor.edit { $0.setRoomFloor(at: at, (base.hasPrefix("photo:") ? "beton" : base) + hex) } }; return }
                        self.editor.edit { $0.setRoomFloor(at: at, c) }
                    }))
                }
            }
            let walls = Materials.walls.map { (id: $0.id, name: $0.name, color: Optional($0.color)) } + Inspector.photoChoices
            stack.addArrangedSubview(popupRow("Murs", ChoicePopup(walls, selected: plan.wallColor) { c in
                if c == "+" { self.addPhotoTexture { pid in self.editor.edit { $0.wallColor = pid } }; self.reload(); return }
                self.editor.edit { $0.wallColor = c }
            }))
            // matières photo du projet (v1.28)
            for t in Materials.photos {
                let sw = NSImageView(image: Materials.photoImage("photo:" + t.id) ?? NSImage())
                sw.imageScaling = .scaleProportionallyUpOrDown
                sw.translatesAutoresizingMaskIntoConstraints = false
                sw.widthAnchor.constraint(equalToConstant: 18).isActive = true; sw.heightAnchor.constraint(equalToConstant: 18).isActive = true
                let name = NSTextField(labelWithString: "\(t.name) · \(NumberField.text(t.size)) cm"); name.font = .systemFont(ofSize: 11); name.textColor = Palette.text
                let del = ActionButton("", symbol: "trash") { self.removePhotoTexture(t.id) }
                del.toolTip = "Retirer cette matière photo"
                stack.addArrangedSubview(NSStackView(views: [sw, name, del]))
            }
            }
            if pg == "pieces" {
            stack.addArrangedSubview(separator())
            let rect = NSTextField(labelWithString: "Ajouter une pièce rectangulaire")
            rect.font = .systemFont(ofSize: 12, weight: .semibold); rect.textColor = Palette.ink
            stack.addArrangedSubview(rect)
            var w = 350.0, d = 300.0
            stack.addArrangedSubview(row("Largeur", w) { w = $0 })
            stack.addArrangedSubview(row("Longueur", d) { d = $0 })
            stack.addArrangedSubview(ActionButton("Ajouter cette pièce", symbol: "plus.square") {
                self.window?.makeFirstResponder(nil)   // valide le champ en cours
                guard w > 10, d > 10 else { return }
                self.editor.edit { p in
                    let x = (p.bounds?.max.x).map { $0 + 50 } ?? 0
                    p.addRectangle(width: w, depth: d, origin: Pt(x: x, y: 0))
                }
                NotificationCenter.default.post(name: .volumFit, object: nil)
            })
            }
            if pg == "aide" {
            stack.addArrangedSubview(note("""
            Raccourcis : V sélection · M mur · P porte · F fenêtre · E prise · I interrupteur · L lampe · T mètre.
            Clic droit dans une pièce : type de pièce, spots.
            Mur : clique-glisse. Maj = bien droit. Effacer = supprimer. ⌘Z = annuler.
            Molette ou deux doigts = se déplacer ; pincer ou ⌘ + molette = zoomer.
            """))
            }
        }
    }
}

extension Notification.Name {
    static let volumNewPlan = Notification.Name("VolumNewPlan")
    static let volumPhotoPlan = Notification.Name("VolumPhotoPlan")
    static let volumFit = Notification.Name("VolumFit")
    static let volumSaveState = Notification.Name("VolumSaveState")
}

