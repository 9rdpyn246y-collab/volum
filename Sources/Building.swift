// Building — plusieurs étages (v1.18) : les plans d'un projet qui ont un niveau forment un bâtiment.
// Ajouter un étage, empiler les niveaux en 3D, et poser un toit (plat, 2 pans, 4 pans).
import Cocoa
import SceneKit

enum Building {
    static let slab = 20.0   // épaisseur d'un plancher entre deux niveaux (cm)

    static func levelName(_ l: Int) -> String {
        l == 0 ? "Rez-de-chaussée" : l < 0 ? (l == -1 ? "Sous-sol" : "Sous-sol \(-l)") : (l == 1 ? "1er étage" : "\(l)e étage")
    }

    /// Les plans du bâtiment, du plus bas au plus haut.
    static func levels(_ project: Project) -> [Plan] {
        project.plans.filter { $0.level != nil }.sorted { ($0.level ?? 0) < ($1.level ?? 0) }
    }

    /// Hauteur du sol d'un niveau (cm), le rez-de-chaussée à 0.
    static func elevation(of plan: Plan, in project: Project) -> Double {
        guard let l = plan.level else { return 0 }
        let all = levels(project)
        // chaque niveau a son plancher (Plan.slab, 20 cm par défaut) : celui du dessous d'un étage, ou celui du rez-de-chaussée pour un sous-sol
        var z = 0.0
        for p in all {
            let pl = p.level ?? 0
            if l >= 0 {
                if pl >= 0 && pl < l { z += p.wallHeight }
                if pl > 0 && pl <= l { z += Structure.slab(of: p) }
            } else {
                if pl < 0 && pl >= l { z -= p.wallHeight }
                if pl <= 0 && pl > l { z -= Structure.slab(of: p) }
            }
        }
        return z
    }

    /// Le niveau juste en dessous (pour le voir en transparence sur le plan).
    static func below(_ plan: Plan, in project: Project) -> Plan? {
        guard let l = plan.level else { return nil }
        return levels(project).last { ($0.level ?? 0) < l }
    }

    /// Nouveau niveau au-dessus (ou en dessous) du plan : mêmes murs extérieurs, sans portes ni meubles.
    static func newLevel(from plan: Plan, in project: Project, up: Bool) -> Plan {
        let used = Set(project.plans.compactMap(\.level))
        var l = (plan.level ?? 0) + (up ? 1 : -1)
        while used.contains(l) { l += up ? 1 : -1 }
        var p = Plan(name: levelName(l), type: plan.type)
        p.level = l
        p.floor = plan.floor
        p.wallColor = plan.wallColor
        // on garde les murs qui font le tour (ceux d'une pièce fermée), avec de nouveaux identifiants
        let rooms = Rooms.find(in: plan)
        let outer: [Wall] = plan.walls.filter { w in rooms.isEmpty || rooms.contains { r in Norms.walls(of: r, in: plan).contains { $0.id == w.id } } }
        p.walls = outer.map { var w = $0; w.id = UUID(); w.color = nil; w.hideDim = nil; return w }
        return p
    }

    // MARK: 3D

    /// Les autres niveaux du bâtiment, posés à leur hauteur. Les niveaux au-dessus sont transparents pour voir dedans.
    static func addOtherLevels(of plan: Plan, project: Project, to root: SCNNode, hour: Double) {
        guard plan.level != nil else { return }
        let base = elevation(of: plan, in: project)
        for other in levels(project) where other.id != plan.id {
            let scene = Scene3D.build(other, walk: false, hour: hour, building: false)
            let holder = SCNNode()
            holder.name = "niveau:" + other.id.uuidString
            holder.position = SCNVector3(0, CGFloat((elevation(of: other, in: project) - base) / 100), 0)
            for n in scene.rootNode.childNodes where n.light == nil && n.camera == nil && n.name != "camera" {
                n.removeFromParentNode()
                holder.addChildNode(n)
            }
            if (other.level ?? 0) > (plan.level ?? 0) { holder.opacity = 0.22 }
            // plancher entre les niveaux
            if let b = other.bounds, (other.level ?? 0) != 0 {
                let w = b.max.x - b.min.x, d = b.max.y - b.min.y
                let t = Structure.slab(of: other)
                let g = SCNBox(width: CGFloat(w / 100), height: CGFloat(t / 100), length: CGFloat(d / 100), chamferRadius: 0)
                g.firstMaterial = Scene3D.material(NSColor(white: 0.82, alpha: 1), roughness: 0.9)
                let s = SCNNode(geometry: g)
                s.position = SCNVector3(CGFloat((b.min.x + w / 2) / 100), CGFloat(-t / 200 - 0.012), CGFloat((b.min.y + d / 2) / 100))
                holder.addChildNode(s)
            }
            root.addChildNode(holder)
        }
    }

    /// Le toit du plan, posé en haut des murs.
    static func roofNode(_ plan: Plan) -> SCNNode? {
        guard let kind = plan.roof, let b = plan.bounds else { return nil }
        let over = 30.0 + (plan.walls.map(\.thickness).max() ?? 15) / 2
        let x0 = (b.min.x - over) / 100, x1 = (b.max.x + over) / 100
        let z0 = (b.min.y - over) / 100, z1 = (b.max.y + over) / 100
        let y0 = plan.wallHeight / 100
        let tiles = Scene3D.material(NSColor(calibratedRed: 0.61, green: 0.29, blue: 0.20, alpha: 1), roughness: 0.85)
        tiles.isDoubleSided = true
        let gable = Scene3D.material(Materials.wall(plan.wallColor).color, roughness: 0.9)
        gable.isDoubleSided = true
        let node = SCNNode()
        node.name = "toit"
        if kind == "plat" {
            let g = SCNBox(width: CGFloat(x1 - x0), height: 0.25, length: CGFloat(z1 - z0), chamferRadius: 0)
            g.firstMaterial = Scene3D.material(NSColor(white: 0.55, alpha: 1), roughness: 0.9)
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(CGFloat((x0 + x1) / 2), CGFloat(y0 + 0.125), CGFloat((z0 + z1) / 2))
            node.addChildNode(n)
            return node
        }
        let pitch = (plan.roofPitch ?? 35) * .pi / 180
        let alongX = (x1 - x0) >= (z1 - z0)          // le faîtage suit le grand côté
        let half = alongX ? (z1 - z0) / 2 : (x1 - x0) / 2
        let rise = tan(pitch) * half
        let cx = (x0 + x1) / 2, cz = (z0 + z1) / 2
        let top = y0 + rise
        // faîtage : 2 pans = d'un bout à l'autre ; 4 pans = raccourci de « half » à chaque bout
        let inset = kind == "quatre-pans" ? half : 0
        var v: [SCNVector3] = []
        func V(_ x: Double, _ y: Double, _ z: Double) -> SCNVector3 { SCNVector3(CGFloat(x), CGFloat(y), CGFloat(z)) }
        let r1: SCNVector3, r2: SCNVector3
        if alongX { r1 = V(x0 + inset, top, cz); r2 = V(x1 - inset, top, cz) } else { r1 = V(cx, top, z0 + inset); r2 = V(cx, top, z1 - inset) }
        let c00 = V(x0, y0, z0), c10 = V(x1, y0, z0), c11 = V(x1, y0, z1), c01 = V(x0, y0, z1)
        var slopes: [[SCNVector3]] = []
        var ends: [[SCNVector3]] = []
        if alongX {
            slopes = [[c00, c10, r2, r1], [c01, r1, r2, c11]]
            ends = [[c00, r1, c01], [c10, c11, r2]]
        } else {
            slopes = [[c00, r1, r2, c01], [c10, c11, r2, r1]]
            ends = [[c00, c10, r1], [c01, r2, c11]]
        }
        func mesh(_ polys: [[SCNVector3]], _ mat: SCNMaterial) -> SCNNode {
            v = []
            var idx: [Int32] = []
            for poly in polys {
                let start = Int32(v.count)
                v += poly
                for k in 1..<(poly.count - 1) { idx += [start, start + Int32(k), start + Int32(k + 1)] }
            }
            let src = SCNGeometrySource(vertices: v)
            let el = SCNGeometryElement(indices: idx, primitiveType: .triangles)
            let g = SCNGeometry(sources: [src], elements: [el])
            g.firstMaterial = mat
            return SCNNode(geometry: g)
        }
        node.addChildNode(mesh(slopes, tiles))
        // 2 pans : pignons en maçonnerie ; 4 pans : croupes en tuiles
        node.addChildNode(mesh(ends, kind == "quatre-pans" ? tiles : gable))
        return node
    }

    /// Test anti-plantage : 2 niveaux + toit, et la scène 3D se construit.
    static func selfTest() -> String? {
        var p0 = Plan(name: "RDC", type: .maison)
        p0.addPolygon([Pt(x: 0, y: 0), Pt(x: 800, y: 0), Pt(x: 800, y: 600), Pt(x: 0, y: 600)], height: 250)
        p0.level = 0
        var proj = Project(plans: [p0])
        var p1 = newLevel(from: p0, in: proj, up: true)
        p1.roof = "deux-pans"
        proj.plans.append(p1)
        guard p1.level == 1, p1.walls.count == 4, elevation(of: p1, in: proj) == 270 else { return nil }
        guard roofNode(p1) != nil else { return nil }
        p1.roof = "quatre-pans"
        guard roofNode(p1) != nil else { return nil }
        let scene = Scene3D.build(p1, project: proj)
        let n = scene.rootNode.childNodes.filter { ($0.name ?? "").hasPrefix("niveau:") }.count
        return "\(proj.plans.count) niveaux, \(n) autre(s) niveau(x) en 3D, 1er étage à \(Int(elevation(of: p1, in: proj))) cm"
    }
}
