// Norms — les règles de la norme NF C 15-100 pour dessiner un plan juste : nombre de prises et de points lumineux
// par pièce, interrupteur à chaque porte, hauteurs, volumes de la salle de bain. Vérifie le plan et sait le compléter.
import Foundation

enum RoomUsage: String, CaseIterable {
    case sejour, chambre, cuisine, sdb, wc, entree, bureau, autre
    var label: String {
        switch self {
        case .sejour: return "Séjour / salon"
        case .chambre: return "Chambre"
        case .cuisine: return "Cuisine"
        case .sdb: return "Salle de bain"
        case .wc: return "WC"
        case .entree: return "Entrée / couloir"
        case .bureau: return "Bureau"
        case .autre: return "Autre pièce"
        }
    }
    /// Nom court pour les messages.
    var short: String {
        switch self {
        case .sejour: return "Séjour"
        case .entree: return "Entrée"
        case .autre: return "Pièce"
        default: return label
        }
    }
}

struct NormIssue {
    /// 0 = conseil, 1 = à corriger, 2 = interdit.
    var level: Int
    var text: String
    var at: Pt?
}

enum Norms {
    static let source = "NF C 15-100"

    // MARK: pièces

    static func pointIn(_ p: Pt, _ poly: [Pt]) -> Bool {
        var inside = false
        var j = poly.count - 1
        for i in poly.indices {
            let a = poly[i], b = poly[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    /// Le type de la pièce : celui posé par Marc, sinon deviné d'après les meubles, sinon d'après le nom du plan.
    static func usage(of room: Room, in plan: Plan, roomCount: Int) -> (RoomUsage, guessed: Bool) {
        if let t = plan.rooms.last(where: { pointIn($0.pos, room.inner) }), let u = RoomUsage(rawValue: t.usage) { return (u, false) }
        let shapes = Set(plan.furniture.filter { pointIn($0.pos, room.inner) }.map(\.shape))
        if shapes.contains(.bathtub) || shapes.contains(.shower) || shapes.contains(.sink) && !shapes.contains(.fridge) { return (.sdb, true) }
        if shapes.contains(.toilet) { return (.wc, true) }
        if shapes.contains(.fridge) { return (.cuisine, true) }
        if shapes.contains(.bed) { return (.chambre, true) }
        if shapes.contains(.sofa) { return (.sejour, true) }
        if shapes.contains(.desk) { return (.bureau, true) }
        if roomCount == 1 {
            let n = plan.name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            let words: [(String, RoomUsage)] = [("chambre", .chambre), ("salle de bain", .sdb), ("sdb", .sdb), ("cuisine", .cuisine),
                                                ("sejour", .sejour), ("salon", .sejour), ("wc", .wc), ("toilette", .wc),
                                                ("entree", .entree), ("couloir", .entree), ("bureau", .bureau)]
            if let w = words.first(where: { n.contains($0.0) }) { return (w.1, true) }
        }
        if room.area <= 4 { return (.entree, true) }
        return (.autre, true)
    }

    /// Minimum de prises (16 A) demandé par la norme.
    static func outletsNeeded(_ u: RoomUsage, area: Double) -> Int {
        switch u {
        case .sejour: return area <= 28 ? max(5, Int((area / 4).rounded(.up))) : 7
        case .chambre: return 3
        case .cuisine: return area > 4 ? 6 : 3
        case .sdb: return 1
        case .wc: return 0
        case .entree, .bureau, .autre: return area > 4 ? 1 : 0
        }
    }

    /// Point du plan où se trouve l'élément (côté pièce pour une prise ou un interrupteur).
    static func point(of i: Item, in plan: Plan) -> Pt {
        guard let w = plan.wall(i.wallID) else { return i.pos }
        let side = i.kind.isOpening ? 1.0 : i.side
        return w.point(at: i.t) + w.normal * (side * (w.thickness / 2 + 5))
    }

    /// Les murs qui bordent la pièce.
    static func walls(of room: Room, in plan: Plan) -> [Wall] {
        plan.walls.filter { w in room.axis.contains { $0.dist(w.a) < 1 } && room.axis.contains { $0.dist(w.b) < 1 } }
    }

    /// Distance d'un point au rectangle d'un meuble (0 s'il est dedans).
    static func distance(_ p: Pt, to f: Furniture) -> Double {
        let c = f.corners
        if pointIn(p, c) { return 0 }
        var best = Double.infinity
        for k in c.indices {
            let a = c[k], b = c[(k + 1) % c.count]
            let ab = b - a, l2 = max(ab.x * ab.x + ab.y * ab.y, 0.0001)
            let t = min(max(((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / l2, 0), 1)
            best = min(best, (a + ab * t).dist(p))
        }
        return best
    }

    // MARK: vérification

    static func check(_ plan: Plan) -> [NormIssue] {
        var out: [NormIssue] = []
        let rooms = Rooms.find(in: plan)
        let wet = plan.furniture.filter { $0.shape == .bathtub || $0.shape == .shower }

        for r in rooms {
            let (u, guessed) = usage(of: r, in: plan, roomCount: rooms.count)
            let name = u.short + (rooms.count > 1 ? " (\(String(format: "%.1f", r.area).replacingOccurrences(of: ".", with: ",")) m²)" : "")
            let inside = plan.items.filter { !$0.kind.isOpening && pointIn(point(of: $0, in: plan), r.inner) }
            let outlets = inside.filter { $0.kind == .outlet }.count
            let lamps = inside.filter { $0.kind == .lamp }
            let need = outletsNeeded(u, area: r.area)
            if guessed && u == .autre {
                out.append(NormIssue(level: 0, text: "Pièce de \(String(format: "%.1f", r.area)) m² : indique son type (clic droit dans la pièce) pour vérifier les bons minimums.", at: r.center))
            }
            if outlets < need {
                out.append(NormIssue(level: 1, text: "\(name) : \(outlets) prise\(outlets > 1 ? "s" : ""), il en faut au moins \(need)\(u == .cuisine && need == 6 ? " (dont 4 au-dessus du plan de travail)" : "").", at: r.center))
            }
            if lamps.isEmpty {
                out.append(NormIssue(level: 1, text: "\(name) : aucun point lumineux. Il en faut au moins un au plafond (ou une applique).", at: r.center))
            } else if [.sejour, .chambre, .cuisine].contains(u) && !lamps.contains(where: Lights.isCenter) {
                out.append(NormIssue(level: 1, text: "\(name) : pas de point de centre (suspension, plafonnier…). La norme demande un point au plafond avec une prise DCL.", at: r.center))
            }
            // un interrupteur près de chaque porte de la pièce
            let switches = inside.filter { $0.kind == .lightSwitch }.map { point(of: $0, in: plan) }
            for w in walls(of: r, in: plan) {
                for d in plan.items where d.kind == .door && d.wallID == w.id {
                    let dp = w.point(at: d.t)
                    if !switches.contains(where: { $0.dist(dp) <= d.width / 2 + 100 }) && !lamps.isEmpty {
                        out.append(NormIssue(level: 1, text: "\(name) : pas d'interrupteur près de la porte (à poser à côté, côté poignée, entre 90 et 130 cm du sol).", at: dp))
                    }
                }
            }
            if u == .sdb {
                for i in inside where i.kind == .outlet || i.kind == .lightSwitch {
                    let p = point(of: i, in: plan)
                    if let f = wet.first(where: { distance(p, to: $0) < 60 }) {
                        out.append(NormIssue(level: 2, text: "Salle de bain : \(i.kind.label.lowercased()) à moins de 60 cm de la \(f.shape == .bathtub ? "baignoire" : "douche") (volumes 0, 1 ou 2). C'est interdit : éloigne-la.", at: p))
                    }
                }
                for i in lamps where i.elevation < 225 {
                    if let f = wet.first(where: { distance(i.pos, to: $0) < 60 }) {
                        out.append(NormIssue(level: 0, text: "Salle de bain : la lampe au-dessus de la \(f.shape == .bathtub ? "baignoire" : "douche") doit être protégée contre l'eau (IP).", at: i.pos))
                    }
                }
            }
        }

        // hauteurs
        for i in plan.items {
            let p = point(of: i, in: plan)
            let inKitchen = rooms.contains { pointIn(p, $0.inner) && usage(of: $0, in: plan, roomCount: rooms.count).0 == .cuisine }
            if i.kind == .outlet && i.elevation < 5 {
                out.append(NormIssue(level: 2, text: "Prise à \(safeInt(i.elevation)) cm du sol : il faut au moins 5 cm.", at: p))
            } else if i.kind == .outlet && i.elevation > 130 && !inKitchen {
                out.append(NormIssue(level: 1, text: "Prise à \(safeInt(i.elevation)) cm du sol : au-dessus de 130 cm, elle n'est pas accessible à tous.", at: p))
            }
            if i.kind == .lightSwitch && (i.elevation < 90 || i.elevation > 130) {
                out.append(NormIssue(level: 1, text: "Interrupteur à \(safeInt(i.elevation)) cm du sol : il doit être entre 90 et 130 cm.", at: p))
            }
        }
        let lampCount = plan.items.filter { $0.kind == .lamp }.count
        if lampCount > 8 {
            out.append(NormIssue(level: 0, text: "\(lampCount) points lumineux : 8 au plus par circuit, il faut donc au moins \(Int((Double(lampCount) / 8).rounded(.up))) circuits d'éclairage.", at: nil))
        }
        if rooms.isEmpty && !plan.walls.isEmpty {
            out.append(NormIssue(level: 0, text: "Aucune pièce fermée : ferme les murs pour que Volum puisse compter les prises et les lampes de chaque pièce.", at: nil))
        }
        return out
    }

    // MARK: compléter le plan

    /// Ajoute ce qui manque selon la norme : prises réparties sur les murs, point de centre, interrupteur à chaque porte.
    /// Rend le nombre d'éléments ajoutés.
    @discardableResult
    static func complete(_ plan: inout Plan) -> Int {
        let rooms = Rooms.find(in: plan)
        let wet = plan.furniture.filter { $0.shape == .bathtub || $0.shape == .shower }
        var added = 0
        for r in rooms {
            let (u, _) = usage(of: r, in: plan, roomCount: rooms.count)
            let rw = walls(of: r, in: plan)
            // côté du mur tourné vers la pièce
            func side(_ w: Wall) -> Double { pointIn(w.point(at: w.length / 2) + w.normal * (w.thickness / 2 + 5), r.inner) ? 1 : -1 }
            let ceiling = rw.map(\.height).max() ?? plan.wallHeight

            // 1. point lumineux
            var lamps = plan.items.filter { $0.kind == .lamp && pointIn($0.pos, r.inner) }
            if lamps.isEmpty || ([.sejour, .chambre, .cuisine].contains(u) && !lamps.contains(where: Lights.isCenter)) {
                var l = Item.make(.lamp); l.pos = r.center; l.elevation = max(ceiling - 20, 10)
                plan.items.append(l); lamps.append(l); added += 1
            }

            // 2. interrupteur à chaque porte
            for w in rw {
                for d in plan.items where d.kind == .door && d.wallID == w.id {
                    let dp = w.point(at: d.t)
                    let has = plan.items.contains { $0.kind == .lightSwitch && pointIn(point(of: $0, in: plan), r.inner) && point(of: $0, in: plan).dist(dp) <= d.width / 2 + 100 }
                    if has { continue }
                    var s = Item.make(.lightSwitch)
                    s.wallID = w.id; s.side = side(w); s.elevation = 110
                    let after = d.t + d.width / 2 + 15, before = d.t - d.width / 2 - 15
                    s.t = after < w.length - 8 ? after : max(before, 8)
                    plan.items.append(s); added += 1
                }
            }

            // 3. prises : on remplit les places libres les plus éloignées des prises existantes
            let need = outletsNeeded(u, area: r.area)
            var have = plan.items.filter { $0.kind == .outlet && pointIn(point(of: $0, in: plan), r.inner) }.map { point(of: $0, in: plan) }
            guard have.count < need else { continue }
            var spots: [(wall: Wall, t: Double, p: Pt)] = []
            for w in rw where w.length > 70 {
                let blocked = plan.items.filter { $0.wallID == w.id && $0.kind.isOpening }.map { ($0.t - $0.width / 2 - 20, $0.t + $0.width / 2 + 20) }
                var t = 35.0
                while t <= w.length - 35 {
                    if !blocked.contains(where: { t > $0.0 && t < $0.1 }) {
                        var probe = Item.make(.outlet); probe.wallID = w.id; probe.t = t; probe.side = side(w)
                        let p = point(of: probe, in: plan)
                        if pointIn(p, r.inner) && (u != .sdb || !wet.contains { distance(p, to: $0) < 60 }) { spots.append((w, t, p)) }
                    }
                    t += 20
                }
            }
            while have.count < need, !spots.isEmpty {
                let pick = spots.indices.max { a, b in
                    let da = have.map { $0.dist(spots[a].p) }.min() ?? 1e9, db = have.map { $0.dist(spots[b].p) }.min() ?? 1e9
                    return da < db
                }!
                let s = spots.remove(at: pick)
                var o = Item.make(.outlet); o.wallID = s.wall.id; o.t = s.t; o.side = side(s.wall)
                if u == .sdb || u == .cuisine && have.count >= 2 { o.elevation = 110 }
                plan.items.append(o); have.append(s.p); added += 1
            }
        }
        return added
    }

    /// Pose le type d'une pièce (remplace celui qui était déjà posé dans cette pièce).
    static func setUsage(_ u: RoomUsage, at p: Pt, in plan: inout Plan) {
        let rooms = Rooms.find(in: plan)
        if let r = rooms.first(where: { pointIn(p, $0.inner) }) {
            plan.rooms.removeAll { pointIn($0.pos, r.inner) }
            plan.rooms.append(RoomTag(pos: r.center, usage: u.rawValue))
        } else {
            plan.rooms.append(RoomTag(pos: p, usage: u.rawValue))
        }
    }

    /// Pose une grille de spots dans la pièce qui contient p (espacement ~1,5 m, à 60 cm des murs au moins).
    static func spotGrid(at p: Pt, in plan: inout Plan) -> Int {
        guard let r = Rooms.find(in: plan).first(where: { pointIn(p, $0.inner) }) else { return 0 }
        let xs = r.inner.map(\.x), ys = r.inner.map(\.y)
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return 0 }
        let w = x1 - x0, h = y1 - y0
        let nx = max(1, Int(((w - 80) / 150).rounded()) + 1), ny = max(1, Int(((h - 80) / 150).rounded()) + 1)
        let ceiling = walls(of: r, in: plan).map(\.height).max() ?? plan.wallHeight
        var n = 0
        for i in 0..<nx {
            for j in 0..<ny {
                let q = Pt(x: x0 + w * (Double(i) + 0.5) / Double(nx), y: y0 + h * (Double(j) + 0.5) / Double(ny))
                guard pointIn(q, r.inner) else { continue }
                var s = Item.make(.lamp); s.style = "spot"; s.width = 8; s.height = 2; s.pos = q; s.elevation = ceiling
                plan.items.append(s); n += 1
            }
        }
        return n
    }
}

extension Norms {
    /// Test automatique : une chambre et une salle de bain avec douche, sans rien d'électrique. Après « compléter »,
    /// il ne doit plus rester d'alerte, et aucune prise près de la douche. Rend le plan (avec des spots dans la salle de bain).
    static func selfTest() -> Plan? {
        var p = Plan(name: "Test normes", type: .maison)
        p.addPolygon([Pt(x: 0, y: 0), Pt(x: 400, y: 0), Pt(x: 400, y: 300), Pt(x: 0, y: 300)])
        // salle de bain accolée : 3 murs de plus, le mur du milieu est partagé
        for (a, b) in [(Pt(x: 400, y: 0), Pt(x: 600, y: 0)), (Pt(x: 600, y: 0), Pt(x: 600, y: 300)), (Pt(x: 600, y: 300), Pt(x: 400, y: 300))] {
            p.walls.append(Wall(a: a, b: b, thickness: 20, height: 250))
        }
        var door = Item.make(.door); door.wallID = p.walls[2].id; door.t = 200
        var door2 = Item.make(.door); door2.wallID = p.walls[6].id; door2.t = 100
        p.items += [door, door2]
        var shower = Furniture(from: Catalog.model("douche")!, at: Pt(x: 550, y: 50))
        shower.rotation = 0
        p.furniture.append(shower)
        let before = check(p).filter { $0.level > 0 }
        guard before.count >= 4 else { print("SMOKE normes : alertes attendues, trouvé \(before.count)"); return nil }
        setUsage(.chambre, at: Pt(x: 200, y: 150), in: &p)
        let n = complete(&p)
        let after = check(p).filter { $0.level > 0 }
        let outlets = p.items.filter { $0.kind == .outlet }.count
        print("SMOKE normes : \(before.count) alertes avant, \(n) ajouts, \(after.count) après, \(outlets) prises — " + after.map(\.text).joined(separator: " | "))
        guard after.isEmpty, outlets >= 4 else { return nil }
        guard spotGrid(at: Pt(x: 500, y: 200), in: &p) > 0, check(p).filter({ $0.level > 0 }).isEmpty else { print("SMOKE normes : spots"); return nil }
        // une prise trop près de la douche doit être interdite
        var bad = Item.make(.outlet); bad.wallID = p.walls[4].id; bad.t = 150; bad.side = -1
        var q = p; q.items.append(bad)
        let forbid = check(q).filter { $0.level == 2 }
        guard !forbid.isEmpty else { print("SMOKE normes : prise près de la douche non vue"); return nil }
        return p
    }
}
