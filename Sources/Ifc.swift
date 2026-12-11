// Ifc — échange BIM (ArchiCAD, Revit, BIMcollab, Solibri…). Même logique que le site (web/js/ifc.js).
// Export : IFC4 en texte (STEP). Un plan Volum = un IfcBuildingStorey ; murs (IfcWall avec axe + volume), portes et fenêtres
// (IfcDoor / IfcWindow dans une IfcOpeningElement), pièces (IfcSpace), meubles (IfcFurniture), prises, interrupteurs, lampes.
// Import : les étages, les murs (axe, volume rectangulaire ou contour), leur épaisseur et hauteur, les portes et les fenêtres.
import Cocoa
import UniformTypeIdentifiers

enum Ifc {
    // MARK: identifiants (22 caractères, base 64 propre à l'IFC)

    static let b64 = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_$")

    static func guid(_ id: UUID = UUID()) -> String {
        let u = id.uuid
        let bytes: [UInt8] = [u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7, u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15]
        var bits: [Int] = []
        for b in bytes { for k in (0..<8).reversed() { bits.append(Int(b >> UInt8(k)) & 1) } }
        func val(_ from: Int, _ n: Int) -> Int { var v = 0; for k in from..<(from + n) { v = v * 2 + bits[k] }; return v }
        var out = String(b64[val(0, 2)])
        var k = 2
        while k < 128 { out.append(b64[val(k, 6)]); k += 6 }
        return out
    }

    // MARK: écriture STEP

    static func num(_ v: Double) -> String {
        let r = (v * 1e6).rounded() / 1e6
        if r == r.rounded(), abs(r) < 1e12 { return "\(Int(r))." }
        return String(format: "%.6f", r).replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
    }

    static func str(_ s: String?) -> String {
        guard let s = s, !s.isEmpty else { return "$" }
        var o = ""
        for ch in s.unicodeScalars {
            if ch == "'" { o += "''" }
            else if ch == "\\" { o += "\\\\" }
            else if ch.value >= 32 && ch.value < 127 { o.unicodeScalars.append(ch) }
            else if ch.value <= 0xFFFF { o += "\\X2\\" + String(format: "%04X", ch.value) + "\\X0\\" }
            else { o += "\\X4\\" + String(format: "%08X", ch.value) + "\\X0\\" }
        }
        return "'" + o + "'"
    }

    private final class W {
        var lines: [String] = []
        var n = 0
        @discardableResult func add(_ s: String) -> String { n += 1; lines.append("#\(n)=\(s);"); return "#\(n)" }
        func pt3(_ x: Double, _ y: Double, _ z: Double) -> String { add("IFCCARTESIANPOINT((\(num(x)),\(num(y)),\(num(z))))") }
        func pt2(_ x: Double, _ y: Double) -> String { add("IFCCARTESIANPOINT((\(num(x)),\(num(y))))") }
        func dir3(_ x: Double, _ y: Double, _ z: Double) -> String { add("IFCDIRECTION((\(num(x)),\(num(y)),\(num(z))))") }
        func ax3(_ o: String, _ z: String? = nil, _ x: String? = nil) -> String { add("IFCAXIS2PLACEMENT3D(\(o),\(z ?? "$"),\(x ?? "$"))") }
        func place(_ rel: String?, _ x: Double, _ y: Double, _ z: Double, _ dx: Double = 1, _ dy: Double = 0) -> String {
            let a = ax3(pt3(x, y, z), dir3(0, 0, 1), dir3(dx, dy, 0))
            return add("IFCLOCALPLACEMENT(\(rel ?? "$"),\(a))")
        }
    }

    /// Le texte IFC4 du projet. Mesures Volum en cm, IFC en mètres ; y du plan retourné (dans l'IFC, y monte).
    static func text(_ project: Project, name: String) -> String {
        let w = W()
        func m(_ cm: Double) -> Double { cm / 100 }
        let origin = w.pt3(0, 0, 0)
        let world = w.ax3(origin)
        let ctx = w.add("IFCGEOMETRICREPRESENTATIONCONTEXT($,'Model',3,1.E-05,\(world),$)")
        let body = w.add("IFCGEOMETRICREPRESENTATIONSUBCONTEXT('Body','Model',*,*,*,*,\(ctx),$,.MODEL_VIEW.,$)")
        let axisCtx = w.add("IFCGEOMETRICREPRESENTATIONSUBCONTEXT('Axis','Model',*,*,*,*,\(ctx),$,.GRAPH_VIEW.,$)")
        let u1 = w.add("IFCSIUNIT(*,.LENGTHUNIT.,$,.METRE.)"), u2 = w.add("IFCSIUNIT(*,.AREAUNIT.,$,.SQUARE_METRE.)")
        let u3 = w.add("IFCSIUNIT(*,.VOLUMEUNIT.,$,.CUBIC_METRE.)"), u4 = w.add("IFCSIUNIT(*,.PLANEANGLEUNIT.,$,.RADIAN.)")
        let units = w.add("IFCUNITASSIGNMENT((\(u1),\(u2),\(u3),\(u4)))")
        let proj = w.add("IFCPROJECT('\(guid())',$,\(str(name)),$,$,$,$,(\(ctx)),\(units))")
        let sitePl = w.add("IFCLOCALPLACEMENT($,\(world))")
        let site = w.add("IFCSITE('\(guid())',$,'Terrain',$,$,\(sitePl),$,$,.ELEMENT.,$,$,$,$,$)")
        let bldPl = w.add("IFCLOCALPLACEMENT(\(sitePl),\(world))")
        let bld = w.add("IFCBUILDING('\(guid())',$,\(str(name)),$,$,\(bldPl),$,$,.ELEMENT.,$,$,$)")
        w.add("IFCRELAGGREGATES('\(guid())',$,$,$,\(proj),(\(site)))")
        w.add("IFCRELAGGREGATES('\(guid())',$,$,$,\(site),(\(bld)))")

        func box(_ cx: Double, _ cy: Double, _ wd: Double, _ d: Double, _ h: Double, _ z0: Double = 0) -> String {
            let pos = w.add("IFCAXIS2PLACEMENT2D(\(w.pt2(cx, cy)),\(w.add("IFCDIRECTION((1.,0.))")))")
            let prof = w.add("IFCRECTANGLEPROFILEDEF(.AREA.,$,\(pos),\(num(wd)),\(num(d)))")
            let solid = w.add("IFCEXTRUDEDAREASOLID(\(prof),\(w.ax3(w.pt3(0, 0, z0))),\(w.dir3(0, 0, 1)),\(num(h)))")
            return w.add("IFCSHAPEREPRESENTATION(\(body),'Body','SweptSolid',(\(solid)))")
        }

        // matières des murs en couches (v1.23) : une IfcMaterial par matière, un jeu de couches par mur
        var mats: [String: String] = [:]
        func matOf(_ l: WallLayer) -> String {
            let k = l.kind + "|" + l.name
            if let r = mats[k] { return r }
            let r = w.add("IFCMATERIAL(\(str(l.name)),$,\(str(Structure.materials[l.kind]?.name ?? l.name)))")
            mats[k] = r
            return r
        }
        func wallMaterial(_ wall: Wall, _ ref: String) {
            guard let layers = wall.layers, !layers.isEmpty else { return }
            // dans l'IFC, les couches vont du côté -Y vers +Y du mur ; dans Volum la 1re couche est côté normale (= +Y)
            let ls = layers.reversed().map { l in w.add("IFCMATERIALLAYER(\(matOf(l)),\(num(m(l.thickness))),$,\(str(l.name)),$,$,$)") }
            let set = w.add("IFCMATERIALLAYERSET((\(ls.joined(separator: ","))),\(str(wall.composition ?? "Mur")),$)")
            let usage = w.add("IFCMATERIALLAYERSETUSAGE(\(set),.AXIS2.,.POSITIVE.,\(num(-m(wall.thickness) / 2)),$)")
            w.add("IFCRELASSOCIATESMATERIAL('\(guid())',$,$,$,(\(ref)),\(usage))")
        }

        var storeys: [String] = []
        for plan in project.plans {
            let z = m(Building.elevation(of: plan, in: project))
            let stPl = w.place(bldPl, 0, 0, z)
            let lname = plan.level.map { Building.levelName($0) + " — " + plan.name } ?? plan.name
            let st = w.add("IFCBUILDINGSTOREY('\(guid(plan.id))',$,\(str(lname)),$,$,\(stPl),$,$,.ELEMENT.,\(num(z)))")
            storeys.append(st)
            var inside: [String] = [], spaces: [String] = []

            for wall in plan.walls {
                let len = wall.length; guard len >= 1 else { continue }
                let d = wall.dir
                let wp = w.place(stPl, m(wall.a.x), -m(wall.a.y), 0, d.x, -d.y)
                let poly = w.add("IFCPOLYLINE((\(w.pt2(0, 0)),\(w.pt2(m(len), 0))))")
                let axis = w.add("IFCSHAPEREPRESENTATION(\(axisCtx),'Axis','Curve2D',(\(poly)))")
                let shape = w.add("IFCPRODUCTDEFINITIONSHAPE($,$,(\(axis),\(box(m(len) / 2, 0, m(len), m(wall.thickness), m(wall.height)))))")
                let wl = w.add("IFCWALL('\(guid(wall.id))',$,'Mur',$,$,\(wp),\(shape),$,.STANDARD.)")
                inside.append(wl)
                wallMaterial(wall, wl)
                for i in plan.items where i.wallID == wall.id && i.kind.isOpening {
                    let t0 = max(i.t - i.width / 2, 0), wd = min(i.width, len - t0)
                    let op = w.place(wp, m(t0), 0, m(i.elevation))
                    let opShape = w.add("IFCPRODUCTDEFINITIONSHAPE($,$,(\(box(m(wd) / 2, 0, m(wd), m(wall.thickness) + 0.02, m(i.height)))))")
                    let opening = w.add("IFCOPENINGELEMENT('\(guid())',$,'Ouverture',$,$,\(op),\(opShape),$,.OPENING.)")
                    w.add("IFCRELVOIDSELEMENT('\(guid())',$,$,$,\(wl),\(opening))")
                    let fp = w.place(op, 0, 0, 0)
                    let fShape = w.add("IFCPRODUCTDEFINITIONSHAPE($,$,(\(box(m(wd) / 2, 0, m(wd), i.kind == .door ? 0.05 : 0.07, m(i.height)))))")
                    let el: String
                    if i.kind == .door {
                        el = w.add("IFCDOOR('\(guid(i.id))',$,'Porte',$,$,\(fp),\(fShape),$,\(num(m(i.height))),\(num(m(wd))),.DOOR.,.\(Doors.ifcOperation(wall, i)).,$)")
                    } else {
                        el = w.add("IFCWINDOW('\(guid(i.id))',$,\(str("Fenêtre")),$,$,\(fp),\(fShape),$,\(num(m(i.height))),\(num(m(wd))),.WINDOW.,.SINGLE_PANEL.,$)")
                    }
                    w.add("IFCRELFILLSELEMENT('\(guid())',$,$,$,\(opening),\(el))")
                    inside.append(el)
                }
            }

            for i in plan.items where !i.kind.isOpening {
                var p = i.pos
                if i.kind != .lamp { guard let wall = plan.wall(i.wallID) else { continue }; p = wall.point(at: i.t) }
                let ep = w.place(stPl, m(p.x), -m(p.y), m(i.elevation))
                switch i.kind {
                case .outlet: inside.append(w.add("IFCOUTLET('\(guid(i.id))',$,'Prise',$,$,\(ep),$,$,.POWEROUTLET.)"))
                case .lightSwitch: inside.append(w.add("IFCSWITCHINGDEVICE('\(guid(i.id))',$,'Interrupteur',$,$,\(ep),$,$,.TOGGLESWITCH.)"))
                default: inside.append(w.add("IFCLIGHTFIXTURE('\(guid(i.id))',$,\(str(i.isSpot ? "Spot encastré" : "Point lumineux")),$,$,\(ep),$,$,.POINTSOURCE.)"))
                }
            }

            for f in plan.furniture {
                let r = f.rotation * .pi / 180
                let fp = w.place(stPl, m(f.pos.x), -m(f.pos.y), m(Structure.base(of: f, in: plan)), cos(r), -sin(r))
                let shape = w.add("IFCPRODUCTDEFINITIONSHAPE($,$,(\(box(0, 0, m(f.width), m(f.depth), m(f.height > 0 ? f.height : 50)))))")
                switch f.shape {
                case .column: inside.append(w.add("IFCCOLUMN('\(guid(f.id))',$,\(str(f.name)),$,$,\(fp),\(shape),$,.COLUMN.)"))
                case .beam: inside.append(w.add("IFCBEAM('\(guid(f.id))',$,\(str(f.name)),$,$,\(fp),\(shape),$,.BEAM.)"))
                default: inside.append(w.add("IFCFURNITURE('\(guid(f.id))',$,\(str(f.name)),$,$,\(fp),\(shape),$,$)"))
                }
            }

            let rooms = Rooms.find(in: plan)
            let hgt = plan.walls.map(\.height).max() ?? 250
            for r in rooms {
                let u = Norms.usage(of: r, in: plan, roomCount: rooms.count).0
                let sp = w.place(stPl, 0, 0, 0)
                let pts = r.axis.map { w.pt2(m($0.x), -m($0.y)) }
                guard let first = pts.first else { continue }
                let poly = w.add("IFCPOLYLINE((\((pts + [first]).joined(separator: ","))))")
                let prof = w.add("IFCARBITRARYCLOSEDPROFILEDEF(.AREA.,$,\(poly))")
                let solid = w.add("IFCEXTRUDEDAREASOLID(\(prof),\(w.ax3(w.pt3(0, 0, 0))),\(w.dir3(0, 0, 1)),\(num(m(hgt))))")
                let rep = w.add("IFCSHAPEREPRESENTATION(\(body),'Body','SweptSolid',(\(solid)))")
                let shape = w.add("IFCPRODUCTDEFINITIONSHAPE($,$,(\(rep)))")
                // plancher sous la pièce (dalle), épaisseur du niveau
                let t = m(Structure.slab(of: plan))
                let slabSolid = w.add("IFCEXTRUDEDAREASOLID(\(prof),\(w.ax3(w.pt3(0, 0, -t))),\(w.dir3(0, 0, 1)),\(num(t)))")
                let slabRep = w.add("IFCSHAPEREPRESENTATION(\(body),'Body','SweptSolid',(\(slabSolid)))")
                let slabShape = w.add("IFCPRODUCTDEFINITIONSHAPE($,$,(\(slabRep)))")
                let slabName = (plan.level ?? 0) == 0 ? "Dalle" : "Plancher"
                inside.append(w.add("IFCSLAB('\(guid())',$,\(str(slabName)),$,$,\(w.place(stPl, 0, 0, 0)),\(slabShape),$,.FLOOR.)"))
                let long = u.label + " — " + String(format: "%.2f", r.area).replacingOccurrences(of: ".", with: ",") + " m²"
                spaces.append(w.add("IFCSPACE('\(guid())',$,\(str(u.short)),$,$,\(sp),\(shape),\(str(long)),.ELEMENT.,.INTERNAL.,$)"))
            }
            if !inside.isEmpty { w.add("IFCRELCONTAINEDINSPATIALSTRUCTURE('\(guid())',$,$,$,(\(inside.joined(separator: ","))),\(st))") }
            if !spaces.isEmpty { w.add("IFCRELAGGREGATES('\(guid())',$,$,$,\(st),(\(spaces.joined(separator: ","))))") }
        }
        if !storeys.isEmpty { w.add("IFCRELAGGREGATES('\(guid())',$,$,$,\(bld),(\(storeys.joined(separator: ","))))") }

        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        let head = ["ISO-10303-21;", "HEADER;", "FILE_DESCRIPTION(('ViewDefinition [ReferenceView_V1.2]'),'2;1');",
                    "FILE_NAME(\(str(name + ".ifc")),'\(iso.string(from: Date()))',(''),(''),'Volum','Volum','');", "FILE_SCHEMA(('IFC4'));", "ENDSEC;", "DATA;"]
        return (head + w.lines + ["ENDSEC;", "END-ISO-10303-21;", ""]).joined(separator: "\n")
    }

    // MARK: lecture STEP

    indirect enum V {
        case ref(Int), s(String), e(String), n(Double), list([V]), null
        var ref: Int? { if case let .ref(r) = self { return r }; return nil }
        var str: String? { if case let .s(x) = self { return x }; return nil }
        var en: String? { if case let .e(x) = self { return x }; return nil }
        var num: Double? { if case let .n(x) = self { return x }; return nil }
        var list: [V] { if case let .list(l) = self { return l }; return [] }
    }
    struct Ent { let type: String; let args: [V] }

    static func parse(_ text: String) -> [Int: Ent] {
        let s = Array(text.utf8)
        var ents: [Int: Ent] = [:]
        var k = 0
        // début des données
        if let r = text.range(of: "DATA;") { k = text.utf8.distance(from: text.utf8.startIndex, to: r.upperBound) }
        func isDigit(_ c: UInt8) -> Bool { c >= 48 && c <= 57 }
        func isAlpha(_ c: UInt8) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || isDigit(c) }
        func readList(_ start: Int) -> ([V], Int) {
            var out: [V] = []
            var i = start
            while i < s.count {
                let c = s[i]
                if c == 41 { return (out, i + 1) }                            // )
                if c == 44 || c == 32 || c == 10 || c == 13 || c == 9 { i += 1; continue }
                if c == 40 { let (l, e) = readList(i + 1); out.append(.list(l)); i = e; continue }   // (
                if c == 39 {                                                  // '
                    var bytes: [UInt8] = []; i += 1
                    while i < s.count {
                        if s[i] == 39 { if i + 1 < s.count, s[i + 1] == 39 { bytes.append(39); i += 2; continue }; i += 1; break }
                        bytes.append(s[i]); i += 1
                    }
                    out.append(.s(decode(String(decoding: bytes, as: UTF8.self)))); continue
                }
                if c == 35 {                                                  // #
                    var e = i + 1; var v = 0
                    while e < s.count, isDigit(s[e]) { v = v * 10 + Int(s[e] - 48); e += 1 }
                    out.append(.ref(v)); i = e; continue
                }
                if c == 36 || c == 42 { out.append(.null); i += 1; continue }  // $ *
                if c == 46 {                                                  // .ENUM.
                    var e = i + 1; while e < s.count, s[e] != 46 { e += 1 }
                    out.append(.e(String(decoding: s[(i + 1)..<min(e, s.count)], as: UTF8.self))); i = e + 1; continue
                }
                if (c >= 65 && c <= 90) || (c >= 97 && c <= 122) {
                    var e = i; while e < s.count, isAlpha(s[e]) { e += 1 }
                    if e < s.count, s[e] == 40 { let (l, e2) = readList(e + 1); out.append(l.first ?? .null); i = e2; continue }
                    i = e; continue
                }
                var e = i
                while e < s.count, (isDigit(s[e]) || s[e] == 45 || s[e] == 43 || s[e] == 46 || s[e] == 69 || s[e] == 101) { e += 1 }
                out.append(.n(Double(String(decoding: s[i..<e], as: UTF8.self)) ?? 0)); i = max(e, i + 1)
            }
            return (out, i)
        }
        while k < s.count {
            guard s[k] == 35 else { k += 1; continue }                         // #
            var e = k + 1; var id = 0
            while e < s.count, isDigit(s[e]) { id = id * 10 + Int(s[e] - 48); e += 1 }
            while e < s.count, s[e] == 32 { e += 1 }
            guard e < s.count, s[e] == 61 else { k = e; continue }             // =
            e += 1
            while e < s.count, s[e] == 32 { e += 1 }
            var t = e
            while t < s.count, isAlpha(s[t]) { t += 1 }
            let type = String(decoding: s[e..<t], as: UTF8.self).uppercased()
            guard t < s.count, s[t] == 40 else { k = t; continue }
            let (args, end) = readList(t + 1)
            ents[id] = Ent(type: type, args: args)
            k = end
        }
        return ents
    }

    static func decode(_ v: String) -> String {
        guard v.contains("\\") else { return v }
        var out = v
        if let re = try? NSRegularExpression(pattern: "\\\\X2\\\\([0-9A-Fa-f]+)\\\\X0\\\\") {
            let ns = out as NSString
            var res = ""
            var last = 0
            for mt in re.matches(in: out, range: NSRange(location: 0, length: ns.length)) {
                res += ns.substring(with: NSRange(location: last, length: mt.range.location - last))
                let hx = ns.substring(with: mt.range(at: 1))
                var i = hx.startIndex
                while hx.distance(from: i, to: hx.endIndex) >= 4 {
                    let j = hx.index(i, offsetBy: 4)
                    if let c = UInt32(hx[i..<j], radix: 16), let sc = Unicode.Scalar(c) { res.unicodeScalars.append(sc) }
                    i = j
                }
                last = mt.range.location + mt.range.length
            }
            res += ns.substring(from: last)
            out = res
        }
        return out.replacingOccurrences(of: "\\\\", with: "\\")
    }

    // MARK: import

    struct T3 { var o: [Double]; var x: [Double]; var y: [Double]; var z: [Double] }
    static let identity = T3(o: [0, 0, 0], x: [1, 0, 0], y: [0, 1, 0], z: [0, 0, 1])

    static func apply(_ t: T3, _ p: [Double]) -> [Double] {
        let pz = p.count > 2 ? p[2] : 0
        return (0..<3).map { k in t.o[k] + t.x[k] * p[0] + t.y[k] * p[1] + t.z[k] * pz }
    }
    static func rot(_ a: T3, _ v: [Double]) -> [Double] { (0..<3).map { k in a.x[k] * v[0] + a.y[k] * v[1] + a.z[k] * v[2] } }
    static func compose(_ a: T3, _ b: T3) -> T3 { T3(o: apply(a, b.o), x: rot(a, b.x), y: rot(a, b.y), z: rot(a, b.z)) }
    static func norm(_ v: [Double]) -> [Double] { let l = max((v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).squareRoot(), 1e-12); return v.map { $0 / l } }
    static func cross(_ a: [Double], _ b: [Double]) -> [Double] { [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]] }

    /// Lit un IFC : un plan Volum par étage (en cm), avec les murs, portes et fenêtres.
    static func importPlans(_ text: String, type: PlanType = .maison) -> (plans: [Plan], walls: Int, doors: Int, windows: Int, columns: Int, beams: Int) {
        let E = parse(text)
        func get(_ v: V?) -> Ent? { v?.ref.flatMap { E[$0] } }
        func all(_ types: Set<String>) -> [(Int, Ent)] { E.filter { types.contains($0.value.type) }.map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 } }
        func arg(_ e: Ent, _ k: Int) -> V? { k < e.args.count ? e.args[k] : nil }

        var unit = 1.0
        for (_, e) in all(["IFCSIUNIT"]) where arg(e, 1)?.en == "LENGTHUNIT" {
            switch arg(e, 2)?.en { case "MILLI": unit = 0.001; case "CENTI": unit = 0.01; case "DECI": unit = 0.1; default: unit = 1 }
        }
        for (_, e) in all(["IFCCONVERSIONBASEDUNIT"]) where arg(e, 1)?.en == "LENGTHUNIT" && (arg(e, 2)?.str ?? "").uppercased().contains("FOOT") { unit = 0.3048 }
        func cm(_ v: Double) -> Double { v * unit * 100 }

        func vec(_ v: V?) -> [Double]? { guard let e = get(v) else { return nil }; return arg(e, 0)?.list.compactMap(\.num) }
        func pad3(_ v: [Double]) -> [Double] { Array((v + [0, 0, 0]).prefix(3)) }
        func axis(_ v: V?) -> T3 {
            guard let e = get(v) else { return identity }
            let o = pad3(vec(arg(e, 0)) ?? [0, 0, 0])
            if e.type == "IFCAXIS2PLACEMENT2D" {
                let x = norm(pad3(vec(arg(e, 1)) ?? [1, 0]))
                return T3(o: o, x: x, y: cross([0, 0, 1], x), z: [0, 0, 1])
            }
            let z = norm(pad3(vec(arg(e, 1)) ?? [0, 0, 1]))
            var x = pad3(vec(arg(e, 2)) ?? [1, 0, 0])
            let dz = x[0] * z[0] + x[1] * z[1] + x[2] * z[2]
            x = norm([x[0] - z[0] * dz, x[1] - z[1] * dz, x[2] - z[2] * dz])
            return T3(o: o, x: x, y: cross(z, x), z: z)
        }
        var cache: [Int: T3] = [:]
        func placement(_ v: V?, _ depth: Int = 0) -> T3 {
            guard let r = v?.ref, let e = E[r], depth < 50 else { return identity }
            if let c = cache[r] { return c }
            var t = identity
            if e.type == "IFCLOCALPLACEMENT" {
                let parent = arg(e, 0)?.ref != nil ? placement(arg(e, 0), depth + 1) : identity
                t = compose(parent, axis(arg(e, 1)))
            }
            cache[r] = t
            return t
        }

        struct Storey { var id: Int; var name: String; var z: Double; var els: Set<Int> }
        var storeys: [Storey] = all(["IFCBUILDINGSTOREY"]).map { id, e in
            let z = arg(e, 9)?.num ?? placement(arg(e, 5)).o[2]
            return Storey(id: id, name: arg(e, 2)?.str ?? "Étage", z: cm(z), els: [])
        }
        storeys.sort { $0.z < $1.z }
        for (_, e) in all(["IFCRELCONTAINEDINSPATIALSTRUCTURE"]) {
            guard let k = storeys.firstIndex(where: { $0.id == arg(e, 5)?.ref }) else { continue }
            for r in arg(e, 4)?.list ?? [] { if let id = r.ref { storeys[k].els.insert(id) } }
        }
        if storeys.isEmpty { storeys = [Storey(id: -1, name: "Plan", z: 0, els: [])] }
        func storeyIndex(_ id: Int) -> Int? { storeys.firstIndex { $0.els.contains(id) } }

        var layer: [Int: Double] = [:]
        var layerList: [Int: [WallLayer]] = [:]
        for (_, e) in all(["IFCRELASSOCIATESMATERIAL"]) {
            var mat = get(arg(e, 5))
            if mat?.type == "IFCMATERIALLAYERSETUSAGE" { mat = get(mat.flatMap { arg($0, 0) }) }
            guard let set = mat, set.type == "IFCMATERIALLAYERSET" else { continue }
            let ls = (arg(set, 0)?.list ?? []).compactMap { get($0) }
            let t = ls.compactMap { arg($0, 1)?.num }.reduce(0, +)
            // couches (v1.23) : nom de la couche, sinon de sa matière ; ordre IFC -Y → +Y, Volum de +normale vers -normale
            var list: [WallLayer] = []
            for l in ls {
                let th = ((cm(arg(l, 1)?.num ?? 0)) * 100).rounded() / 100
                guard th > 0 else { continue }
                let name = arg(l, 3)?.str ?? get(arg(l, 0)).flatMap { arg($0, 0)?.str } ?? "Couche"
                list.append(WallLayer(kind: Structure.guessKind(name), name: name, thickness: th))
            }
            for r in arg(e, 4)?.list ?? [] {
                if let id = r.ref { layer[id] = t; if list.count > 1 { layerList[id] = list.reversed() } }
            }
        }
        func curvePts(_ c: Ent?) -> [[Double]] {
            guard let c = c else { return [] }
            if c.type == "IFCPOLYLINE" { return (arg(c, 0)?.list ?? []).compactMap { vec($0) } }
            if c.type == "IFCINDEXEDPOLYCURVE", let l = get(arg(c, 0)) { return (arg(l, 0)?.list ?? []).map { $0.list.compactMap(\.num) } }
            return []
        }
        func reps(_ e: Ent) -> [Ent] { guard let pds = get(arg(e, 6)) else { return [] }; return (arg(pds, 2)?.list ?? []).compactMap { get($0) } }
        func items(_ rep: Ent) -> [Ent] { (arg(rep, 3)?.list ?? []).compactMap { get($0) } }

        var plans: [Plan] = storeys.map { s in
            var name = s.name
            if let r = name.range(of: " — ") { name = String(name[r.upperBound...]) }
            return Plan(name: name.isEmpty ? s.name : name, type: type)
        }
        if storeys.count > 1 {
            var g = 0
            for k in storeys.indices where abs(storeys[k].z) < abs(storeys[g].z) { g = k }
            for k in plans.indices { plans[k].level = k - g }
        }
        var nw = 0, nd = 0, nwin = 0

        for (id, e) in all(["IFCWALL", "IFCWALLSTANDARDCASE", "IFCWALLELEMENTEDCASE"]) {
            let T = placement(arg(e, 5))
            var a: [Double]?, b: [Double]?
            var thick = layer[id]
            var height: Double?
            for rep in reps(e) {
                let ident = arg(rep, 1)?.str
                for it in items(rep) {
                    if ident == "Axis", it.type == "IFCPOLYLINE" || it.type == "IFCINDEXEDPOLYCURVE" {
                        let pts = curvePts(it)
                        if pts.count >= 2 { a = apply(T, pad3(pts[0])); b = apply(T, pad3(pts[pts.count - 1])) }
                    }
                    guard it.type == "IFCEXTRUDEDAREASOLID" else { continue }
                    height = arg(it, 3)?.num
                    guard let prof = get(arg(it, 0)) else { continue }
                    let S = compose(T, axis(arg(it, 1)))
                    if prof.type == "IFCRECTANGLEPROFILEDEF" {
                        if thick == nil { thick = arg(prof, 4)?.num }
                        if a == nil, let len = arg(prof, 3)?.num {
                            let P2 = axis(arg(prof, 2))
                            a = apply(S, apply(P2, [-len / 2, 0, 0])); b = apply(S, apply(P2, [len / 2, 0, 0]))
                        }
                    } else if prof.type == "IFCARBITRARYCLOSEDPROFILEDEF", a == nil {
                        let pts = curvePts(get(arg(prof, 2))).map(pad3)
                        guard pts.count >= 3 else { continue }
                        var bestL = -1.0, dx = 1.0, dy = 0.0
                        for k in pts.indices {
                            let q = pts[(k + 1) % pts.count], p = pts[k]
                            let l = ((q[0] - p[0]) * (q[0] - p[0]) + (q[1] - p[1]) * (q[1] - p[1])).squareRoot()
                            if l > bestL, l > 0 { bestL = l; dx = (q[0] - p[0]) / l; dy = (q[1] - p[1]) / l }
                        }
                        let along = pts.map { $0[0] * dx + $0[1] * dy }, across = pts.map { -$0[0] * dy + $0[1] * dx }
                        let a0 = along.min()!, a1 = along.max()!, c0 = across.min()!, c1 = across.max()!
                        let cc = (c0 + c1) / 2
                        a = apply(S, [a0 * dx - cc * dy, a0 * dy + cc * dx, 0]); b = apply(S, [a1 * dx - cc * dy, a1 * dy + cc * dx, 0])
                        if thick == nil { thick = c1 - c0 }
                    }
                }
            }
            guard let pa = a, let pb = b else { continue }
            var wall = Wall(a: Pt(x: cm(pa[0]), y: -cm(pa[1])), b: Pt(x: cm(pb[0]), y: -cm(pb[1])))
            wall.thickness = max(cm(thick ?? 0.2 / unit), 1)
            wall.height = max(cm(height ?? 2.5 / unit), 10)
            guard wall.length >= 1 else { continue }
            wall.layers = layerList[id]
            plans[storeyIndex(id) ?? 0].walls.append(wall); nw += 1
        }

        for (id, e) in all(["IFCDOOR", "IFCWINDOW", "IFCDOORSTANDARDCASE", "IFCWINDOWSTANDARDCASE"]) {
            let door = e.type.hasPrefix("IFCDOOR")
            let T = placement(arg(e, 5))
            let wRaw = arg(e, 9)?.num ?? (door ? 0.83 : 1) / unit, hRaw = arg(e, 8)?.num ?? (door ? 2.04 : 1.15) / unit
            let c3 = apply(T, [wRaw / 2, 0, 0])
            var k = storeyIndex(id) ?? 0
            if storeyIndex(id) == nil {
                for j in storeys.indices where abs(cm(c3[2]) - storeys[j].z) < abs(cm(c3[2]) - storeys[k].z) { k = j }
            }
            let c = Pt(x: cm(c3[0]), y: -cm(c3[1]))
            var best: (Int, Double, Double)?
            for (j, w) in plans[k].walls.enumerated() {
                let pr = w.project(c)
                if pr.dist < w.thickness + 40, best == nil || pr.dist < best!.2 { best = (j, pr.t, pr.dist) }
            }
            guard let (j, t, _) = best else { continue }
            let w = plans[k].walls[j]
            let wd = cm(wRaw), ht = cm(hRaw)
            var it = Item.make(door ? .door : .window)
            it.wallID = w.id
            it.t = min(max(t, wd / 2), max(w.length - wd / 2, wd / 2))
            it.width = wd; it.height = ht
            it.elevation = door ? 0 : max(0, (cm(T.o[2]) - storeys[k].z).rounded())
            if door, let op = arg(e, 11)?.en, let st = Doors.style(fromIfc: op) { it.style = st }   // type de porte (v1.50)
            plans[k].items.append(it)
            if door { nd += 1 } else { nwin += 1 }
        }
        // poteaux et poutres : boîte englobante de leur volume (profil rectangle extrudé)
        var ncol = 0, nbeam = 0
        for (id, e) in all(["IFCCOLUMN", "IFCBEAM", "IFCCOLUMNSTANDARDCASE", "IFCBEAMSTANDARDCASE"]) {
            let T = placement(arg(e, 5))
            var pts: [[Double]] = []
            for rep in reps(e) {
                for it in items(rep) where it.type == "IFCEXTRUDEDAREASOLID" {
                    guard let prof = get(arg(it, 0)), prof.type == "IFCRECTANGLEPROFILEDEF",
                          let pw = arg(prof, 3)?.num, let pd = arg(prof, 4)?.num else { continue }
                    let S = compose(T, axis(arg(it, 1))), P2 = axis(arg(prof, 2))
                    let dir = pad3(vec(arg(it, 2)) ?? [0, 0, 1]), h = arg(it, 3)?.num ?? 0
                    for sx in [-1.0, 1.0] { for sy in [-1.0, 1.0] { for k in [0.0, 1.0] {
                        let q = apply(P2, [sx * pw / 2, sy * pd / 2, 0])
                        pts.append(apply(S, [q[0] + dir[0] * h * k, q[1] + dir[1] * h * k, dir[2] * h * k]))
                    } } }
                }
            }
            guard !pts.isEmpty else { continue }
            let xs = pts.map { cm($0[0]) }, ys = pts.map { -cm($0[1]) }, zs = pts.map { cm($0[2]) }
            let k = storeyIndex(id) ?? 0
            let beam = e.type.hasPrefix("IFCBEAM")
            guard let model = Catalog.model(beam ? "poutre-beton" : "poteau-beton") else { continue }
            var f = Furniture(from: model, at: Pt(x: (xs.min()! + xs.max()!) / 2, y: (ys.min()! + ys.max()!) / 2))
            f.name = arg(e, 2)?.str ?? (beam ? "Poutre" : "Poteau")
            f.width = max(xs.max()! - xs.min()!, 1); f.depth = max(ys.max()! - ys.min()!, 1); f.height = max(zs.max()! - zs.min()!, 1)
            f.elevation = max(0, (zs.min()! - storeys[k].z).rounded())
            plans[k].furniture.append(f)
            if beam { nbeam += 1 } else { ncol += 1 }
        }
        // épaisseur des planchers
        for (id, e) in all(["IFCSLAB"]) {
            let k = storeyIndex(id) ?? 0
            guard plans[k].slab == nil else { continue }
            for rep in reps(e) {
                for it in items(rep) where it.type == "IFCEXTRUDEDAREASOLID" {
                    let t = cm(arg(it, 3)?.num ?? 0)
                    if t >= 5 && t <= 80 { plans[k].slab = (t * 10).rounded() / 10 }
                }
            }
        }
        return (plans.filter { !$0.walls.isEmpty }, nw, nd, nwin, ncol, nbeam)
    }

    // MARK: menus

    static func exportProject() {
        let ed = Editor.shared
        guard !ed.project.plans.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ifc") ?? .data]
        panel.nameFieldStringValue = DxfExport.safeName(Store.projectName) + ".ifc"
        panel.message = "La maquette BIM (IFC4) de tout le projet : un étage par plan, murs, portes, fenêtres, pièces, meubles, électricité."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try text(ed.project, name: Store.projectName).data(using: .utf8)!.write(to: url, options: .atomic) }
        catch { MarcUpdater.showAlert("Export impossible", error.localizedDescription) }
    }

    static func importFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ifc") ?? .data]
        panel.message = "Choisis un fichier IFC (ArchiCAD, Revit…) : ses étages, murs, portes et fenêtres sont ajoutés au projet."
        guard panel.runModal() == .OK, let url = panel.url, let d = try? Data(contentsOf: url) else { return }
        let txt = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? ""
        let r = importPlans(txt)
        guard !r.plans.isEmpty else { MarcUpdater.showAlert("Import IFC", "Je n'ai trouvé aucun mur dans ce fichier IFC."); return }
        Editor.shared.addPlans(r.plans)
        var msg = "\(r.plans.count) plan(s) ajouté(s) : \(r.walls) murs, \(r.doors) portes, \(r.windows) fenêtres"
        if r.columns + r.beams > 0 { msg += ", \(r.columns) poteaux, \(r.beams) poutres" }
        MarcUpdater.showAlert("Import IFC", msg + ".")
    }

    /// Test anti-plantage : export du projet puis relecture.
    static func selfTest(_ project: Project) -> String? {
        let t = text(project, name: "Test")
        guard t.hasPrefix("ISO-10303-21;"), t.contains("IFCWALL("), t.hasSuffix("END-ISO-10303-21;\n") else { return "IFC incomplet" }
        let walls = project.plans.reduce(0) { $0 + $1.walls.filter { $0.length >= 1 }.count }
        let r = importPlans(t)
        guard r.walls == walls else { return "relecture : \(r.walls) murs au lieu de \(walls)" }
        print("SMOKE IFC : \(t.count) caractères, relu \(r.plans.count) étage(s), \(r.walls) murs, \(r.doors) portes, \(r.windows) fenêtres")
        return nil
    }
}
