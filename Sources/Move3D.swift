// Move3D (v1.57) — mode « Éditer » de la vue 3D : attraper un objet et le déplacer directement en 3D.
// Meubles : glissés au sol (collés au mur s'ils arrivent tout près). Lampes et spots : glissés au plafond.
// Portes, fenêtres, prises, interrupteurs : glissés le long du mur ou sur un autre mur ; ⌥ pour changer la hauteur.
// Même logique que le site web (web/js/move3d.js et le mode Éditer de web/js/main.js).
import Cocoa
import SceneKit

enum Move3D {
    /// Distance à laquelle un meuble vient se coller au mur (cm).
    static let stick = 12.0

    private static func snap(_ v: Double, _ g: Double) -> Double { (v / g).rounded() * g }
    private static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { min(max(v, a), b) }

    /// Pose un élément de mur à `t` (cm depuis le début du mur `wall`), du côté `side` ; `height` = règle aussi la hauteur.
    @discardableResult
    static func placeOnWall(_ it: inout Item, wall w: Wall, t: Double, y: Double, side: Double?, height: Bool = false, grabY: Double = 0) -> Bool {
        guard it.kind.onWall else { return false }
        let half = it.kind.isOpening ? it.width / 2 : 4
        guard w.length > 2 * half else { return false }
        let before = it
        it.wallID = w.id
        it.t = clamp(snap(t, 5), half, w.length - half)
        if !it.kind.isOpening, let s = side { it.side = s }   // une prise passe du côté d'où on la regarde
        if height {
            let top = it.kind.isOpening ? w.height - it.height : w.height - 5
            it.elevation = clamp(snap(y - grabY, 5), 0, max(top, 0))
        }
        return it != before
    }

    /// Pose une lampe (ou un spot) au plafond, au point visé.
    static func placeLamp(_ it: inout Item, at p: Pt) {
        it.pos = Pt(x: snap(p.x, 5), y: snap(p.y, 5))
    }

    /// Pose un meuble au sol, centré sur `p`. Rend le mur contre lequel il s'est collé (ou nil).
    @discardableResult
    static func placeFurniture(_ f: inout Furniture, at p: Pt, in plan: Plan) -> Wall? {
        f.pos = Pt(x: p.x.rounded(), y: p.y.rounded())
        guard f.shape != .rug, f.shape != .tree else { return nil }
        let r = f.rotation * .pi / 180, u = Pt(x: cos(r), y: sin(r))
        var best: (w: Wall, gap: Double, n: Pt, sign: Double)?
        for w in plan.walls where w.length >= 20 {
            let d = w.dir, n = w.normal
            let cross = abs(u.x * d.y - u.y * d.x), dot = abs(u.x * d.x + u.y * d.y)
            let half: Double, along: Double
            if cross < 0.05 { half = f.depth / 2; along = f.width / 2 }        // la largeur longe le mur
            else if dot < 0.05 { half = f.width / 2; along = f.depth / 2 }     // la profondeur longe le mur
            else { continue }
            let rel = f.pos - w.a
            let t = rel.x * d.x + rel.y * d.y, s = rel.x * n.x + rel.y * n.y
            if t < -along + 5 || t > w.length + along - 5 { continue }
            let gap = abs(s) - w.thickness / 2 - half
            if gap > stick || gap < -half { continue }
            if best == nil || abs(gap) < abs(best!.gap) { best = (w, gap, n, s >= 0 ? 1 : -1) }
        }
        guard let b = best else { return nil }
        if abs(b.gap) >= 0.5 {
            f.pos = Pt(x: (f.pos.x - b.n.x * b.sign * b.gap).rounded(), y: (f.pos.y - b.n.y * b.sign * b.gap).rounded())
        }
        return b.w
    }

    /// Test automatique (sans 3D) : nil si tout va bien, sinon ce qui ne va pas. Mêmes cas que selfTest() du site.
    static func selfTest() -> String? {
        var plan = Plan(name: "Test", type: .piece)
        let w = Wall(a: Pt(x: 0, y: 0), b: Pt(x: 400, y: 0), thickness: 20, height: 250)
        plan.walls = [w]
        var it = Item.make(.outlet)
        it.elevation = 30
        guard placeOnWall(&it, wall: w, t: 123, y: 80, side: -1) else { return "prise non posée" }
        guard it.t == 125, it.side == -1, it.elevation == 30 else { return "prise mal posée" }
        placeOnWall(&it, wall: w, t: 500, y: 82, side: -1, height: true)
        guard it.t == 396, it.elevation == 80 else { return "prise : bout du mur ou hauteur" }
        guard let mdl = Catalog.models.first(where: { $0.id == "armoire-2" }) else { return "modèle d'armoire absent" }
        var f = Furniture(from: mdl, at: Pt(x: 0, y: 0))   // 100 × 60 cm
        guard placeFurniture(&f, at: Pt(x: 200, y: -48), in: plan) != nil, f.pos.y == -40 else { return "meuble pas collé au mur" }
        guard placeFurniture(&f, at: Pt(x: 200, y: -80), in: plan) == nil, f.pos.y == -80 else { return "meuble collé trop loin" }
        return nil
    }

    /// Les murs entre la caméra et le centre du plan (devenus transparents en mode Éditer).
    static func frontWalls(_ plan: Plan, eye: Pt) -> Set<UUID> {
        let xs = plan.walls.flatMap { [$0.a.x, $0.b.x] }, ys = plan.walls.flatMap { [$0.a.y, $0.b.y] }
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return [] }
        let c = Pt(x: (x0 + x1) / 2, y: (y0 + y1) / 2)
        var out = Set<UUID>()
        for w in plan.walls {
            let n = w.normal, ce = eye - w.a, cc = c - w.a
            let sc = ce.x * n.x + ce.y * n.y, sm = cc.x * n.x + cc.y * n.y
            if (sc >= 0) != (sm >= 0), abs(sc) > w.thickness { out.insert(w.id) }
        }
        return out
    }
}

/// Un objet attrapé dans la 3D.
struct Grab3D {
    enum Kind { case furniture, lamp, wallItem }
    let kind: Kind
    let id: UUID
    var moved = false
    let start: CGPoint
    /// Écart entre le pointeur et le centre de l'objet (cm), hauteur du plan de glisse (cm).
    var off = Pt(x: 0, y: 0)
    var h = 0.0
    /// Pour un élément de mur : écart le long du mur et en hauteur.
    var dT = 0.0
    var grabY = 0.0
}

extension MainController {
    // MARK: rayon sous le pointeur

    /// Le rayon de la caméra sous le point v (origine, direction) en mètres.
    func ray3D(_ v: CGPoint) -> (o: SCNVector3, d: SCNVector3) {
        let a = scnView.unprojectPoint(SCNVector3(v.x, v.y, 0)), b = scnView.unprojectPoint(SCNVector3(v.x, v.y, 1))
        return (a, SCNVector3(b.x - a.x, b.y - a.y, b.z - a.z))
    }
    /// Point du plan (cm) sous v, sur un plan horizontal à `h` cm du sol.
    func floor3D(_ v: CGPoint, h: Double) -> Pt? {
        let r = ray3D(v)
        guard abs(r.d.y) > 1e-6 else { return nil }
        let k = (CGFloat(h / 100) - r.o.y) / r.d.y
        guard k > 0 else { return nil }
        return Pt(x: Double(r.o.x + r.d.x * k) * 100, y: Double(r.o.z + r.d.z * k) * 100)
    }
    /// Le long du plan vertical d'un mur : t (non borné), hauteur (cm), distance (m), et si le pointeur est bien sur le mur.
    func along3D(_ v: CGPoint, wall w: Wall) -> (t: Double, y: Double, dist: Double, inside: Bool)? {
        let r = ray3D(v), n = w.normal
        let den = Double(r.d.x) * n.x + Double(r.d.z) * n.y
        guard abs(den) > 1e-9 else { return nil }
        let k = ((w.a.x / 100 - Double(r.o.x)) * n.x + (w.a.y / 100 - Double(r.o.z)) * n.y) / den
        guard k > 0 else { return nil }
        let q = Pt(x: (Double(r.o.x) + Double(r.d.x) * k) * 100, y: (Double(r.o.z) + Double(r.d.z) * k) * 100)
        let y = (Double(r.o.y) + Double(r.d.y) * k) * 100
        let rel = q - w.a, t = rel.x * w.dir.x + rel.y * w.dir.y
        let len = (Double(r.d.x * r.d.x + r.d.y * r.d.y + r.d.z * r.d.z)).squareRoot() * k
        return (t, y, len, t >= 0 && t <= w.length && y >= 0 && y <= w.height)
    }
    /// La porte ou la fenêtre dont l'ouverture est sous le pointeur (la plus proche) : on vise aussi par le trou.
    func opening3D(_ v: CGPoint, in plan: Plan) -> (id: UUID, dist: Double)? {
        var best: (id: UUID, dist: Double)?
        for i in plan.items where i.kind.isOpening {
            guard let w = plan.wall(i.wallID), let a = along3D(v, wall: w) else { continue }
            guard abs(a.t - i.t) <= i.width / 2, a.y >= i.elevation, a.y <= i.elevation + i.height else { continue }
            if best == nil || a.dist < best!.dist { best = (i.id, a.dist) }
        }
        return best
    }
    /// Le mur sous le pointeur, sans tenir compte de ce qui y est posé (les murs transparents sont ignorés).
    func wallUnder3D(_ v: CGPoint, in plan: Plan) -> (id: UUID, t: Double, y: Double, side: Double, dist: Double)? {
        let hits = scnView.hitTest(v, options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .ignoreHiddenNodes: true])
        let eye = scnView.pointOfView?.worldPosition ?? SCNVector3(0, 5, 0)
        for h in hits {
            if h.node.opacity < 0.5 { continue }
            var n: SCNNode? = h.node
            while let cur = n, (cur.name ?? "").isEmpty { n = cur.parent }
            guard let name = n?.name else { continue }
            if name == "floor" || name == "ceiling" { return nil }
            guard name.hasPrefix("wall:"), let id = UUID(uuidString: String(name.dropFirst(5))), let w = plan.wall(id) else { continue }
            let p = Pt(x: Double(h.worldCoordinates.x) * 100, y: Double(h.worldCoordinates.z) * 100)
            let t = w.project(p).t
            let c = Pt(x: Double(eye.x) * 100, y: Double(eye.z) * 100) - w.point(at: t)
            let side: Double = (c.x * w.normal.x + c.y * w.normal.y) >= 0 ? 1 : -1
            let dx = h.worldCoordinates.x - eye.x, dy = h.worldCoordinates.y - eye.y, dz = h.worldCoordinates.z - eye.z
            return (id, t, Double(h.worldCoordinates.y) * 100, side, Double(dx * dx + dy * dy + dz * dz).squareRoot())
        }
        return nil
    }

    // MARK: mode Éditer

    func setEdit3D(_ on: Bool) {
        edit3D = on
        if on, brush != nil { setBrush(nil) }
        if on, scnView.walking { toggleWalk() }
        bar3D.setEditing(on)
        if on { bar3D.flash("Éditer : clique sur un objet pour le choisir, fais-le glisser pour le déplacer (⌥ pour la hauteur d'une prise, d'une fenêtre…). R tourne un meuble, ⌫ l'enlève.", keep: true) }
        else { bar3D.setNote(nil) }
        cutawayTimer?.invalidate(); cutawayTimer = nil
        if on {
            cutawayTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.applyCutaway() }
        }
        updateRightPanel()
        if showing3D { rebuild3D() }
    }

    /// Après chaque reconstruction de la 3D : murs de devant transparents + cadre bleu autour de l'objet choisi.
    func decorate3D() {
        lastCutaway = nil
        applyCutaway()
        scnView.scene?.rootNode.childNode(withName: "selection3D", recursively: false)?.removeFromParentNode()
        guard edit3D, !scnView.walking, let plan = editor.plan, let box = selectionBox(plan) else { return }
        scnView.scene?.rootNode.addChildNode(box)
    }

    private func applyCutaway() {
        guard let plan = editor.plan, let root = scnView.scene?.rootNode else { return }
        let eye = scnView.pointOfView?.worldPosition ?? SCNVector3(0, 5, 0)
        let front = edit3D && !scnView.walking ? Move3D.frontWalls(plan, eye: Pt(x: Double(eye.x) * 100, y: Double(eye.z) * 100)) : []
        if front == lastCutaway { return }
        lastCutaway = front
        for node in root.childNodes {
            guard let name = node.name, name.hasPrefix("wall:"), let id = UUID(uuidString: String(name.dropFirst(5))) else { continue }
            let o: CGFloat = front.contains(id) ? 0.12 : 1
            for c in node.childNodes where !(c.name ?? "").hasPrefix("at:") { c.opacity = o; c.castsShadow = o == 1 }
        }
    }

    /// Un cadre bleu (arêtes d'une boîte) autour de l'objet choisi.
    private func selectionBox(_ plan: Plan) -> SCNNode? {
        func m(_ cm: Double) -> CGFloat { CGFloat(cm / 100) }
        var c = SCNVector3(0, 0, 0), size = (w: 0.0, h: 0.0, d: 0.0), rot = 0.0
        switch editor.selection {
        case .furniture(let id)?:
            guard let f = plan.furniture.first(where: { $0.id == id }) else { return nil }
            c = SCNVector3(m(f.pos.x), m(Structure.base(of: f, in: plan) + f.height / 2), m(f.pos.y))
            size = (f.width + 4, f.height + 4, f.depth + 4); rot = -f.rotation * .pi / 180
        case .item(let id)?:
            guard let i = plan.items.first(where: { $0.id == id }) else { return nil }
            if i.kind == .lamp {
                let y = i.isSpot ? plan.wallHeight - 2 : i.elevation, s = max(i.width, 10) + 6
                c = SCNVector3(m(i.pos.x), m(y), m(i.pos.y)); size = (s, i.isSpot ? 6 : s, s)
            } else {
                guard let w = plan.wall(i.wallID) else { return nil }
                let p = w.point(at: i.t), op = i.kind.isOpening, off = op ? 0 : (w.thickness / 2 + 1) * i.side
                c = SCNVector3(m(p.x + w.normal.x * off), m(op ? i.elevation + i.height / 2 : i.elevation), m(p.y + w.normal.y * off))
                size = op ? (i.width + 4, i.height + 4, w.thickness + 6) : (14.0, 14.0, 4.0)
                rot = -atan2(w.dir.y, w.dir.x)
            }
        default: return nil
        }
        let hx = m(size.w / 2), hy = m(size.h / 2), hz = m(size.d / 2)
        var v: [SCNVector3] = []
        for x in [-hx, hx] { for y in [-hy, hy] { for z in [-hz, hz] { v.append(SCNVector3(x, y, z)) } } }
        // 12 arêtes (indices des coins : x*4 + y*2 + z)
        let edges: [Int32] = [0, 1, 2, 3, 4, 5, 6, 7, 0, 2, 1, 3, 4, 6, 5, 7, 0, 4, 1, 5, 2, 6, 3, 7]
        let geo = SCNGeometry(sources: [SCNGeometrySource(vertices: v)], elements: [SCNGeometryElement(indices: edges, primitiveType: .line)])
        let mat = SCNMaterial()
        mat.lightingModel = .constant
        mat.diffuse.contents = NSColor.systemBlue
        mat.readsFromDepthBuffer = false
        geo.firstMaterial = mat
        let n = SCNNode(geometry: geo)
        n.name = "selection3D"
        n.position = c
        n.eulerAngles.y = CGFloat(rot)
        n.renderingOrder = 100
        return n
    }

    /// Bouton de la souris enfoncé en mode Éditer : attrape l'objet sous le pointeur. Rend vrai si un objet est attrapé.
    func editDown3D(at v: CGPoint) -> Bool {
        guard edit3D, !scnView.walking, let plan = editor.plan else { return false }
        var target: Pick3D?
        var hitY = 0.0
        let hole = opening3D(v, in: plan)
        let hits = scnView.hitTest(v, options: [.searchMode: SCNHitTestSearchMode.all.rawValue, .ignoreHiddenNodes: true])
        let eye = scnView.pointOfView?.worldPosition ?? SCNVector3(0, 5, 0)
        for h in hits {
            if h.node.opacity < 0.5 { continue }   // mur transparent : on vise à travers
            let dx = h.worldCoordinates.x - eye.x, dy = h.worldCoordinates.y - eye.y, dz = h.worldCoordinates.z - eye.z
            if let o = hole, o.dist < Double(dx * dx + dy * dy + dz * dz).squareRoot() { target = .item(o.id); break }
            var n: SCNNode? = h.node
            while let cur = n, (cur.name ?? "").isEmpty { n = cur.parent }
            guard let name = n?.name, let p = Pick3D.make(name: name, hit: h.worldCoordinates, eye: eye, plan: plan) else { continue }
            target = p; hitY = Double(h.worldCoordinates.y) * 100
            break
        }
        if target == nil, let o = hole { target = .item(o.id) }
        switch target {
        case .furniture(let id)?:
            guard let f = plan.furniture.first(where: { $0.id == id }) else { return false }
            editor.selection = .furniture(id)
            var g = Grab3D(kind: .furniture, id: id, start: v)
            g.h = min(max(hitY, 0), 300)
            if let p = floor3D(v, h: g.h) { g.off = f.pos - p }
            grab3D = g
        case .item(let id)?:
            guard let i = plan.items.first(where: { $0.id == id }) else { return false }
            editor.selection = .item(id)
            if i.kind == .lamp {
                var g = Grab3D(kind: .lamp, id: id, start: v)
                g.h = i.isSpot ? plan.wallHeight : i.elevation
                if let p = floor3D(v, h: g.h) { g.off = i.pos - p }
                grab3D = g
            } else {
                var g = Grab3D(kind: .wallItem, id: id, start: v)
                if let w = plan.wall(i.wallID), let a = along3D(v, wall: w) { g.dT = i.t - a.t; g.grabY = a.y - i.elevation }
                grab3D = g
            }
        default: return false
        }
        return true
    }

    func editDrag3D(at v: CGPoint, alt: Bool) {
        guard var g = grab3D, let plan = editor.plan else { return }
        if !g.moved {
            guard hypot(v.x - g.start.x, v.y - g.start.y) >= 4 else { return }
            g.moved = true
            editor.snapshot()
            dragging3D = true
        }
        var info = ""
        switch g.kind {
        case .furniture:
            guard let p = floor3D(v, h: g.h) else { break }
            var stuck = false, name = ""
            editor.edit(undoable: false) { pl in
                guard let k = pl.furniture.firstIndex(where: { $0.id == g.id }) else { return }
                stuck = Move3D.placeFurniture(&pl.furniture[k], at: p + g.off, in: pl) != nil
                name = pl.furniture[k].name
            }
            info = name + (stuck ? " · collé au mur" : "")
        case .lamp:
            guard let p = floor3D(v, h: g.h) else { break }
            editor.edit(undoable: false) { pl in
                guard let k = pl.items.firstIndex(where: { $0.id == g.id }) else { return }
                Move3D.placeLamp(&pl.items[k], at: p + g.off)
            }
            info = plan.items.first(where: { $0.id == g.id })?.isSpot == true ? "Spot encastré" : "Lampe"
        case .wallItem:
            guard let it = plan.items.first(where: { $0.id == g.id }) else { break }
            let cur = plan.wall(it.wallID)
            let a = cur.flatMap { along3D(v, wall: $0) }, u = wallUnder3D(v, in: plan)
            var target: (w: Wall, t: Double, y: Double, side: Double?)?
            if let u = u, u.id != it.wallID, a == nil || !a!.inside || u.dist < a!.dist - 0.05, let w = plan.wall(u.id) {
                // un autre mur devant celui-ci (ou le pointeur a quitté ce mur) : l'élément passe dessus
                target = (w, u.t, u.y, u.side)
                g.dT = 0; g.grabY = it.kind.isOpening ? it.height / 2 : 0
            } else if let a = a, let w = cur {
                target = (w, a.t + g.dT, a.y, u?.id == w.id ? u?.side : nil)
            }
            guard let tg = target else { break }
            let grabY = g.grabY
            editor.edit(undoable: false) { pl in
                guard let k = pl.items.firstIndex(where: { $0.id == g.id }) else { return }
                Move3D.placeOnWall(&pl.items[k], wall: tg.w, t: tg.t, y: tg.y, side: tg.side, height: alt, grabY: grabY)
            }
            if let i = editor.plan?.items.first(where: { $0.id == g.id }), let w = editor.plan?.wall(i.wallID) {
                let half = i.kind.isOpening ? i.width / 2 : 0
                info = "\(i.kind.label) · à \(Int((i.t - half).rounded())) cm du bout du mur (\(Int((w.length - i.t - half).rounded())) cm de l'autre) · hauteur \(Int(i.elevation.rounded())) cm"
            }
        }
        grab3D = g
        if !info.isEmpty { bar3D.flash(info, keep: true) }
    }

    func editUp3D() {
        guard let g = grab3D else { return }
        grab3D = nil
        if dragging3D { dragging3D = false; rebuild3D() }
        if g.moved { bar3D.flash(bar3D.hint.stringValue) }
    }
}
