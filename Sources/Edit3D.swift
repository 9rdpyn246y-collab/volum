// Edit3D — ajouter et enlever des éléments directement dans la vue 3D (clic droit) :
// sur un mur (porte, fenêtre, prise, interrupteur), sur le sol ou le plafond (lampe, spot, meuble, nouveau mur),
// sur un élément ou un meuble (le supprimer…). Même logique que le site web (web/js/edit3d.js).
import Cocoa
import SceneKit

/// Ce qu'on a touché dans la 3D, en coordonnées du plan (cm).
enum Pick3D {
    case wall(id: UUID, t: Double, y: Double, side: Double)
    case item(UUID)
    case furniture(UUID)
    case floor(Pt)
    case ceiling(Pt)

    /// `name` : nom du nœud touché (ou d'un de ses parents) ; `hit` : point touché (m) ; `eye` : position de la caméra (m).
    static func make(name: String, hit: SCNVector3, eye: SCNVector3, plan: Plan) -> Pick3D? {
        let p = Pt(x: Double(hit.x) * 100, y: Double(hit.z) * 100), y = Double(hit.y) * 100
        if name == "floor" { return .floor(p) }
        if name == "ceiling" { return .ceiling(p) }
        if name.hasPrefix("item:"), let id = UUID(uuidString: String(name.dropFirst(5))) { return .item(id) }
        if name.hasPrefix("furn:"), let id = UUID(uuidString: String(name.dropFirst(5))) { return .furniture(id) }
        if name.hasPrefix("at:"), let id = UUID(uuidString: String(name.dropFirst(3))) { return .item(id) }   // prise, interrupteur (v1.57)
        guard name.hasPrefix("wall:"), let id = UUID(uuidString: String(name.dropFirst(5))), let w = plan.wall(id) else { return nil }
        let t = w.project(p).t
        // une porte, une fenêtre, une prise ou un interrupteur à cet endroit du mur ?
        for i in plan.items where i.wallID == id {
            if i.kind.isOpening, abs(t - i.t) <= i.width / 2, y >= i.elevation - 1, y <= i.elevation + i.height + 1 { return .item(i.id) }
            if !i.kind.isOpening, abs(t - i.t) < 9, abs(y - i.elevation) < 9 { return .item(i.id) }
        }
        let c = Pt(x: Double(eye.x) * 100, y: Double(eye.z) * 100) - w.point(at: t)
        let side: Double = (c.x * w.normal.x + c.y * w.normal.y) >= 0 ? 1 : -1
        return .wall(id: id, t: t, y: y, side: side)
    }

    /// Ajoute un élément sur le mur touché (au bon endroit, du côté d'où on regarde).
    static func addItem(_ kind: ItemKind, wall id: UUID, t: Double, side: Double, in plan: inout Plan) -> Item? {
        guard let w = plan.wall(id) else { return nil }
        var it = Item.make(kind)
        if kind == .door { Doors.applyLast(&it) }
        if kind == .window { Windows.applyLast(&it) }
        it.wallID = id
        let half = kind.isOpening ? it.width / 2 : 4
        guard w.length > 2 * half else { return nil }
        it.t = min(max((t / 5).rounded() * 5, half), w.length - half)
        it.side = side
        plan.items.append(it)
        return it
    }

    static func addLamp(spot: Bool, at p: Pt, in plan: inout Plan) -> Item {
        var it = Item.make(.lamp)
        it.pos = Pt(x: (p.x / 5).rounded() * 5, y: (p.y / 5).rounded() * 5)
        if spot { Lights.setType(&it, "spot", top: plan.wallHeight, remember: false) }
        else { it.elevation = max(plan.wallHeight - 20, 10); Lights.applyLast(&it, top: plan.wallHeight) }
        plan.items.append(it)
        return it
    }
}

/// Un élément de menu qui appelle une fonction.
final class BlockMenuItem: NSMenuItem {
    private var block: () -> Void = {}
    convenience init(_ title: String, _ block: @escaping () -> Void) {
        self.init(title: title, action: #selector(fire), keyEquivalent: "")
        self.block = block
        target = self
    }
    @objc func fire() { block() }
}

extension MainController {
    /// Ce qui est sous ce point de la vue 3D.
    func pick3D(at v: CGPoint) -> Pick3D? {
        guard let plan = editor.plan else { return nil }
        let hits = scnView.hitTest(v, options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .ignoreHiddenNodes: true])
        for h in hits {
            var n: SCNNode? = h.node
            while let cur = n, (cur.name ?? "").isEmpty { n = cur.parent }
            guard let name = n?.name else { continue }
            let eye = scnView.pointOfView?.worldPosition ?? SCNVector3(0, 5, 0)
            if h.node.opacity < 0.5 { continue }   // mur transparent du mode Éditer (v1.57) : on vise à travers
            if let p = Pick3D.make(name: name, hit: h.worldCoordinates, eye: eye, plan: plan) { return p }
        }
        return nil
    }

    /// Le menu du clic droit dans la 3D.
    func menu3D(at v: CGPoint) -> NSMenu? {
        guard let plan = editor.plan, let pick = pick3D(at: v) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ block: @escaping () -> Void) { menu.addItem(BlockMenuItem(title, block)) }
        switch pick {
        case let .wall(id, t, _, side):
            for k in [ItemKind.door, .window, .outlet, .lightSwitch] {
                add("Ajouter ici : \(k.label.lowercased())") { [weak self] in
                    var added: Item?
                    self?.editor.edit { added = Pick3D.addItem(k, wall: id, t: t, side: side, in: &$0) }
                    if let a = added { self?.editor.selection = .item(a.id) } else { NSSound.beep() }
                }
            }
            menu.addItem(.separator())
            let colors = NSMenuItem(title: "Couleur de ce mur", action: nil, keyEquivalent: "")
            let cm = NSMenu()
            cm.addItem(BlockMenuItem("Comme les autres murs") { [weak self] in
                self?.editor.edit { p in if let k = p.walls.firstIndex(where: { $0.id == id }) { p.walls[k].color = nil } }
            })
            for c in Materials.walls {
                cm.addItem(BlockMenuItem(c.name) { [weak self] in
                    self?.editor.edit { p in if let k = p.walls.firstIndex(where: { $0.id == id }) { p.walls[k].color = c.id } }
                })
            }
            colors.submenu = cm
            menu.addItem(colors)
            add("Supprimer ce mur") { [weak self] in self?.editor.selection = .wall(id); self?.editor.deleteSelection() }
        case let .item(id):
            guard let it = plan.items.first(where: { $0.id == id }) else { return nil }
            let label = it.kind == .lamp ? Lights.name(it).lowercased() : it.kind.label.lowercased()
            if it.kind.onWall && it.kind != .window {
                add(it.kind == .door ? "Ouvrir de l'autre côté" : "Passer de l'autre côté du mur") { [weak self] in
                    self?.editor.edit { p in if let k = p.items.firstIndex(where: { $0.id == id }) { p.items[k].side *= -1 } }
                }
            }
            if it.kind == .lamp {
                add(it.isSpot ? "Changer en point de centre" : "Changer en spot encastré") { [weak self] in
                    let h = plan.wallHeight
                    self?.editor.edit { p in
                        guard let k = p.items.firstIndex(where: { $0.id == id }) else { return }
                        let to = p.items[k].isSpot ? "" : "spot"
                        Lights.setType(&p.items[k], to, top: h, remember: false)
                    }
                }
            }
            add("Régler dans le plan 2D…") { [weak self] in self?.set3D(false); self?.editor.selection = .item(id) }
            menu.addItem(.separator())
            add("Supprimer : \(label)") { [weak self] in self?.editor.selection = .item(id); self?.editor.deleteSelection() }
        case let .furniture(id):
            guard let f = plan.furniture.first(where: { $0.id == id }) else { return nil }
            let title = NSMenuItem(title: f.name, action: nil, keyEquivalent: ""); title.isEnabled = false
            menu.addItem(title)
            add("Tourner de 90°") { [weak self] in self?.editor.selection = .furniture(id); self?.editor.rotateSelection() }
            add("Dupliquer") { [weak self] in self?.editor.selection = .furniture(id); self?.editor.duplicateSelection() }
            add("Supprimer ce meuble") { [weak self] in self?.editor.selection = .furniture(id); self?.editor.deleteSelection() }
        case let .floor(p), let .ceiling(p):
            add("Ajouter une lampe au plafond ici") { [weak self] in self?.editor.edit { _ = Pick3D.addLamp(spot: false, at: p, in: &$0) } }
            add("Ajouter un spot encastré ici") { [weak self] in self?.editor.edit { _ = Pick3D.addLamp(spot: true, at: p, in: &$0) } }
            if case .floor = pick {
                let furn = NSMenuItem(title: "Ajouter un meuble ici", action: nil, keyEquivalent: "")
                let fm = NSMenu()
                for cat in Catalog.categories {
                    let ci = NSMenuItem(title: cat, action: nil, keyEquivalent: "")
                    let sub = NSMenu()
                    sub.autoenablesItems = false
                    var fam: String?
                    for m in Catalog.models where m.category == cat {
                        fam = Catalog.familyHeader(m, after: fam, in: sub)
                        sub.addItem(BlockMenuItem(m.name) { [weak self] in
                            guard let self = self else { return }
                            let keep = self.editor.dropPoint
                            self.editor.dropPoint = { p }
                            self.editor.addFurniture(m)
                            self.editor.dropPoint = keep
                        })
                    }
                    ci.submenu = sub
                    fm.addItem(ci)
                }
                furn.submenu = fm
                menu.addItem(furn)
                menu.addItem(.separator())
                if let start = wallStart3D {
                    add("Finir le mur ici") { [weak self] in
                        guard let self = self else { return }
                        let snapped = Pt(x: (p.x / 5).rounded() * 5, y: (p.y / 5).rounded() * 5)
                        guard start.dist(snapped) > 10 else { NSSound.beep(); return }
                        self.editor.edit { pl in
                            pl.walls.append(Wall(a: start, b: snapped, thickness: pl.type.defaultThickness, height: pl.walls.last?.height ?? pl.type.defaultHeight))
                        }
                        self.wallStart3D = nil
                        self.bar3D.setNote(nil)
                    }
                    add("Annuler le mur") { [weak self] in self?.wallStart3D = nil; self?.bar3D.setNote(nil) }
                } else {
                    add("Commencer un mur ici") { [weak self] in
                        self?.wallStart3D = Pt(x: (p.x / 5).rounded() * 5, y: (p.y / 5).rounded() * 5)
                        self?.bar3D.setNote("Mur commencé : clic droit sur le sol à l'autre bout → « Finir le mur ici ».")
                    }
                }
            }
        }
        return menu
    }
}


// MARK: - pinceau (v1.32) : personnaliser les couleurs en cliquant dans la 3D (pour montrer au client)

/// La couleur choisie au pinceau et ce qu'elle peint.
struct Brush {
    enum Target { case wall, floor, item, furniture }
    let target: Target
    let id: String
    let name: String
}

enum Finishes {
    /// Finitions des prises et interrupteurs (comme le site : catalog.js FINISHES). "" = blanc de base.
    static let all: [(id: String, name: String)] = [("", "Blanc (de base)"), ("#F1EEE6", "Crème"), ("#B9BCC0", "Alu"), ("#B89B5E", "Laiton"),
                                                    ("#8E9196", "Gris"), ("#3A3D42", "Anthracite"), ("#1E1F22", "Noir"), ("#B88B5E", "Bois")]
}

extension MainController {
    static var currentBrush: Brush?
    var brush: Brush? { MainController.currentBrush }

    static func swatch(_ c: NSColor?) -> NSImage {
        NSImage(size: NSSize(width: 16, height: 16), flipped: false) { r in
            let p = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4)
            (c ?? .white).setFill(); p.fill(); NSColor(white: 0, alpha: 0.25).setStroke(); p.lineWidth = 1; p.stroke()
            return true
        }
    }

    func setBrush(_ b: Brush?) {
        MainController.currentBrush = b
        if b != nil, edit3D { setEdit3D(false) }   // pinceau et mode Éditer ne vont pas ensemble
        bar3D.brushButton.contentTintColor = b == nil ? nil : Palette.accent
        bar3D.brushButton.state = b == nil ? .off : .on
        if let b = b {
            let what: String
            switch b.target {
            case .wall: what = "un mur (le côté que tu vois)"
            case .floor: what = "le sol d'une pièce"
            case .item: what = "une prise ou un interrupteur"
            case .furniture: what = "un meuble"
            }
            bar3D.setNote("Pinceau « \(b.name) » : clique sur \(what). Échap ou le pinceau pour finir.")
            NSCursor.crosshair.set()
        } else {
            bar3D.setNote(nil)
            NSCursor.arrow.set()
        }
    }

    /// Le menu des couleurs du pinceau.
    func brushMenu(from button: NSButton) {
        if brush != nil { setBrush(nil); return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func section(_ title: String, _ target: Brush.Target, _ list: [(id: String, name: String, color: NSColor?)]) {
            let head = NSMenuItem(title: title, action: nil, keyEquivalent: ""); head.isEnabled = false
            menu.addItem(head)
            for c in list {
                let it = BlockMenuItem("  " + c.name) { [weak self] in self?.setBrush(Brush(target: target, id: c.id, name: c.name)) }
                it.image = MainController.swatch(c.color)
                menu.addItem(it)
            }
            menu.addItem(.separator())
        }
        let photos = Materials.photos.map { (id: "photo:" + $0.id, name: "Photo : " + $0.name, color: Materials.hex($0.hex)) }
        section("Murs (clique sur un côté de mur)", .wall, Materials.walls.map { (id: $0.id, name: $0.name, color: Optional($0.color)) } + photos)
        section("Sols (clique dans une pièce)", .floor, Materials.floors.filter { $0.id != "pelouse" }.map { (id: $0.id, name: $0.name, color: Optional($0.base)) } + photos)
        section("Prises et interrupteurs", .item, Finishes.all.map { (id: $0.id, name: $0.name, color: $0.id.isEmpty ? Optional(NSColor(white: 0.97, alpha: 1)) : Materials.hex($0.id)) })
        section("Meubles", .furniture, Materials.colors.map { (id: $0.id, name: $0.name, color: Optional($0.color)) })
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    /// Un clic dans la 3D avec le pinceau : on peint ce qui est sous la souris. Rend vrai si le pinceau était actif.
    func paint3D(at v: CGPoint) -> Bool {
        guard let b = brush else { return false }
        guard let pick = pick3D(at: v) else { return true }
        switch (pick, b.target) {
        case let (.wall(id, _, _, side), .wall):
            editor.edit { p in
                guard let k = p.walls.firstIndex(where: { $0.id == id }) else { return }
                if p.walls[k].colorA == nil, p.walls[k].colorB == nil, let c = p.walls[k].color { p.walls[k].colorA = c; p.walls[k].colorB = c }
                if side > 0 { p.walls[k].colorA = b.id } else { p.walls[k].colorB = b.id }
            }
        case let (.floor(pt), .floor):
            editor.edit { $0.setRoomFloor(at: pt, b.id) }
        case let (.item(id), .item):
            guard let i = editor.plan?.items.first(where: { $0.id == id }), i.kind == .outlet || i.kind == .lightSwitch else { bar3D.flash("Ce pinceau est pour les prises et interrupteurs."); return true }
            editor.edit { p in if let k = p.items.firstIndex(where: { $0.id == id }) { p.items[k].color = b.id.isEmpty ? nil : b.id } }
        case let (.furniture(id), .furniture):
            editor.edit { p in if let k = p.furniture.firstIndex(where: { $0.id == id }) { p.furniture[k].color = b.id } }
        default:
            let what: String
            switch b.target {
            case .wall: what = "les murs"
            case .floor: what = "les sols"
            case .item: what = "les prises et interrupteurs"
            case .furniture: what = "les meubles"
            }
            bar3D.flash("Ce pinceau est pour \(what). Change de couleur avec le pinceau.")
        }
        return true
    }
}


// MARK: - lumières (v1.34) : allumer / éteindre les lampes dans la 3D

extension MainController {
    /// Les lampes du plan, avec un nom (« Lampe 2 · Chambre », « Spot 1 · Cuisine »).
    func lampList(_ plan: Plan) -> [(id: UUID, name: String)] {
        let rooms = Rooms.find(in: plan)
        var n: [String: Int] = [:]
        return plan.items.filter { $0.kind == .lamp }.map { i in
            let kind = Lights.shortName(i)   // « Applique murale 2 », « Spot encastré 1 » (v1.59)
            n[kind, default: 0] += 1
            let r = rooms.first { Norms.pointIn(i.pos, $0.axis) }
            let room = r.map { " · " + Norms.usage(of: $0, in: plan, roomCount: rooms.count).0.short } ?? ""
            return (id: i.id, name: "\(kind) \(n[kind] ?? 1)\(room)")
        }
    }
    /// Les lampes d'un interrupteur : celles reliées (v1.31), sinon celles de sa pièce.
    func lampsOf(switch s: Item, in plan: Plan) -> (ids: [UUID], linked: Bool) {
        let own = (s.controls ?? []).filter { id in plan.items.contains { $0.id == id && $0.kind == .lamp } }
        if !own.isEmpty { return (own, true) }
        let at = Norms.point(of: s, in: plan)
        guard let r = Rooms.find(in: plan).first(where: { Norms.pointIn(at, $0.axis) }) else { return ([], false) }
        return (plan.items.filter { $0.kind == .lamp && Norms.pointIn($0.pos, r.axis) }.map(\.id), false)
    }
    /// Allume (si toutes sont éteintes) ou éteint ces lampes. Rend vrai si allumées.
    @discardableResult
    func toggleLamps(_ ids: [UUID]) -> Bool {
        let on = ids.allSatisfy { View3D.lampsOff.contains($0) }
        for id in ids { if on { View3D.lampsOff.remove(id) } else { View3D.lampsOff.insert(id) } }
        rebuild3D()
        return on
    }
    /// Un clic dans la 3D sur un interrupteur ou une lampe : allume / éteint. Rend vrai s'il a servi.
    func switch3D(at v: CGPoint) -> Bool {
        guard let plan = editor.plan, case let .item(id)? = pick3D(at: v), let it = plan.items.first(where: { $0.id == id }) else { return false }
        if it.kind == .lamp { bar3D.flash(toggleLamps([id]) ? "Lampe allumée." : "Lampe éteinte."); return true }
        guard it.kind == .lightSwitch else { return false }
        let (ids, linked) = lampsOf(switch: it, in: plan)
        guard !ids.isEmpty else { bar3D.flash("Cet interrupteur n'allume aucune lampe : sur le plan, choisis-le puis « Relier à des lampes sur le plan… »."); return true }
        let on = toggleLamps(ids)
        let night = View3D.hour < 8 || View3D.hour > 19 ? "" : " Mets la nuit avec le soleil pour mieux voir."
        bar3D.flash("\(on ? "Allumé" : "Éteint") : \(ids.count) lampe\(ids.count > 1 ? "s" : "")\(linked ? "" : " de la pièce (interrupteur relié à aucune lampe)").\(night)")
        return true
    }
    /// Le menu du bouton Lumières : chaque lampe (cochée = allumée), tout allumer / éteindre, la nuit.
    func lightsMenu(from button: NSButton) {
        guard let plan = editor.plan else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        let list = lampList(plan)
        let head = NSMenuItem(title: list.isEmpty ? "Aucune lampe dans ce plan" : "Lumières (clique pour allumer / éteindre)", action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        for l in list {
            let it = BlockMenuItem(l.name) { [weak self] in self?.toggleLamps([l.id]) }
            it.state = View3D.lampsOff.contains(l.id) ? .off : .on
            menu.addItem(it)
        }
        if !list.isEmpty {
            menu.addItem(.separator())
            menu.addItem(BlockMenuItem("Tout allumer") { [weak self] in for l in list { View3D.lampsOff.remove(l.id) }; self?.rebuild3D() })
            menu.addItem(BlockMenuItem("Tout éteindre") { [weak self] in for l in list { View3D.lampsOff.insert(l.id) }; self?.rebuild3D() })
            menu.addItem(BlockMenuItem("Voir de nuit (21 h)") { [weak self] in View3D.hour = 21; self?.bar3D.syncHour(); self?.rebuild3D() })
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }
}
