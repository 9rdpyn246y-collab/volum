// Render — v1.25 : rendus de présentation depuis la 3D : image HD (4K), panorama 360° (avec les infos 360 lues par
// Facebook, Google Photos, Kuula…) et vidéo MP4 du tour du bâtiment. Même idée que le site (web/js/render.js).
import Cocoa
import SceneKit
import AVFoundation
import UniformTypeIdentifiers

enum Render {
    /// La scène du plan pour un rendu : tous les étages, l'heure choisie, le point de vue donné (ou celui par défaut).
    static func scene(_ plan: Plan, project: Project, walk: Bool, pov: SCNMatrix4?) -> (SCNScene, SCNNode)? {
        guard !plan.walls.isEmpty else { return nil }
        let scene = Scene3D.build(plan, walk: walk, hour: View3D.hour, building: true, project: project)
        guard let cam = scene.rootNode.childNode(withName: "camera", recursively: false) else { return nil }
        if let t = pov { cam.transform = t }
        realistic(scene, cam)
        return (scene, cam)
    }

    /// Réglages « rendu » : ombres plus fines, occlusion ambiante plus marquée, léger éclat des zones lumineuses.
    static func realistic(_ scene: SCNScene, _ cam: SCNNode) {
        scene.rootNode.enumerateChildNodes { n, _ in
            if let l = n.light, l.castsShadow { l.shadowMapSize = CGSize(width: 4096, height: 4096); l.shadowSampleCount = 16 }
        }
        cam.camera?.screenSpaceAmbientOcclusionIntensity = 1.0
        cam.camera?.bloomIntensity = 0.15
        cam.camera?.bloomThreshold = 0.9
    }

    static func renderer(_ scene: SCNScene, _ cam: SCNNode) -> SCNRenderer {
        let r = SCNRenderer(device: nil, options: nil)
        r.scene = scene
        r.pointOfView = cam
        return r
    }

    /// Vue d'ensemble : la caméra avait reculé pour une fenêtre étroite ; pour une image large on la rapproche (même angle).
    static func refit(_ cam: SCNNode, plan: Plan, from oldAspect: CGFloat, to aspect: CGFloat) {
        guard let b = plan.bounds else { return }
        func k(_ a: CGFloat) -> CGFloat { max(1, 1.25 / max(a, 0.01)) }
        let f = k(aspect) / k(oldAspect)
        guard abs(f - 1) > 0.01 else { return }
        let c = SCNVector3(CGFloat((b.min.x + b.max.x) / 200), CGFloat(plan.wallHeight / 300), CGFloat((b.min.y + b.max.y) / 200))
        let p = cam.position
        cam.position = SCNVector3(c.x + (p.x - c.x) * f, c.y + (p.y - c.y) * f, c.z + (p.z - c.z) * f)
    }

    // MARK: image HD

    static func imageHD(_ plan: Plan, project: Project, pov: SCNMatrix4?, walking: Bool, viewAspect: CGFloat, size: CGSize = CGSize(width: 3840, height: 2160)) -> NSImage? {
        guard let (scene, cam) = scene(plan, project: project, walk: walking, pov: pov) else { return nil }
        if !walking { refit(cam, plan: plan, from: viewAspect, to: size.width / size.height) }
        return renderer(scene, cam).snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
    }

    // MARK: panorama 360°

    /// Point de vue du panorama : l'œil du visiteur en visite, sinon le milieu du plan à 1,60 m.
    static func panoramaPoint(_ plan: Plan, eye: SCNVector3?) -> SCNVector3 {
        if let e = eye { return e }
        guard let b = plan.bounds else { return SCNVector3(0, 1.6, 0) }
        return SCNVector3(CGFloat((b.min.x + b.max.x) / 200), 1.6, CGFloat((b.min.y + b.max.y) / 200))
    }

    struct V3 { var x: Double; var y: Double; var z: Double
        static func dot(_ a: V3, _ b: V3) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
        static func cross(_ a: V3, _ b: V3) -> V3 { V3(x: a.y * b.z - a.z * b.y, y: a.z * b.x - a.x * b.z, z: a.x * b.y - a.y * b.x) }
    }

    /// Panorama équirectangulaire 2:1 (JPEG avec les métadonnées GPano). Six vues à 90° (un cube), puis la sphère dépliée.
    static func panorama(_ plan: Plan, project: Project, eye: SCNVector3?, width: Int = 4096) -> Data? {
        guard let (scene, cam) = scene(plan, project: project, walk: true, pov: nil) else { return nil }
        let pos = panoramaPoint(plan, eye: eye)
        cam.camera?.fieldOfView = 90
        cam.camera?.projectionDirection = .vertical
        cam.camera?.zNear = 0.02
        let r = renderer(scene, cam)
        let n = min(2048, max(256, width / 4))
        // les 6 faces : (vers l'avant, vers le haut)
        let faces: [(V3, V3)] = [
            (V3(x: 0, y: 0, z: -1), V3(x: 0, y: 1, z: 0)), (V3(x: 1, y: 0, z: 0), V3(x: 0, y: 1, z: 0)),
            (V3(x: 0, y: 0, z: 1), V3(x: 0, y: 1, z: 0)), (V3(x: -1, y: 0, z: 0), V3(x: 0, y: 1, z: 0)),
            (V3(x: 0, y: 1, z: 0), V3(x: 0, y: 0, z: 1)), (V3(x: 0, y: -1, z: 0), V3(x: 0, y: 0, z: -1)),
        ]
        var pix: [[UInt8]] = []
        for (f, u) in faces {
            cam.position = pos
            cam.look(at: SCNVector3(pos.x + CGFloat(f.x), pos.y + CGFloat(f.y), pos.z + CGFloat(f.z)), up: SCNVector3(CGFloat(u.x), CGFloat(u.y), CGFloat(u.z)), localFront: SCNVector3(0, 0, -1))
            let img = r.snapshot(atTime: 0, with: CGSize(width: n, height: n), antialiasingMode: .multisampling4X)
            guard let buf = rgba(img, n, n) else { return nil }
            pix.append(buf)
        }
        let w = width, h = width / 2
        var out = [UInt8](repeating: 255, count: w * h * 4)
        let rights = faces.map { V3.cross($0.0, $0.1) }
        for row in 0..<h {
            let lat = (0.5 - (Double(row) + 0.5) / Double(h)) * .pi
            let cl = cos(lat), sl = sin(lat)
            for col in 0..<w {
                let lon = ((Double(col) + 0.5) / Double(w) - 0.5) * 2 * .pi
                let d = V3(x: cl * sin(lon), y: sl, z: -cl * cos(lon))
                var best = 0, bd = -2.0
                for k in 0..<6 { let v = V3.dot(d, faces[k].0); if v > bd { bd = v; best = k } }
                let x = V3.dot(d, rights[best]) / bd, y = V3.dot(d, faces[best].1) / bd
                let px = min(n - 1, max(0, Int((x + 1) / 2 * Double(n)))), py = min(n - 1, max(0, Int((1 - y) / 2 * Double(n))))
                let s = (py * n + px) * 4, o = (row * w + col) * 4
                out[o] = pix[best][s]; out[o + 1] = pix[best][s + 1]; out[o + 2] = pix[best][s + 2]
            }
        }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: w * 4, bitsPerPixel: 32) else { return nil }
        guard let dst = rep.bitmapData else { return nil }
        out.withUnsafeBytes { src in if let a = src.baseAddress { memcpy(dst, a, w * h * 4) } }
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92]) else { return nil }
        return addPanoXMP(jpeg, w, h)
    }

    /// Pixels RGBA d'une image (n × n).
    static func rgba(_ img: NSImage, _ w: Int, _ h: Int) -> [UInt8]? {
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ok: Bool = buf.withUnsafeMutableBytes { p in
            guard let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? buf : nil
    }

    /// Ajoute le bloc XMP « GPano » qui dit aux visionneuses que la photo est un panorama 360°.
    static func addPanoXMP(_ jpeg: Data, _ w: Int, _ h: Int) -> Data {
        let xmp = "<?xpacket begin=\"\u{FEFF}\" id=\"W5M0MpCehiHzreSzNTczkc9d\"?><x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">"
            + "<rdf:Description rdf:about=\"\" xmlns:GPano=\"http://ns.google.com/photos/1.0/panorama/\" GPano:ProjectionType=\"equirectangular\" GPano:UsePanoramaViewer=\"True\" "
            + "GPano:FullPanoWidthPixels=\"\(w)\" GPano:FullPanoHeightPixels=\"\(h)\" GPano:CroppedAreaImageWidthPixels=\"\(w)\" GPano:CroppedAreaImageHeightPixels=\"\(h)\" "
            + "GPano:CroppedAreaLeftPixels=\"0\" GPano:CroppedAreaTopPixels=\"0\" GPano:InitialViewHeadingDegrees=\"180\"/></rdf:RDF></x:xmpmeta><?xpacket end=\"w\"?>"
        var payload = Data("http://ns.adobe.com/xap/1.0/".utf8); payload.append(0)
        payload.append(Data(xmp.utf8))
        let len = payload.count + 2
        var seg = Data([0xFF, 0xE1, UInt8((len >> 8) & 0xFF), UInt8(len & 0xFF)]); seg.append(payload)
        let b = [UInt8](jpeg)
        var at = 2
        if b.count > 6, b[2] == 0xFF, b[3] == 0xE0 { at = 4 + (Int(b[4]) << 8 | Int(b[5])) }
        var out = Data(b[0..<at]); out.append(seg); out.append(contentsOf: b[at...])
        return out
    }

    // MARK: vidéo

    /// Vidéo MP4 (H.264) : la caméra fait un tour complet du bâtiment. Rend une erreur ou nil.
    static func video(_ plan: Plan, project: Project, pov: SCNMatrix4?, viewAspect: CGFloat, to url: URL, seconds: Double = 10,
                      size: CGSize = CGSize(width: 1920, height: 1080), fps: Int = 30, progress: ((Double) -> Void)? = nil) -> String? {
        guard let (scene, cam) = scene(plan, project: project, walk: false, pov: pov) else { return "pas de murs" }
        refit(cam, plan: plan, from: viewAspect, to: size.width / size.height)
        return writeVideo(scene, cam, plan: plan, to: url, seconds: seconds, size: size, fps: fps, progress: progress)
    }

    /// Filme la scène déjà construite (peut tourner hors du fil principal).
    static func writeVideo(_ scene: SCNScene, _ cam: SCNNode, plan: Plan, to url: URL, seconds: Double, size: CGSize, fps: Int, progress: ((Double) -> Void)?) -> String? {
        guard let b = plan.bounds else { return "pas de murs" }
        let c = SCNVector3(CGFloat((b.min.x + b.max.x) / 200), CGFloat(plan.wallHeight / 300), CGFloat((b.min.y + b.max.y) / 200))
        let p0 = cam.position
        let radius = Double(hypot(p0.x - c.x, p0.z - c.z)), height = p0.y, a0 = atan2(Double(p0.z - c.z), Double(p0.x - c.x))
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return "écriture impossible" }
        let w = Int(size.width), h = Int(size.height)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
        ])
        guard writer.canAdd(input) else { return "vidéo refusée" }
        writer.add(input)
        guard writer.startWriting() else { return writer.error?.localizedDescription ?? "vidéo impossible" }
        writer.startSession(atSourceTime: .zero)
        let r = renderer(scene, cam)
        let frames = max(2, Int(seconds * Double(fps)))
        for k in 0..<frames {
            let a = a0 + Double(k) / Double(frames) * 2 * .pi
            cam.position = SCNVector3(c.x + CGFloat(cos(a) * radius), height, c.z + CGFloat(sin(a) * radius))
            cam.look(at: c)
            let img = r.snapshot(atTime: Double(k) / Double(fps), with: size, antialiasingMode: .multisampling4X)
            guard let pool = adaptor.pixelBufferPool, let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "image vide" }
            var pb: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
            guard let buf = pb else { return "mémoire" }
            CVPixelBufferLockBaseAddress(buf, [])
            if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: w, height: h, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buf),
                                   space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) {
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            CVPixelBufferUnlockBaseAddress(buf, [])
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
            adaptor.append(buf, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: CMTimeScale(fps)))
            progress?(Double(k + 1) / Double(frames))
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        return writer.status == .completed ? nil : (writer.error?.localizedDescription ?? "vidéo incomplète")
    }

    // MARK: menus

    static func save(_ title: String, name: String, type: UTType, message: String) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = name
        panel.message = message
        return panel.runModal() == .OK ? panel.url : nil
    }

    /// Test anti-plantage : petite image, petit panorama, vidéo d'une seconde.
    static func selfTest(_ plan: Plan, project: Project) -> String? {
        guard let img = imageHD(plan, project: project, pov: nil, walking: false, viewAspect: 1, size: CGSize(width: 640, height: 360)),
              img.size.width > 0 else { return "image HD" }
        guard let pano = panorama(plan, project: project, eye: nil, width: 512) else { return "panorama" }
        guard String(decoding: pano.prefix(600), as: UTF8.self).contains("GPano") else { return "panorama sans infos 360" }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("volum-test-tour.mp4")
        if let err = video(plan, project: project, pov: nil, viewAspect: 1, to: url, seconds: 1, size: CGSize(width: 320, height: 180), fps: 10) { return "vidéo : " + err }
        let bytes = (try? Data(contentsOf: url))?.count ?? 0
        guard bytes > 1000 else { return "vidéo vide" }
        print("SMOKE rendu : image \(Int(img.size.width)) px, panorama \(pano.count) octets, vidéo \(bytes) octets")
        return nil
    }
}
