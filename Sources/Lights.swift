import Foundation

/// Types de lampes et d'ampoules (v1.59) : même code que web/js/lights.js (et LAMP_STYLES de web/js/symbols.js) sur le site.
/// Une lampe garde son type dans `style` (nil = suspension, comme les fichiers d'avant la v1.59 ; "spot" = spot encastré),
/// son ampoule dans `socket` (culot), `watts` (puissance LED) et `kelvin` (teinte) : nil = ceux du type.
/// `angle` (degrés) = sens d'une réglette ou d'un ruban LED sur le plan (nil = 0, vers la droite).
/// Une applique ou un hublot se colle au mur le plus proche (à moins de 60 cm) en 3D et sur le plan.
enum Lights {
    enum Place { case hang, ceiling, wall, strip, floor }   // floor (v1.60) : posée au sol, elevation = haut de la lampe
    struct LampType {
        let id: String, name: String, sym: String, w: Double, h: Double, place: Place
        var drop = 0.0, elev = 0.0, down = 0.0
        let socket: String, watts: Double
        var center = false, linear = false
    }
    static let types: [LampType] = [
        LampType(id: "", name: "Suspension", sym: "point", w: 30, h: 20, place: .hang, drop: 20, socket: "E27", watts: 8, center: true),
        LampType(id: "ampoule", name: "Ampoule (douille)", sym: "point", w: 6, h: 11, place: .hang, drop: 35, socket: "E27", watts: 8, center: true),
        LampType(id: "plafonnier", name: "Plafonnier", sym: "point", w: 35, h: 9, place: .ceiling, socket: "LED intégrée", watts: 18, center: true),
        LampType(id: "spot", name: "Spot encastré", sym: "spot", w: 8, h: 2, place: .ceiling, socket: "GU10", watts: 5),
        LampType(id: "applique", name: "Applique murale", sym: "applique", w: 20, h: 15, place: .wall, elev: 180, socket: "E14", watts: 5),
        LampType(id: "reglette", name: "Réglette LED", sym: "reglette", w: 120, h: 4, place: .ceiling, socket: "LED intégrée", watts: 18, center: true, linear: true),
        LampType(id: "ruban", name: "Ruban LED", sym: "ruban", w: 200, h: 1, place: .strip, down: 5, socket: "LED intégrée", watts: 20, linear: true),
        LampType(id: "hublot", name: "Hublot (extérieur, IP44)", sym: "exterieur", w: 25, h: 12, place: .wall, elev: 200, socket: "E27", watts: 10),
        // v1.60
        LampType(id: "lustre", name: "Lustre", sym: "point", w: 60, h: 40, place: .hang, drop: 60, socket: "E14", watts: 20, center: true),
        LampType(id: "boule", name: "Suspension boule", sym: "point", w: 35, h: 35, place: .hang, drop: 45, socket: "E27", watts: 8, center: true),
        LampType(id: "spot-saillie", name: "Spot en saillie (orientable)", sym: "spot", w: 8, h: 10, place: .ceiling, socket: "GU10", watts: 5),
        LampType(id: "rail", name: "Rail de spots", sym: "reglette", w: 150, h: 4, place: .ceiling, socket: "GU10", watts: 15, linear: true),
        LampType(id: "liseuse", name: "Liseuse (lecture)", sym: "applique", w: 12, h: 12, place: .wall, elev: 120, socket: "LED intégrée", watts: 3),
        LampType(id: "balisage", name: "Balisage encastré (mur)", sym: "applique", w: 8, h: 8, place: .wall, elev: 30, socket: "LED intégrée", watts: 2),
        LampType(id: "lampadaire", name: "Lampadaire", sym: "point-attente", w: 40, h: 30, place: .floor, elev: 160, socket: "E27", watts: 10),
        LampType(id: "borne", name: "Borne de jardin", sym: "exterieur", w: 15, h: 60, place: .floor, elev: 60, socket: "LED intégrée", watts: 6),
    ]
    /// Famille (v1.60) : pour ranger le menu « Type » (comme lampFamily du site).
    static func family(_ id: String) -> String {
        switch id {
        case "", "ampoule", "lustre", "boule": return "Suspendues"
        case "plafonnier", "spot", "spot-saillie", "rail", "reglette", "ruban": return "Au plafond"
        case "applique", "liseuse", "balisage": return "Au mur"
        case "lampadaire", "borne", "hublot": return "Au sol et dehors"
        default: return "Autres"
        }
    }
    static let sockets = ["E27", "E14", "B22", "GU10", "GU5.3", "G9", "LED intégrée"]
    struct Tint { let k: Int, name: String, r: Double, g: Double, b: Double }
    static let tints: [Tint] = [
        Tint(k: 2700, name: "Chaud · 2700 K", r: 1, g: 0.851, b: 0.651),
        Tint(k: 3000, name: "Doux · 3000 K", r: 1, g: 0.894, b: 0.745),
        Tint(k: 4000, name: "Neutre · 4000 K", r: 1, g: 0.953, b: 0.894),
        Tint(k: 6500, name: "Jour · 6500 K", r: 0.933, g: 0.953, b: 1),
    ]

    static func type(_ i: Item) -> LampType { types.first { $0.id == (i.style ?? "") } ?? types[0] }
    static func name(_ i: Item) -> String { type(i).name }
    /// Nom court pour les listes : « Hublot » plutôt que « Hublot (extérieur, IP44) ».
    static func shortName(_ i: Item) -> String {
        let n = name(i)
        if let r = n.range(of: " (") { return String(n[..<r.lowerBound]) }
        return n
    }
    static func socket(_ i: Item) -> String { i.socket ?? type(i).socket }
    static func watts(_ i: Item) -> Double { (i.watts ?? 0) > 0 ? i.watts! : type(i).watts }
    static func kelvin(_ i: Item) -> Int { tints.contains { $0.k == i.kelvin } ? i.kelvin! : 2700 }
    static func tint(_ i: Item) -> Tint { tints.first { $0.k == kelvin(i) } ?? tints[0] }
    /// Lumens d'une ampoule LED (environ 90 lm par watt).
    static func lumens(_ i: Item) -> Int { Int((watts(i) * 90 / 10).rounded()) * 10 }
    /// Compte comme point de centre (norme NF C 15-100 : séjour, chambres, cuisine).
    static func isCenter(_ i: Item) -> Bool { i.kind == .lamp && type(i).center }
    static func isLinear(_ i: Item) -> Bool { i.kind == .lamp && type(i).linear }
    static func wattsText(_ w: Double) -> String { w == w.rounded() ? String(Int(w)) : String(format: "%.1f", w) }

    /// Hauteur (du sol) d'une lampe de ce type, sous un plafond à `top` cm.
    static func elevation(_ t: LampType, top: Double) -> Double {
        switch t.place {
        case .hang: return max(top - t.drop, 10)
        case .ceiling: return top
        case .strip: return max(top - t.down, 10)
        case .wall: return min(t.elev, max(top - 20, 10))
        case .floor: return min(t.elev, max(top - 10, 10))
        }
    }

    /// Type choisi pour les prochaines lampes posées avec l'outil (gardé pendant la session).
    static var lastStyle = ""
    static func applyLast(_ i: inout Item, top: Double) { if !lastStyle.isEmpty { setType(&i, lastStyle, top: top, remember: false) } }

    /// Change le type : taille, hauteur et ampoule suivent ; le symbole du plan revient à celui du type.
    static func setType(_ i: inout Item, _ id: String, top: Double, remember: Bool = true) {
        let nw = types.first { $0.id == id } ?? types[0]
        i.width = nw.w; i.height = nw.h; i.elevation = elevation(nw, top: top)
        i.style = nw.id.isEmpty ? nil : nw.id
        i.symbol = nil; i.socket = nil; i.watts = nil
        if !nw.linear { i.angle = nil }
        if remember { lastStyle = nw.id }
    }
    /// Le type de lampe qui va avec un symbole (ou nil).
    static func typeFor(symbol: String) -> LampType? { types.first { $0.sym == symbol } }

    /// Le mur contre lequel se pose une applique / un hublot (à moins de 60 cm) : normale tournée vers la lampe, point sur la face.
    static func wallOf(_ plan: Plan, _ i: Item) -> (wall: Wall, n: Pt, face: Pt)? {
        guard type(i).place == .wall else { return nil }
        var best: (w: Wall, t: Double, d: Double)?
        for w in plan.walls {
            let pr = w.project(i.pos)
            if pr.dist > w.thickness / 2 + 60 { continue }
            if best == nil || pr.dist < best!.d { best = (w, pr.t, pr.dist) }
        }
        guard let b = best else { return nil }
        let c = b.w.point(at: b.t), nn = b.w.normal
        let s: Double = (i.pos.x - c.x) * nn.x + (i.pos.y - c.y) * nn.y >= 0 ? 1 : -1
        let n = nn * s
        return (b.w, n, c + n * (b.w.thickness / 2))
    }

    // MARK: volumes 3D (comme lampParts du site)
    enum Shape { case box, cyl, disc, sphere, dome, cone }
    enum Mat { case glow, shade, dark, white, metal }
    /// at = (x, y du plan, z = hauteur du sol) en cm ; box : l le long de ang (radians, sur le plan), d en travers, h en hauteur ;
    /// disc : r, h (épaisseur), axis (vecteur du plan) ; dome : demi-boule sous le plafond (at = centre du haut).
    struct Part { let s: Shape; let x: Double, y: Double, z: Double; var l = 0.0, d = 0.0, h = 0.0, r = 0.0, ang = 0.0; var axis = Pt(x: 0, y: 1); let mat: Mat }
    struct Light { let spot: Bool; let x: Double, y: Double, z: Double; let power: Double }

    static func parts(_ plan: Plan, _ i: Item) -> (parts: [Part], lights: [Light]) {
        let t = type(i), top = plan.wallHeight
        let x = i.pos.x, y = i.pos.y, W = max(i.width > 0 ? i.width : t.w, 2), H = max(i.height > 0 ? i.height : t.h, 0.5)
        let z = min(i.elevation, top)
        var ps: [Part] = [], ls: [Light] = []
        let power = min(max((watts(i) / t.watts).squareRoot(), 0.4), 2.5)
        func cord(_ from: Double) { if top - from > 1 { ps.append(Part(s: .cyl, x: x, y: y, z: (top + from) / 2, h: top - from, r: 0.4, mat: .dark)) } }
        switch t.id {
        case "spot":
            ps.append(Part(s: .cyl, x: x, y: y, z: top - 0.8, h: 1, r: W / 2, mat: .glow))
            ps.append(Part(s: .cyl, x: x, y: y, z: top - 0.4, h: 0.6, r: W / 2 + 0.8, mat: .white))
            ls.append(Light(spot: true, x: x, y: y, z: top - 3, power: power))
        case "ampoule":
            cord(z + H / 2 + 4)
            ps.append(Part(s: .cyl, x: x, y: y, z: z + H / 2 + 2, h: 4, r: 1.8, mat: .dark))
            ps.append(Part(s: .sphere, x: x, y: y, z: z, r: W / 2, mat: .glow))
            ls.append(Light(spot: false, x: x, y: y, z: z - 4, power: power))
        case "plafonnier":
            ps.append(Part(s: .dome, x: x, y: y, z: top, h: H, r: W / 2, mat: .glow))
            ls.append(Light(spot: false, x: x, y: y, z: top - H - 10, power: power))
        case "reglette", "ruban":
            let ang = (i.angle ?? 0) * .pi / 180, d = Pt(x: cos(ang), y: sin(ang))
            if t.id == "reglette" {
                ps.append(Part(s: .box, x: x, y: y, z: top - H / 2, l: W, d: 7, h: H, ang: ang, mat: .white))
                ps.append(Part(s: .box, x: x, y: y, z: top - H - 0.3, l: W - 2, d: 5, h: 0.6, ang: ang, mat: .glow))
            } else {
                ps.append(Part(s: .box, x: x, y: y, z: z, l: W, d: 1.2, h: max(H, 0.4), ang: ang, mat: .glow))
            }
            let zl = t.id == "reglette" ? top - H - 12 : z - 6, n = W > 150 ? 2 : 1
            for k in 0..<n {
                let o = n == 1 ? 0 : (k == 1 ? W / 4 : -W / 4)
                ls.append(Light(spot: false, x: x + d.x * o, y: y + d.y * o, z: zl, power: power / Double(n)))
            }
        case "applique", "hublot":
            let wf = wallOf(plan, i)
            let n = wf?.n ?? Pt(x: 0, y: 1), base = wf?.face ?? Pt(x: x, y: y), ang = atan2(n.y, n.x) + .pi / 2
            func c(_ off: Double) -> Pt { base + n * off }
            if t.id == "applique" {
                let b = c(1); ps.append(Part(s: .box, x: b.x, y: b.y, z: z, l: 10, d: 2, h: 14, ang: ang, mat: .metal))
                let g = c(2 + W / 4); ps.append(Part(s: .box, x: g.x, y: g.y, z: z, l: W, d: W / 2, h: H, ang: ang, mat: .glow))
                let l = c(W / 2 + 10); ls.append(Light(spot: false, x: l.x, y: l.y, z: z, power: power))
            } else {
                let b = c(2); ps.append(Part(s: .disc, x: b.x, y: b.y, z: z, h: 4, r: W / 2, axis: n, mat: .dark))
                let g = c(4.5); ps.append(Part(s: .disc, x: g.x, y: g.y, z: z, h: 1.5, r: W / 2 - 2.5, axis: n, mat: .glow))
                let l = c(25); ls.append(Light(spot: false, x: l.x, y: l.y, z: z, power: power))
            }
        // v1.60
        case "lustre":
            cord(z + H / 2)
            ps.append(Part(s: .cyl, x: x, y: y, z: z, h: H, r: 2, mat: .metal))
            let n = 6, R = W / 2 - 4
            for k in 0..<n {
                let a = Double(k) * 2 * .pi / Double(n), px = x + cos(a) * R, py = y + sin(a) * R
                ps.append(Part(s: .box, x: (x + px) / 2, y: (y + py) / 2, z: z - H / 4, l: R, d: 1, h: 1, ang: a, mat: .metal))
                ps.append(Part(s: .sphere, x: px, y: py, z: z - H / 4 + 3, r: 3, mat: .glow))
            }
            ls.append(Light(spot: false, x: x, y: y, z: z - H / 2 - 5, power: power))
        case "boule":
            cord(z + W / 2)
            ps.append(Part(s: .sphere, x: x, y: y, z: z, r: W / 2, mat: .glow))
            ls.append(Light(spot: false, x: x, y: y, z: z - W / 2 - 5, power: power))
        case "spot-saillie":
            ps.append(Part(s: .cyl, x: x, y: y, z: top - H / 2, h: H, r: W / 2, mat: .white))
            ps.append(Part(s: .cyl, x: x, y: y, z: top - H - 0.3, h: 0.6, r: W / 2 - 1, mat: .glow))
            ls.append(Light(spot: true, x: x, y: y, z: top - H - 3, power: power))
        case "rail":
            let ang = (i.angle ?? 0) * .pi / 180, d = Pt(x: cos(ang), y: sin(ang))
            ps.append(Part(s: .box, x: x, y: y, z: top - 1.5, l: W, d: 3.5, h: 3, ang: ang, mat: .dark))
            for o in [-W / 3, 0, W / 3] {
                let px = x + d.x * o, py = y + d.y * o
                ps.append(Part(s: .cyl, x: px, y: py, z: top - 8, h: 9, r: 3.5, mat: .dark))
                ps.append(Part(s: .cyl, x: px, y: py, z: top - 12.8, h: 0.6, r: 2.8, mat: .glow))
                ls.append(Light(spot: true, x: px, y: py, z: top - 15, power: power / 3))
            }
        case "liseuse", "balisage":
            let wf = wallOf(plan, i)
            let n = wf?.n ?? Pt(x: 0, y: 1), base = wf?.face ?? Pt(x: x, y: y), ang = atan2(n.y, n.x) + .pi / 2
            func c(_ off: Double) -> Pt { base + n * off }
            if t.id == "liseuse" {
                let b = c(1); ps.append(Part(s: .disc, x: b.x, y: b.y, z: z, h: 2, r: 4, axis: n, mat: .metal))
                let g = c(10); ps.append(Part(s: .box, x: g.x, y: g.y, z: z + 4, l: 1.2, d: 18, h: 1.2, ang: ang, mat: .metal))
                let hd = c(18)
                ps.append(Part(s: .cyl, x: hd.x, y: hd.y, z: z + 2, h: 6, r: W / 4, mat: .dark))
                ps.append(Part(s: .cyl, x: hd.x, y: hd.y, z: z - 1.2, h: 0.5, r: W / 4 - 0.5, mat: .glow))
                ls.append(Light(spot: true, x: hd.x, y: hd.y, z: z - 3, power: power))
            } else {
                let b = c(0.3); ps.append(Part(s: .box, x: b.x, y: b.y, z: z, l: W, d: 0.6, h: H, ang: ang, mat: .white))
                let g = c(0.7); ps.append(Part(s: .box, x: g.x, y: g.y, z: z - H / 6, l: W - 2, d: 0.3, h: H / 3, ang: ang, mat: .glow))
                let l = c(15); ls.append(Light(spot: false, x: l.x, y: l.y, z: z - 10, power: power))
            }
        case "lampadaire":
            ps.append(Part(s: .cyl, x: x, y: y, z: 1, h: 2, r: 14, mat: .metal))
            ps.append(Part(s: .cyl, x: x, y: y, z: (z - H / 2) / 2 + 1, h: max(z - H / 2 - 2, 1), r: 1.2, mat: .metal))
            ps.append(Part(s: .cyl, x: x, y: y, z: z, h: H, r: W / 2, mat: .shade))   // abat-jour droit
            ps.append(Part(s: .sphere, x: x, y: y, z: z - H / 4, r: 3.5, mat: .glow))
            ls.append(Light(spot: false, x: x, y: y, z: z - H / 2 - 5, power: power))
        case "borne":
            ps.append(Part(s: .cyl, x: x, y: y, z: (z - 10) / 2, h: max(z - 10, 1), r: W / 2, mat: .dark))
            ps.append(Part(s: .cyl, x: x, y: y, z: z - 5, h: 10, r: W / 2 - 1, mat: .glow))
            ps.append(Part(s: .cyl, x: x, y: y, z: z + 0.5, h: 1, r: W / 2 + 1, mat: .dark))
            ls.append(Light(spot: false, x: x, y: y, z: z - 5, power: power))
        default: // suspension (abat-jour)
            cord(z + H / 2)
            ps.append(Part(s: .cone, x: x, y: y, z: z, h: H, r: W / 2, mat: .shade))
            ps.append(Part(s: .sphere, x: x, y: y, z: z - H / 2 + 3, r: 3.5, mat: .glow))
            ls.append(Light(spot: false, x: x, y: y, z: z - 12, power: power))
        }
        return (ps, ls)
    }

    /// Sur le plan : la ligne d'une réglette / d'un ruban, ou le mur d'une applique / d'un hublot.
    static func planLine(_ i: Item) -> (a: Pt, b: Pt, dashed: Bool)? {
        let t = type(i)
        guard t.linear else { return nil }
        let ang = (i.angle ?? 0) * .pi / 180, d = Pt(x: cos(ang), y: sin(ang)), W = i.width > 0 ? i.width : t.w
        return (i.pos + d * (-W / 2), i.pos + d * (W / 2), t.id == "ruban")
    }
}
