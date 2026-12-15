import Foundation

/// Types de fenêtres (v1.59) : même code que web/js/windows.js sur le site.
/// Une fenêtre garde son type dans `style` (nil = battante 2 vantaux, comme les fichiers d'avant la v1.59),
/// `side` = côté où elle s'ouvre (l'intérieur), `hand` = côté des gonds d'une fenêtre à 1 vantail (comme une porte, voir Doors).
enum Windows {
    struct WindowType {
        let id: String, name: String, w: Double, h: Double, e: Double
        var swing = 0, tilt = false, slide = false, fixed = false, low = false, transom = false, sash = false   // transom, sash : v1.60
    }
    static let types: [WindowType] = [
        WindowType(id: "", name: "Battante 2 vantaux", w: 100, h: 115, e: 95, swing: 2),
        WindowType(id: "battant1", name: "Battante 1 vantail", w: 60, h: 95, e: 110, swing: 1),
        WindowType(id: "oscillo", name: "Oscillo-battante", w: 80, h: 125, e: 90, swing: 1, tilt: true),
        WindowType(id: "soufflet", name: "À soufflet", w: 80, h: 50, e: 160, tilt: true),
        WindowType(id: "coulissante", name: "Coulissante", w: 140, h: 125, e: 90, slide: true),
        WindowType(id: "fixe", name: "Fixe", w: 100, h: 100, e: 100, fixed: true),
        WindowType(id: "porte-fenetre", name: "Porte-fenêtre", w: 120, h: 215, e: 0, swing: 2, low: true),
        WindowType(id: "baie", name: "Baie vitrée coulissante", w: 240, h: 215, e: 0, slide: true, low: true),
        // v1.60
        WindowType(id: "oscillo2", name: "Oscillo-battante 2 vantaux", w: 120, h: 135, e: 85, swing: 2, tilt: true),
        WindowType(id: "imposte", name: "Battante avec imposte", w: 100, h: 160, e: 70, swing: 2, transom: true),
        WindowType(id: "guillotine", name: "À guillotine", w: 80, h: 140, e: 85, fixed: true, sash: true),
        WindowType(id: "porte-fenetre1", name: "Porte-fenêtre 1 vantail", w: 80, h: 215, e: 0, swing: 1, low: true),
        WindowType(id: "baie-galandage", name: "Baie à galandage", w: 200, h: 215, e: 0, slide: true, low: true),
    ]
    /// Famille (v1.60) : pour ranger le menu « Type » (comme windowFamily du site).
    static func family(_ id: String) -> String {
        switch id {
        case "", "battant1", "oscillo", "oscillo2", "imposte", "soufflet": return "Battantes"
        case "coulissante", "guillotine": return "Coulissantes"
        case "fixe": return "Fixes"
        case "porte-fenetre", "porte-fenetre1", "baie", "baie-galandage": return "Portes-fenêtres et baies"
        default: return "Autres"
        }
    }
    static func type(_ i: Item) -> WindowType { types.first { $0.id == (i.style ?? "") } ?? types[0] }
    /// « Fenêtre battante 2 vantaux », « Porte-fenêtre », « Baie vitrée coulissante »… (métrés, titre du panneau).
    static func label(_ i: Item) -> String {
        let t = type(i)
        return t.low ? t.name : "Fenêtre " + t.name.prefix(1).lowercased() + t.name.dropFirst()
    }
    static func hasHand(_ i: Item) -> Bool { type(i).swing == 1 }
    static func hasSide(_ i: Item) -> Bool { !type(i).fixed && !type(i).slide }
    static func hand(_ i: Item) -> Double { i.hand == -1 ? -1 : 1 }
    static func side(_ i: Item) -> Double { i.side == -1 ? -1 : 1 }

    /// Type choisi pour les prochaines fenêtres posées avec l'outil (gardé pendant la session).
    static var lastStyle = ""
    static func applyLast(_ i: inout Item) { if !lastStyle.isEmpty { setType(&i, lastStyle, remember: false) } }

    /// Change le type : largeur, hauteur et allège suivent si elles étaient celles du type d'avant.
    static func setType(_ i: inout Item, _ id: String, remember: Bool = true) {
        let old = type(i), nw = types.first { $0.id == id } ?? types[0]
        if i.width.rounded() == old.w { i.width = nw.w }
        if i.height.rounded() == old.h { i.height = nw.h }
        if i.elevation.rounded() == old.e { i.elevation = nw.e }
        i.style = nw.id.isEmpty ? nil : nw.id
        if nw.swing != 1 { i.hand = nil }
        if remember { lastStyle = nw.id }
    }

    // MARK: symbole du plan
    enum Stroke { case frame, thin, arc, hidden }
    struct Part { var pts: [Pt]; var style: Stroke }

    /// Le symbole de la fenêtre sur le plan, en traits (cm du plan) : frame = dormant / vitrage, thin = vantail ouvert, flèche,
    /// arc = débattement (pointillé), hidden = bascule (tirets).
    static func symbol(_ w: Wall, _ i: Item) -> [Part] {
        let L = w.length, t0 = max(i.t - i.width / 2, 0), t1 = min(i.t + i.width / 2, L), W = t1 - t0
        let T = w.thickness, n = w.normal, d = w.dir, s = side(i), h = hand(i), ty = type(i), m = (t0 + t1) / 2
        func at(_ t: Double, _ off: Double) -> Pt { w.point(at: t) + n * off }
        var out: [Part] = []
        func push(_ pts: [Pt], _ st: Stroke) { out.append(Part(pts: pts, style: st)) }
        for t in [t0, t1] { push([at(t, T / 2), at(t, -T / 2)], .frame) }
        func swing(_ tH: Double, _ u: Double, _ r: Double) {
            let hinge = at(tH, s * T / 2)
            push([hinge, hinge + n * (s * r)], .thin)
            var arc: [Pt] = []
            for k in 0...16 { let a = Double(k) / 16 * .pi / 2; arc.append(hinge + d * (u * cos(a) * r) + n * (s * sin(a) * r)) }
            push(arc, .arc)
        }
        if ty.fixed { push([at(t0, 0), at(t1, 0)], .frame); return out }
        if ty.slide {
            push([at(t0, -2), at(m + 5, -2)], .frame); push([at(m - 5, 2), at(t1, 2)], .frame)
            func arr(_ ta: Double, _ tb: Double, _ off: Double) {
                let a = at(ta, off), b = at(tb, off), k: Double = tb > ta ? 1 : -1
                push([a, b], .thin)
                push([b + d * (-k * 5) + n * 3, b, b + d * (-k * 5) + n * (-3)], .thin)
            }
            arr(m - W * 0.15, m - W * 0.35, -T / 2 - 6); arr(m + W * 0.15, m + W * 0.35, T / 2 + 6)
            return out
        }
        for k in [-0.3, 0.3] { push([at(t0, k * T), at(t1, k * T)], .frame) }
        if ty.swing == 2 { swing(t0, 1, W / 2); swing(t1, -1, W / 2) }
        else if ty.swing == 1 { swing(h == 1 ? t0 : t1, h, W) }
        if ty.tilt {
            let o = s * (T / 2 + min(12, W / 5))
            push([at(t0 + 4, s * T / 2), at(t0 + 4, o), at(t1 - 4, o), at(t1 - 4, s * T / 2)], .hidden)
        }
        return out
    }

    // MARK: 3D
    /// La fenêtre en boîtes dans le repère du mur (comme Doors.parts) : mat "frame", "glass" ou "metal".
    static func parts(_ w: Wall, _ i: Item, _ t0: Double, _ t1: Double, _ y0: Double, _ y1: Double) -> [Doors.Box] {
        let s = side(i), h = hand(i), ty = type(i), m = (t0 + t1) / 2
        var out: [Doors.Box] = []
        func box(_ ta: Double, _ tb: Double, _ ya: Double, _ yb: Double, _ off: Double, _ dz: Double, _ mat: String = "frame") {
            if tb - ta > 0.2 && yb - ya > 0.2 { out.append(Doors.Box(t: (ta + tb) / 2, y: (ya + yb) / 2, off: off, dt: tb - ta, dy: yb - ya, dz: dz, mat: mat)) }
        }
        let fw: Double = ty.fixed ? 4 : 5, fd = 6.0
        func frame(_ a: Double, _ b: Double, _ ya: Double, _ yb: Double, _ off: Double, _ dz: Double, _ k: Double) {
            box(a, b, ya, ya + k, off, dz); box(a, b, yb - k, yb, off, dz); box(a, a + k, ya, yb, off, dz); box(b - k, b, ya, yb, off, dz)
        }
        func knob(_ t: Double, _ y: Double) { box(t - 1, t + 1, y - 7, y + 7, s * (fd / 2 + 1.2), 2.4, "metal") }
        let yk = ty.low ? y0 + 105 : (y0 + y1) / 2
        if ty.slide {
            frame(t0, t1, y0, y1, 0, fd + 4, 4)
            for (a, b, off) in [(t0 + 4, m + 3, -2.2), (m - 3, t1 - 4, 2.2)] {
                frame(a, b, y0 + 4, y1 - 4, off, 3, 5)
                box(a + 5, b - 5, y0 + 9, y1 - 9, off, 1, "glass")
            }
            box(m + 3 - 6, m + 3 - 4, yk - 10, yk + 10, -2.2 - 2.5, 1.5, "metal"); box(m - 3 + 4, m - 3 + 6, yk - 10, yk + 10, 2.2 + 2.5, 1.5, "metal")
            return out
        }
        frame(t0, t1, y0, y1, 0, fd, fw)
        if ty.low { box(t0 + fw, t1 - fw, y0 + fw, y0 + 18, 0, fd - 1) }   // soubassement de la porte-fenêtre
        box(t0 + fw, t1 - fw, ty.low ? y0 + 18 : y0 + fw, y1 - fw, 0, 2, "glass")
        let yt = ty.transom ? y1 - min(40, (y1 - y0) / 3) : y1   // imposte (v1.60)
        if ty.transom { box(t0 + fw, t1 - fw, yt - 3, yt + 3, 0, fd) }
        if ty.sash { let ym = (y0 + y1) / 2; box(t0 + fw, t1 - fw, ym - 2.5, ym + 2.5, 0, fd + 2); box(m - 5, m + 5, ym - 4, ym - 2.5, 3, 1.5, "metal") }
        if ty.swing == 2 { box(m - 3, m + 3, y0, yt, 0, fd); knob(m + 4.5, min(yk, yt - 15)) }
        else if ty.swing == 1 { knob(h == 1 ? t1 - fw - 3 : t0 + fw + 3, yk) }
        else if ty.tilt { box(m - 7, m + 7, y1 - fw - 3, y1 - fw - 1, s * (fd / 2 + 1.2), 2.4, "metal") }
        return out
    }

    /// Type IFC (IfcWindowTypePartitioningEnum).
    static func ifcPartitioning(_ i: Item) -> String { let t = type(i); return t.swing == 2 || t.slide ? "DOUBLE_PANEL_VERTICAL" : "SINGLE_PANEL" }
}
