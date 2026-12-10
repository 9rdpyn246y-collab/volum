// Elevation — façades nord / sud / est / ouest et coupe A-A générées depuis le plan (même calcul que web/js/elevation.js).
// Façade : le bâtiment vu de loin depuis ce côté (tous les étages, portes, fenêtres, toit).
// Coupe A-A : le bâtiment coupé à mi-profondeur (ligne est-ouest), vu vers le nord : murs coupés en noir, planchers, niveaux.
import Cocoa

enum Elevation {
    static let views: [(id: String, label: String)] = [("nord", "Façade nord"), ("sud", "Façade sud"), ("est", "Façade est"), ("ouest", "Façade ouest"), ("coupe", "Coupe A-A")]

    struct Shape { var kind: String; var d: Double; var pts: [(Double, Double)] }
    struct Level { var z: Double; var label: String? }
    struct Result { var shapes: [Shape]; var u0, u1, z0, z1: Double; var levels: [Level] }

    static func style(_ kind: String) -> (NSColor, NSColor) {
        let ink = Palette.ink
        switch kind {
        case "roof": return (NSColor(calibratedRed: 0.71, green: 0.38, blue: 0.29, alpha: 1), NSColor(calibratedRed: 0.43, green: 0.20, blue: 0.14, alpha: 1))
        case "window": return (NSColor(calibratedRed: 0.81, green: 0.89, blue: 0.97, alpha: 1), ink)
        case "door": return (NSColor(calibratedRed: 0.73, green: 0.54, blue: 0.35, alpha: 1), ink)
        case "cut": return (ink, ink)
        case "slab": return (Palette.dim, ink)
        case "ground": return (NSColor(calibratedRed: 0.86, green: 0.92, blue: 0.82, alpha: 1), NSColor(calibratedRed: 0.37, green: 0.54, blue: 0.31, alpha: 1))
        default: return (NSColor(calibratedRed: 0.96, green: 0.945, blue: 0.92, alpha: 1), ink)
        }
    }

    static func rect(_ u0: Double, _ u1: Double, _ z0: Double, _ z1: Double) -> [(Double, Double)] { [(u0, z0), (u1, z0), (u1, z1), (u0, z1)] }

    /// Formes 2D (u horizontal, z vertical, en cm) de la vue, de la plus lointaine à la plus proche.
    static func shapes(_ project: Project, _ plan: Plan, view: String) -> Result? {
        let list: [Plan] = plan.level != nil ? Building.levels(project) : [plan]
        let all = list.map { ($0, Building.elevation(of: $0, in: project)) }
        let bs = all.compactMap { $0.0.bounds }
        guard !bs.isEmpty else { return nil }
        let cy = ((bs.map { $0.min.y }.min() ?? 0) + (bs.map { $0.max.y }.max() ?? 0)) / 2
        func U(_ q: Pt) -> Double {
            switch view { case "nord": return -q.x; case "est": return -q.y; case "ouest": return q.y; default: return q.x }
        }
        func D(_ q: Pt) -> Double {
            switch view { case "nord": return q.y; case "sud": return -q.y; case "est": return -q.x; case "ouest": return q.x; default: return cy - q.y }
        }
        let minZ = all.map(\.1).min() ?? 0
        var out: [Shape] = []
        var levels: [Level] = []
        // terrain (v1.26) : bande verte autour de la maison (3 m de chaque côté), derrière tout le reste
        if let t = Terrains.of(plan, in: project) {
            let base = all.first { ($0.0.level ?? 0) == 0 }?.0 ?? plan
            let c = Terrains.center(base)
            if let bb = base.bounds {
                var q: [[Double]]
                if view == "coupe" {
                    let x0 = bb.min.x - 300, x1 = bb.max.x + 300
                    q = [[x0, t.height(at: Pt(x: x0, y: cy), center: c)], [x1, t.height(at: Pt(x: x1, y: cy), center: c)]]
                } else {
                    let cs = [Pt(x: bb.min.x - 300, y: bb.min.y - 300), Pt(x: bb.max.x + 300, y: bb.min.y - 300), Pt(x: bb.max.x + 300, y: bb.max.y + 300), Pt(x: bb.min.x - 300, y: bb.max.y + 300)]
                    q = cs.map { [U($0), t.height(at: $0, center: c)] }
                }
                let hull = convexHull(q.flatMap { [[$0[0], $0[1]], [$0[0], $0[1] - 40]] })
                if hull.count >= 3 { out.append(Shape(kind: "ground", d: 1e9, pts: hull.map { ($0[0], $0[1]) })) }
            }
        }
        var top = 0.0
        for (p, z0) in all {
            levels.append(Level(z: z0, label: p.level.map { Building.levelName($0) } ?? p.name))
            top = max(top, z0 + p.wallHeight)
            for w in p.walls {
                let L = w.length; guard L >= 1 else { continue }
                let n = w.normal * (w.thickness / 2)
                let corners = [w.a + n, w.b + n, w.b - n, w.a - n]
                if view == "coupe" {
                    var xs: [Double] = []
                    for k in 0..<4 {
                        let a = corners[k], c = corners[(k + 1) % 4]
                        if (a.y - cy) * (c.y - cy) < 0 || a.y == cy { xs.append(a.y == c.y ? a.x : a.x + (c.x - a.x) * (cy - a.y) / (c.y - a.y)) }
                    }
                    if xs.count >= 2 {
                        let u0 = xs.min()!, u1 = xs.max()!
                        var gaps: [(Double, Double)] = []
                        if abs(w.dir.y) > 1e-6 {
                            let tc = (cy - w.a.y) / w.dir.y
                            for i in p.items where i.wallID == w.id && i.kind.isOpening && abs(i.t - tc) <= i.width / 2 {
                                gaps.append((z0 + i.elevation, z0 + i.elevation + i.height))
                            }
                        }
                        var z = z0
                        for g in gaps.sorted(by: { $0.0 < $1.0 }) {
                            if g.0 > z { out.append(Shape(kind: "cut", d: -1, pts: rect(u0, u1, z, g.0))) }
                            z = max(z, g.1)
                        }
                        if z < z0 + w.height { out.append(Shape(kind: "cut", d: -1, pts: rect(u0, u1, z, z0 + w.height))) }
                        continue
                    }
                    if corners.contains(where: { D($0) < 0 }) { continue }
                }
                let us = corners.map(U)
                let depth = corners.map(D).reduce(0, +) / 4
                let u0 = us.min()!, u1 = us.max()!
                out.append(Shape(kind: "wall", d: depth, pts: rect(u0, u1, z0, z0 + w.height)))
                guard u1 - u0 >= w.thickness * 1.5 else { continue }
                for i in p.items where i.wallID == w.id && i.kind.isOpening {
                    let t0 = max(i.t - i.width / 2, 0), t1 = min(i.t + i.width / 2, L)
                    let a = U(w.point(at: t0)), c = U(w.point(at: t1))
                    let e = z0 + (i.kind == .door ? 0 : i.elevation)
                    out.append(Shape(kind: i.kind == .door ? "door" : "window", d: depth - 0.01, pts: rect(min(a, c), max(a, c), e, e + i.height)))
                }
            }
            // poteaux et poutres (v1.23) : coupés en noir s'ils traversent la coupe
            for f in p.furniture where Structure.isStructure(f) {
                let cs = f.corners, us = cs.map(U), ys = cs.map(\.y)
                let e0 = z0 + Structure.base(of: f, in: p), e1 = e0 + f.height
                if view == "coupe" && ys.min()! <= cy && ys.max()! >= cy { out.append(Shape(kind: "cut", d: -1, pts: rect(us.min()!, us.max()!, e0, e1))); continue }
                if view == "coupe" && cs.contains(where: { D($0) < 0 }) { continue }
                let depth = cs.map(D).reduce(0, +) / 4
                out.append(Shape(kind: "wall", d: depth, pts: rect(us.min()!, us.max()!, e0, e1)))
            }
            // planchers entre les étages
            if !p.walls.isEmpty, all.count > 1, view == "coupe" || z0 > minZ {
                let cs = p.walls.flatMap { w -> [Pt] in let n = w.normal * (w.thickness / 2); return [w.a + n, w.a - n, w.b + n, w.b - n] }
                let us = cs.map(U)
                let front = cs.map(D).min() ?? 0
                out.append(Shape(kind: view == "coupe" ? "slab" : "wall", d: view == "coupe" ? -0.5 : front - 0.02, pts: rect(us.min()!, us.max()!, z0 - Structure.slab(of: p), z0)))
            }
            // toit
            if let kind = p.roof, let b = p.bounds {
                let over = 30.0 + (p.walls.map(\.thickness).max() ?? 15) / 2
                let x0 = b.min.x - over, x1 = b.max.x + over, y0 = b.min.y - over, y1 = b.max.y + over
                let h0 = z0 + p.wallHeight
                if kind == "plat" {
                    let cs = [Pt(x: x0, y: y0), Pt(x: x1, y: y0), Pt(x: x1, y: y1), Pt(x: x0, y: y1)]
                    let us = cs.map(U)
                    out.append(Shape(kind: "roof", d: cs.map(D).reduce(0, +) / 4, pts: rect(us.min()!, us.max()!, h0, h0 + 25)))
                } else {
                    let pitch = (p.roofPitch ?? 35) * .pi / 180
                    let alongX = (x1 - x0) >= (y1 - y0)
                    let half = alongX ? (y1 - y0) / 2 : (x1 - x0) / 2
                    let topZ = h0 + tan(pitch) * half
                    let cx = (x0 + x1) / 2, cyr = (y0 + y1) / 2
                    let inset = kind == "quatre-pans" ? half : 0
                    // sommets : (x, y du plan, hauteur)
                    let r1 = alongX ? (x0 + inset, cyr, topZ) : (cx, y0 + inset, topZ)
                    let r2 = alongX ? (x1 - inset, cyr, topZ) : (cx, y1 - inset, topZ)
                    let c00 = (x0, y0, h0), c10 = (x1, y0, h0), c11 = (x1, y1, h0), c01 = (x0, y1, h0)
                    let slopes = alongX ? [[c00, c10, r2, r1], [c01, r1, r2, c11]] : [[c00, r1, r2, c01], [c10, c11, r2, r1]]
                    let ends = alongX ? [[c00, r1, c01], [c10, c11, r2]] : [[c00, c10, r1], [c01, r2, c11]]
                    for (faces, k) in [(slopes, "roof"), (ends, "gable")] {
                        for f in faces {
                            let ds = f.map { D(Pt(x: $0.0, y: $0.1)) }
                            if view == "coupe" && ds.allSatisfy({ $0 < 0 }) { continue }
                            out.append(Shape(kind: k, d: ds.reduce(0, +) / Double(ds.count), pts: f.map { (U(Pt(x: $0.0, y: $0.1)), $0.2) }))
                        }
                    }
                }
            }
        }
        out.sort { $0.d > $1.d }
        let pts = out.flatMap(\.pts)
        guard !pts.isEmpty else { return nil }
        levels.append(Level(z: top, label: nil))
        var seen = Set<Int>()
        levels = levels.filter { seen.insert(Int($0.z.rounded())).inserted }
        return Result(shapes: out, u0: pts.map(\.0).min()!, u1: pts.map(\.0).max()!, z0: min(0, pts.map(\.1).min()!), z1: pts.map(\.1).max()!, levels: levels)
    }

    /// Dessine la vue dans le cadre (vue retournée : y vers le bas).
    static func draw(_ ev: Result?, in r: CGRect, title: String? = nil) {
        let font: (CGFloat, NSFont.Weight) -> NSFont = { NSFont.systemFont(ofSize: $0, weight: $1) }
        if let t = title {
            (t as NSString).draw(at: CGPoint(x: r.minX + 8, y: r.minY + 6), withAttributes: [.font: font(13, .semibold), .foregroundColor: Palette.ink])
        }
        guard let ev = ev else {
            ("Rien à montrer : dessine d'abord des murs." as NSString).draw(at: CGPoint(x: r.minX + 10, y: r.minY + 30), withAttributes: [.font: font(12, .regular), .foregroundColor: Palette.dim])
            return
        }
        let mL: CGFloat = 104, mR: CGFloat = 20, mT: CGFloat = title == nil ? 16 : 34, mB: CGFloat = 30
        let k = min((r.width - mL - mR) / CGFloat(max(ev.u1 - ev.u0, 50)), (r.height - mT - mB) / CGFloat(max(ev.z1 - ev.z0, 50)))
        let ox = r.minX + mL + ((r.width - mL - mR) - CGFloat(ev.u1 - ev.u0) * k) / 2
        let oy = r.maxY - mB
        func V(_ u: Double, _ z: Double) -> CGPoint { CGPoint(x: ox + CGFloat(u - ev.u0) * k, y: oy - CGFloat(z - ev.z0) * k) }
        // sol
        let g = NSBezierPath()
        g.move(to: CGPoint(x: max(V(ev.u0 - 100, 0).x, r.minX + mL - 20), y: V(0, 0).y))
        g.line(to: CGPoint(x: min(V(ev.u1 + 100, 0).x, r.maxX - 6), y: V(0, 0).y))
        Palette.ink.setStroke(); g.lineWidth = 1.5; g.stroke()
        for s in ev.shapes {
            let (fill, stroke) = style(s.kind)
            let p = NSBezierPath()
            for (i, q) in s.pts.enumerated() { if i == 0 { p.move(to: V(q.0, q.1)) } else { p.line(to: V(q.0, q.1)) } }
            p.close()
            fill.setFill(); p.fill()
            stroke.setStroke(); p.lineWidth = s.kind == "cut" ? 1 : 0.8; p.stroke()
            if s.kind == "window", s.pts.count == 4 {
                let a = V(s.pts[0].0, s.pts[0].1), c = V(s.pts[2].0, s.pts[2].1)
                let m = NSBezierPath(); m.move(to: CGPoint(x: (a.x + c.x) / 2, y: a.y)); m.line(to: CGPoint(x: (a.x + c.x) / 2, y: c.y))
                m.lineWidth = 0.6; m.stroke()
            }
        }
        // niveaux
        let small: [NSAttributedString.Key: Any] = [.font: font(10, .regular), .foregroundColor: Palette.ink]
        let dim: [NSAttributedString.Key: Any] = [.font: font(10, .regular), .foregroundColor: Palette.dim]
        for l in ev.levels {
            let vy = V(0, l.z).y, lx = r.minX + mL - 8
            let t = NSBezierPath(); t.move(to: CGPoint(x: lx, y: vy)); t.line(to: CGPoint(x: lx - 5, y: vy - 6)); t.line(to: CGPoint(x: lx + 5, y: vy - 6)); t.close()
            Palette.accent.setFill(); t.fill()
            let txt = ((l.z >= 0 ? "+" : "") + String(format: "%.2f", l.z / 100).replacingOccurrences(of: ".", with: ",")) as NSString
            let ts = txt.size(withAttributes: small)
            txt.draw(at: CGPoint(x: lx - 8 - ts.width, y: vy - 3 - ts.height / 2), withAttributes: small)
            if let lab = l.label as NSString? {
                let ls = lab.size(withAttributes: dim)
                lab.draw(at: CGPoint(x: lx - 8 - ls.width, y: vy + 8 - ls.height / 2), withAttributes: dim)
            }
        }
    }

    /// Test anti-plantage : les 5 vues d'un projet.
    /// Enveloppe convexe de points [u, z].
    static func convexHull(_ pts: [[Double]]) -> [[Double]] {
        let p = pts.sorted { $0[0] != $1[0] ? $0[0] < $1[0] : $0[1] < $1[1] }
        guard p.count >= 3 else { return p }
        func cr(_ o: [Double], _ a: [Double], _ b: [Double]) -> Double { (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]) }
        var lo: [[Double]] = [], up: [[Double]] = []
        for q in p { while lo.count >= 2 && cr(lo[lo.count - 2], lo[lo.count - 1], q) <= 0 { lo.removeLast() }; lo.append(q) }
        for q in p.reversed() { while up.count >= 2 && cr(up[up.count - 2], up[up.count - 1], q) <= 0 { up.removeLast() }; up.append(q) }
        return Array(lo.dropLast()) + Array(up.dropLast())
    }

    static func selfTest(_ project: Project, _ plan: Plan) -> String? {
        var n = 0
        for v in views {
            guard let r = shapes(project, plan, view: v.id) else { return "\(v.label) vide" }
            n += r.shapes.count
        }
        print("SMOKE façades et coupe : \(n) formes")
        return nil
    }
}

/// La fenêtre « Façades et coupe » : 5 onglets.
final class ElevationView: NSView {
    var view: String = UserDefaults.standard.string(forKey: "VolumFacade") ?? "sud" { didSet { UserDefaults.standard.set(view, forKey: "VolumFacade"); needsDisplay = true } }
    override var isFlipped: Bool { true }
    // v1.35 : une façade est une feuille de dessin : toujours claire, même en mode sombre
    override func viewWillMove(toWindow w: NSWindow?) { super.viewWillMove(toWindow: w); appearance = NSAppearance(named: .aqua) }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill(); bounds.fill()
        let ed = Editor.shared
        guard let plan = ed.plan else { return }
        Elevation.draw(Elevation.shapes(ed.project, plan, view: view), in: bounds.insetBy(dx: 8, dy: 8))
    }
}

final class ElevationWindow: NSObject {
    static var shared: ElevationWindow?
    let window: NSWindow
    let canvas = ElevationView()
    let seg = NSSegmentedControl(labels: Elevation.views.map(\.label), trackingMode: .selectOne, target: nil, action: nil)

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = "Façades et coupe"
        window.isReleasedWhenClosed = false
        seg.target = self; seg.action = #selector(pick)
        seg.selectedSegment = Elevation.views.firstIndex { $0.id == canvas.view } ?? 1
        let info = NSTextField(labelWithString: "Générées depuis le plan : tous les étages, les portes, les fenêtres et le toit. La coupe A-A passe au milieu du bâtiment, d'est en ouest.")
        info.textColor = .secondaryLabelColor; info.font = .systemFont(ofSize: 11)
        let stack = NSStackView(views: [seg, info, canvas])
        stack.orientation = .vertical; stack.alignment = .centerX; stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        canvas.translatesAutoresizingMaskIntoConstraints = false
        canvas.setContentHuggingPriority(.defaultLow, for: .vertical)
        window.contentView = stack
        canvas.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        window.center()
        Editor.shared.observers.append { [weak self] _ in self?.canvas.needsDisplay = true }
    }
    @objc func pick() { canvas.view = Elevation.views[max(seg.selectedSegment, 0)].id }

    static func show() {
        if shared == nil { shared = ElevationWindow() }
        shared?.canvas.needsDisplay = true
        shared?.window.makeKeyAndOrderFront(nil)
    }
}
