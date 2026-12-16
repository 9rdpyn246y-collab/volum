import Foundation

/// Types de portes (v1.50) : même code que web/js/doors.js sur le site.
/// Une porte garde son type dans `style` (nil = simple battant, comme les fichiers d'avant la v1.50),
/// `side` = côté où elle s'ouvre (battant) ou côté du rail (coulissante en applique),
/// `hand` = côté des gonds / côté où elle se range en coulissant (1 = début du mur, -1 = fin ; nil = 1),
/// `leaf` = largeur du vantail principal d'une porte double battant (nil = moitié).
enum Doors {
    struct DoorType {
        let id: String, name: String, w: Double, h: Double
        var swing = false, leaf = false, both = false, slide = false, two = false, pocket = false, fold = false, garage = false
        var front = false, glass = false, grid = false   // v1.60 : porte d'entrée, porte vitrée, petits bois (atelier)
    }
    static let types: [DoorType] = [
        DoorType(id: "battant", name: "Simple battant", w: 83, h: 204, swing: true),
        DoorType(id: "double", name: "Double battant", w: 140, h: 204, swing: true, leaf: true),
        DoorType(id: "va-et-vient", name: "Va-et-vient", w: 83, h: 204, swing: true, both: true),
        DoorType(id: "coulissante", name: "Coulissante en applique", w: 83, h: 204, slide: true),
        DoorType(id: "coulissante-double", name: "Coulissante double", w: 160, h: 204, slide: true, two: true),
        DoorType(id: "galandage", name: "À galandage", w: 83, h: 204, pocket: true),
        DoorType(id: "galandage-double", name: "Galandage double", w: 160, h: 204, two: true, pocket: true),
        // v1.60
        DoorType(id: "entree", name: "Porte d'entrée", w: 90, h: 215, swing: true, front: true),
        DoorType(id: "vitree", name: "Porte vitrée", w: 83, h: 204, swing: true, glass: true),
        DoorType(id: "atelier", name: "Porte atelier (verrière)", w: 83, h: 204, swing: true, glass: true, grid: true),
        DoorType(id: "double-vitree", name: "Double porte vitrée", w: 140, h: 204, swing: true, leaf: true, glass: true),
        DoorType(id: "pliante", name: "Pliante (accordéon)", w: 80, h: 204, fold: true),
        DoorType(id: "garage", name: "Porte de garage", w: 240, h: 200, garage: true),
    ]
    /// Famille (v1.60) : pour ranger le menu « Type » (comme doorFamily du site).
    static func family(_ id: String) -> String {
        switch id {
        case "battant", "double", "va-et-vient", "entree": return "Battantes"
        case "vitree", "double-vitree", "atelier": return "Vitrées"
        case "coulissante", "coulissante-double", "galandage", "galandage-double": return "Coulissantes"
        default: return "Autres"
        }
    }
    static func type(_ i: Item) -> DoorType { types.first { $0.id == i.style } ?? types[0] }
    /// « Porte coulissante en applique », « Porte de garage »… (métrés, titre du panneau).
    static func label(_ i: Item) -> String {
        let t = type(i)
        return t.garage ? t.name : "Porte " + t.name.prefix(1).lowercased() + t.name.dropFirst()
    }
    static func hand(_ i: Item) -> Double { i.hand == -1 ? -1 : 1 }
    static func side(_ i: Item) -> Double { i.side == -1 ? -1 : 1 }

    /// Type choisi pour les prochaines portes posées avec l'outil (gardé pendant la session).
    static var lastStyle = ""
    static func applyLast(_ i: inout Item) { if !lastStyle.isEmpty { setType(&i, lastStyle, remember: false) } }

    /// Change le type : la largeur et la hauteur suivent si elles étaient celles du type d'avant.
    static func setType(_ i: inout Item, _ id: String, remember: Bool = true) {
        let old = type(i), nw = types.first { $0.id == id } ?? types[0]
        if i.width.rounded() == old.w { i.width = nw.w }
        if i.height.rounded() == old.h { i.height = nw.h }
        i.style = nw.id == "battant" ? nil : nw.id
        if !nw.leaf { i.leaf = nil }
        if remember { lastStyle = nw.id == "battant" ? "" : nw.id }
    }

    /// Largeur du vantail principal (double battant).
    static func mainLeaf(_ i: Item) -> Double { min(max(i.leaf ?? i.width / 2, 20), max(i.width - 20, 20)) }

    // MARK: gauche / droite (y vers le bas, comme le plan à l'écran)
    /// « gauche » ou « droite » : gonds vus depuis le côté où l'on pousse (battant), ou sens où elle coulisse vue depuis le côté du rail.
    static func handOf(_ w: Wall, _ i: Item) -> String {
        let t = type(i), s = side(i)
        let toHinge = w.dir * (-hand(i))
        let facing = t.swing || t.fold ? w.normal * s : w.normal * (-s)
        let right = Pt(x: -facing.y, y: facing.x)
        return toHinge.x * right.x + toHinge.y * right.y > 0 ? "droite" : "gauche"
    }
    static func setHand(_ w: Wall, _ i: inout Item, _ lr: String) {
        i.hand = nil
        if handOf(w, i) != lr { i.hand = -1 }
    }
    static func hasHand(_ i: Item) -> Bool { let t = type(i); return !t.two && !t.garage }
    static func hasSide(_ i: Item) -> Bool { let t = type(i); return !t.pocket && !t.both }

    // MARK: symbole du plan
    enum Stroke { case leaf, arc, hidden, thin, cut }
    struct Part { var pts: [Pt]; var style: Stroke }

    /// Le symbole de la porte sur le plan, en traits (cm du plan).
    /// leaf = vantail (trait épais), arc = débattement (pointillé), hidden = caché / position ouverte (tirets), thin = rail, flèche,
    /// cut = creux du galandage dans le mur (surface à vider, à dessiner en premier, pas de trait).
    static func symbol(_ w: Wall, _ i: Item) -> [Part] {
        let L = w.length, t0 = max(i.t - i.width / 2, 0), t1 = min(i.t + i.width / 2, L), W = t1 - t0
        let T = w.thickness, n = w.normal, d = w.dir, s = side(i), h = hand(i), ty = type(i)
        func at(_ t: Double, _ off: Double) -> Pt { w.point(at: t) + n * off }
        var out: [Part] = []
        func push(_ pts: [Pt], _ st: Stroke) { out.append(Part(pts: pts, style: st)) }
        func rect(_ ta: Double, _ tb: Double, _ oa: Double, _ ob: Double) -> [Pt] { [at(ta, oa), at(tb, oa), at(tb, ob), at(ta, ob), at(ta, oa)] }
        func arrow(_ ta: Double, _ tb: Double, _ off: Double) {
            let a = at(ta, off), b = at(tb, off), k: Double = tb > ta ? 1 : -1
            push([a, b], .thin)
            push([b + d * (-k * 6) + n * 4, b, b + d * (-k * 6) + n * (-4)], .thin)
        }
        func swing(_ tH: Double, _ u: Double, _ r: Double, _ sd: Double, _ off: Double) {
            let hinge = at(tH, off)
            push([hinge, hinge + n * (sd * r)], .leaf)
            var arc: [Pt] = []
            for k in 0...16 { let a = Double(k) / 16 * .pi / 2; arc.append(hinge + d * (u * cos(a) * r) + n * (sd * sin(a) * r)) }
            push(arc, .arc)
        }
        let tS = h == 1 ? t0 : t1, tE = h == 1 ? t1 : t0, m = (t0 + t1) / 2
        switch ty.id {
        case "double", "double-vitree":
            let a = min(mainLeaf(i), W - 5)
            swing(tS, h, a, s, s * T / 2); swing(tE, -h, W - a, s, s * T / 2)
        case "va-et-vient":
            swing(tS, h, W, 1, 0); swing(tS, h, W, -1, 0)
        case "coulissante", "coulissante-double":
            let o0 = s * (T / 2 + 1), o1 = s * (T / 2 + 5), rail = s * (T / 2 + 7)
            if ty.two {
                push(rect(t0 - 5, m, o0, o1), .leaf); push(rect(m, t1 + 5, o0, o1), .leaf)
                push(rect(t0 - W / 2 - 5, t0, o0, o1), .hidden); push(rect(t1, t1 + W / 2 + 5, o0, o1), .hidden)
                push([at(t0 - W / 2 - 5, rail), at(t1 + W / 2 + 5, rail)], .thin)
                arrow(m - 4, m - min(W / 4, 30), s * (T / 2 + 14)); arrow(m + 4, m + min(W / 4, 30), s * (T / 2 + 14))
            } else {
                push(rect(t0 - 5, t1 + 5, o0, o1), .leaf)
                let a = h == 1 ? t0 - W : t1, b = h == 1 ? t0 + 5 : t1 + W
                push(rect(h == 1 ? t0 - W - 5 : t1 - 5, h == 1 ? t0 + 5 : t1 + W + 5, o0, o1), .hidden)
                push([at(min(a, t0) - 5, rail), at(max(b, t1) + 5, rail)], .thin)
                arrow(m + h * min(W / 4, 25), m - h * min(W / 4, 25), s * (T / 2 + 14))
            }
        case "galandage", "galandage-double":
            let half = min(2.5, T / 2 - 0.5), skin = max(T / 2 - 1.5, half + 0.5)
            if ty.two {
                out.insert(contentsOf: [Part(pts: rect(t0 - W / 2, t0, -skin, skin), style: .cut), Part(pts: rect(t1, t1 + W / 2, -skin, skin), style: .cut)], at: 0)
                push(rect(t0, m - 0.5, -2, 2), .leaf); push(rect(m + 0.5, t1, -2, 2), .leaf)
                for o in [-half, half] { push([at(t0 - W / 2, o), at(t0, o)], .hidden); push([at(t1, o), at(t1 + W / 2, o)], .hidden) }
                arrow(m - 4, m - min(W / 4, 30), T / 2 + 10); arrow(m + 4, m + min(W / 4, 30), T / 2 + 10)
            } else {
                out.insert(Part(pts: rect(min(tS, tS - h * W), max(tS, tS - h * W), -skin, skin), style: .cut), at: 0)
                push(rect(t0, t1, -2, 2), .leaf)
                for o in [-half, half] { push([at(tS - h * W, o), at(tS, o)], .hidden) }
                arrow(m + h * min(W / 4, 25), m - h * min(W / 4, 25), s * (T / 2 + 10))
            }
        case "pliante":
            let N = folds(W), pw = W / Double(N), dep = min(pw * 0.55, 14)
            push((0...N).map { k in at(tS + h * Double(k) * pw, s * (T / 2 + (k % 2 == 1 ? dep : 0))) }, .leaf)
            push([at(tS, s * T / 2), at(tE, s * T / 2)], .arc)
        case "garage":
            push(rect(t0, t1, -2, 2), .leaf)
            let D = min(max(i.height, 150), 300)
            push(rect(t0, t1, s * T / 2, s * (T / 2 + D)), .hidden)
            push([at(t0, s * (T / 2 + D)), at(t1, s * T / 2)], .hidden)
        default:
            swing(tS, h, W, s, s * T / 2)
        }
        return out
    }
    /// Nombre de panneaux d'une porte pliante (pair, au moins 2).
    static func folds(_ W: Double) -> Int { let n = Int((W / 22).rounded()) & ~1; return max(2, n == 0 ? 2 : n) }

    // MARK: 3D
    /// Une boîte de la porte dans le repère du mur : t (le long du mur), y (hauteur), off (vers la normale), dt / dy / dz (tailles), en cm.
    struct Box { var t, y, off, dt, dy, dz: Double; var mat: String }
    /// La porte en 3D. mat : "door" (bois), "garage" (tôle laquée), "groove" (rainures), "metal" (poignée, rail).
    static func parts(_ w: Wall, _ i: Item, _ t0: Double, _ t1: Double, _ y0: Double, _ y1: Double) -> [Box] {
        let T = w.thickness, s = side(i), h = hand(i), ty = type(i), W = t1 - t0, Hh = y1 - y0
        var out: [Box] = []
        func box(_ ta: Double, _ tb: Double, _ ya: Double, _ yb: Double, _ off: Double, _ dz: Double, _ mat: String = "door") {
            if tb - ta > 0.2 && yb - ya > 0.2 { out.append(Box(t: (ta + tb) / 2, y: (ya + yb) / 2, off: off, dt: tb - ta, dy: yb - ya, dz: dz, mat: mat)) }
        }
        func knob(_ t: Double, _ off: Double) { box(t - 6, t + 6, y0 + 99, y0 + 101.5, off, 3, "metal") }
        let tS = h == 1 ? t0 : t1, tE = h == 1 ? t1 : t0, m = (t0 + t1) / 2
        // vantail vitré (v1.60) : cadre + vitre (+ petits bois façon atelier)
        func glassLeaf(_ a: Double, _ b: Double) {
            let k: Double = ty.grid ? 4 : 10, fm = ty.grid ? "groove" : "door", yb: Double = ty.grid ? 4 : 22
            box(a, b, y0, y0 + yb, 0, 4, fm); box(a, b, y1 - 0.5 - k, y1 - 0.5, 0, 4, fm)
            box(a, a + k, y0, y1 - 0.5, 0, 4, fm); box(b - k, b, y0, y1 - 0.5, 0, 4, fm)
            box(a + k, b - k, y0 + yb, y1 - 0.5 - k, 0, 1.5, "glass")
            if ty.grid {
                for r in 1..<4 { let y = y0 + 4 + Double(r) * (Hh - 8.5) / 4; box(a + k, b - k, y - 1, y + 1, 0, 3, "groove") }
                let tm = (a + b) / 2; box(tm - 1, tm + 1, y0 + 4, y1 - 0.5 - k, 0, 3, "groove")
            }
        }
        func leaf(_ p: Double, _ q: Double) { if ty.glass { glassLeaf(p, q) } else { box(p, q, y0, y1 - 0.5, 0, 4) } }
        switch ty.id {
        case "double", "double-vitree":
            let a = min(mainLeaf(i), W - 5), tm = tS + h * a
            leaf(min(tS, tm) + 1, max(tS, tm) - 0.3)
            leaf(min(tE, tm) + 0.3, max(tE, tm) - 1)
            for o in [-3.5, 3.5] { knob(tm - h * 8, o) }
        case "coulissante", "coulissante-double":
            let off = s * (T / 2 + 3)
            if ty.two { box(t0 - 5, m - 0.3, y0, y1 + 3, off, 4); box(m + 0.3, t1 + 5, y0, y1 + 3, off, 4) }
            else { box(t0 - 5, t1 + 5, y0, y1 + 3, off, 4) }
            let r0 = ty.two ? t0 - W / 2 - 5 : (h == 1 ? t0 - W - 5 : t0 - 5), r1 = ty.two ? t1 + W / 2 + 5 : (h == 1 ? t1 + 5 : t1 + W + 5)
            box(r0, r1, y1 + 4, y1 + 9, off, 6, "metal")
            func grip(_ t: Double) { box(t - 1, t + 1, y0 + 85, y0 + 125, s * (T / 2 + 6), 2, "metal") }
            if ty.two { grip(m - 8); grip(m + 8) } else { grip(tE - h * 8) }
        case "galandage", "galandage-double":
            if ty.two {
                box(t0 + 1, m - 0.3, y0, y1 - 0.5, 0, 4); box(m + 0.3, t1 - 1, y0, y1 - 0.5, 0, 4)
                for o in [-2.2, 2.2] { box(m - 5, m - 3, y0 + 95, y0 + 110, o, 0.6, "metal"); box(m + 3, m + 5, y0 + 95, y0 + 110, o, 0.6, "metal") }
            } else {
                box(t0 + 1, t1 - 1, y0, y1 - 0.5, 0, 4)
                for o in [-2.2, 2.2] { box(tE - h * 6 - 1, tE - h * 6 + 1, y0 + 95, y0 + 110, o, 0.6, "metal") }
            }
        case "pliante":
            let N = folds(W), pw = (W - 2) / Double(N)
            for k in 0..<N { box(t0 + 1 + Double(k) * pw + 0.3, t0 + 1 + Double(k + 1) * pw - 0.3, y0, y1 - 0.5, (k % 2 == 1 ? 1 : -1) * 0.8, 3) }
            for o in [-2.5, 2.5] { knob(tE - h * 6, o) }
        case "garage":
            box(t0 + 1, t1 - 1, y0, y1 - 0.5, 0, 4, "garage")
            let n = max(3, Int((Hh / 50).rounded()))
            for k in 1..<n { let y = y0 + Double(k) * Hh / Double(n); box(t0 + 1, t1 - 1, y - 0.8, y + 0.8, 0, 4.8, "groove") }
        default:   // simple battant, va-et-vient, porte d'entrée, porte vitrée (v1.60)
            if ty.glass { glassLeaf(t0 + 1, t1 - 1) } else { box(t0 + 1, t1 - 1, y0, y1 - 0.5, 0, ty.front ? 6 : 4) }
            if ty.front { for k in [0.3, 0.5, 0.7] { box(t0 + 12, t1 - 12, y0 + Hh * k - 0.6, y0 + Hh * k + 0.6, 0, 6.6, "groove") } }
            if !ty.both { for o in [-3.5, 3.5] { knob(tE - h * 8, o) } }
            else { for o in [-2.5, 2.5] { box(tE - h * 22 - 10, tE - h * 22 + 10, y0 + 95, y0 + 130, o, 0.6, "metal") } }   // plaques de poussée
        }
        return out
    }

    // MARK: IFC
    /// Type IFC (IfcDoorTypeOperationEnum).
    static func ifcOperation(_ w: Wall, _ i: Item) -> String {
        let lr = handOf(w, i) == "gauche" ? "LEFT" : "RIGHT"
        switch type(i).id {
        case "double", "double-vitree": return "DOUBLE_DOOR_SINGLE_SWING"
        case "va-et-vient": return "DOUBLE_SWING_" + lr
        case "coulissante", "galandage": return "SLIDING_TO_" + lr
        case "coulissante-double", "galandage-double": return "DOUBLE_DOOR_SLIDING"
        case "pliante": return "FOLDING_TO_" + lr
        case "garage": return "ROLLINGUP"
        default: return "SINGLE_SWING_" + lr
        }
    }
    static func style(fromIfc op: String) -> String? {
        let o = op.replacingOccurrences(of: ".", with: "").uppercased()
        if o == "DOUBLE_DOOR_SINGLE_SWING" || o == "DOUBLE_DOOR_DOUBLE_SWING" { return "double" }
        if o.hasPrefix("DOUBLE_SWING") { return "va-et-vient" }
        if o.hasPrefix("SLIDING") { return "coulissante" }
        if o == "DOUBLE_DOOR_SLIDING" { return "coulissante-double" }
        if o.contains("FOLDING") { return "pliante" }
        if o == "ROLLINGUP" { return "garage" }
        return nil
    }
}
