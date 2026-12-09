// Terrain — v1.26 : la parcelle (dessinée ou trouvée au cadastre), son implantation, la pente du terrain.
// Même logique que le site (web/js/terrain.js).
import Cocoa
import SceneKit

/// Plan.terrain : contour de la parcelle (cm, centré, nord en haut), sa position (x, y), sa rotation (°),
/// la pente (%) et son sens (° : 0 = le terrain descend vers le nord, 90 = vers l'est), la référence et la surface du cadastre.
struct Terrain: Codable, Equatable {
    var parcel: [[Double]]
    var x = 0.0, y = 0.0, rot = 0.0
    var slope = 0.0, slopeDir = 0.0
    var ref: String?
    var area: Double?

    init(parcel: [[Double]], x: Double = 0, y: Double = 0, rot: Double = 0, slope: Double = 0, slopeDir: Double = 0, ref: String? = nil, area: Double? = nil) {
        self.parcel = parcel; self.x = x; self.y = y; self.rot = rot; self.slope = slope; self.slopeDir = slopeDir; self.ref = ref; self.area = area
    }
    enum CodingKeys: String, CodingKey { case parcel, x, y, rot, slope, slopeDir, ref, area }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        parcel = try c.decodeIfPresent([[Double]].self, forKey: .parcel) ?? []
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? 0
        rot = try c.decodeIfPresent(Double.self, forKey: .rot) ?? 0
        slope = try c.decodeIfPresent(Double.self, forKey: .slope) ?? 0
        slopeDir = try c.decodeIfPresent(Double.self, forKey: .slopeDir) ?? 0
        ref = try c.decodeIfPresent(String.self, forKey: .ref)
        area = try c.decodeIfPresent(Double.self, forKey: .area)
    }

    /// Contour de la parcelle sur le plan (cm).
    var points: [Pt] {
        let a = rot * .pi / 180, c = cos(a), s = sin(a)
        return parcel.compactMap { q in q.count >= 2 ? Pt(x: x + q[0] * c - q[1] * s, y: y + q[0] * s + q[1] * c) : nil }
    }

    /// Hauteur du terrain en un point (cm) : 0 au centre de la maison, la pente descend vers slopeDir.
    func height(at p: Pt, center: Pt) -> Double {
        guard slope != 0 else { return 0 }
        let a = slopeDir * .pi / 180
        return -(slope / 100) * ((p.x - center.x) * sin(a) + (p.y - center.y) * -cos(a))
    }
}

enum Terrains {
    static let dirs: [(Double, String)] = [(0, "le nord"), (45, "le nord-est"), (90, "l'est"), (135, "le sud-est"), (180, "le sud"), (225, "le sud-ouest"), (270, "l'ouest"), (315, "le nord-ouest")]

    /// Le terrain qui s'applique à ce plan : le sien, sinon celui d'un autre niveau du même bâtiment.
    static func of(_ plan: Plan, in project: Project?) -> Terrain? {
        if let t = plan.terrain { return t }
        guard plan.level != nil, let p = project else { return nil }
        return p.plans.first { $0.terrain != nil && $0.level != nil }?.terrain
    }

    static func area(_ pts: [Pt]) -> Double {
        var a = 0.0
        for i in pts.indices { let q = pts[i], r = pts[(i + 1) % pts.count]; a += q.x * r.y - r.x * q.y }
        return abs(a / 2)
    }

    static func center(_ plan: Plan) -> Pt {
        guard let b = plan.bounds else { return Pt(x: 0, y: 0) }
        return Pt(x: (b.min.x + b.max.x) / 2, y: (b.min.y + b.max.y) / 2)
    }

    /// Coins extérieurs des murs (pour les reculs).
    static func outerCorners(_ plan: Plan) -> [Pt] {
        plan.walls.flatMap { w -> [Pt] in let n = w.normal * (w.thickness / 2); return [w.a + n, w.a - n, w.b + n, w.b - n] }
    }
    static func outerBox(_ plan: Plan) -> (min: Pt, max: Pt)? {
        let cs = outerCorners(plan)
        guard !cs.isEmpty else { return nil }
        return (Pt(x: cs.map(\.x).min()!, y: cs.map(\.y).min()!), Pt(x: cs.map(\.x).max()!, y: cs.map(\.y).max()!))
    }

    /// Parcelle rectangulaire autour de la maison : largeur, profondeur, recul à gauche (ouest) et devant (sud).
    static func rect(_ plan: Plan, w: Double, d: Double, left: Double, front: Double) -> Terrain {
        let b = outerBox(plan) ?? (Pt(x: 0, y: 0), Pt(x: 0, y: 0))
        let x0 = b.min.x - left, y1 = b.max.y + front
        return Terrain(parcel: [[-w / 2, -d / 2], [w / 2, -d / 2], [w / 2, d / 2], [-w / 2, d / 2]], x: x0 + w / 2, y: y1 - d / 2)
    }

    struct Setback { var d: Double; var from: Pt; var to: Pt }
    /// Pour chaque côté de la parcelle : le plus petit recul de la maison à ce côté.
    static func setbacks(_ plan: Plan, _ t: Terrain) -> [Setback] {
        let pts = t.points, cs = outerCorners(plan)
        guard pts.count >= 3, !cs.isEmpty else { return [] }
        return pts.indices.compactMap { i in
            let a = pts[i], b = pts[(i + 1) % pts.count]
            let dx = b.x - a.x, dy = b.y - a.y, l2 = max(dx * dx + dy * dy, 1)
            var best: Setback?
            for c in cs {
                let k = max(0, min(1, ((c.x - a.x) * dx + (c.y - a.y) * dy) / l2))
                let q = Pt(x: a.x + dx * k, y: a.y + dy * k)
                let d = c.dist(q)
                if best == nil || d < best!.d { best = Setback(d: d, from: c, to: q) }
            }
            return best
        }
    }

    /// Emprise au sol (m², murs compris).
    static func footprint(_ plan: Plan) -> Double {
        Rooms.find(in: plan).reduce(0) { $0 + $1.area } + plan.walls.reduce(0) { $0 + $1.length * $1.thickness } / 10000
    }

    // MARK: cadastre (France)

    static func parcelRef(_ pr: [String: Any]) -> String {
        var parts = ["Parcelle"]
        if let s = pr["section"] as? String, !s.isEmpty { parts.append("section " + s) }
        if let n = pr["numero"] as? String, !n.isEmpty { parts.append("n° " + String(n.drop { $0 == "0" })) }
        if let c = pr["nom_com"] as? String, !c.isEmpty { parts.append("— " + c) }
        return parts.joined(separator: " ")
    }

    /// Contour GeoJSON (lon, lat) → points en cm, centrés, nord en haut (y vers le sud).
    static func parcel(fromGeoJSON geom: [String: Any]) -> [[Double]]? {
        var ring: [[Double]] = []
        if geom["type"] as? String == "MultiPolygon", let polys = geom["coordinates"] as? [[[[Double]]]] {
            ring = polys.compactMap(\.first).max { $0.count < $1.count } ?? []
        } else if let poly = geom["coordinates"] as? [[[Double]]] { ring = poly.first ?? [] }
        if ring.count > 1, ring.first! == ring.last! { ring.removeLast() }
        guard ring.count >= 3 else { return nil }
        let lon0 = ring.map { $0[0] }.reduce(0, +) / Double(ring.count), lat0 = ring.map { $0[1] }.reduce(0, +) / Double(ring.count)
        let kx = cos(lat0 * .pi / 180) * 111320 * 100, ky = 110540.0 * 100
        let pts = ring.map { [($0[0] - lon0) * kx, -($0[1] - lat0) * ky] }
        let cx = pts.map { $0[0] }.reduce(0, +) / Double(pts.count), cy = pts.map { $0[1] }.reduce(0, +) / Double(pts.count)
        return pts.map { [(($0[0] - cx) * 10).rounded() / 10, (($0[1] - cy) * 10).rounded() / 10] }
    }

    static func getJSON(_ url: URL) -> [String: Any]? {
        var out: [String: Any]?
        let sem = DispatchSemaphore(value: 0)
        var req = URLRequest(url: url); req.timeoutInterval = 20
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200, let d = data { out = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
            sem.signal()
        }.resume()
        sem.wait()
        return out
    }

    /// Cherche l'adresse (Géoplateforme IGN), puis la parcelle cadastrale qui la contient (API Carto IGN). Hors du fil principal.
    static func fromCadastre(_ address: String) -> Result<(Terrain, String), Error> {
        struct E: LocalizedError { let errorDescription: String? }
        var q = URLComponents(string: "https://data.geopf.fr/geocodage/search")!
        q.queryItems = [URLQueryItem(name: "limit", value: "1"), URLQueryItem(name: "q", value: address)]
        guard let g = getJSON(q.url!), let f = (g["features"] as? [[String: Any]])?.first,
              let coords = (f["geometry"] as? [String: Any])?["coordinates"] as? [Double], coords.count >= 2 else { return .failure(E(errorDescription: "adresse introuvable")) }
        let label = ((f["properties"] as? [String: Any])?["label"] as? String) ?? address
        var c = URLComponents(string: "https://apicarto.ign.fr/api/cadastre/parcelle")!
        c.queryItems = [URLQueryItem(name: "geom", value: "{\"type\":\"Point\",\"coordinates\":[\(coords[0]),\(coords[1])]}")]
        guard let cad = getJSON(c.url!) else { return .failure(E(errorDescription: "cadastre indisponible")) }
        guard let pf = (cad["features"] as? [[String: Any]])?.first, let geom = pf["geometry"] as? [String: Any], let pts = parcel(fromGeoJSON: geom) else {
            return .failure(E(errorDescription: "aucune parcelle à cette adresse"))
        }
        let pr = pf["properties"] as? [String: Any] ?? [:]
        let area = (pr["contenance"] as? Double) ?? (pr["contenance"] as? Int).map(Double.init)
        return .success((Terrain(parcel: pts, ref: parcelRef(pr), area: area), label))
    }

    // MARK: 3D

    /// La parcelle en pente, trouée sous la maison, et le soubassement de la maison.
    static func nodes(_ plan: Plan, _ t: Terrain) -> [SCNNode] {
        let pts = t.points
        guard pts.count >= 3 else { return [] }
        let c = center(plan)
        func m(_ v: Double) -> CGFloat { CGFloat(v / 100) }
        let path = NSBezierPath()
        path.windingRule = .evenOdd
        for (k, p) in pts.enumerated() { let q = NSPoint(x: m(p.x), y: m(p.y)); if k == 0 { path.move(to: q) } else { path.line(to: q) } }
        path.close()
        var out: [SCNNode] = []
        if let b = outerBox(plan) {
            path.appendRect(NSRect(x: m(b.min.x), y: m(b.min.y), width: m(b.max.x - b.min.x), height: m(b.max.y - b.min.y)))
            let hs = [b.min, b.max, Pt(x: b.min.x, y: b.max.y), Pt(x: b.max.x, y: b.min.y)].map { t.height(at: $0, center: c) }
            let lo = min(0, hs.min() ?? 0) - 15
            let box = SCNBox(width: m(b.max.x - b.min.x), height: m(-lo), length: m(b.max.y - b.min.y), chamferRadius: 0)
            box.firstMaterial = Scene3D.material(NSColor(calibratedRed: 0.73, green: 0.71, blue: 0.68, alpha: 1), roughness: 0.95)
            let n = SCNNode(geometry: box)
            n.position = SCNVector3(m((b.min.x + b.max.x) / 2), m(lo) / 2 - 0.012, m((b.min.y + b.max.y) / 2))
            out.append(n)
        }
        let shape = SCNShape(path: path, extrusionDepth: 0.02)
        let grass = Materials.floor("pelouse")
        let mat = Scene3D.material(.white, roughness: 0.95)
        mat.diffuse.contents = Materials.texture(for: grass)
        mat.diffuse.wrapS = .repeat; mat.diffuse.wrapT = .repeat
        mat.diffuse.contentsTransform = SCNMatrix4MakeScale(1, 1, 1)
        shape.materials = [mat, mat, mat]
        let node = SCNNode(geometry: shape)
        node.name = "floor"
        // à plat (le chemin est dans le plan x-y, couché sur le sol), puis cisaillé pour suivre la pente : Y += a·X + b·Z + t
        let a = t.slopeDir * .pi / 180, s = t.slope / 100
        let dx = sin(a), dy = -cos(a)
        var shear = SCNMatrix4Identity
        shear.m12 = CGFloat(-s * dx); shear.m32 = CGFloat(-s * dy); shear.m42 = CGFloat(s * (dx * c.x + dy * c.y) / 100 - 0.008)
        node.transform = SCNMatrix4Mult(SCNMatrix4MakeRotation(.pi / 2, 1, 0, 0), shear)
        out.append(node)
        return out
    }

    /// Test anti-plantage : parcelle rectangle, pente, reculs, GeoJSON, 3D, fichier.
    static func selfTest(_ plan: Plan) -> (ok: Bool, text: String) {
        var p = plan
        var t = rect(p, w: 2000, d: 3000, left: 500, front: 600)
        t.slope = 8; t.slopeDir = 180
        p.terrain = t
        let sb = setbacks(p, t)
        guard sb.count == 4, let minD = sb.map(\.d).min(), abs(minD - 500) < 1 else { return (false, "reculs : \(sb.map(\.d))") }
        let geo: [String: Any] = ["type": "MultiPolygon", "coordinates": [[[[2.3499, 48.8499], [2.3502, 48.8499], [2.35025, 48.85015], [2.3499, 48.85012], [2.3499, 48.8499]]]]]
        guard let g = parcel(fromGeoJSON: geo), g.count == 4 else { return (false, "GeoJSON") }
        let ga = area(g.map { Pt(x: $0[0], y: $0[1]) }) / 10000
        guard ga > 300 && ga < 900 else { return (false, "surface GeoJSON \(ga)") }
        guard nodes(p, t).count == 2 else { return (false, "3D") }
        guard let d = try? JSONEncoder().encode(p), let back = try? JSONDecoder().decode(Plan.self, from: d), back.terrain == t else { return (false, "fichier") }
        let web = #"{"parcel":[[-100,-100],[100,-100],[100,100]],"x":5}"#
        guard let tw = try? JSONDecoder().decode(Terrain.self, from: Data(web.utf8)), tw.x == 5, tw.slope == 0 else { return (false, "terrain du site") }
        return (true, "parcelle \(Int(area(t.points) / 10000)) m², recul mini \(Int(minD)) cm, parcelle du cadastre \(Int(ga)) m², emprise \(String(format: "%.1f", footprint(p))) m²")
    }
}
