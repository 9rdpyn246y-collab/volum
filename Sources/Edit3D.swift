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
        if spot { it.style = "spot"; it.width = 8; it.height = 2; it.elevation = plan.wallHeight }
        else { it.elevation = max(plan.wallHeight - 20, 10) }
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
            let label = it.isSpot ? "spot" : it.kind.label.lowercased()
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
                        if p.items[k].isSpot { p.items[k].style = nil; p.items[k].width = 30; p.items[k].height = 20; p.items[k].elevation = max(h - 20, 10) }
                        else { p.items[k].style = "spot"; p.items[k].width = 8; p.items[k].height = 2; p.items[k].elevation = h }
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
                    for m in Catalog.models where m.category == cat {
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
