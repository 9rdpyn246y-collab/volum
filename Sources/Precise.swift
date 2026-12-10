// Precise — dessin précis (v1.27) : saisie de longueur / angle / coordonnées, accrochages fins
// (extrémité, milieu, intersection, perpendiculaire, sur le mur), lignes de construction, décalage, arcs.
// Même logique que web/js/precise.js.
import Foundation

enum SnapKind: Int {
    case end = 0, inter, mid, perp, on, guide
    var label: String {
        switch self {
        case .end: return "Extrémité"
        case .mid: return "Milieu"
        case .inter: return "Intersection"
        case .perp: return "Perpendiculaire"
        case .on: return "Sur le mur"
        case .guide: return "Sur la ligne"
        }
    }
}

enum Precise {
    /// Caractères acceptés pendant la saisie au clavier.
    static let entryChars = "0123456789,.<;-@"

    private static func num(_ s: Substring) -> Double? {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    /// « 350 » = 350 cm vers la souris ; « 350<30 » = 350 cm à 30° (0° à droite, sens inverse des aiguilles d'une montre) ;
    /// « 120;-40 » = 120 cm à droite et 40 cm vers le bas (le haut est positif, comme en DAO).
    static func parse(_ text: String, from last: Pt, toward: Pt?) -> Pt? {
        var t = text.replacingOccurrences(of: " ", with: "")
        if t.hasPrefix("@") { t.removeFirst() }
        if t.isEmpty { return nil }
        if t.contains(";") {
            let parts = t.split(separator: ";", omittingEmptySubsequences: false)
            guard parts.count == 2, let dx = num(parts[0]), let dy = num(parts[1]), dx != 0 || dy != 0 else { return nil }
            return Pt(x: last.x + dx, y: last.y - dy)
        }
        if t.contains("<") {
            let parts = t.split(separator: "<", omittingEmptySubsequences: false)
            guard parts.count == 2, let l = num(parts[0]), l > 0, let a = num(parts[1]) else { return nil }
            let r = a * .pi / 180
            return Pt(x: last.x + cos(r) * l, y: last.y - sin(r) * l)
        }
        guard let l = num(Substring(t)), l > 0 else { return nil }
        var d = (toward ?? last + Pt(x: 1, y: 0)) - last
        if d.length < 1e-6 { d = Pt(x: 1, y: 0) }
        return last + d * (l / d.length)
    }

    static func label(_ text: String) -> String {
        if text.isEmpty { return "tape 350, 350<30 (angle) ou 120;-40" }
        if text.contains(";") { return "Décalage : " + text.replacingOccurrences(of: ";", with: " ; ") + " cm  ↵" }
        if text.contains("<") {
            let p = text.split(separator: "<", omittingEmptySubsequences: false)
            return "Longueur \(p[0]) cm, angle \(p.count > 1 && !p[1].isEmpty ? String(p[1]) : "…")°  ↵"
        }
        return "Longueur : \(text) cm  ↵"
    }

    /// Lignes de construction du plan (deux points distincts chacune).
    static func guides(_ plan: Plan) -> [(Pt, Pt)] {
        (plan.guides ?? []).compactMap { g in
            guard g.count == 4 else { return nil }
            let a = Pt(x: g[0], y: g[1]), b = Pt(x: g[2], y: g[3])
            return a.dist(b) > 0.01 ? (a, b) : nil
        }
    }

    static func lineInter(_ a: Pt, _ b: Pt, _ c: Pt, _ d: Pt) -> (p: Pt, t: Double, u: Double)? {
        let r = b - a, s = d - c
        let den = r.x * s.y - r.y * s.x
        if abs(den) < 1e-9 { return nil }
        let q = c - a
        let t = (q.x * s.y - q.y * s.x) / den
        let u = (q.x * r.y - q.y * r.x) / den
        return (a + r * t, t, u)
    }

    static func foot(_ a: Pt, _ b: Pt, _ p: Pt, clamp: Bool) -> (p: Pt, t: Double) {
        let d = b - a
        let l2 = d.x * d.x + d.y * d.y
        if l2 < 1e-9 { return (a, 0) }
        var t = ((p.x - a.x) * d.x + (p.y - a.y) * d.y) / l2
        if clamp { t = min(max(t, 0), 1) }
        return (a + d * t, t)
    }

    private struct Line { let a: Pt; let b: Pt; let seg: Bool }
    private struct Cand { let p: Pt; let kind: SnapKind; let d: Double }

    /// Accrochage fin : le meilleur point près de p (rayon r en cm), ou nil.
    /// Ordre : extrémité, intersection, milieu, perpendiculaire (depuis `from`), sur le mur, sur une ligne de construction.
    static func snap(_ plan: Plan, _ p: Pt, radius r: Double, from: Pt? = nil, excluding: Set<UUID> = []) -> (p: Pt, kind: SnapKind)? {
        let walls = plan.walls.filter { !excluding.contains($0.id) }
        let gs = guides(plan)
        var cands: [Cand] = []
        func push(_ q: Pt, _ k: SnapKind) {
            let d = q.dist(p)
            if d < r { cands.append(Cand(p: q, kind: k, d: d)) }
        }
        for w in walls {
            push(w.a, .end); push(w.b, .end)
            push((w.a + w.b) * 0.5, .mid)
        }
        var lines: [Line] = walls.filter { $0.length > 1 }.map { Line(a: $0.a, b: $0.b, seg: true) }
        lines += gs.map { Line(a: $0.0, b: $0.1, seg: false) }
        let near = lines.filter { foot($0.a, $0.b, p, clamp: $0.seg).p.dist(p) < r }
        if near.count > 1 {
            for i in 0..<(near.count - 1) {
                for j in (i + 1)..<near.count {
                    guard let x = lineInter(near[i].a, near[i].b, near[j].a, near[j].b) else { continue }
                    let okI = !near[i].seg || (x.t > -0.02 && x.t < 1.02)
                    let okJ = !near[j].seg || (x.u > -0.02 && x.u < 1.02)
                    if okI && okJ { push(x.p, .inter) }
                }
            }
        }
        if let f0 = from {
            for w in walls {
                let f = foot(w.a, w.b, f0, clamp: false)
                if f.t > 0.001 && f.t < 0.999 && f.p.dist(f0) > 1 { push(f.p, .perp) }
            }
        }
        for w in walls {
            let f = foot(w.a, w.b, p, clamp: true)
            if f.t > 0 && f.t < 1 { push(f.p, .on) }
        }
        for g in gs { push(foot(g.0, g.1, p, clamp: false).p, .guide) }
        // les accrochages forts gagnent s'ils sont assez près (60 % du rayon)
        func score(_ c: Cand) -> Int { (c.d < r * 0.6 ? 0 : 10) + c.kind.rawValue }
        guard let best = cands.min(by: { score($0) != score($1) ? score($0) < score($1) : $0.d < $1.d }) else { return nil }
        return (Pt(x: (best.p.x * 10).rounded() / 10, y: (best.p.y * 10).rounded() / 10), best.kind)
    }

    /// Copie parallèle d'un segment, décalée de d cm (même côté que le site pour d > 0).
    static func offset(_ a: Pt, _ b: Pt, by d: Double) -> (Pt, Pt) {
        let l = max(a.dist(b), 0.0001)
        let n = Pt(x: -(b.y - a.y) / l, y: (b.x - a.x) / l)
        return (a + n * d, b + n * d)
    }

    /// Points d'un arc de a à b passant par m (cercle par 3 points), segments d'environ `seg` cm (6 à 48).
    static func arc(_ a: Pt, _ m: Pt, _ b: Pt, seg: Double = 40) -> [Pt] {
        let m1 = (a + m) * 0.5, m2 = (m + b) * 0.5
        let n1 = m1 + Pt(x: -(m.y - a.y), y: m.x - a.x)
        let n2 = m2 + Pt(x: -(b.y - m.y), y: b.x - m.x)
        guard let x = lineInter(m1, n1, m2, n2) else { return [a, b] }
        let c = x.p, r = c.dist(a)
        if r > 1e5 { return [a, b] }
        func ang(_ q: Pt) -> Double { atan2(q.y - c.y, q.x - c.x) }
        func norm(_ v: Double) -> Double { var t = v.truncatingRemainder(dividingBy: 2 * .pi); if t < 0 { t += 2 * .pi }; return t }
        let a0 = ang(a)
        var sweep = norm(ang(b) - a0)
        if norm(ang(m) - a0) > sweep { sweep -= 2 * .pi }
        let n = min(48, max(6, Int((abs(sweep) * r / seg).rounded(.up))))
        var pts: [Pt] = []
        for k in 0...n {
            if k == 0 { pts.append(a); continue }
            if k == n { pts.append(b); continue }
            let t = a0 + sweep * Double(k) / Double(n)
            pts.append(Pt(x: c.x + r * cos(t), y: c.y + r * sin(t)))
        }
        return pts
    }

    /// Vérification rapide (même test que le site). Rend la liste des erreurs.
    static func selfTest() -> [String] {
        var errs: [String] = []
        let o = Pt(x: 0, y: 0)
        func near(_ q: Pt?, _ x: Double, _ y: Double) -> Bool { guard let q = q else { return false }; return abs(q.x - x) < 0.01 && abs(q.y - y) < 0.01 }
        if !near(parse("350<90", from: o, toward: nil), 0, -350) { errs.append("angle") }
        if !near(parse("120;-40", from: o, toward: nil), 120, 40) { errs.append("coordonnées") }
        if !near(parse("2,5", from: o, toward: Pt(x: 0, y: 10)), 0, 2.5) { errs.append("longueur") }
        var plan = Plan(name: "test", type: .piece)
        plan.walls = [Wall(a: Pt(x: 0, y: 0), b: Pt(x: 400, y: 0)), Wall(a: Pt(x: 200, y: -100), b: Pt(x: 200, y: 300))]
        plan.guides = [[0, 100, 10, 100]]
        if let s = snap(plan, Pt(x: 203, y: 2), radius: 10), s.kind == .mid || s.kind == .inter {} else { errs.append("milieu/intersection") }
        if let s = snap(plan, Pt(x: 198, y: 101), radius: 10), s.kind == .inter {} else { errs.append("intersection ligne") }
        if !near(snap(plan, Pt(x: 50, y: 3), radius: 10, from: Pt(x: 50, y: 200))?.p, 50, 0) { errs.append("perpendiculaire") }
        if !near(offset(Pt(x: 0, y: 0), Pt(x: 100, y: 0), by: 20).0, 0, 20) { errs.append("décalage") }
        let pts = arc(Pt(x: 0, y: 0), Pt(x: 100, y: -100), Pt(x: 200, y: 0))
        if pts.count < 7 || !pts.allSatisfy({ abs($0.dist(Pt(x: 100, y: 0)) - 100) < 0.01 }) { errs.append("arc") }
        return errs
    }
}
