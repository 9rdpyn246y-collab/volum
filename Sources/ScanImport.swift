// ScanImport — « Nouveau plan depuis un scan iPhone » : lit un fichier USDZ exporté par une app
// qui utilise RoomPlan d'Apple (murs, portes, fenêtres, meubles nommés Wall0, Door0, Bed0…) et en fait un plan coté modifiable.
import Cocoa
import SceneKit
import UniformTypeIdentifiers

enum ScanImport {
    struct Box {
        var name: String
        var category: String
        /// Extrémités du grand côté, vues de dessus (cm, x à droite, y vers le bas).
        var a: Pt
        var b: Pt
        var center: Pt
        var length: Double
        var depth: Double
        var height: Double
        var bottom: Double
    }

    static let structure = ["wall", "door", "window", "opening", "floor"]
    /// Catégories d'objets RoomPlan → modèles du catalogue Volum.
    static func catalogID(_ cat: String, width: Double) -> String? {
        switch cat {
        case "bed": return width <= 110 ? "lit-90" : width <= 150 ? "lit-140" : width <= 170 ? "lit-160" : "lit-180"
        case "storage": return width >= 140 ? "armoire-3" : "armoire-2"
        case "sofa": return width >= 190 ? "canape-3" : width >= 110 ? "canape-2" : "fauteuil"
        case "chair": return "chaise"
        case "table": return width <= 130 ? "bureau-120" : "table-160"
        case "television": return "meuble-tv"
        case "refrigerator": return "frigo"
        case "stove", "oven", "dishwasher", "washerdryer", "washer", "dryer", "sink": return cat == "sink" ? "lavabo" : "plan-travail"
        case "bathtub": return "baignoire"
        case "toilet": return "wc"
        case "shower": return "douche"
        default: return nil
        }
    }

    /// « Wall12 », « Door_3 », « Bed0_grp »… → (catégorie, nom) ; nil si ce n'est pas un élément RoomPlan.
    static func category(of name: String) -> String? {
        let low = name.lowercased()
        let known = structure + ["bed", "storage", "sofa", "chair", "table", "television", "refrigerator", "stove", "oven",
                                 "dishwasher", "washerdryer", "washer", "dryer", "sink", "bathtub", "toilet", "shower", "fireplace", "stairs"]
        for c in known.sorted(by: { $0.count > $1.count }) where low.hasPrefix(c) {
            let rest = low.dropFirst(c.count).drop(while: { $0 == "_" })
            // « Wall0 » oui, « Wall_grp » non, « Wall0_grp » non (on prend le parent qui porte le numéro)
            if let f = rest.first, f.isNumber, rest.allSatisfy({ $0.isNumber }) { return c }
        }
        return nil
    }

    /// Lit les boîtes de tous les éléments reconnus dans la scène.
    static func boxes(in scene: SCNScene) -> [Box] {
        var out: [Box] = []
        func visit(_ n: SCNNode) {
            if let name = n.name, let cat = category(of: name) {
                let (lo, hi) = n.boundingBox
                if hi.x >= lo.x {
                    let cy = (lo.y + hi.y) / 2, cz = (lo.z + hi.z) / 2
                    // grand côté horizontal : x ou z local
                    let dx = Double(hi.x - lo.x), dz = Double(hi.z - lo.z)
                    let alongX = dx >= dz
                    let p1 = alongX ? SCNVector3(lo.x, cy, cz) : SCNVector3((lo.x + hi.x) / 2, cy, lo.z)
                    let p2 = alongX ? SCNVector3(hi.x, cy, cz) : SCNVector3((lo.x + hi.x) / 2, cy, hi.z)
                    let q1 = alongX ? SCNVector3((lo.x + hi.x) / 2, cy, lo.z) : SCNVector3(lo.x, cy, cz)
                    let q2 = alongX ? SCNVector3((lo.x + hi.x) / 2, cy, hi.z) : SCNVector3(hi.x, cy, cz)
                    let w1 = n.convertPosition(p1, to: nil), w2 = n.convertPosition(p2, to: nil)
                    let v1 = n.convertPosition(q1, to: nil), v2 = n.convertPosition(q2, to: nil)
                    let top = n.convertPosition(SCNVector3((lo.x + hi.x) / 2, hi.y, cz), to: nil)
                    let bot = n.convertPosition(SCNVector3((lo.x + hi.x) / 2, lo.y, cz), to: nil)
                    let a = Pt(x: Double(w1.x), y: Double(w1.z)), b = Pt(x: Double(w2.x), y: Double(w2.z))
                    let depth = Pt(x: Double(v1.x), y: Double(v1.z)).dist(Pt(x: Double(v2.x), y: Double(v2.z)))
                    out.append(Box(name: name, category: cat, a: a, b: b, center: Pt(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2),
                                   length: a.dist(b), depth: depth, height: abs(Double(top.y - bot.y)), bottom: Double(min(top.y, bot.y))))
                }
                return   // pas besoin de descendre dans le détail de cet élément
            }
            for c in n.childNodes { visit(c) }
        }
        visit(scene.rootNode)
        return out
    }

    /// Construit le plan à partir des boîtes (unités du fichier : mètres en général).
    static func build(_ raw: [Box], name: String, type: PlanType) -> (Plan?, String) {
        let walls0 = raw.filter { $0.category == "wall" && $0.length > 0 }
        guard !walls0.isEmpty else {
            return (nil, "Je ne trouve aucun mur dans ce fichier. Il faut un scan fait en mode « Room » / RoomPlan (pas un scan d'objet ou un nuage de points).")
        }
        // Mètres → cm (si les murs font en moyenne moins de 30 unités, le fichier est en mètres).
        let avg = walls0.map(\.length).reduce(0, +) / Double(walls0.count)
        let k = avg < 30 ? 100.0 : 1.0
        var boxes = raw.map { b -> Box in
            var b = b
            b.a = b.a * k; b.b = b.b * k; b.center = b.center * k
            b.length *= k; b.depth *= k; b.height *= k; b.bottom *= k
            return b
        }
        let floorY = boxes.filter { $0.category == "wall" }.map(\.bottom).min() ?? 0
        // On recale tout pour que le plan commence en (0, 0).
        let all = boxes.filter { $0.category == "wall" }.flatMap { [$0.a, $0.b] }
        let shift = Pt(x: -(all.map(\.x).min() ?? 0) + 20, y: -(all.map(\.y).min() ?? 0) + 20)
        boxes = boxes.map { b in var b = b; b.a = b.a + shift; b.b = b.b + shift; b.center = b.center + shift; return b }

        var plan = Plan(name: name, type: type)
        // Murs : on soude les extrémités proches (moins de 20 cm) pour que les pièces se ferment.
        var ends: [Pt] = []
        func weld(_ p: Pt) -> Pt {
            if let q = ends.first(where: { $0.dist(p) < 20 }) { return q }
            ends.append(p); return p
        }
        var heights: [Double] = []
        for w in boxes where w.category == "wall" && w.length > 5 {
            let a = weld(w.a), b = weld(w.b)
            guard a.dist(b) > 5 else { continue }
            let h = max(w.height, 100)
            heights.append(h)
            plan.walls.append(Wall(a: a, b: b, thickness: max(min(w.depth, 30), type.defaultThickness), height: h))
        }
        // Portes, fenêtres, ouvertures : sur le mur le plus proche.
        var counts: [String: Int] = [:]
        for o in boxes where ["door", "window", "opening"].contains(o.category) {
            guard let w = plan.walls.min(by: { $0.project(o.center).dist < $1.project(o.center).dist }) else { continue }
            let pr = w.project(o.center)
            guard pr.dist < 60 else { continue }
            var it = Item.make(o.category == "window" ? .window : .door)
            it.wallID = w.id
            it.width = max(min(o.length, w.length - 4), 20)
            it.height = max(o.height, 30)
            it.elevation = o.category == "window" ? max(o.bottom - floorY, 0) : 0
            it.t = min(max(pr.t, it.width / 2), max(w.length - it.width / 2, it.width / 2))
            plan.items.append(it)
            counts[o.category, default: 0] += 1
        }
        // Meubles.
        var skipped = 0
        for o in boxes where !structure.contains(o.category) {
            guard let id = catalogID(o.category, width: o.length), let m = Catalog.model(id) else { skipped += 1; continue }
            var f = Furniture(from: m, at: o.center)
            f.width = max(o.length, 10); f.depth = max(o.depth, 10); f.height = max(o.height, 10)
            f.rotation = (atan2(o.b.y - o.a.y, o.b.x - o.a.x) * 180 / .pi).rounded()
            plan.furniture.append(f)
        }
        // Une lampe au centre de chaque pièce trouvée.
        let ceiling = heights.isEmpty ? type.defaultHeight : heights.sorted()[heights.count / 2]
        for r in Rooms.find(in: plan) {
            var lamp = Item.make(.lamp); lamp.pos = r.center; lamp.elevation = max(ceiling - 20, 10)
            plan.items.append(lamp)
        }
        var msg = "\(plan.walls.count) murs, \(counts["door"] ?? 0) portes, \(counts["window"] ?? 0) fenêtres"
        if let o = counts["opening"], o > 0 { msg += ", \(o) ouvertures (posées comme des portes)" }
        msg += ", \(plan.furniture.count) meubles."
        if skipped > 0 { msg += " \(skipped) objets sans équivalent dans le catalogue ont été laissés de côté." }
        msg += " Les prises et interrupteurs ne sont pas détectés par le scan : ajoute-les à la main."
        return (plan, msg)
    }

    // MARK: depuis le menu

    static func start(onPlan: @escaping (Plan) -> Void) {
        let open = NSOpenPanel()
        open.title = "Choisis le fichier du scan (USDZ)"
        open.prompt = "Importer"
        var types: [UTType] = [.usdz, .usd]
        if let t = UTType(filenameExtension: "usda") { types.append(t) }
        if let t = UTType(filenameExtension: "usdc") { types.append(t) }
        open.allowedContentTypes = types
        guard open.runModal() == .OK, let url = open.url else { return }
        let (plan, msg) = importFile(url)
        guard let p = plan else { MarcUpdater.showAlert("Import du scan", msg); return }
        onPlan(p)
        let a = NSAlert()
        a.messageText = "Scan importé : « \(p.name) »"
        a.informativeText = msg + "\n\nVérifie quelques cotes au mètre : le scan est en général juste à 1 ou 2 cm près.\n\nLe scan ne garde pas les couleurs. Ajoute quelques photos de la pièce et Claude reprendra les vraies couleurs des murs, du sol et des meubles."
        a.addButton(withTitle: "Ajouter des photos pour les couleurs…")
        a.addButton(withTitle: "Plus tard")
        if a.runModal() == .alertFirstButtonReturn { RealColors.start(in: NSApp.mainWindow) }
    }

    static func importFile(_ url: URL, type: PlanType = .piece) -> (Plan?, String) {
        guard let scene = try? SCNScene(url: url, options: [.convertToYUp: true]) else {
            return (nil, "Je n'arrive pas à ouvrir ce fichier. Exporte-le en USDZ depuis l'app de scan.")
        }
        var name = url.deletingPathExtension().lastPathComponent
        if name.isEmpty || name.lowercased().hasPrefix("untitled") { name = Editor.shared.nextName(for: type) }
        let b = boxes(in: scene)
        if b.contains(where: { $0.category == "wall" }) { return build(b, name: name, type: type) }
        // Pas de murs nommés : c'est un maillage (ex. 3D Scanner App) → on retrouve la pièce dans les points.
        return MeshRoom.build(MeshRoom.vertices(scene), name: name, type: type)
    }

    /// Petit scan de test (pièce 4 × 3 m, une porte, une fenêtre, un lit), écrit en USDA comme RoomPlan.
    static func sampleUSDA() -> String {
        func box(_ name: String, _ cx: Double, _ cy: Double, _ cz: Double, _ w: Double, _ h: Double, _ d: Double, rotY: Double = 0) -> String {
            let c = cos(rotY), s = sin(rotY)
            let x = w / 2, y = h / 2, z = d / 2
            let pts = [(-x,-y,-z),(x,-y,-z),(x,y,-z),(-x,y,-z),(-x,-y,z),(x,-y,z),(x,y,z),(-x,y,z)].map { "(\($0.0), \($0.1), \($0.2))" }.joined(separator: ", ")
            return """
                def Xform "\(name)" {
                    matrix4d xformOp:transform = ( (\(c), 0, \(-s), 0), (0, 1, 0, 0), (\(s), 0, \(c), 0), (\(cx), \(cy), \(cz), 1) )
                    uniform token[] xformOpOrder = ["xformOp:transform"]
                    def Mesh "\(name)_geom" {
                        int[] faceVertexCounts = [4, 4, 4, 4, 4, 4]
                        int[] faceVertexIndices = [0, 1, 2, 3, 4, 5, 6, 7, 0, 1, 5, 4, 2, 3, 7, 6, 0, 3, 7, 4, 1, 2, 6, 5]
                        point3f[] points = [\(pts)]
                    }
                }

            """
        }
        var t = "#usda 1.0\n(\n    metersPerUnit = 1\n    upAxis = \"Y\"\n)\n\ndef Xform \"Room\" {\n"
        t += box("Wall0", 2, 1.25, 0, 4, 2.5, 0.01)
        t += box("Wall1", 4, 1.25, 1.5, 3, 2.5, 0.01, rotY: .pi / 2)
        t += box("Wall2", 2, 1.25, 3, 4, 2.5, 0.01)
        t += box("Wall3", 0, 1.25, 1.5, 3, 2.5, 0.01, rotY: .pi / 2)
        t += box("Door0", 3, 1.02, 3, 0.83, 2.04, 0.05)
        t += box("Window0", 2, 1.5, 0, 1.2, 1.1, 0.05)
        t += box("Bed0", 1.2, 0.25, 1.1, 1.4, 0.5, 1.9)
        return t + "}\n"
    }
}
