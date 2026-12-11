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
        /// Vraie couleur relevée sur les photos du scan (#RRGGBB), si on l'a.
        var color: String? = nil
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
            var wall = Wall(a: a, b: b, thickness: max(min(w.depth, 30), type.defaultThickness), height: h)
            wall.color = w.color
            plan.walls.append(wall)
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
            if let c = o.color { f.color = c }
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
        open.prompt = "Importer"
        open.canChooseDirectories = true
        open.title = "Choisis le scan : le zip « All Data » de 3D Scanner App (le plus complet), ou un fichier USDZ"
        open.message = "Pas encore de scan ? Installe « \(ScanGuide.appName) » sur un iPhone Pro (LiDAR), scanne en mode RoomPlan, puis Partager → « All Data ». Ou demande à Claude : « Comment je fais un plan avec mon iPhone ? »"
        var types: [UTType] = [.usdz, .usd, .zip, .json, .folder]
        if let t = UTType(filenameExtension: "usda") { types.append(t) }
        if let t = UTType(filenameExtension: "usdc") { types.append(t) }
        open.allowedContentTypes = types
        guard open.runModal() == .OK, let url = open.url else { return }
        // lire le scan et relever les couleurs prend quelques secondes : on montre une attente
        let win = NSApp.mainWindow
        let wait = WaitPanel(text: "Volum lit le scan et relève les vraies couleurs…", hint: "Quelques secondes.")
        win?.beginSheet(wait)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let (plan, msg) = importFile(url)
            win?.endSheet(wait)
            guard let p = plan else { MarcUpdater.showAlert("Import du scan", msg); return }
            onPlan(p)
            showImported(p, msg)
        }
    }

    static func showImported(_ p: Plan, _ msg: String) {
        let a = NSAlert()
        a.messageText = "Scan importé : « \(p.name) »"
        let colored = p.walls.contains { $0.color != nil }
        let hasPhotos = !p.photos.isEmpty
        a.informativeText = msg + "\n\nVérifie quelques cotes au mètre : le scan est en général juste à 1 ou 2 cm près."
            + (colored ? "\n\nLes couleurs viennent des photos du scan. Pour les affiner, ou pour les matières, demande à Claude (menu Plan → Reprendre les vraies couleurs)."
                       : "\n\nLe scan ne contient pas de photos exploitables pour les couleurs. Claude peut les relever sur des photos de la pièce.")
        if !colored {
            a.addButton(withTitle: "Reprendre les couleurs avec Claude")
            a.addButton(withTitle: "Plus tard")
            if a.runModal() == .alertFirstButtonReturn {
                if APIKeyStore.key == nil { (NSApp.delegate as? AppDelegate)?.main.askColorsOnWeb() }
                else if hasPhotos { RealColors.runWithWait(in: NSApp.mainWindow, photos: p.photos.map { Store.photosDir.appendingPathComponent($0) }) }
                else { RealColors.startWithKey(in: NSApp.mainWindow) }
            }
        } else {
            a.runModal()
        }
    }

    // MARK: le fichier room.json de RoomPlan (export « All Data » de 3D Scanner App : dossier roomplan/)

    /// Lit room.json (CapturedRoom d'Apple) : murs, portes, fenêtres, ouvertures et objets, avec leurs vraies dimensions.
    static func roomJSONBoxes(_ data: Data, colors: [String: String] = [:]) -> (boxes: [Box], sections: [String])? {
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let walls = d["walls"] as? [[String: Any]], !walls.isEmpty else { return nil }
        func num(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? 0 }
        struct Raw { var cat: String; var pos: SIMD3<Double>; var dir: SIMD2<Double>; var dims: [Double]; var color: String? }
        func raw(_ o: [String: Any], _ cat: String) -> Raw? {
            guard let t = (o["transform"] as? [Any])?.map(num), t.count == 16, let dm = (o["dimensions"] as? [Any])?.map(num), dm.count >= 2 else { return nil }
            let dir = SIMD2(t[0], t[2])
            let l = max((dir.x * dir.x + dir.y * dir.y).squareRoot(), 1e-6)
            return Raw(cat: cat, pos: SIMD3(t[12], t[13], t[14]), dir: dir / l, dims: dm, color: (o["identifier"] as? String).flatMap { colors[$0] })
        }
        var raws: [Raw] = walls.compactMap { raw($0, "wall") }
        for (key, cat) in [("doors", "door"), ("windows", "window"), ("openings", "opening")] {
            raws += ((d[key] as? [[String: Any]]) ?? []).compactMap { raw($0, cat) }
        }
        for o in (d["objects"] as? [[String: Any]]) ?? [] {
            let cat = ((o["category"] as? [String: Any])?.keys.first ?? "storage").lowercased()
            if let r = raw(o, cat) { raws.append(r) }
        }
        // On redresse le plan : l'orientation moyenne des murs (à 90° près) devient l'axe x.
        var sc = 0.0, ss = 0.0
        for w in raws where w.cat == "wall" {
            let a = atan2(w.dir.y, w.dir.x) * 4
            sc += cos(a) * w.dims[0]; ss += sin(a) * w.dims[0]
        }
        let rotA = -atan2(ss, sc) / 4
        let c = cos(rotA), s = sin(rotA)
        func rot(_ x: Double, _ z: Double) -> Pt { Pt(x: x * c - z * s, y: x * s + z * c) }
        let boxes = raws.map { r -> Box in
            let len = r.dims[0], h = r.dims[1], depth = r.dims.count > 2 ? r.dims[2] : 0
            let a = rot(r.pos.x - r.dir.x * len / 2, r.pos.z - r.dir.y * len / 2)
            let b = rot(r.pos.x + r.dir.x * len / 2, r.pos.z + r.dir.y * len / 2)
            return Box(name: r.cat, category: r.cat, a: a, b: b, center: rot(r.pos.x, r.pos.z), length: len, depth: depth,
                       height: h, bottom: r.pos.y - h / 2, color: r.color)
        }
        let sections = ((d["sections"] as? [[String: Any]]) ?? []).compactMap { $0["label"] as? String }
        return (boxes, sections)
    }

    static func sectionName(_ s: String) -> String {
        ["bedroom": "chambre", "bathroom": "salle de bain", "kitchen": "cuisine", "livingroom": "salon", "livingRoom": "salon",
         "diningroom": "salle à manger", "diningRoom": "salle à manger", "unidentified": "pièce"][s] ?? s
    }

    static func importRoomJSON(_ data: Data, name: String, type: PlanType, colors: [String: String] = [:]) -> (Plan?, String)? {
        guard let (b, sections) = roomJSONBoxes(data, colors: colors) else { return nil }
        let t: PlanType = sections.count > 1 && type == .piece ? .maison : type
        var (plan, msg) = build(b, name: name, type: t)
        if var p = plan, !colors.isEmpty {
            // le sol, et une couleur de murs par défaut (celle qui revient le plus) pour les murs ajoutés ensuite
            if let f = colors["floor"] { p.floor = (p.floor.isEmpty ? Materials.floors[0].id : String(p.floor.split(separator: "#").first ?? "")) + f }
            let wallCols = p.walls.compactMap(\.color)
            if !wallCols.isEmpty {
                let sorted = wallCols.sorted { (Materials.hex($0)?.brightnessComponent ?? 0) < (Materials.hex($1)?.brightnessComponent ?? 0) }
                p.wallColor = sorted[sorted.count / 2]
            }
            let n = p.walls.filter { $0.color != nil }.count, m = p.furniture.filter { $0.color.hasPrefix("#") }.count
            msg += " Vraies couleurs reprises des photos du scan : \(n) murs\(colors["floor"] != nil ? ", le sol" : "")\(m > 0 ? ", \(m) meubles" : "")."
            plan = p
        }
        let names = sections.map(sectionName)
        return (plan, (names.isEmpty ? "" : "Pièces du scan : " + names.joined(separator: ", ") + ". ") + msg)
    }

    /// Lance unzip et rend ce qu'il écrit.
    static func unzip(_ args: [String]) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return data.isEmpty ? nil : data
    }

    /// Les photos couleur prises pendant le scan (frame_XXXXX.jpg) : on en garde `count`, réparties sur tout le scan,
    /// copiées dans le dossier Photos du projet. Rend leurs noms.
    static func scanPhotos(inZip url: URL, count: Int = 8) -> [String] {
        guard let list = unzip(["-Z1", url.path]).flatMap({ String(data: $0, encoding: .utf8) }) else { return [] }
        let frames = list.split(separator: "\n").map(String.init)
            .filter { !$0.hasPrefix("__MACOSX") && ($0 as NSString).lastPathComponent.hasPrefix("frame_") && $0.lowercased().hasSuffix(".jpg") }
            .sorted()
        guard !frames.isEmpty else { return [] }
        let n = min(count, frames.count)
        var names: [String] = []
        for k in 0..<n {
            let f = frames[min(frames.count - 1, (k * frames.count + frames.count / 2) / n)]
            guard let d = unzip(["-p", url.path, f]) else { continue }
            let name = UUID().uuidString + ".jpg"
            if (try? d.write(to: Store.photosDir.appendingPathComponent(name))) != nil { names.append(name) }
        }
        return names
    }

    /// Cherche roomplan/room.json dans le zip « All Data » de 3D Scanner App.
    static func roomJSON(inZip url: URL) -> Data? {
        unzip(["-p", url.path, "*roomplan/room.json"])
    }

    static func importFile(_ url: URL, type: PlanType = .piece) -> (Plan?, String) {
        var name = url.deletingPathExtension().lastPathComponent
        if name.isEmpty || name.lowercased().hasPrefix("untitled") || name.first?.isNumber == true || name == "room" { name = Editor.shared.nextName(for: type) }
        let ext = url.pathExtension.lowercased()
        if ext == "zip" || ext == "json" || url.hasDirectoryPath {
            let data: Data?
            var colors: [String: String] = [:]
            if ext == "zip" {
                data = roomJSON(inZip: url)
                if let d = data { colors = ScanColors.colors(zip: url, room: d) }
            } else if url.hasDirectoryPath, let d = (try? Data(contentsOf: url.appendingPathComponent("roomplan/room.json"))),
                      let r = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
                data = d
                colors = ScanColors.colors(folder: url, room: r)
            }
            else if url.hasDirectoryPath { data = (try? Data(contentsOf: url.appendingPathComponent("room.json"))) }
            else { data = try? Data(contentsOf: url) }
            guard let d = data, let res = importRoomJSON(d, name: name, type: type, colors: colors) else {
                return (nil, "Je ne trouve pas le relevé RoomPlan (roomplan/room.json) dans ce fichier. Exporte « All Data » depuis 3D Scanner App, avec un scan fait en mode RoomPlan.")
            }
            // Les photos prises pendant le scan restent avec le plan : elles servent aux vraies couleurs et à Claude.
            if ext == "zip", var plan = res.0 {
                plan.photos += scanPhotos(inZip: url)
                return (plan, res.1 + (plan.photos.isEmpty ? "" : " \(plan.photos.count) photos du scan sont gardées avec le plan."))
            }
            return res
        }
        guard let scene = try? SCNScene(url: url, options: [.convertToYUp: true]) else {
            return (nil, "Je n'arrive pas à ouvrir ce fichier. Exporte-le en USDZ depuis l'app de scan.")
        }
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

    /// Test : faux room.json (chambre 4 × 3 m + salle de bain 2 × 3 m accolée, tournées de 20°), une porte, une fenêtre, un lit.
    static func roomJSONSelfTest() -> Plan? {
        let ang = 20.0 * Double.pi / 180
        let c = cos(ang), s = sin(ang)
        func item(_ cx: Double, _ cz: Double, _ cy: Double, along: Bool, _ dims: [Double], _ cat: [String: Any]) -> [String: Any] {
            // repère local tourné de 20° (+ 90° si le mur est « vertical » sur le plan)
            let a = along ? ang : ang + Double.pi / 2
            let x = cx * c - cz * s, z = cx * s + cz * c
            let t: [Double] = [cos(a), 0, sin(a), 0, 0, 1, 0, 0, -sin(a), 0, cos(a), 0, x, cy, z, 1]
            return ["transform": t, "dimensions": dims, "category": cat]
        }
        let H = 2.5, y = 0.0
        var walls: [[String: Any]] = []
        func wall(_ x0: Double, _ z0: Double, _ x1: Double, _ z1: Double) {
            let horizontal = abs(z1 - z0) < 1e-6
            walls.append(item((x0 + x1) / 2, (z0 + z1) / 2, y, along: horizontal, [hypot(x1 - x0, z1 - z0), H, 0], ["wall": [:]]))
        }
        wall(0, 0, 4, 0); wall(4, 0, 4, 3); wall(4, 3, 0, 3); wall(0, 3, 0, 0)        // chambre
        wall(4, 0, 6, 0); wall(6, 0, 6, 3); wall(6, 3, 4, 3)                           // salle de bain
        let json: [String: Any] = [
            "walls": walls,
            "doors": [item(4, 1.5, y - H / 2 + 1.02, along: false, [0.8, 2.04, 0], ["door": ["isOpen": false]])],
            "windows": [item(2, 0, y - H / 2 + 0.95 + 0.6, along: true, [1.2, 1.2, 0], ["window": [:]])],
            "openings": [],
            "objects": [item(1.5, 1.5, y - H / 2 + 0.25, along: true, [1.4, 0.5, 2.0], ["bed": [:]])],
            "sections": [["label": "bedroom"], ["label": "bathroom"]],
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: json), let res = importRoomJSON(data, name: "Test JSON", type: .piece),
              let p = res.0 else { print("SMOKE room.json : rien"); return nil }
        let lens: String = p.walls.map { String(format: "%.0f", $0.length) }.joined(separator: ", ")
        let areas: String = Rooms.find(in: p).map { String(format: "%.2f", $0.area) }.joined(separator: ", ")
        print("SMOKE room.json : \(res.1) · murs \(lens) · pièces \(areas)")
        let rooms = Rooms.find(in: p)
        let ok: Bool = p.walls.count == 7 && rooms.count == 2 && p.items.contains { $0.kind == .door } && p.items.contains { $0.kind == .window }
            && p.furniture.contains { $0.model == "lit-140" } && abs(p.walls[0].a.y - p.walls[0].b.y) < 1
        return ok ? p : nil
    }
}
