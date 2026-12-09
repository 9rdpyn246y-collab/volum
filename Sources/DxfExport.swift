// DxfExport — le plan en DXF (même dessin que le site, web/js/dxf.js) et la maquette 3D en OBJ / USDZ / STL.
// DXF « R12 » en texte, en Windows-1252 : s'ouvre dans AutoCAD, DraftSight, LibreCAD, SketchUp, ArchiCAD, Revit…
// Unité du DXF : le centimètre (comme dans Volum). L'axe y est retourné (dans un DXF, y monte).
import Cocoa
import SceneKit
import UniformTypeIdentifiers

enum DxfExport {
    /// Calques : nom + couleur AutoCAD (1 rouge, 3 vert, 4 cyan, 5 bleu, 6 magenta, 7 noir/blanc, 8 gris).
    static let layers: [(String, Int)] = [("MURS", 7), ("PORTES", 1), ("FENETRES", 4), ("MOBILIER", 8), ("ELECTRICITE", 6), ("COTES", 5), ("PIECES", 3), ("STRUCTURE", 2), ("PARCELLE", 3)]

    private final class Writer {
        var out: [String] = []
        func pair(_ code: Int, _ v: Any) { out.append(String(code)); out.append("\(v)") }
        func f(_ n: Double) -> String {
            let v = (n * 1000).rounded() / 1000
            if v == v.rounded(), abs(v) < 1e12 { return String(Int(v)) }
            return String(v)
        }
        func line(_ layer: String, _ a: Pt, _ b: Pt) {
            guard a.dist(b) >= 0.01 else { return }
            pair(0, "LINE"); pair(8, layer)
            pair(10, f(a.x)); pair(20, f(-a.y)); pair(30, 0)
            pair(11, f(b.x)); pair(21, f(-b.y)); pair(31, 0)
        }
        func poly(_ layer: String, _ p: [Pt]) { for k in p.indices { line(layer, p[k], p[(k + 1) % p.count]) } }
        func circle(_ layer: String, _ c: Pt, _ r: Double) {
            pair(0, "CIRCLE"); pair(8, layer); pair(10, f(c.x)); pair(20, f(-c.y)); pair(30, 0); pair(40, f(r))
        }
        /// Angles en degrés dans le repère du plan (y vers le bas), a0 < a1.
        func arc(_ layer: String, _ c: Pt, _ r: Double, _ a0: Double, _ a1: Double) {
            pair(0, "ARC"); pair(8, layer); pair(10, f(c.x)); pair(20, f(-c.y)); pair(30, 0); pair(40, f(r))
            pair(50, f(-a1)); pair(51, f(-a0))
        }
        func text(_ layer: String, _ p: Pt, _ h: Double, _ s: String, angle: Double = 0) {
            pair(0, "TEXT"); pair(8, layer)
            pair(10, f(p.x)); pair(20, f(-p.y)); pair(30, 0); pair(40, f(h))
            pair(1, s.replacingOccurrences(of: "\n", with: " "))
            if angle != 0 { pair(50, f(angle)) }
            pair(72, 1); pair(73, 2); pair(11, f(p.x)); pair(21, f(-p.y)); pair(31, 0)
        }
    }

    static func deg(_ v: Pt) -> Double { atan2(v.y, v.x) * 180 / .pi }
    static func cmText(_ cm: Double) -> String {
        let v = (cm * 10).rounded() / 10
        return (v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")) + " cm"
    }

    /// Le texte du fichier DXF de ce plan.
    static func text(_ plan: Plan) -> String {
        let w = Writer()
        w.pair(0, "SECTION"); w.pair(2, "HEADER")
        w.pair(9, "$ACADVER"); w.pair(1, "AC1009")
        w.pair(9, "$DWGCODEPAGE"); w.pair(3, "ANSI_1252")
        w.pair(9, "$INSUNITS"); w.pair(70, 5)
        w.pair(0, "ENDSEC")
        w.pair(0, "SECTION"); w.pair(2, "TABLES")
        w.pair(0, "TABLE"); w.pair(2, "LAYER"); w.pair(70, layers.count)
        for (name, color) in layers { w.pair(0, "LAYER"); w.pair(2, name); w.pair(70, 0); w.pair(62, color); w.pair(6, "CONTINUOUS") }
        w.pair(0, "ENDTAB"); w.pair(0, "ENDSEC")
        w.pair(0, "SECTION"); w.pair(2, "ENTITIES")

        // murs : les deux faces, coupées aux portes et fenêtres
        for wall in plan.walls {
            let L = wall.length; guard L >= 0.5 else { continue }
            let n = wall.normal * (wall.thickness / 2)
            let gaps = plan.items.filter { $0.wallID == wall.id && $0.kind.isOpening }
                .map { (max($0.t - $0.width / 2, 0), min($0.t + $0.width / 2, L)) }.sorted { $0.0 < $1.0 }
            var t = 0.0
            var segs: [(Double, Double)] = []
            for (g0, g1) in gaps { if g0 > t { segs.append((t, g0)) }; t = max(t, g1) }
            if t < L { segs.append((t, L)) }
            // un bout relié à un autre mur : la face intérieure de l'angle s'arrête sur l'autre mur, l'extérieure va jusqu'au coin
            func joined(_ p: Pt) -> Wall? { plan.walls.first { $0.id != wall.id && ($0.a.dist(p) < 2 || $0.b.dist(p) < 2) } }
            let ja = joined(wall.a), jb = joined(wall.b)
            func away(_ o: Wall, _ p: Pt) -> Pt { let q = o.a.dist(p) < 2 ? o.b : o.a; let l = max(q.dist(p), 0.001); return (q - p) * (1 / l) }
            func ext(_ t: Double, _ k: Double) -> Double {
                var end: (Wall, Pt, Double)?
                if t <= 0, let o = ja { end = (o, wall.a, -1) } else if t >= L, let o = jb { end = (o, wall.b, 1) }
                guard let e = end else { return t }
                let (o, p, sgn) = e
                let d = away(o, p)
                let dot = (wall.normal.x * k * d.x + wall.normal.y * k * d.y)
                return t + sgn * (dot > 0.2 ? -1 : dot < -0.2 ? 1 : 0) * o.thickness / 2
            }
            for (s0, s1) in segs { for k in [1.0, -1.0] { w.line("MURS", wall.point(at: ext(s0, k)) + n * k, wall.point(at: ext(s1, k)) + n * k) } }
            var caps = gaps.flatMap { [$0.0, $0.1] }.filter { $0 > 0.01 && $0 < L - 0.01 }
            if ja == nil { caps.append(0) }
            if jb == nil { caps.append(L) }
            for c in caps { w.line("MURS", wall.point(at: c) + n, wall.point(at: c) - n) }

            // cote de longueur, à l'extérieur du mur
            let off = wall.normal * (wall.thickness / 2 + 30)
            let a = wall.a + off, b = wall.b + off
            w.line("COTES", a, b)
            let tick = (wall.dir + wall.normal) * 5
            for p in [a, b] { w.line("COTES", p + tick, p - tick) }
            var ang = -deg(wall.dir); if ang > 90 { ang -= 180 }; if ang <= -90 { ang += 180 }
            w.text("COTES", (a + b) * 0.5 + wall.normal * 12, 12, cmText(L), angle: ang)
        }

        // portes et fenêtres
        for i in plan.items where i.kind.isOpening {
            guard let wall = plan.wall(i.wallID) else { continue }
            let L = wall.length, t0 = max(i.t - i.width / 2, 0), t1 = min(i.t + i.width / 2, L)
            let n = wall.normal * (wall.thickness / 2)
            if i.kind == .window {
                for k in [-0.6, 0, 0.6] { w.line("FENETRES", wall.point(at: t0) + n * k, wall.point(at: t1) + n * k) }
            } else {
                let side = i.side == 0 ? 1 : i.side, r = t1 - t0
                let hinge = wall.point(at: t0) + n * side
                w.line("PORTES", hinge, hinge + wall.normal * (side * r))
                let a0 = deg(wall.dir), a1 = deg(wall.normal * side)
                var d = a1 - a0; while d > 180 { d -= 360 }; while d < -180 { d += 360 }
                if d > 0 { w.arc("PORTES", hinge, r, a0, a0 + d) } else { w.arc("PORTES", hinge, r, a0 + d, a0) }
            }
        }

        // prises, interrupteurs, lampes
        for i in plan.items where !i.kind.isOpening {
            if i.kind == .lamp {
                let r = i.isSpot ? 5.0 : 12.0
                w.circle("ELECTRICITE", i.pos, r)
                if !i.isSpot {
                    let k = r * 0.7
                    w.line("ELECTRICITE", i.pos + Pt(x: -k, y: -k), i.pos + Pt(x: k, y: k))
                    w.line("ELECTRICITE", i.pos + Pt(x: -k, y: k), i.pos + Pt(x: k, y: -k))
                }
                continue
            }
            guard let wall = plan.wall(i.wallID) else { continue }
            let nn = wall.normal * (i.side == 0 ? 1 : i.side)
            let base = wall.point(at: i.t) + nn * (wall.thickness / 2)
            let c = base + nn * 12
            w.line("ELECTRICITE", base, c)
            if i.kind == .outlet {
                let a = deg(nn)
                w.arc("ELECTRICITE", c + nn * 8, 8, a - 90, a + 90)
            } else {
                w.circle("ELECTRICITE", c, 5)
                w.line("ELECTRICITE", c, c + Pt(x: nn.x * 10 - nn.y * 10, y: nn.y * 10 + nn.x * 10))
            }
        }

        // parcelle (v1.26)
        if let t = plan.terrain { w.poly("PARCELLE", t.points) }

        // meubles
        for f in plan.furniture {
            let lay = f.shape == .column || f.shape == .beam ? "STRUCTURE" : "MOBILIER"
            w.poly(lay, f.corners)
            var ang = -f.rotation
            ang = (ang.truncatingRemainder(dividingBy: 180) + 270).truncatingRemainder(dividingBy: 180) - 90
            w.text(lay, f.pos, max(6, min(12, min(f.width, f.depth) / 6)), f.name, angle: ang)
        }

        // pièces : nom + surface
        let rooms = Rooms.find(in: plan)
        for r in rooms {
            let u = Norms.usage(of: r, in: plan, roomCount: rooms.count).0
            w.text("PIECES", r.center, 16, u.short)
            w.text("PIECES", r.center + Pt(x: 0, y: 22), 11, String(format: "%.2f", r.area).replacingOccurrences(of: ".", with: ",") + " m²")
        }

        w.pair(0, "ENDSEC"); w.pair(0, "EOF")
        return w.out.joined(separator: "\r\n") + "\r\n"
    }

    static func data(_ plan: Plan) -> Data {
        text(plan).data(using: .windowsCP1252, allowLossyConversion: true) ?? Data(text(plan).utf8)
    }

    static func safeName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|")
        return s.components(separatedBy: bad).joined(separator: "-")
    }

    /// Fichier → Exporter le plan en DXF…
    static func exportPlan() {
        guard let plan = Editor.shared.plan else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "dxf") ?? .data]
        panel.nameFieldStringValue = safeName(plan.name) + ".dxf"
        panel.message = "Le plan en DXF (centimètres), avec un calque par sorte d'élément : murs, portes, fenêtres, meubles, électricité, cotes, pièces."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data(plan).write(to: url, options: .atomic) }
        catch { MarcUpdater.showAlert("Export impossible", error.localizedDescription) }
    }

    // MARK: 3D

    static let formats3D: [(ext: String, label: String)] = [
        ("usdz", "USDZ (iPhone, iPad, Mac : réalité augmentée, Blender)"),
        ("obj", "OBJ (tous les logiciels 3D)"),
        ("stl", "STL (impression 3D)"),
    ]

    /// Écrit la maquette 3D du plan (en mètres) dans le format de l'extension du fichier.
    static func write3D(_ plan: Plan, project: Project?, to url: URL) throws {
        let scene = Scene3D.build(plan, walk: false, hour: View3D.defaultHour, building: true, project: project)
        let ext = url.pathExtension.lowercased()
        if ext == "usdz" {
            // les textures dessinées par Volum (sols…) font planter l'écriture USDZ : on les remplace par leur couleur moyenne
            let clean = SCNScene()
            for c in scene.rootNode.childNodes where c.light == nil && c.camera == nil { clean.rootNode.addChildNode(c.clone()) }
            plainMaterials(clean.rootNode)
            guard clean.write(to: url, options: nil, delegate: nil, progressHandler: nil) else {
                throw NSError(domain: "Volum", code: 1, userInfo: [NSLocalizedDescriptionKey: "Le fichier USDZ n'a pas pu être écrit."])
            }
            return
        }
        // OBJ / STL : écrits par Volum à partir des triangles de la scène (ModelIO plante sur certaines géométries)
        let tris = triangles(scene.rootNode)
        guard !tris.isEmpty else { throw NSError(domain: "Volum", code: 2, userInfo: [NSLocalizedDescriptionKey: "La 3D est vide."]) }
        if ext == "stl" { try stl(tris).write(to: url, options: .atomic); return }
        let mtlURL = url.deletingPathExtension().appendingPathExtension("mtl")
        let (obj, mtl) = objText(tris, mtlName: mtlURL.lastPathComponent)
        try obj.data(using: .utf8)!.write(to: url, options: .atomic)
        try mtl.data(using: .utf8)!.write(to: mtlURL, options: .atomic)
    }

    struct Tri { var a: SCNVector3; var b: SCNVector3; var c: SCNVector3; var color: NSColor }

    /// Tous les triangles de la scène, en coordonnées du monde (mètres), avec la couleur de leur matière.
    static func triangles(_ root: SCNNode) -> [Tri] {
        var out: [Tri] = []
        func visit(_ n: SCNNode) {
            if n.isHidden { return }
            if let g = n.geometry, let src = g.sources(for: .vertex).first {
                let count = src.vectorCount, stride = src.dataStride, off = src.dataOffset
                let bpc = src.bytesPerComponent, isFloat = src.usesFloatComponents
                var verts: [SCNVector3] = []
                verts.reserveCapacity(count)
                let data = src.data
                data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
                    for i in 0..<count {
                        let base = i * stride + off
                        guard isFloat, base + 3 * bpc <= buf.count else { break }
                        func comp(_ k: Int) -> CGFloat {
                            bpc == 8 ? CGFloat(buf.loadUnaligned(fromByteOffset: base + k * 8, as: Double.self))
                                     : CGFloat(buf.loadUnaligned(fromByteOffset: base + k * 4, as: Float.self))
                        }
                        verts.append(n.convertPosition(SCNVector3(comp(0), comp(1), comp(2)), to: nil))
                    }
                }
                for (ei, el) in g.elements.enumerated() {
                    let mats = g.materials
                    let m: SCNMaterial? = mats.isEmpty ? nil : mats[ei % mats.count]
                    let color: NSColor = (m?.diffuse.contents as? NSColor) ?? averageColor(m?.diffuse.contents)
                    var idx: [Int] = []
                    let bpi = el.bytesPerIndex
                    el.data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
                        let total = buf.count / max(bpi, 1)
                        for k in 0..<total {
                            switch bpi {
                            case 1: idx.append(Int(buf.load(fromByteOffset: k, as: UInt8.self)))
                            case 2: idx.append(Int(buf.loadUnaligned(fromByteOffset: k * 2, as: UInt16.self)))
                            case 4: idx.append(Int(buf.loadUnaligned(fromByteOffset: k * 4, as: UInt32.self)))
                            default: break
                            }
                        }
                    }
                    func add(_ i: Int, _ j: Int, _ k: Int) {
                        guard i < verts.count, j < verts.count, k < verts.count else { return }
                        out.append(Tri(a: verts[i], b: verts[j], c: verts[k], color: color))
                    }
                    if el.primitiveType == .triangles {
                        var k = 0
                        while k + 2 < idx.count { add(idx[k], idx[k + 1], idx[k + 2]); k += 3 }
                    } else if el.primitiveType == .triangleStrip {
                        if idx.count >= 3 { for k in 0..<(idx.count - 2) { k % 2 == 0 ? add(idx[k], idx[k + 1], idx[k + 2]) : add(idx[k + 1], idx[k], idx[k + 2]) } }
                    }
                }
            }
            for c in n.childNodes { visit(c) }
        }
        visit(root)
        return out
    }

    static func stl(_ tris: [Tri]) -> Data {
        var d = Data(count: 80)
        var n = UInt32(tris.count); d.append(Data(bytes: &n, count: 4))
        func f(_ v: CGFloat) { var x = Float(v); d.append(Data(bytes: &x, count: 4)) }
        for t in tris {
            let u = SCNVector3(t.b.x - t.a.x, t.b.y - t.a.y, t.b.z - t.a.z), v = SCNVector3(t.c.x - t.a.x, t.c.y - t.a.y, t.c.z - t.a.z)
            var nx = u.y * v.z - u.z * v.y, ny = u.z * v.x - u.x * v.z, nz = u.x * v.y - u.y * v.x
            let l = max((nx * nx + ny * ny + nz * nz).squareRoot(), 1e-9); nx /= l; ny /= l; nz /= l
            f(nx); f(ny); f(nz)
            for p in [t.a, t.b, t.c] { f(p.x); f(p.y); f(p.z) }
            var attr: UInt16 = 0; d.append(Data(bytes: &attr, count: 2))
        }
        return d
    }

    static func objText(_ tris: [Tri], mtlName: String) -> (String, String) {
        var obj = "# Volum — maquette 3D (mètres)\nmtllib \(mtlName)\n"
        var mtl = "# Volum — couleurs\n"
        var names: [String: String] = [:]
        func key(_ c: NSColor) -> String {
            let s = c.usingColorSpace(.sRGB) ?? c
            return String(format: "%.3f %.3f %.3f", s.redComponent, s.greenComponent, s.blueComponent)
        }
        var vi = 1, current = ""
        for t in tris {
            let k = key(t.color)
            let name: String
            if let n = names[k] { name = n } else { name = "couleur\(names.count + 1)"; names[k] = name; mtl += "newmtl \(name)\nKd \(k)\nKa 0 0 0\nd 1\n\n" }
            if name != current { obj += "usemtl \(name)\n"; current = name }
            for p in [t.a, t.b, t.c] { obj += String(format: "v %.4f %.4f %.4f\n", p.x, p.y, p.z) }
            obj += "f \(vi) \(vi + 1) \(vi + 2)\n"; vi += 3
        }
        return (obj, mtl)
    }

    /// Remplace les images des matières par leur couleur moyenne (copie des géométries : la scène d'origine ne change pas).
    static func plainMaterials(_ node: SCNNode) {
        node.light = nil
        if let g = node.geometry?.copy() as? SCNGeometry {
            g.materials = g.materials.map { m0 -> SCNMaterial in
                let m = (m0.copy() as? SCNMaterial) ?? SCNMaterial()
                if !(m.diffuse.contents is NSColor) { m.diffuse.contents = averageColor(m.diffuse.contents) }
                for p in [m.normal, m.roughness, m.metalness, m.ambientOcclusion, m.emission, m.specular, m.transparent, m.displacement] where !(p.contents is NSColor) && !(p.contents is NSNumber) {
                    p.contents = nil
                }
                return m
            }
            node.geometry = g
        }
        for c in node.childNodes { plainMaterials(c) }
    }

    static func averageColor(_ contents: Any?) -> NSColor {
        var img: CGImage?
        if let i = contents as? NSImage { img = i.cgImage(forProposedRect: nil, context: nil, hints: nil) }
        guard let cg = img, let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return NSColor(white: 0.85, alpha: 1)
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let d = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return NSColor(white: 0.85, alpha: 1) }
        return NSColor(srgbRed: CGFloat(d[0]) / 255, green: CGFloat(d[1]) / 255, blue: CGFloat(d[2]) / 255, alpha: 1)
    }

    /// Fichier → Exporter la 3D…
    static func export3D() {
        guard let plan = Editor.shared.plan else { return }
        let panel = NSSavePanel()
        let pop = NSPopUpButton(frame: .zero, pullsDown: false)
        for f in formats3D { pop.addItem(withTitle: f.label) }
        let saved = UserDefaults.standard.integer(forKey: "VolumFormat3D")
        if saved < formats3D.count { pop.selectItem(at: saved) }
        let label = NSTextField(labelWithString: "Format :")
        let row = NSStackView(views: [label, pop]); row.orientation = .horizontal; row.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        panel.accessoryView = row
        func apply() {
            let f = formats3D[max(pop.indexOfSelectedItem, 0)]
            panel.allowedContentTypes = [UTType(filenameExtension: f.ext) ?? .data]
            panel.nameFieldStringValue = safeName(plan.name) + "." + f.ext
        }
        apply()
        let target = PopTarget(apply); pop.target = target; pop.action = #selector(PopTarget.fire)
        panel.message = "La maquette 3D du plan (murs, sols, portes, fenêtres, meubles, étages), en mètres."
        guard panel.runModal() == .OK, var url = panel.url else { return }
        withExtendedLifetime(target) {}
        UserDefaults.standard.set(pop.indexOfSelectedItem, forKey: "VolumFormat3D")
        let ext = formats3D[max(pop.indexOfSelectedItem, 0)].ext
        if url.pathExtension.lowercased() != ext { url = url.deletingPathExtension().appendingPathExtension(ext) }
        do { try write3D(plan, project: Editor.shared.project, to: url) }
        catch { MarcUpdater.showAlert("Export impossible", error.localizedDescription) }
    }

    private final class PopTarget: NSObject {
        let fn: () -> Void
        init(_ fn: @escaping () -> Void) { self.fn = fn }
        @objc func fire() { fn() }
    }

    // MARK: import (fond de plan)

    static let underlayMax = 30000

    /// Lit les traits d'un DXF (LINE, LWPOLYLINE, POLYLINE, CIRCLE, ARC), en cm, y vers le bas, posés sur le plan.
    /// Les blocs (INSERT) et les textes sont ignorés. Même règle que le site (web/js/dxf.js).
    static func parse(_ text: String, plan: Plan?) -> (segs: [[Double]], unit: String) {
        let lines = text.components(separatedBy: CharacterSet.newlines).filter { _ in true }
        // \r\n donne des lignes vides : on les retire seulement si le fichier est en \r\n
        let ls = text.contains("\r\n") ? text.components(separatedBy: "\r\n") : lines
        var pairs: [(Int, String)] = []
        var k = 0
        while k + 1 < ls.count {
            pairs.append((Int(ls[k].trimmingCharacters(in: .whitespaces)) ?? -1, ls[k + 1].trimmingCharacters(in: .whitespaces)))
            k += 2
        }
        var raw: [[Double]] = []
        func seg(_ a: (Double, Double), _ b: (Double, Double)) {
            if raw.count < underlayMax, a != b { raw.append([a.0, a.1, b.0, b.1]) }
        }
        func chain(_ p: [(Double, Double)], _ closed: Bool) {
            if p.count > 1 { for i in 0..<(p.count - 1) { seg(p[i], p[i + 1]) } }
            if closed, p.count > 2 { seg(p[p.count - 1], p[0]) }
        }
        func arcPts(_ cx: Double, _ cy: Double, _ r: Double, _ a0: Double, _ a1In: Double) -> [(Double, Double)] {
            var a1 = a1In; while a1 <= a0 { a1 += 360 }
            let n = max(4, Int(((a1 - a0) / 10).rounded(.up)))
            var out: [(Double, Double)] = []
            let span: Double = a1 - a0
            for i in 0...n {
                let f: Double = Double(i) / Double(n)
                let a: Double = (a0 + span * f) * Double.pi / 180
                out.append((cx + r * cos(a), cy + r * sin(a)))
            }
            return out
        }
        var section = "", insunits = 0
        var poly: (pts: [(Double, Double)], closed: Bool)?
        var i = 0
        while i < pairs.count {
            let (code, val) = pairs[i]
            if code == 9, val == "$INSUNITS", i + 1 < pairs.count { insunits = Int(pairs[i + 1].1) ?? 0 }
            guard code == 0 else { i += 1; continue }
            if val == "SECTION" { section = i + 1 < pairs.count ? pairs[i + 1].1 : ""; i += 1; continue }
            if val == "ENDSEC" { section = ""; i += 1; continue }
            var e: [(Int, String)] = []
            var j = i + 1
            while j < pairs.count, pairs[j].0 != 0 { e.append(pairs[j]); j += 1 }
            i = j
            guard section == "ENTITIES" else { continue }
            func num(_ c: Int) -> Double { e.first { $0.0 == c }.flatMap { Double($0.1) } ?? 0 }
            let flag = Int(num(70))
            switch val {
            case "LINE": seg((num(10), num(20)), (num(11), num(21)))
            case "CIRCLE": chain(arcPts(num(10), num(20), num(40), 0, 360), false)
            case "ARC": chain(arcPts(num(10), num(20), num(40), num(50), num(51)), false)
            case "LWPOLYLINE":
                var pts: [(Double, Double)] = []; var x: Double?
                for (c, v) in e { if c == 10 { x = Double(v) } else if c == 20, let xx = x { pts.append((xx, Double(v) ?? 0)); x = nil } }
                chain(pts, flag & 1 == 1)
            case "POLYLINE": poly = ([], flag & 1 == 1)
            case "VERTEX": poly?.pts.append((num(10), num(20)))
            case "SEQEND": if let p = poly { chain(p.pts, p.closed) }; poly = nil
            default: break
            }
        }
        guard !raw.isEmpty else { return ([], "") }
        var lo = (Double.infinity, Double.infinity), hi = (-Double.infinity, -Double.infinity)
        for q in raw { for (x, y) in [(q[0], q[1]), (q[2], q[3])] { lo = (min(lo.0, x), min(lo.1, y)); hi = (max(hi.0, x), max(hi.1, y)) } }
        let size = max(hi.0 - lo.0, hi.1 - lo.1)
        let units: [Int: (Double, String)] = [1: (2.54, "pouces"), 2: (30.48, "pieds"), 4: (0.1, "mm"), 5: (1, "cm"), 6: (100, "m")]
        let (sc, unit) = units[insunits] ?? (size > 5000 ? (0.1, "mm (deviné)") : size < 100 ? (100, "m (deviné)") : (1, "cm (deviné)"))
        var segs = raw.map { (q: [Double]) -> [Double] in [q[0] * sc, -q[1] * sc, q[2] * sc, -q[3] * sc] }
        let ulo = Pt(x: lo.0 * sc, y: -hi.1 * sc), uhi = Pt(x: hi.0 * sc, y: -lo.1 * sc)
        var tmin = Pt(x: 0, y: 0), tmax = Pt(x: 0, y: 0)
        if let p = plan, !p.walls.isEmpty {
            let xs = p.walls.flatMap { [$0.a.x, $0.b.x] }, ys = p.walls.flatMap { [$0.a.y, $0.b.y] }
            tmin = Pt(x: xs.min()!, y: ys.min()!); tmax = Pt(x: xs.max()!, y: ys.max()!)
        }
        let farX: Bool = uhi.x < tmin.x - 1000 || ulo.x > tmax.x + 1000
        let farY: Bool = uhi.y < tmin.y - 1000 || ulo.y > tmax.y + 1000
        let far = farX || farY
        if far {
            let dx: Double = tmin.x - ulo.x, dy: Double = tmin.y - ulo.y
            segs = segs.map { (q: [Double]) -> [Double] in [q[0] + dx, q[1] + dy, q[2] + dx, q[3] + dy] }
        }
        segs = segs.map { (q: [Double]) -> [Double] in q.map { (v: Double) -> Double in (v * 10).rounded() / 10 } }
        return (segs, unit)
    }

    /// Fichier → Importer un DXF comme fond de plan…
    static func importUnderlay() {
        guard Editor.shared.plan != nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "dxf") ?? .data]
        panel.message = "Choisis un plan DXF (AutoCAD…) : il sera posé en gris sous ton plan, pour redessiner les murs par-dessus."
        guard panel.runModal() == .OK, let url = panel.url, let d = try? Data(contentsOf: url) else { return }
        let txt = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .windowsCP1252) ?? ""
        let r = parse(txt, plan: Editor.shared.plan)
        guard !r.segs.isEmpty else {
            MarcUpdater.showAlert("Fond de plan", "Je n'ai trouvé aucun trait dans ce DXF (les blocs et les textes ne sont pas lus).")
            return
        }
        Editor.shared.edit { $0.underlay = r.segs }
        (NSApp.delegate as? AppDelegate)?.main?.canvas.fit()
        MarcUpdater.showAlert("Fond de plan importé", "\(r.segs.count) traits, en \(r.unit). Ils sont en gris sous le plan : trace tes murs par-dessus. Fichier → « Retirer le fond de plan DXF » pour l'enlever.")
    }

    /// Test anti-plantage : le DXF du plan + les trois formats 3D dans un dossier temporaire.
    static func selfTest(_ plan: Plan, project: Project?) -> String? {
        let t = text(plan)
        guard t.hasPrefix("0\r\nSECTION"), t.hasSuffix("EOF\r\n"), t.contains("\r\nMURS\r\n"), t.contains("LINE") else { return "DXF incomplet" }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("volum-export-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var sizes: [String] = ["dxf \(data(plan).count) o"]
        for f in formats3D {
            let url = dir.appendingPathComponent("test." + f.ext)
            print("SMOKE export \(f.ext)…"); fflush(stdout)
            do { try write3D(plan, project: project, to: url) } catch { return "\(f.ext) : \(error.localizedDescription)" }
            let n = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            guard n > 200 else { return "\(f.ext) vide (\(n) o)" }
            sizes.append("\(f.ext) \(n) o")
        }
        let back = parse(t, plan: plan)
        guard back.segs.count > 20, back.unit == "cm" else { return "relecture du DXF : \(back.segs.count) traits, \(back.unit)" }
        sizes.append("relu \(back.segs.count) traits")
        print("SMOKE export : " + sizes.joined(separator: ", "))
        return nil
    }
}
