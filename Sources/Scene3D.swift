// Scene3D — transforme un plan en scène 3D (SceneKit) : sol, murs percés de portes et fenêtres, prises, interrupteurs, lampes.
// Le plan est en cm (x à droite, y vers le bas) ; la scène est en mètres (x à droite, y en haut, z vers nous).
import Cocoa
import SceneKit

enum Scene3D {
    private static func m(_ cm: Double) -> CGFloat { CGFloat(cm / 100) }

    static func material(_ color: NSColor, roughness: CGFloat = 0.8, transparency: CGFloat = 1) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.diffuse.contents = color
        mat.roughness.contents = roughness
        mat.metalness.contents = 0
        mat.transparency = transparency
        if transparency < 1 { mat.isDoubleSided = true; mat.blendMode = .alpha }
        return mat
    }

    /// `walk` : visite à hauteur d'yeux (plafond posé, portes ouvertes). `hour` : heure du jour pour le soleil (6 h à 22 h).
    /// `building` : ajoute les autres niveaux du bâtiment (du projet `project`, sinon du projet ouvert).
    static func build(_ plan: Plan, walk: Bool = false, hour: Double = View3D.hour, building: Bool = true, project: Project? = nil) -> SCNScene {
        let scene = SCNScene()
        let sunInfo = View3D.sun(hour: hour)
        scene.background.contents = sunInfo.sky
        let root = scene.rootNode
        let outdoor = plan.type == .exterieur

        let doorMat = material(NSColor(calibratedRed: 0.55, green: 0.38, blue: 0.24, alpha: 1), roughness: 0.6)
        let garageMat = material(NSColor(calibratedRed: 0.89, green: 0.90, blue: 0.91, alpha: 1), roughness: 0.45)
        let grooveMat = material(NSColor(calibratedRed: 0.66, green: 0.68, blue: 0.71, alpha: 1), roughness: 0.5)
        let metalMat = material(NSColor(calibratedRed: 0.79, green: 0.80, blue: 0.82, alpha: 1), roughness: 0.25)
        let glassMat = material(NSColor(calibratedRed: 0.62, green: 0.80, blue: 1.0, alpha: 1), roughness: 0.05, transparency: 0.35)
        let frameMat = material(NSColor(white: 0.97, alpha: 1), roughness: 0.4)
        let plasticMat = material(NSColor(white: 0.98, alpha: 1), roughness: 0.3)

        // sol : chaque pièce fermée a son sol ; sinon un grand rectangle
        let b = plan.bounds ?? (Pt(x: 0, y: 0), Pt(x: 400, y: 400))
        let fm = Materials.floor(plan.floor)
        func floorMaterial(_ f: FloorMaterial, w: Double, d: Double) -> SCNMaterial {
            let mat = material(.white, roughness: f.pattern == .tiles ? 0.35 : 0.75)
            mat.diffuse.contents = Materials.texture(for: f)
            mat.diffuse.wrapS = .repeat
            mat.diffuse.wrapT = .repeat
            mat.diffuse.contentsTransform = SCNMatrix4MakeScale(CGFloat(w / f.tile), CGFloat(d / f.tile), 1)
            return mat
        }
        let rooms = Rooms.find(in: plan)
        // terrain (v1.26) : la parcelle en pente, trouée sous la maison, avec son soubassement
        let terrain = (plan.level ?? 0) == 0 ? Terrains.of(plan, in: project ?? Editor.shared.project) : nil
        if let t = terrain { for n in Terrains.nodes(plan, t) { root.addChildNode(n) } }
        if terrain == nil, outdoor || rooms.isEmpty {
            let margin = outdoor ? 300.0 : 0.0
            let fw = max(b.max.x - b.min.x, 100) + margin * 2, fd = max(b.max.y - b.min.y, 100) + margin * 2
            let ground = outdoor ? Materials.floor("pelouse") : fm
            let floor = SCNBox(width: m(fw), height: 0.02, length: m(fd), chamferRadius: 0)
            floor.firstMaterial = floorMaterial(ground, w: fw, d: fd)
            let floorNode = SCNNode(geometry: floor)
            floorNode.name = "floor"
            floorNode.position = SCNVector3(m((b.min.x + b.max.x) / 2), -0.012, m((b.min.y + b.max.y) / 2))
            root.addChildNode(floorNode)
        }
        for r in rooms where !(outdoor && fm.id == "pelouse") {
            let path = NSBezierPath()
            for (k, p) in r.axis.enumerated() {
                let q = NSPoint(x: m(p.x), y: m(p.y))
                if k == 0 { path.move(to: q) } else { path.line(to: q) }
            }
            path.close()
            let shape = SCNShape(path: path, extrusionDepth: 0.02)
            let xs = r.axis.map(\.x), ys = r.axis.map(\.y)
            let rf = Materials.floor(plan.roomFloor(r.axis))   // sol de cette pièce (v1.32)
            let mat = floorMaterial(rf, w: (xs.max()! - xs.min()!), d: (ys.max()! - ys.min()!))
            shape.materials = [mat, mat, mat]
            let n = SCNNode(geometry: shape)
            n.name = "floor"
            n.eulerAngles.x = .pi / 2
            n.position = SCNVector3(0, -0.01, 0)
            root.addChildNode(n)
        }

        // murs
        for w in plan.walls where w.length > 0.5 {
            let node = SCNNode()
            node.name = "wall:" + w.id.uuidString
            node.position = SCNVector3(m(w.a.x), 0, m(w.a.y))
            node.eulerAngles.y = CGFloat(-atan2(w.b.y - w.a.y, w.b.x - w.a.x))
            root.addChildNode(node)
            let L = w.length, H = w.height, T = w.thickness
            let wallMat = material(Materials.wall(w.color ?? plan.wallColor).color)
            // matière depuis une photo (v1.28) : la photo garde sa taille réelle sur chaque morceau de mur
            let wallPhotoID = Materials.photo(w.color ?? plan.wallColor).map { "photo:" + $0.id }
            let wallTile = Materials.photo(w.color ?? plan.wallColor)?.size ?? 100
            // chaque côté du mur peut avoir sa couleur (v1.32) : côté de la normale = −z (face « back » de la boîte)
            let sided = w.colorA != nil || w.colorB != nil
            func faceMat(_ id: String, _ fw: Double, _ fh: Double) -> SCNMaterial {
                if let ph = Materials.photo(id), let img = Materials.photoImage(id) {
                    let pm = material(.white, roughness: 0.85)
                    pm.diffuse.contents = img; pm.diffuse.wrapS = .repeat; pm.diffuse.wrapT = .repeat
                    pm.diffuse.contentsTransform = SCNMatrix4MakeScale(CGFloat(fw / ph.size), CGFloat(fh / ph.size), 1)
                    return pm
                }
                return material(Materials.wall(id).color)
            }

            func box(_ x0: Double, _ x1: Double, _ y0: Double, _ y1: Double, _ mat: SCNMaterial, depth: Double? = nil, z: Double = 0) {
                guard x1 - x0 > 0.1, y1 - y0 > 0.1 else { return }
                let g = SCNBox(width: m(x1 - x0), height: m(y1 - y0), length: m(depth ?? T), chamferRadius: 0)
                g.firstMaterial = mat
                if mat === wallMat, let pid = wallPhotoID, let img = Materials.photoImage(pid) {
                    let pm = material(.white, roughness: 0.85)
                    pm.diffuse.contents = img
                    pm.diffuse.wrapS = .repeat
                    pm.diffuse.wrapT = .repeat
                    pm.diffuse.contentsTransform = SCNMatrix4MakeScale(CGFloat((x1 - x0) / wallTile), CGFloat((y1 - y0) / wallTile), 1)
                    g.firstMaterial = pm
                }
                if mat === wallMat, sided, let base = g.firstMaterial {
                    let ma = faceMat(w.sideColor(1, plan: plan), x1 - x0, y1 - y0), mb = faceMat(w.sideColor(-1, plan: plan), x1 - x0, y1 - y0)
                    g.materials = [mb, base, ma, base, base, base]   // avant (+z), droite, arrière (−z), gauche, dessus, dessous
                }
                let n = SCNNode(geometry: g)
                n.position = SCNVector3(m((x0 + x1) / 2), m((y0 + y1) / 2), m(z))
                if mat === glassMat { n.castsShadow = false }   // le soleil passe par les vitres
                node.addChildNode(n)
            }

            // on découpe le mur autour des ouvertures (portes, fenêtres)
            let openings = plan.items.filter { $0.wallID == w.id && $0.kind.isOpening }
                .map { o -> (Double, Double, Item) in (max(o.t - o.width / 2, 0), min(o.t + o.width / 2, L), o) }
                .sorted { $0.0 < $1.0 }
            var x = -T / 2   // le mur déborde de la moitié de son épaisseur à chaque bout, pour fermer les angles
            for (s, e, o) in openings where e > x {
                box(x, s, 0, H, wallMat)
                let top = min(o.elevation + o.height, H)
                box(s, e, 0, max(o.elevation, 0), wallMat)   // allège sous la fenêtre
                box(s, e, top, H, wallMat)                   // linteau au-dessus
                if o.kind == .door && walk {
                    // en visite, les portes sont ouvertes : on passe d'une pièce à l'autre
                } else if o.kind == .door {
                    // vantaux, rail, poignées selon le type de porte (v1.50) ; la normale du plan correspond à −z
                    for q in Doors.parts(w, o, s, e, max(o.elevation, 0), top) {
                        let mt = q.mat == "garage" ? garageMat : q.mat == "groove" ? grooveMat : q.mat == "metal" ? metalMat : q.mat == "glass" ? glassMat : doorMat
                        box(q.t - q.dt / 2, q.t + q.dt / 2, q.y - q.dy / 2, q.y + q.dy / 2, mt, depth: q.dz, z: -q.off)
                    }
                } else {
                    // menuiserie, vitres et poignées selon le type de fenêtre (v1.59)
                    for q in Windows.parts(w, o, s, e, max(o.elevation, 0), top) {
                        let mt = q.mat == "glass" ? glassMat : q.mat == "metal" ? metalMat : frameMat
                        box(q.t - q.dt / 2, q.t + q.dt / 2, q.y - q.dy / 2, q.y + q.dy / 2, mt, depth: q.dz, z: -q.off)
                    }
                }
                x = e
            }
            box(x, L + T / 2, 0, H, wallMat)

            // prises et interrupteurs collés au mur
            for i in plan.items where i.wallID == w.id && !i.kind.isOpening {
                // prise ou interrupteur selon son type (v1.59, voir Fittings) : prise double, USB, étanche, variateur, détecteur…
                let sd: Double = i.side == -1 ? -1 : 1
                let plateMat = i.color.flatMap { Materials.hex($0) }.map { material($0, roughness: 0.3) } ?? plasticMat
                let keyMat = i.color.flatMap { Materials.hex($0) }.map { c -> SCNMaterial in
                    let l = c.usingColorSpace(.deviceRGB).map { ($0.redComponent + $0.greenComponent + $0.blueComponent) / 3 } ?? 0.5
                    return material(l > 0.8 ? c.blended(withFraction: 0.08, of: .black) ?? c : c.blended(withFraction: 0.12, of: .white) ?? c, roughness: 0.3)
                } ?? frameMat
                for q in Fittings.parts(i) {
                    let mt: SCNMaterial
                    switch q.mat {
                    case "plate": mt = plateMat
                    case "key": mt = keyMat
                    case "insert": mt = material(NSColor(white: 0.89, alpha: 1))
                    case "dark": mt = material(NSColor(calibratedRed: 0.17, green: 0.18, blue: 0.22, alpha: 1))
                    case "grey": mt = material(NSColor(calibratedRed: 0.73, green: 0.74, blue: 0.75, alpha: 1), roughness: 0.5)
                    case "metal": mt = metalMat
                    default: mt = material(NSColor(calibratedRed: 1, green: 0.7, blue: 0.28, alpha: 1)); mt.emission.contents = NSColor(calibratedRed: 1, green: 0.6, blue: 0.12, alpha: 1)
                    }
                    let z = -sd * (T / 2 + q.out)   // la normale « gauche » du plan correspond à −z dans le repère du mur
                    let g: SCNGeometry = q.cyl ? SCNCylinder(radius: m(q.w / 2), height: m(q.d)) : SCNBox(width: m(q.w), height: m(q.h), length: m(q.d), chamferRadius: 0)
                    g.firstMaterial = mt
                    let n = SCNNode(geometry: g)
                    n.name = "at:" + i.id.uuidString   // v1.57 : la plaque s'attrape directement (mode Éditer), même sur un mur transparent
                    if q.cyl { n.eulerAngles.x = .pi / 2 }
                    n.position = SCNVector3(m(i.t + q.u), m(i.elevation + q.v), m(z))
                    node.addChildNode(n)
                }
            }
        }

        // lampes (v1.59, voir Lights) : suspension, ampoule, plafonnier, spot, applique, réglette, ruban LED, hublot,
        // avec la teinte et la puissance de l'ampoule ; une vraie lumière pour chacune
        var spotShadows = 0
        for i in plan.items where i.kind == .lamp {
            let off = View3D.lampsOff.contains(i.id)   // lampe éteinte (v1.34)
            let tint = Lights.tint(i), tc = NSColor(calibratedRed: CGFloat(tint.r), green: CGFloat(tint.g), blue: CGFloat(tint.b), alpha: 1)
            let (parts, lights) = Lights.parts(plan, i)
            for q in parts {
                let geo: SCNGeometry
                switch q.s {
                case .box: geo = SCNBox(width: m(q.l), height: m(q.h), length: m(q.d), chamferRadius: 0)
                case .cyl, .disc: geo = SCNCylinder(radius: m(q.r), height: m(q.h))
                case .sphere: geo = SCNSphere(radius: m(q.r))
                case .dome: let sp = SCNSphere(radius: m(q.r)); sp.segmentCount = 32; geo = sp
                case .cone: geo = SCNCone(topRadius: 0.004, bottomRadius: m(q.r), height: m(q.h))
                }
                let mat: SCNMaterial
                switch q.mat {
                case .glow:
                    mat = material(off ? NSColor(white: 0.88, alpha: 1) : NSColor(calibratedRed: 1, green: 0.99, blue: 0.96, alpha: 1), roughness: 0.4)
                    mat.emission.contents = off ? NSColor.black : tc
                case .shade: mat = material(NSColor(calibratedRed: 0.95, green: 0.93, blue: 0.9, alpha: 1), roughness: 0.7); mat.isDoubleSided = true
                case .dark: mat = material(NSColor(calibratedRed: 0.17, green: 0.18, blue: 0.22, alpha: 1))
                case .metal: mat = material(NSColor(white: 0.76, alpha: 1), roughness: 0.35); mat.metalness.contents = 0.6
                case .white: mat = material(NSColor(white: 0.93, alpha: 1), roughness: 0.5)
                }
                geo.firstMaterial = mat
                let n = SCNNode(geometry: geo)
                n.name = "item:" + i.id.uuidString
                n.position = SCNVector3(m(q.x), m(q.z), m(q.y))
                switch q.s {
                case .box: n.eulerAngles.y = CGFloat(-q.ang)
                case .disc:
                    // l'axe du cylindre (y) tourné vers la normale du mur
                    let ax = simd_normalize(SIMD3<Float>(Float(q.axis.x), 0, Float(q.axis.y)))
                    n.simdOrientation = simd_quatf(from: SIMD3<Float>(0, 1, 0), to: ax)
                case .dome:
                    // demi-boule sous le plafond : on aplatit la boule et on garde sa moitié basse (le haut est dans le plafond)
                    n.scale = SCNVector3(1, CGFloat(q.h / max(q.r, 0.1)), 1)
                default: break
                }
                n.castsShadow = q.mat != .glow
                root.addChildNode(n)
            }
            for l in lights {
                let light = SCNLight()
                light.color = tc
                light.attenuationEndDistance = 6
                if l.spot {
                    light.type = .spot
                    light.intensity = off ? 0 : 450 * CGFloat(l.power)
                    light.spotInnerAngle = 30; light.spotOuterAngle = 75
                    light.attenuationStartDistance = 0.3
                    if spotShadows < 6 {
                        light.castsShadow = true; light.shadowMode = .deferred
                        light.shadowColor = NSColor(white: 0, alpha: 0.45); light.shadowSampleCount = 4
                        spotShadows += 1
                    }
                } else {
                    light.type = .omni
                    light.intensity = off ? 0 : 900 * CGFloat(l.power)
                    light.attenuationStartDistance = 0.5
                    light.attenuationEndDistance = 8
                }
                let ln = SCNNode()
                ln.name = "item:" + i.id.uuidString
                ln.light = light
                ln.position = SCNVector3(m(l.x), m(l.z), m(l.y))
                if l.spot { ln.eulerAngles.x = -.pi / 2 }
                root.addChildNode(ln)
            }
        }

        // meubles
        for f in plan.furniture {
            let fn = FurnitureMesh.node(for: f, in: plan)
            fn.name = "furn:" + f.id.uuidString
            root.addChildNode(fn)
        }

        // toit, puis les autres étages du bâtiment
        if let roof = Building.roofNode(plan), !walk { root.addChildNode(roof) }
        if building { Building.addOtherLevels(of: plan, project: project ?? Editor.shared.project, to: root, hour: hour) }

        // plafond (en visite) : une plaque par pièce, à la hauteur des murs
        if walk && !outdoor {
            for r in rooms {
                let path = NSBezierPath()
                for (k, p) in r.axis.enumerated() {
                    let q = NSPoint(x: m(p.x), y: m(p.y))
                    if k == 0 { path.move(to: q) } else { path.line(to: q) }
                }
                path.close()
                let shape = SCNShape(path: path, extrusionDepth: 0.02)
                let cm = material(NSColor(white: 0.97, alpha: 1), roughness: 0.9)
                cm.isDoubleSided = true
                shape.materials = [cm, cm, cm]
                let n = SCNNode(geometry: shape)
                n.name = "ceiling"
                n.eulerAngles.x = .pi / 2
                let h = Norms.walls(of: r, in: plan).map(\.height).max() ?? plan.wallHeight
                n.position = SCNVector3(0, m(h) + 0.01, 0)
                root.addChildNode(n)
            }
        }

        // lumière générale : le ciel (ambiante) et le soleil selon l'heure
        let amb = SCNNode(); amb.light = SCNLight(); amb.light?.type = .ambient
        amb.light?.intensity = sunInfo.ambient; amb.light?.color = sunInfo.ambientColor
        root.addChildNode(amb)
        if sunInfo.intensity > 0 {
            let sun = SCNNode(); sun.light = SCNLight(); sun.light?.type = .directional
            sun.light?.intensity = sunInfo.intensity; sun.light?.color = sunInfo.color
            sun.light?.castsShadow = true
            sun.light?.shadowMode = .deferred; sun.light?.shadowColor = NSColor(white: 0, alpha: 0.55)
            sun.light?.shadowSampleCount = 8; sun.light?.shadowRadius = 2
            sun.light?.shadowMapSize = CGSize(width: 2048, height: 2048)
            let ext = m(max(b.max.x - b.min.x, b.max.y - b.min.y, 300)) * 0.9
            sun.light?.orthographicScale = ext
            sun.light?.automaticallyAdjustsShadowProjection = true
            sun.eulerAngles = SCNVector3(-sunInfo.elevation, sunInfo.azimuth, 0)
            sun.position = SCNVector3(m((b.min.x + b.max.x) / 2), 0, m((b.min.y + b.max.y) / 2))
            root.addChildNode(sun)
        }
        // Lampes : la nuit elles éclairent plus fort ; le jour elles sont presque éteintes.
        // Leur total est plafonné : avec beaucoup de spots, tout devenait blanc et on ne voyait plus les couleurs.
        let lamps = root.childNodes.filter { $0.light?.type == .omni || $0.light?.type == .spot }
        let day = sunInfo.intensity > 0 && sunInfo.lampBoost <= 1
        let total = lamps.reduce(CGFloat(0)) { $0 + ($1.light?.intensity ?? 0) }
        let cap: CGFloat = day ? 500 : 1400
        let k = min(1, cap / max(total, 1)) * (day ? 0.6 : sunInfo.lampBoost)
        for n in lamps { n.light?.intensity *= k }

        // caméra : en hauteur, en biais, qui regarde le centre de la pièce
        let center = SCNVector3(m((b.min.x + b.max.x) / 2), m(plan.wallHeight / 3), m((b.min.y + b.max.y) / 2))
        let size = m(max(b.max.x - b.min.x, b.max.y - b.min.y, 200))
        let cam = SCNNode()
        cam.camera = SCNCamera()
        cam.camera?.fieldOfView = 50
        cam.camera?.zNear = 0.05
        cam.camera?.zFar = 500
        // HDR + exposition fixe : les zones très éclairées gardent leur couleur au lieu de devenir blanches
        cam.camera?.wantsHDR = true
        cam.camera?.wantsExposureAdaptation = false
        cam.camera?.exposureOffset = -0.3
        cam.camera?.bloomIntensity = 0
        // ombres de contact dans les coins (rendu plus réaliste)
        cam.camera?.screenSpaceAmbientOcclusionIntensity = walk ? 0.9 : 0.6
        cam.camera?.screenSpaceAmbientOcclusionRadius = 0.25
        cam.position = SCNVector3(center.x + size * 0.55, center.y + size * 1.1, center.z + size * 1.15)
        cam.look(at: center)
        cam.name = "camera"
        root.addChildNode(cam)
        return scene
    }
}
