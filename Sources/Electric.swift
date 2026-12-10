// Electric — le plan électrique (v1.17) : circuits du tableau, et quel interrupteur commande quelles lampes.
// Règles NF C 15-100 (logement) utilisées :
//  - éclairage : disjoncteur 10 A (fils 1,5 mm²), 8 points lumineux au plus par circuit ;
//  - prises 16 A : disjoncteur 16 A (1,5 mm²) → 8 prises au plus, ou 20 A (2,5 mm²) → 12 prises au plus ;
//  - spécialisé (four, plaque, lave-linge…) : un appareil par circuit, 20 ou 32 A.
import Foundation

enum Electric {
    // MARK: filtre du plan (v1.33), comme electric.js elecMatch / filterChoices

    static func isElectric(_ i: Item) -> Bool { i.kind == .outlet || i.kind == .lamp || i.kind == .lightSwitch }
    /// Vrai si l'élément passe le filtre (les autres sont estompés sur le plan).
    static func matches(_ i: Item, _ f: String, in plan: Plan, rooms: [Room]) -> Bool {
        guard !f.isEmpty, isElectric(i), f.count > 2 else { return true }
        let k = f.prefix(1), v = String(f.dropFirst(2))
        let special = ElecSymbols.of(i)?.group == "Circuits spécialisés"
        switch k {
        case "c": return i.circuit?.uuidString == v
        case "t":
            if v == "special" { return special }
            if v == "outlet" { return i.kind == .outlet && !special }
            return i.kind.rawValue == v
        case "r":
            let xy = v.split(separator: ",").compactMap { Double($0) }
            guard xy.count == 2, let r = rooms.first(where: { Norms.pointIn(Pt(x: xy[0], y: xy[1]), $0.axis) }) else { return false }
            return Norms.pointIn(Norms.point(of: i, in: plan), r.axis)
        default: return true
        }
    }
    /// Les choix du filtre : (valeur, nom).
    static func filterChoices(_ plan: Plan) -> [(String, String)] {
        var out: [(String, String)] = [("", "Tout voir")]
        for (k, c) in plan.circuits.enumerated() { out.append(("c:" + c.id.uuidString, "Circuit Q\(k + 1) · \(c.name)")) }
        let rooms = Rooms.find(in: plan)
        var seen: [String: Int] = [:]
        for r in rooms {
            let name = Norms.usage(of: r, in: plan, roomCount: rooms.count).0.short
            seen[name, default: 0] += 1
            var at = Rooms.centroid(r.axis)
            if !Norms.pointIn(at, r.axis), r.axis.count > 2 { at = (r.axis[0] + r.axis[2]) * 0.5 }
            out.append(("r:\(Int(at.x.rounded())),\(Int(at.y.rounded()))", "Pièce · " + name + ((seen[name] ?? 0) > 1 ? " \(seen[name]!)" : "")))
        }
        out += [("t:outlet", "Type · prises"), ("t:lamp", "Type · lampes"), ("t:lightSwitch", "Type · interrupteurs"), ("t:special", "Type · appareils (spécialisés)")]
        return out
    }

    static let colors = ["#E0A100", "#2F7DE1", "#D9480F", "#2E9D5B", "#9C36B5", "#0C8599", "#C2255C", "#5C7CFA", "#74B816", "#862E9C"]

    static func kindLabel(_ k: String) -> String {
        switch k {
        case "eclairage": return "Éclairage"
        case "prises": return "Prises"
        default: return "Spécialisé"
        }
    }
    /// Nombre de points au plus sur ce circuit (nil = pas de limite connue).
    static func maxPoints(_ c: Circuit) -> Int {
        switch c.kind {
        case "eclairage": return 8
        case "prises": return c.amps >= 20 ? 12 : 8
        default: return 1
        }
    }
    static func defaultAmps(_ kind: String) -> Int { kind == "eclairage" ? 10 : kind == "prises" ? 20 : 32 }

    /// Ce qu'un circuit alimente (les interrupteurs ne comptent pas comme points).
    static func points(of c: Circuit, in p: Plan) -> [Item] {
        p.items.filter { $0.circuit == c.id && $0.kind != .lightSwitch }
    }

    /// Nombre de points : posés sur le plan + ajoutés dans le schéma électrique (v1.30).
    static func count(of c: Circuit, in p: Plan) -> Int {
        points(of: c, in: p).count + (c.extras ?? []).reduce(0) { $0 + max($1.count ?? 1, 1) }
    }

    /// Nouveau circuit, avec un nom et une couleur libres.
    static func newCircuit(kind: String, in p: Plan) -> Circuit {
        let n = p.circuits.filter { $0.kind == kind }.count + 1
        let used = Set(p.circuits.map(\.color))
        let color = colors.first { !used.contains($0) } ?? colors[p.circuits.count % colors.count]
        return Circuit(name: "\(kindLabel(kind)) \(n)", kind: kind, amps: defaultAmps(kind), color: color)
    }

    /// La pièce fermée (contour intérieur) qui contient ce point, s'il y en a une.
    private static func roomIndex(_ pt: Pt, _ rooms: [Room]) -> Int? {
        rooms.firstIndex { Norms.pointIn(pt, $0.inner) || Norms.pointIn(pt, $0.axis) }
    }

    /// Propose tout le plan électrique : circuits d'éclairage et de prises (en respectant les maximums),
    /// et chaque interrupteur commande les lampes de sa pièce. Rend le nombre de circuits.
    @discardableResult
    static func propose(_ p: inout Plan) -> Int {
        // les circuits faits dans le schéma électrique (sans rien posé sur le plan) sont gardés
        let onPlan = Set(p.items.compactMap(\.circuit))
        p.circuits = p.circuits.filter { !($0.extras ?? []).isEmpty && !onPlan.contains($0.id) }
        for k in p.circuits.indices { p.circuits[k].rcd = nil }
        for k in p.items.indices { p.items[k].circuit = nil }
        let rooms = Rooms.find(in: p)
        // ordre : pièce par pièce, puis de gauche à droite, pour garder des circuits « logiques »
        func order(_ a: Item, _ b: Item) -> Bool {
            let pa = Norms.point(of: a, in: p), pb = Norms.point(of: b, in: p)
            let ra = roomIndex(pa, rooms) ?? Int.max, rb = roomIndex(pb, rooms) ?? Int.max
            if ra != rb { return ra < rb }
            return pa.x + pa.y < pb.x + pb.y
        }
        // un appareil (lave-linge, four, plaque…) = un circuit spécialisé à lui ; RJ45 / TV = courant faible, hors tableau
        let special = p.items.filter { $0.kind == .outlet && ElecSymbols.of($0)?.group == "Circuits spécialisés" }.sorted(by: order)
        for it in special {
            guard let s = ElecSymbols.of(it) else { continue }
            var c = newCircuit(kind: "specialise", in: p)
            c.name = s.name; c.amps = s.amps > 0 ? s.amps : 20
            p.circuits.append(c)
            if let k = p.items.firstIndex(where: { $0.id == it.id }) { p.items[k].circuit = c.id }
        }
        let skip = Set(special.map(\.id))
        for (kind, itemKind) in [("eclairage", ItemKind.lamp), ("prises", ItemKind.outlet)] {
            let list = p.items.filter { $0.kind == itemKind && !skip.contains($0.id) && ElecSymbols.of($0)?.weak != true }.sorted(by: order)
            var current: Circuit?
            var count = 0
            for it in list {
                if current == nil || count >= maxPoints(current!) {
                    let c = newCircuit(kind: kind, in: p)
                    p.circuits.append(c); current = c; count = 0
                }
                if let k = p.items.firstIndex(where: { $0.id == it.id }) { p.items[k].circuit = current!.id }
                count += 1
            }
        }
        // interrupteurs : les lampes de la même pièce (ou toutes si une seule pièce), et le circuit de la 1re lampe
        let lamps = p.items.filter { $0.kind == .lamp }
        for k in p.items.indices where p.items[k].kind == .lightSwitch {
            let sp = Norms.point(of: p.items[k], in: p)
            let r = nearestRoom(of: p.items[k], in: p, rooms) ?? roomIndex(sp, rooms)
            var mine = lamps.filter { roomIndex(Norms.point(of: $0, in: p), rooms) == r }
            if mine.isEmpty, let near = lamps.min(by: { Norms.point(of: $0, in: p).dist(sp) < Norms.point(of: $1, in: p).dist(sp) }) { mine = [near] }
            p.items[k].controls = mine.map(\.id)
            p.items[k].circuit = mine.first.flatMap { l in p.items.first { $0.id == l.id }?.circuit }
        }
        // folio de chaque circuit (schéma électrique, v1.31) : la pièce où il a le plus de points
        let names = rooms.map { Norms.usage(of: $0, in: p, roomCount: rooms.count).0.short }
        var roomName: [String] = []
        for (k, n) in names.enumerated() {
            let same = names.filter { $0 == n }.count
            roomName.append(same > 1 ? "\(n) \(names[0...k].filter { $0 == n }.count)" : n)
        }
        for c in p.circuits.indices {
            var votes: [Int: Int] = [:]
            for i in p.items where i.circuit == p.circuits[c].id {
                if let k = roomIndex(Norms.point(of: i, in: p), rooms) { votes[k, default: 0] += 1 }
            }
            if let best = votes.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) { p.circuits[c].folio = roomName[best.key] }
        }
        return p.circuits.count
    }

    /// Un interrupteur posé sur un mur peut être de l'autre côté : on regarde aussi son côté du mur.
    private static func nearestRoom(of i: Item, in p: Plan, _ rooms: [Room]) -> Int? {
        guard let w = p.wall(i.wallID) else { return nil }
        let at = w.point(at: i.t)
        for s in [i.side, -i.side] {
            if let r = roomIndex(at + w.normal * (s * (w.thickness / 2 + 10)), rooms) { return r }
        }
        return nil
    }

    /// Ce qui ne va pas dans le plan électrique (texte simple, pour l'inspecteur).
    static func check(_ p: Plan) -> [String] {
        var out: [String] = []
        let elec = p.items.filter { $0.kind == .outlet || $0.kind == .lamp || $0.kind == .lightSwitch }
        guard !elec.isEmpty else { return [] }
        if p.circuits.isEmpty { return ["Aucun circuit : « Proposer les circuits » les crée pour toi."] }
        for c in p.circuits {
            let n = count(of: c, in: p)
            let mx = maxPoints(c)
            if n > mx { out.append("\(c.name) : \(n) points, \(mx) au plus en \(c.amps) A.") }
        }
        let ids = Set(p.circuits.map(\.id))
        let loose = elec.filter { (i: Item) -> Bool in
            guard i.kind != .lightSwitch, ElecSymbols.of(i)?.weak != true else { return false }
            guard let c = i.circuit else { return true }
            return !ids.contains(c)
        }.count
        if loose > 0 { out.append("\(loose) élément\(loose > 1 ? "s" : "") sans circuit.") }
        let lampIDs = Set(p.items.filter { $0.kind == .lamp }.map(\.id))
        let controlled = Set(p.items.filter { $0.kind == .lightSwitch }.flatMap { $0.controls ?? [] })
        let free = lampIDs.subtracting(controlled).count
        if free > 0 { out.append("\(free) lampe\(free > 1 ? "s" : "") sans interrupteur.") }
        let dead = p.items.filter { $0.kind == .lightSwitch && ($0.controls ?? []).filter { lampIDs.contains($0) }.isEmpty }.count
        if dead > 0 { out.append("\(dead) interrupteur\(dead > 1 ? "s" : "") ne commande\(dead > 1 ? "nt" : "") aucune lampe.") }
        return out
    }

    /// Enlève un circuit (ses éléments n'ont plus de circuit).
    static func remove(_ id: UUID, from p: inout Plan) {
        p.circuits.removeAll { $0.id == id }
        for k in p.items.indices where p.items[k].circuit == id { p.items[k].circuit = nil }
    }

    /// Test anti-plantage : un plan avec 10 prises, 9 lampes et 2 interrupteurs.
    static func selfTest() -> (ok: Bool, text: String) {
        var p = Plan(name: "Test électrique", type: .piece)
        p.walls = [Wall(a: Pt(x: 0, y: 0), b: Pt(x: 600, y: 0)), Wall(a: Pt(x: 600, y: 0), b: Pt(x: 600, y: 400)),
                   Wall(a: Pt(x: 600, y: 400), b: Pt(x: 0, y: 400)), Wall(a: Pt(x: 0, y: 400), b: Pt(x: 0, y: 0))]
        for k in 0..<10 { var o = Item.make(.outlet); o.wallID = p.walls[k % 4].id; o.t = Double(30 + k * 25); o.side = 1; p.items.append(o) }
        for k in 0..<9 { var l = Item.make(.lamp); l.pos = Pt(x: Double(60 + k * 55), y: 200); p.items.append(l) }
        for k in 0..<2 { var s = Item.make(.lightSwitch); s.wallID = p.walls[0].id; s.t = Double(100 + k * 300); p.items.append(s) }
        let before = check(p)
        let n = propose(&p)
        let after = check(p)
        let light = p.circuits.filter { $0.kind == "eclairage" }.count, plugs = p.circuits.filter { $0.kind == "prises" }.count
        let switchesOK = p.items.filter { $0.kind == .lightSwitch }.allSatisfy { !($0.controls ?? []).isEmpty }
        let text = "\(n) circuits (\(light) éclairage, \(plugs) prises), avant : \(before.first ?? "-"), après : \(after.isEmpty ? "rien à revoir" : after.joined(separator: " "))"
        return (light == 2 && plugs == 1 && switchesOK && after.isEmpty, text)
    }
}
