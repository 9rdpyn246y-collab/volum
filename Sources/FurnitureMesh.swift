// FurnitureMesh — dessine chaque meuble en 3D avec des formes simples (boîtes, cylindres), à ses vraies dimensions.
import Cocoa
import SceneKit

enum FurnitureMesh {
    private static func m(_ cm: Double) -> CGFloat { CGFloat(cm / 100) }

    static func node(for f: Furniture, in plan: Plan? = nil) -> SCNNode {
        let node = SCNNode()
        node.position = SCNVector3(m(f.pos.x), m(Structure.base(of: f, in: plan)), m(f.pos.y))
        node.eulerAngles.y = CGFloat(-f.rotation * .pi / 180)

        let main = Scene3D.material(Materials.color(f.color).color, roughness: 0.7)
        let white = Scene3D.material(NSColor(white: 0.95, alpha: 1), roughness: 0.6)
        let dark = Scene3D.material(NSColor(white: 0.18, alpha: 1), roughness: 0.5)
        let metal = Scene3D.material(NSColor(white: 0.75, alpha: 1), roughness: 0.3)
        let fabric = Scene3D.material((Materials.color(f.color).color.blended(withFraction: 0.15, of: .white)) ?? .gray, roughness: 0.95)

        let W = f.width, D = f.depth, H = f.height
        /// Une boîte : centre en x et z (cm, repère du meuble), bas à y0, taille w × h × d.
        func box(_ x: Double, _ y0: Double, _ z: Double, _ w: Double, _ h: Double, _ d: Double, _ mat: SCNMaterial, round: Double = 0) {
            guard w > 0, h > 0, d > 0 else { return }
            let g = SCNBox(width: m(w), height: m(h), length: m(d), chamferRadius: m(round))
            g.firstMaterial = mat
            let n = SCNNode(geometry: g)
            n.position = SCNVector3(m(x), m(y0 + h / 2), m(z))
            node.addChildNode(n)
        }
        func legs(_ inset: Double, _ h: Double, _ size: Double, _ mat: SCNMaterial) {
            for sx in [-1.0, 1.0] { for sz in [-1.0, 1.0] {
                box(sx * (W / 2 - inset), 0, sz * (D / 2 - inset), size, h, size, mat)
            } }
        }

        // Objets perso : absents de la bibliothèque → mode dégradé (boîte grise) ; meubles « boîte » → boîte avec la photo.
        if Library.isCustom(f.model) {
            if Library.object(f.model) == nil {
                let g = SCNBox(width: m(W), height: m(H), length: m(D), chamferRadius: 0)
                let mat = Scene3D.material(NSColor(white: 0.6, alpha: 1), roughness: 0.9, transparency: 0.55)
                g.materials = [mat]
                let n = SCNNode(geometry: g); n.position = SCNVector3(0, m(H / 2), 0)
                node.addChildNode(n)
                return node
            }
            if [.cabinet, .shelf, .fridge, .nightstand].contains(f.shape), let img = Library.image(f.model) {
                let g = SCNBox(width: m(W), height: m(H), length: m(D), chamferRadius: m(0.5))
                let face = Scene3D.material(.white, roughness: 0.6)
                face.diffuse.contents = img
                g.materials = [face, main, main, main, main, main]   // devant (+z) = la photo
                let n = SCNNode(geometry: g); n.position = SCNVector3(0, m(H / 2), 0)
                node.addChildNode(n)
                return node
            }
        }

        switch f.shape {
        case .bed:
            let base = min(H * 0.6, 30.0)
            box(0, 5, 0, W, base, D, main, round: 1)
            legs(4, 5, 5, main)
            box(0, 5 + base, 3, W - 6, 18, D - 10, white, round: 4)                     // matelas
            box(0, 5 + base + 18, D * 0.15, W - 4, 3, D * 0.68, fabric, round: 1.5)     // couette
            box(0, 0, -D / 2 + 3, W, base + 75, 6, main, round: 1)                      // tête de lit
            let pw = W > 110 ? min(W * 0.42, 70) : min(W * 0.7, 60)
            for x in (W > 110 ? [-W / 4, W / 4] : [0.0]) {
                box(x, 5 + base + 18, -D / 2 + 22, pw, 12, 30, white, round: 5)          // oreillers
            }
        case .cabinet, .nightstand:
            box(0, 0, 0, W, H, D, main, round: 0.5)
            let doors = max(1, safeInt((W / 50).rounded()))
            for k in 0..<doors {
                let x = -W / 2 + W / Double(doors) * (Double(k) + 0.5)
                box(x, 0.5, D / 2, W / Double(doors) - 1, H - 1, 0.6, main)
                box(x + W / Double(doors) * 0.35 * (k % 2 == 0 ? 1 : -1), H * 0.5 - 6, D / 2 + 1, 1.5, 12, 2, metal)
            }
        case .fridge:
            box(0, 0, 0, W, H, D, main, round: 2)
            box(0, H * 0.62, D / 2 + 0.2, W - 2, 0.6, 0.6, dark)
            box(W / 2 - 6, H * 0.35, D / 2 + 1.5, 2, 40, 3, metal)
            box(W / 2 - 6, H * 0.72, D / 2 + 1.5, 2, 25, 3, metal)
        case .shelf:
            box(-W / 2 + 1, 0, 0, 2, H, D, main)
            box(W / 2 - 1, 0, 0, 2, H, D, main)
            box(0, 0, -D / 2 + 0.5, W, H, 1, main)
            let n = max(2, safeInt(H / 38))
            for k in 0...n { box(0, Double(k) * (H - 2) / Double(n), 0, W - 4, 2, D - 1, main) }
        case .table, .desk:
            box(0, H - 3, 0, W, 3, D, main, round: 0.5)
            legs(4, H - 3, f.shape == .desk ? 4 : 5, f.shape == .desk ? metal : main)
        case .chair:
            box(0, 44, 0, W, 4, D * 0.9, main, round: 1)
            legs(3, 44, 3, main)
            box(0, 48, -D / 2 + 3, W, H - 48, 3, main, round: 1)
        case .sofa, .armchair:
            box(0, 0, 0, W, 42, D, fabric, round: 4)
            box(0, 42, -D / 2 + 10, W, H - 42, 20, fabric, round: 6)                       // dossier
            box(-W / 2 + 7, 42, 0, 14, 20, D, fabric, round: 5)                              // accoudoirs
            box(W / 2 - 7, 42, 0, 14, 20, D, fabric, round: 5)
            let seats = f.shape == .sofa ? max(2, safeInt((W - 28) / 65)) : 1
            let sw = (W - 28) / Double(seats)
            for k in 0..<seats {
                box(-W / 2 + 14 + sw * (Double(k) + 0.5), 42, 8, sw - 2, 10, D - 28, fabric, round: 4)
            }
        case .rug:
            box(0, 0, 0, W, max(H, 1), D, fabric, round: 0)
        case .column, .beam:
            box(0, 0, 0, W, H, D, main)
        case .stairs:
            // marches de ~18 cm : la première en bas (côté +y du plan), la dernière arrive à la hauteur de l'étage
            let n = max(2, Int((H / 18).rounded()))
            let rise = H / Double(n), run = D / Double(n)
            for k in 0..<n {
                let z = D / 2 - run * (Double(k) + 0.5)
                box(0, rise * Double(k), z, W, rise, run + 0.5, main)
            }
            // limon (côtés) et main courante
            box(-W / 2 - 1.5, 0, 0, 3, 4, D, dark)
            for k in stride(from: 0, through: n - 1, by: max(1, n / 5)) {
                let z = D / 2 - run * (Double(k) + 0.5)
                box(W / 2 - 2, rise * Double(k + 1), z, 2, 90, 2, metal)
            }
        case .shower:
            box(0, 0, 0, W, 5, D, white, round: 1)
            let glass = Scene3D.material(NSColor(calibratedRed: 0.75, green: 0.88, blue: 1, alpha: 1), roughness: 0.05, transparency: 0.3)
            box(W / 2 - 0.5, 5, 0, 1, H - 5, D, glass)
            box(0, 5, D / 2 - 0.5, W, H - 5, 1, glass)
            box(-W / 2 + 4, H - 20, -D / 2 + 10, 12, 1.5, 12, metal)                         // pommeau
        case .bathtub:
            box(0, 0, 0, W, H, D, white, round: 4)
            let water = Scene3D.material(NSColor(calibratedRed: 0.55, green: 0.75, blue: 0.9, alpha: 1), roughness: 0.05)
            box(0, H - 12, 0, W - 12, 12.5, D - 12, water, round: 4)
        case .sink:
            box(0, 0, 0, W, H - 15, D, main, round: 0.5)
            box(0, H - 15, 0, W, 15, D, white, round: 3)
            box(0, H, -D / 2 + 6, 3, 18, 3, metal)
        case .toilet:
            box(0, 0, -D / 2 + 9, W, H, 18, white, round: 3)                                 // réservoir
            let bowl = SCNCylinder(radius: m(W / 2), height: m(40))
            bowl.firstMaterial = white
            let b = SCNNode(geometry: bowl)
            b.position = SCNVector3(0, m(20), m(D / 2 - W / 2))
            node.addChildNode(b)
        case .tree:
            let trunk = SCNCylinder(radius: m(min(W, D) * 0.06), height: m(H * 0.45))
            trunk.firstMaterial = Scene3D.material(NSColor(calibratedRed: 0.42, green: 0.30, blue: 0.2, alpha: 1))
            let t = SCNNode(geometry: trunk); t.position = SCNVector3(0, m(H * 0.225), 0); node.addChildNode(t)
            let leaves = SCNSphere(radius: m(min(W, D) / 2))
            leaves.firstMaterial = main
            let l = SCNNode(geometry: leaves); l.position = SCNVector3(0, m(H - min(W, D) / 2), 0); node.addChildNode(l)
        }
        return node
    }
}
