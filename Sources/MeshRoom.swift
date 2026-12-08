// MeshRoom — lit un scan « maillage » (un seul objet 3D sans noms, comme l'export USDZ de 3D Scanner App)
// et en retrouve la pièce : sol, hauteur, murs (contour), portes et gros meubles.
// Méthode : on prend les points du maillage, on coupe une tranche haute (au-dessus des portes) pour voir les murs,
// on trouve l'orientation des murs, on remplit l'intérieur de la pièce sur une grille de 5 cm, puis on suit son contour.
import Cocoa
import SceneKit
import simd

enum MeshRoom {
    struct P3 { var x: Double; var h: Double; var z: Double }

    /// Tous les sommets de la scène, en coordonnées monde (mètres, y vers le haut).
    static func vertices(_ scene: SCNScene) -> [SIMD3<Double>] {
        var out: [SIMD3<Double>] = []
        scene.rootNode.enumerateHierarchy { node, _ in
            guard let g = node.geometry else { return }
            let m = node.simdWorldTransform
            for src in g.sources(for: .vertex) {
                let n = src.vectorCount, stride = src.dataStride, off = src.dataOffset
                let bpc = src.bytesPerComponent
                guard src.componentsPerVector >= 3, src.usesFloatComponents, bpc == 4 || bpc == 8 else { continue }
                src.data.withUnsafeBytes { raw in
                    for i in 0..<n {
                        let b = i * stride + off
                        guard b + 3 * bpc <= raw.count else { break }
                        let v: SIMD3<Float>
                        if bpc == 4 {
                            v = SIMD3(raw.loadUnaligned(fromByteOffset: b, as: Float.self),
                                      raw.loadUnaligned(fromByteOffset: b + 4, as: Float.self),
                                      raw.loadUnaligned(fromByteOffset: b + 8, as: Float.self))
                        } else {
                            v = SIMD3(Float(raw.loadUnaligned(fromByteOffset: b, as: Double.self)),
                                      Float(raw.loadUnaligned(fromByteOffset: b + 8, as: Double.self)),
                                      Float(raw.loadUnaligned(fromByteOffset: b + 16, as: Double.self)))
                        }
                        let w = m * SIMD4<Float>(v, 1)
                        out.append(SIMD3(Double(w.x), Double(w.y), Double(w.z)))
                    }
                }
            }
        }
        return out
    }

    struct Cell: Hashable { var i: Int; var j: Int }

    static func build(_ pts0: [SIMD3<Double>], name: String, type: PlanType) -> (Plan?, String) {
        let fail = "Je ne retrouve pas la pièce dans ce scan. Refais-le en mode RoomPlan en faisant tout le tour de la pièce, murs bien visibles."
        guard pts0.count > 500 else { return (nil, fail) }
        // Unités : si la pièce fait plus de 60 unités, le fichier est en cm.
        let ys0 = pts0.map(\.y).sorted()
        let span = ys0[ys0.count * 98 / 100] - ys0[ys0.count * 2 / 100]
        let unit = span > 60 ? 0.01 : 1.0
        let pts = unit == 1 ? pts0 : pts0.map { $0 * unit }
        let ys = pts.map(\.y).sorted()
        let floor = ys[ys.count * 2 / 100]

        // Plans horizontaux très chargés (sol, plafond, dessus de meubles) : on les écarte des tranches.
        var hist: [Int: Int] = [:]
        for p in pts { hist[Int((p.y * 100).rounded()), default: 0] += 1 }
        let denseKeys = hist.filter { Double($0.value) > 0.015 * Double(pts.count) }.map { Double($0.key) / 100 }
        func isDense(_ y: Double) -> Bool { denseKeys.contains { abs($0 - y) < 0.03 } }
        // Hauteur sous plafond : le plan horizontal le plus chargé à plus de 2 m du sol.
        let ceilings = hist.filter { Double($0.key) / 100 > floor + 2.0 }.sorted { $0.value > $1.value }
        var height = (ceilings.first.map { Double($0.key) / 100 } ?? ys[ys.count * 98 / 100]) - floor
        if !(2.0...5.0).contains(height) { height = 2.5 }

        // Tranche haute (2,10 à 2,45 m) : les murs passent au-dessus des portes et fenêtres, les meubles sont en dessous.
        var band = pts.filter { $0.y >= floor + 2.10 && $0.y <= floor + min(2.45, height - 0.1) && !isDense($0.y) }.map { SIMD2($0.x, $0.z) }
        if band.count < 200 {
            band = pts.filter { $0.y >= floor + height * 0.6 && $0.y <= floor + height - 0.1 && !isDense($0.y) }.map { SIMD2($0.x, $0.z) }
        }
        guard band.count >= 100 else { return (nil, fail) }

        // Orientation des murs : l'angle qui aligne le mieux les points sur des droites.
        func score(_ th: Double) -> Int {
            let c = cos(th), s = sin(th)
            var hx: [Int: Int] = [:], hz: [Int: Int] = [:]
            for p in band { hx[Int((p.x * c + p.y * s) / 0.02), default: 0] += 1; hz[Int((-p.x * s + p.y * c) / 0.02), default: 0] += 1 }
            return hx.values.reduce(0) { $0 + $1 * $1 } + hz.values.reduce(0) { $0 + $1 * $1 }
        }
        var bestA = 0.0, bestS = -1
        for k in 0..<180 { let a = Double(k) / 2 * .pi / 180; let sc = score(a); if sc > bestS { bestS = sc; bestA = a } }
        let c = cos(bestA), s = sin(bestA)
        func rot(_ x: Double, _ z: Double) -> SIMD2<Double> { SIMD2(x * c + z * s, -x * s + z * c) }
        let rb = band.map { rot($0.x, $0.y) }

        // Grille de 5 cm.
        let cell = 0.05
        let minX = (rb.map(\.x).min() ?? 0) - 0.5, minZ = (rb.map(\.y).min() ?? 0) - 0.5
        let W = Int(((rb.map(\.x).max() ?? 0) + 0.5 - minX) / cell) + 1
        let H = Int(((rb.map(\.y).max() ?? 0) + 0.5 - minZ) / cell) + 1
        guard W > 4, H > 4, W * H < 4_000_000 else { return (nil, fail) }
        var wall = [Bool](repeating: false, count: W * H)
        let D = 2
        for p in rb {
            let i = Int((p.x - minX) / cell), j = Int((p.y - minZ) / cell)
            for dj in -D...D { for di in -D...D {
                let a = i + di, b = j + dj
                if a >= 0, a < W, b >= 0, b < H { wall[b * W + a] = true }
            } }
        }
        // Zones vides fermées (sans toucher le bord) : les pièces. On garde la plus grande.
        var label = [Int](repeating: -1, count: W * H)
        var best: [Cell] = []
        for start in 0..<(W * H) where !wall[start] && label[start] < 0 {
            var stack = [start], comp: [Cell] = [], leak = false
            label[start] = start
            while let k = stack.popLast() {
                let i = k % W, j = k / W
                comp.append(Cell(i: i, j: j))
                if i == 0 || j == 0 || i == W - 1 || j == H - 1 { leak = true }
                for (a, b) in [(i + 1, j), (i - 1, j), (i, j + 1), (i, j - 1)] where a >= 0 && a < W && b >= 0 && b < H {
                    let q = b * W + a
                    if !wall[q] && label[q] < 0 { label[q] = start; stack.append(q) }
                }
            }
            if !leak && comp.count > best.count { best = comp }
        }
        guard Double(best.count) * cell * cell > 2 else { return (nil, fail) }
        let region = Set(best)

        // Contour de la zone (arêtes des cases), dans le sens des aiguilles d'une montre (y vers le bas).
        var out: [Cell: [Cell]] = [:]
        for r in best {
            let i = r.i, j = r.j
            if !region.contains(Cell(i: i, j: j - 1)) { out[Cell(i: i, j: j), default: []].append(Cell(i: i + 1, j: j)) }
            if !region.contains(Cell(i: i + 1, j: j)) { out[Cell(i: i + 1, j: j), default: []].append(Cell(i: i + 1, j: j + 1)) }
            if !region.contains(Cell(i: i, j: j + 1)) { out[Cell(i: i + 1, j: j + 1), default: []].append(Cell(i: i, j: j + 1)) }
            if !region.contains(Cell(i: i - 1, j: j)) { out[Cell(i: i, j: j + 1), default: []].append(Cell(i: i, j: j)) }
        }
        var longest: [Cell] = []
        var used = Set<[Int]>()
        for (a, list) in out { for b in list where !used.contains([a.i, a.j, b.i, b.j]) {
            var loop = [a], cur = (a, b)
            while !used.contains([cur.0.i, cur.0.j, cur.1.i, cur.1.j]) {
                used.insert([cur.0.i, cur.0.j, cur.1.i, cur.1.j])
                loop.append(cur.1)
                guard let nx = out[cur.1]?.first(where: { !used.contains([cur.1.i, cur.1.j, $0.i, $0.j]) }) else { break }
                cur = (cur.1, nx)
            }
            loop.removeLast()
            if loop.count > longest.count { longest = loop }
        } }
        var poly = simplify(longest)
        poly = dejog(poly, minLen: 3)
        guard poly.count >= 4 else { return (nil, fail) }

        // De la case (en m, repère tourné) au plan (cm). Le contour de la zone est à ~12,5 cm des murs :
        // on le décale vers l'extérieur jusqu'à l'axe des murs (surface + demi-épaisseur).
        let thick = 10.0
        let pushOut = (Double(D) + 0.5) * cell * 100 + thick / 2
        var pts2 = poly.map { Pt(x: (minX + Double($0.i) * cell) * 100, y: (minZ + Double($0.j) * cell) * 100) }
        pts2 = offsetRectilinear(pts2, by: pushOut)
        let ox = (pts2.map(\.x).min() ?? 0) - 20, oz = (pts2.map(\.y).min() ?? 0) - 20
        func toPlan(_ x: Double, _ z: Double) -> Pt { Pt(x: x * 100 - ox, y: z * 100 - oz) }   // x, z déjà tournés, en m
        pts2 = pts2.map { Pt(x: $0.x - ox, y: $0.y - oz) }

        var plan = Plan(name: name, type: type)
        plan.addPolygon(pts2, height: (height * 100).rounded(), thickness: thick)

        // Portes : un trou d'au moins 55 cm dans le mur, entre 15 cm et 1,90 m de haut.
        let all = pts.map { p -> P3 in let r = rot(p.x, p.z); return P3(x: r.x, h: p.y - floor, z: r.y) }
        var doors = 0
        for w in plan.walls where w.length > 70 {
            let L = w.length
            let bins = Int(L / 10) + 1
            var low = [Bool](repeating: false, count: bins), mid = low
            let surf = w.a + w.normal * (-thick / 2)   // surface intérieure (côté pièce = −normale)
            for p in all where p.h > 0.15 && p.h < 1.9 {
                let q = toPlan(p.x, p.z) - surf
                let off = q.x * w.normal.x + q.y * w.normal.y, t = q.x * w.dir.x + q.y * w.dir.y
                guard abs(off) < 12, t >= 0, t < L else { continue }
                let b = Int(t / 10)
                if p.h < 0.8 { low[b] = true } else if p.h >= 1.0 { mid[b] = true }
            }
            var k = 1
            while k < bins - 1 {
                if !low[k] && !mid[k] {
                    var e = k
                    while e + 1 < bins - 1 && !low[e + 1] && !mid[e + 1] { e += 1 }
                    let width = Double(e - k + 1) * 10 + 10   // les cases du bord du trou sont à moitié pleines
                    if width >= 55 && width <= 200 {
                        var d = Item.make(.door); d.wallID = w.id; d.width = min(width, L - 10); d.t = (Double(k) + Double(e + 1)) * 5
                        plan.items.append(d); doors += 1
                    }
                    k = e + 1
                } else { k += 1 }
            }
        }

        // Gros meubles : amas de points entre 10 cm et 2,10 m, loin des murs.
        var cells: [Cell: Double] = [:]
        let g = 0.1
        for p in all where p.h > 0.08 && p.h < 2.1 {
            let i = Int((p.x - minX) / cell), j = Int((p.z - minZ) / cell)
            guard [-4, 0, 4].allSatisfy({ di in [-4, 0, 4].allSatisfy { dj in region.contains(Cell(i: i + di, j: j + dj)) } }) else { continue }
            let key = Cell(i: Int((p.x - minX) / g), j: Int((p.z - minZ) / g))
            cells[key] = max(cells[key] ?? 0, p.h)
        }
        var seen = Set<Cell>()
        for k0 in cells.keys where !seen.contains(k0) {
            var stack = [k0], comp: [Cell] = []
            while let k = stack.popLast() {
                guard !seen.contains(k), cells[k] != nil else { continue }
                seen.insert(k); comp.append(k)
                for di in -2...2 { for dj in -2...2 { stack.append(Cell(i: k.i + di, j: k.j + dj)) } }
            }
            let area = Double(comp.count) * g * g
            guard area >= 0.15 else { continue }
            let i0 = comp.map(\.i).min()!, i1 = comp.map(\.i).max()!, j0 = comp.map(\.j).min()!, j1 = comp.map(\.j).max()!
            let w = Double(i1 - i0 + 1) * g * 100, d = Double(j1 - j0 + 1) * g * 100
            let h = (comp.compactMap { cells[$0] }.max() ?? 0.5) * 100
            let center = toPlan(minX + Double(i0 + i1 + 1) / 2 * g, minZ + Double(j0 + j1 + 1) / 2 * g)
            let big = max(w, d), small = min(w, d)
            let id: String
            if h < 75 && big >= 180 && small >= 85 { id = small <= 110 ? "lit-90" : small <= 150 ? "lit-140" : small <= 170 ? "lit-160" : "lit-180" }
            else if h >= 150 { id = big >= 140 ? "armoire-3" : "armoire-2" }
            else if h >= 65 && h < 85 && big >= 90 { id = big >= 150 ? "table-160" : "bureau-120" }
            else if h < 65 && big < 70 { id = "chevet" }
            else if h < 50 && big >= 80 { id = "table-basse" }
            else { id = "commode" }
            guard let m = Catalog.model(id) else { continue }
            var f = Furniture(from: m, at: center)
            // le grand côté du meuble le long de la largeur (x) ; lit : la longueur en profondeur
            if id.hasPrefix("lit") {
                f.width = small; f.depth = big; f.rotation = w > d ? 90 : 0
            } else {
                f.width = big; f.depth = small; f.rotation = w >= d ? 0 : 90
            }
            f.height = max(h, 20)
            plan.furniture.append(f)
        }
        for r in Rooms.find(in: plan) {
            var lamp = Item.make(.lamp); lamp.pos = r.center; lamp.elevation = max(height * 100 - 20, 10)
            plan.items.append(lamp)
        }
        let msg = "Scan lu comme un maillage 3D : \(plan.walls.count) murs (hauteur \(safeInt(height * 100)) cm), \(doors) porte\(doors > 1 ? "s" : ""), \(plan.furniture.count) meuble\(plan.furniture.count > 1 ? "s" : "") repérés à leur taille. Les fenêtres ne se voient pas dans ce type de scan : ajoute-les à la main (clic droit sur le mur)."
        return (plan, msg)
    }

    static func simplify(_ p: [Cell]) -> [Cell] {
        var pts = p
        var changed = true
        while changed && pts.count > 3 {
            changed = false
            let n = pts.count
            for k in 0..<n {
                let a = pts[(k + n - 1) % n], b = pts[k], c = pts[(k + 1) % n]
                if (a.i == b.i && b.i == c.i) || (a.j == b.j && b.j == c.j) { pts.remove(at: k); changed = true; break }
            }
        }
        return pts
    }

    /// Supprime les petits décrochés (< minLen cases) en prolongeant le plus long des deux côtés voisins.
    static func dejog(_ p: [Cell], minLen: Int) -> [Cell] {
        var pts = p
        var guardCount = 0
        var changed = true
        while changed && pts.count > 4 && guardCount < 500 {
            changed = false; guardCount += 1
            let n = pts.count
            for k in 0..<n {
                let a = pts[k], b = pts[(k + 1) % n]
                let L = abs(a.i - b.i) + abs(a.j - b.j)
                guard L < minLen else { continue }
                let prev = pts[(k + n - 1) % n], c = pts[(k + 2) % n]
                let l1 = abs(prev.i - a.i) + abs(prev.j - a.j), l2 = abs(b.i - c.i) + abs(b.j - c.j)
                if a.i == b.i {   // petit côté vertical
                    if l1 >= l2 { pts[(k + 1) % n] = Cell(i: b.i, j: a.j); pts[(k + 2) % n] = Cell(i: c.i, j: a.j) }
                    else { pts[k] = Cell(i: a.i, j: b.j); pts[(k + n - 1) % n] = Cell(i: prev.i, j: b.j) }
                } else {
                    if l1 >= l2 { pts[(k + 1) % n] = Cell(i: a.i, j: b.j); pts[(k + 2) % n] = Cell(i: a.i, j: c.j) }
                    else { pts[k] = Cell(i: b.i, j: a.j); pts[(k + n - 1) % n] = Cell(i: b.i, j: prev.j) }
                }
                pts = simplify(pts)
                changed = true
                break
            }
        }
        return pts
    }

    /// Décale un contour à angles droits (sens horaire, y vers le bas) de d vers l'extérieur.
    static func offsetRectilinear(_ p: [Pt], by d: Double) -> [Pt] {
        let n = p.count
        func shifted(_ k: Int) -> (Pt, Pt) {   // côté k décalé
            let a = p[k], b = p[(k + 1) % n]
            let L = max(a.dist(b), 0.0001)
            let dir = (b - a) * (1 / L)
            let nrm = Pt(x: dir.y, y: -dir.x)
            return (a + nrm * d, b + nrm * d)
        }
        return (0..<n).map { k in
            let (p1, q1) = shifted((k + n - 1) % n), (p2, q2) = shifted(k)
            // intersection des deux droites
            let r = q1 - p1, s = q2 - p2
            let den = r.x * s.y - r.y * s.x
            if abs(den) < 1e-9 { return p2 }
            let t = ((p2.x - p1.x) * s.y - (p2.y - p1.y) * s.x) / den
            return p1 + r * t
        }
    }

    /// Test : pièce en L 5 × 4 m (coin 2 × 1,5 m en moins), 2,60 m, tournée de 20°, une porte de 80 cm, un lit 140 × 200.
    static func selfTest() -> Plan? {
        var pts: [SIMD3<Double>] = []
        let ang: Double = 20.0 * Double.pi / 180
        let c: Double = cos(ang), s: Double = sin(ang)
        func add(_ x: Double, _ y: Double, _ z: Double) {
            let wx: Double = x * c - z * s + 3
            let wz: Double = x * s + z * c - 2
            pts.append(SIMD3<Double>(wx, y - 1.4, wz))
        }
        let corners: [Pt] = [Pt(x: 0, y: 0), Pt(x: 5, y: 0), Pt(x: 5, y: 2.5), Pt(x: 3, y: 2.5), Pt(x: 3, y: 4), Pt(x: 0, y: 4)]
        for k in corners.indices {
            let p0 = corners[k], p1 = corners[(k + 1) % corners.count]
            let L: Double = p0.dist(p1)
            for t in stride(from: 0.0, through: L, by: 0.05) {
                let q = p0 + (p1 - p0) * (t / L)
                for y in stride(from: 0.0, through: 2.6, by: 0.07) {
                    let isDoor: Bool = k == 4 && t > 1.0 && t < 1.8 && y < 2.04
                    if !isDoor { add(q.x, y, q.y) }
                }
            }
        }
        for x in stride(from: 0.0, through: 5.0, by: 0.05) {
            for z in stride(from: 0.0, through: 4.0, by: 0.05) { add(x, 0, z); add(x, 2.6, z) }
        }
        for x in stride(from: 1.0, through: 2.4, by: 0.05) {
            for z in stride(from: 0.5, through: 2.5, by: 0.05) { add(x, 0.55, z) }
            for y in stride(from: 0.0, through: 0.55, by: 0.05) { add(x, y, 0.5); add(x, y, 2.5) }
        }
        let (plan, msg) = build(pts, name: "Maillage test", type: .piece)
        print("SMOKE maillage : \(msg)")
        guard let p = plan else { return nil }
        let walls: String = p.walls.map { String(format: "%.0f", $0.length) }.joined(separator: ", ")
        let doors: String = p.items.filter { $0.kind == .door }.map { String(format: "%.0f", $0.width) }.joined(separator: ", ")
        let furn: String = p.furniture.map { "\($0.model) \(safeInt($0.width))x\(safeInt($0.depth))" }.joined(separator: ", ")
        print("SMOKE maillage murs : \(walls) · portes : \(doors) · meubles : \(furn)")
        // murs sur l'axe (5 cm derrière la surface) : 510, 260, 200, 150, 310, 410 ; surface intérieure 17 m²
        let expected: [Double] = [510, 260, 200, 150, 310, 410]
        let area: Double = Rooms.find(in: p).first?.area ?? 0
        print("SMOKE maillage surface : \(area)")
        let wallsOK: Bool = p.walls.count == 6 && p.walls.allSatisfy { w in expected.contains { abs(w.length - $0) < 12 } } && abs(area - 17) < 0.8
        let doorOK: Bool = p.items.contains { $0.kind == .door }
        let bedOK: Bool = p.furniture.contains { $0.model == "lit-140" }
        return wallsOK && doorOK && bedOK ? p : nil
    }
}
