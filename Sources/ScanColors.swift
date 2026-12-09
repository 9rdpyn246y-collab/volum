// ScanColors — les vraies couleurs d'un scan « All Data » (3D Scanner App, mode RoomPlan), sans Claude et sans clé API.
// Le zip contient, pour chaque photo prise pendant le scan, la position de l'iPhone (frame_XXXXX.json) et une carte de
// profondeur (depth_XXXXX.png). On projette des points de chaque mur, du sol et de chaque meuble dans les photos où ils
// sont visibles (la profondeur écarte ce qui est caché), on relève les pixels, puis on corrige la lumière.
import Cocoa
import ImageIO

enum ScanColors {
    /// Nombre de photos analysées au plus (réparties sur tout le scan).
    static let maxFrames = 70
    /// Largeur à laquelle les photos sont lues (plus petit = plus rapide).
    static let readWidth = 480

    struct Frame {
        var rgb: [UInt8]       // RGB, readWidth × h
        var w: Int, h: Int
        var depth: [UInt16]?   // millimètres
        var dw: Int, dh: Int
        var inv: [Double]      // monde → caméra (4×4, ligne par ligne)
        var fx: Double, fy: Double, cx: Double, cy: Double   // à l'échelle de rgb
    }

    // MARK: lecture des fichiers

    static func image(_ url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    /// Photo réduite en RGB 8 bits (sRGB).
    static func rgb(_ img: CGImage, width: Int) -> (px: [UInt8], w: Int, h: Int)? {
        let w = width, h = max(1, Int((Double(img.height) * Double(width) / Double(img.width)).rounded()))
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        // le contexte a l'origine en bas : la ligne 0 du tampon est le haut de l'image (CGBitmapContext range de haut en bas)
        var out = [UInt8](repeating: 0, count: w * h * 3)
        for i in 0..<(w * h) { out[i * 3] = buf[i * 4]; out[i * 3 + 1] = buf[i * 4 + 1]; out[i * 3 + 2] = buf[i * 4 + 2] }
        return (out, w, h)
    }

    /// Carte de profondeur 16 bits (PNG en niveaux de gris, en millimètres).
    static func depth(_ img: CGImage) -> [UInt16]? {
        guard img.bitsPerComponent == 16, img.bitsPerPixel == 16, let data = img.dataProvider?.data as Data? else { return nil }
        let little = img.bitmapInfo.contains(.byteOrder16Little)
        var out = [UInt16](repeating: 0, count: img.width * img.height)
        data.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            for y in 0..<img.height {
                for x in 0..<img.width {
                    let o = y * img.bytesPerRow + x * 2
                    guard o + 1 < p.count else { continue }
                    let a = UInt16(p[o]), b = UInt16(p[o + 1])
                    out[y * img.width + x] = little ? (b << 8 | a) : (a << 8 | b)
                }
            }
        }
        return out
    }

    static func nums(_ v: Any?) -> [Double]? { (v as? [Any])?.map { ($0 as? NSNumber)?.doubleValue ?? 0 } }

    /// Lit une photo du scan et sa position. `jpg` = …/frame_00042.jpg (le .json et le depth_ sont à côté).
    static func frame(_ jpg: URL) -> Frame? {
        let base = jpg.deletingPathExtension()
        guard let jd = try? Data(contentsOf: base.appendingPathExtension("json")),
              let js = (try? JSONSerialization.jsonObject(with: jd)) as? [String: Any],
              let pose = nums(js["cameraPoseARFrame"]), pose.count == 16, let k = nums(js["intrinsics"]), k.count == 9,
              let img = image(jpg), let (px, w, h) = rgb(img, width: readWidth) else { return nil }
        let s = Double(w) / Double(img.width)
        // inverse d'une pose rigide (rotation R + translation t) : Rᵀ et −Rᵀt
        let R = [[pose[0], pose[1], pose[2]], [pose[4], pose[5], pose[6]], [pose[8], pose[9], pose[10]]]
        let t = [pose[3], pose[7], pose[11]]
        var inv = [Double](repeating: 0, count: 16)
        for r in 0..<3 {
            for c in 0..<3 { inv[r * 4 + c] = R[c][r] }
            let d: Double = R[0][r] * t[0] + R[1][r] * t[1] + R[2][r] * t[2]
            inv[r * 4 + 3] = -d
        }
        inv[15] = 1
        var f = Frame(rgb: px, w: w, h: h, depth: nil, dw: 0, dh: 0, inv: inv,
                      fx: k[0] * s, fy: k[4] * s, cx: k[2] * s, cy: k[5] * s)
        let name = base.lastPathComponent.replacingOccurrences(of: "frame_", with: "depth_")
        if let di = image(base.deletingLastPathComponent().appendingPathComponent(name + ".png")), let d = depth(di) {
            f.depth = d; f.dw = di.width; f.dh = di.height
        }
        return f
    }

    // MARK: points à regarder

    /// Matrice RoomPlan (16 nombres, colonne par colonne) appliquée au point local p.
    static func apply(_ m: [Double], _ p: SIMD3<Double>) -> SIMD3<Double> {
        let x: Double = m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12]
        let y: Double = m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13]
        let z: Double = m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14]
        return SIMD3<Double>(x, y, z)
    }

    /// Les points (en mètres, repère du scan) de chaque élément : clé = identifiant RoomPlan, « floor » pour le sol.
    static func targets(_ room: [String: Any]) -> [String: [SIMD3<Double>]] {
        var out: [String: [SIMD3<Double>]] = [:]
        let grid: [Double] = (0...6).map { Double($0) / 6 * 0.8 - 0.4 }
        for w in (room["walls"] as? [[String: Any]]) ?? [] {
            guard let id = w["identifier"] as? String, let m = nums(w["transform"]), m.count == 16, let d = nums(w["dimensions"]), d.count >= 2 else { continue }
            var pts: [SIMD3<Double>] = []
            for i in grid { for j in grid { pts.append(apply(m, SIMD3<Double>(i * d[0], j * d[1], 0))) } }
            out[id] = pts
        }
        let g4: [Double] = (0...3).map { Double($0) / 3 * 0.8 - 0.4 }
        for o in (room["objects"] as? [[String: Any]]) ?? [] {
            guard let id = o["identifier"] as? String, let m = nums(o["transform"]), m.count == 16, let d = nums(o["dimensions"]), d.count >= 3 else { continue }
            var pts: [SIMD3<Double>] = []
            for i in g4 { for j in g4 {
                pts.append(apply(m, SIMD3<Double>(i * d[0], 0.5 * d[1], j * d[2])))     // dessus
                pts.append(apply(m, SIMD3<Double>(i * d[0], j * d[1], 0.5 * d[2])))     // face avant
            } }
            out[id] = pts
        }
        var floor: [SIMD3<Double>] = []
        for f in (room["floors"] as? [[String: Any]]) ?? [] {
            guard let m = nums(f["transform"]), m.count == 16, let corners = f["polygonCorners"] as? [[Any]], !corners.isEmpty else { continue }
            let xs = corners.compactMap { ($0.first as? NSNumber)?.doubleValue }, ys = corners.compactMap { ($0.count > 1 ? $0[1] as? NSNumber : nil)?.doubleValue }
            guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { continue }
            for i in 0...8 { for j in 0...8 {
                let fx: Double = x0 + (x1 - x0) * Double(i) / 8
                let fy: Double = y0 + (y1 - y0) * Double(j) / 8
                floor.append(apply(m, SIMD3<Double>(fx, fy, 0)))
            } }
        }
        if !floor.isEmpty { out["floor"] = floor }
        return out
    }

    // MARK: relevé

    /// Relève les pixels de chaque élément dans les photos.
    static func samples(_ targets: [String: [SIMD3<Double>]], frames: [Frame]) -> [String: [SIMD3<Double>]] {
        var out: [String: [SIMD3<Double>]] = [:]
        for f in frames {
            let m = f.inv
            for (key, pts) in targets {
                for p in pts {
                    let x: Double = m[0] * p.x + m[1] * p.y + m[2] * p.z + m[3]
                    let y: Double = m[4] * p.x + m[5] * p.y + m[6] * p.z + m[7]
                    let zc: Double = m[8] * p.x + m[9] * p.y + m[10] * p.z + m[11]
                    let z: Double = -zc   // la caméra regarde vers −z
                    guard z > 0.2 else { continue }
                    let u: Double = f.fx * x / z + f.cx
                    let v: Double = f.cy - f.fy * y / z
                    guard u > 2, v > 2, u < Double(f.w - 2), v < Double(f.h - 2) else { continue }
                    if let d = f.depth, f.dw > 0 {
                        let du = min(f.dw - 1, Int(u * Double(f.dw) / Double(f.w))), dv = min(f.dh - 1, Int(v * Double(f.dh) / Double(f.h)))
                        let seen = Double(d[dv * f.dw + du]) / 1000
                        guard seen > 0, abs(seen - z) < 0.12 else { continue }   // caché par autre chose
                    }
                    let o = (Int(v) * f.w + Int(u)) * 3
                    out[key, default: []].append(SIMD3(Double(f.rgb[o]), Double(f.rgb[o + 1]), Double(f.rgb[o + 2])))
                }
            }
        }
        return out
    }

    static func lin(_ c: Double) -> Double { let x = c / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
    static func enc(_ c: Double) -> Int {
        let x = min(max(c, 0), 1)
        return Int(((x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055) * 255).rounded())
    }
    static func median(_ a: [Double]) -> Double { let s = a.sorted(); return s.isEmpty ? 0 : s[s.count / 2] }

    /// Couleur hexadécimale de chaque élément, avec correction de la lumière :
    /// balance des blancs (la lumière jaune des lampes est retirée en partie) et exposition (les photos sont sombres).
    static func colors(_ samples: [String: [SIMD3<Double>]], wallIDs: Set<String>) -> [String: String] {
        let good = samples.filter { $0.value.count >= 5 }
        var all: [SIMD3<Double>] = []
        for list in good.values { for s in list { all.append(SIMD3<Double>(lin(s.x), lin(s.y), lin(s.z))) } }
        guard !all.isEmpty else { return [:] }
        var sum = SIMD3<Double>(repeating: 0)
        for c in all { sum += c }
        let mean: SIMD3<Double> = sum / Double(all.count)
        let lum: Double = (mean.x + mean.y + mean.z) / 3
        func bal(_ c: Double) -> Double { min(1.25, max(0.8, pow(lum / max(c, 1e-4), 0.7))) }
        let wb = SIMD3(bal(mean.x), bal(mean.y), bal(mean.z))
        var wallLum: [Double] = []
        for (key, list) in good where wallIDs.contains(key) {
            for s in list {
                let c: SIMD3<Double> = SIMD3<Double>(lin(s.x), lin(s.y), lin(s.z)) * wb
                wallLum.append((c.x + c.y + c.z) / 3)
            }
        }
        wallLum.sort()
        let p90 = wallLum.isEmpty ? 0.5 : wallLum[min(wallLum.count - 1, wallLum.count * 9 / 10)]
        let gain = min(2.5, max(1, 0.78 / max(p90, 1e-3)))
        var out: [String: String] = [:]
        for (key, s) in good {
            let k: SIMD3<Double> = wb * gain
            var c: [SIMD3<Double>] = s.map { (q: SIMD3<Double>) -> SIMD3<Double> in SIMD3<Double>(lin(q.x), lin(q.y), lin(q.z)) * k }
            if wallIDs.contains(key) {
                // mur : on écarte les pixels les plus sombres (ombres, objets posés devant)
                let l: [Double] = c.map { (q: SIMD3<Double>) -> Double in (q.x + q.y + q.z) / 3 }.sorted()
                let cut = l[l.count / 2]
                c = c.filter { (q: SIMD3<Double>) -> Bool in (q.x + q.y + q.z) / 3 >= cut * 0.999 }
            }
            out[key] = String(format: "#%02X%02X%02X", enc(median(c.map(\.x))), enc(median(c.map(\.y))), enc(median(c.map(\.z))))
        }
        return out
    }

    /// n positions réparties sur count éléments.
    static func spread(_ n: Int, of count: Int) -> [Int] {
        var out: [Int] = []
        for k in 0..<n {
            let i: Int = (k * count + count / 2) / max(n, 1)
            out.append(min(count - 1, i))
        }
        return out
    }

    /// Couleurs à partir d'un dossier « All Data » déjà décompressé.
    static func colors(folder: URL, room: [String: Any]) -> [String: String] {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("frame_") && $0.pathExtension.lowercased() == "jpg" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !files.isEmpty else { return [:] }
        let n = min(maxFrames, files.count)
        let picked: [URL] = spread(n, of: files.count).map { files[$0] }
        let frames = picked.compactMap(frame)
        let t = targets(room)
        let wallIDs = Set(((room["walls"] as? [[String: Any]]) ?? []).compactMap { $0["identifier"] as? String })
        return colors(samples(t, frames: frames), wallIDs: wallIDs)
    }

    /// Couleurs à partir du zip : on n'en sort que les photos utiles, leur position et leur profondeur.
    static func colors(zip: URL, room: Data) -> [String: String] {
        guard let r = (try? JSONSerialization.jsonObject(with: room)) as? [String: Any],
              let list = ScanImport.unzip(["-Z1", zip.path]).flatMap({ String(data: $0, encoding: .utf8) }) else { return [:] }
        let entries = list.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("__MACOSX") }
        let jpgs = entries.filter { ($0 as NSString).lastPathComponent.hasPrefix("frame_") && $0.lowercased().hasSuffix(".jpg") }.sorted()
        guard !jpgs.isEmpty else { return [:] }
        let n = min(maxFrames, jpgs.count)
        let picked: [String] = spread(n, of: jpgs.count).map { jpgs[$0] }
        let have = Set(entries)
        var wanted: [String] = []
        for j in picked {
            let stem = String(j.dropLast(4))
            wanted.append(j)
            if have.contains(stem + ".json") { wanted.append(stem + ".json") }
            let d = (stem as NSString).deletingLastPathComponent + "/" + (stem as NSString).lastPathComponent.replacingOccurrences(of: "frame_", with: "depth_") + ".png"
            if have.contains(d) { wanted.append(d) }
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("VolumScan-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        _ = ScanImport.unzip(["-q", "-o", "-j", zip.path] + wanted + ["-d", tmp.path])
        return colors(folder: tmp, room: r)
    }

    // MARK: test anti-plantage

    /// Une pièce de synthèse : un mur rouge vu par une caméra, sol gris. On vérifie que le mur ressort rouge.
    static func selfTest() -> String? {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("VolumScanTest-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        // caméra à l'origine qui regarde vers −z ; mur à 2 m devant, 3 × 2,5 m ; image 640 × 480 : moitié haute rouge, basse grise
        let W = 640, H = 480
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        ctx.setFillColor(CGColor(srgbRed: 0.7, green: 0.1, blue: 0.1, alpha: 1)); ctx.fill(CGRect(x: 0, y: H / 3, width: W, height: H * 2 / 3))
        guard let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent("frame_00000.jpg") as CFURL,
                                                                                     "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, img, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        let js: [String: Any] = ["cameraPoseARFrame": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1],
                                 "intrinsics": [500, 0, 320, 0, 500, 240, 0, 0, 1]]
        try? JSONSerialization.data(withJSONObject: js).write(to: dir.appendingPathComponent("frame_00000.json"))
        // mur : centre (0, 0.3, −2), largeur 3, hauteur 1 (bien dans la partie rouge de l'image), face vers la caméra
        let room: [String: Any] = ["walls": [["identifier": "W", "dimensions": [3, 1, 0],
                                              "transform": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0.6, -2, 1]]]]
        let c = colors(folder: dir, room: room)
        guard let hex = c["W"], let col = Materials.hex(hex)?.usingColorSpace(.sRGB) else { return nil }
        guard col.redComponent > col.greenComponent * 1.8, col.redComponent > col.blueComponent * 1.8 else { return nil }
        return hex
    }
}
