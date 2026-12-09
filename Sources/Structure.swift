// Structure — v1.23 : murs en couches, planchers (dalles), poteaux et poutres. Même logique que le site (web/js/structure.js).
import Cocoa

/// Une couche d'un mur : matière (clé de Structure.materials), nom affiché, épaisseur (cm).
struct WallLayer: Codable, Equatable {
    var kind: String
    var name: String
    var thickness: Double
}

enum Structure {
    /// Matières des couches : nom, couleur sur le plan.
    static let materials: [String: (name: String, hex: String)] = [
        "enduit": ("Enduit", "#E6DCC6"), "brique": ("Brique", "#C4704F"), "parpaing": ("Parpaing", "#A7A8A2"),
        "beton": ("Béton", "#9AA1A8"), "isolant": ("Isolant", "#F1D45E"), "placo": ("Plaque de plâtre", "#F3F1EC"),
        "bois": ("Ossature bois", "#C99A66"), "bardage": ("Bardage bois", "#A8774A"), "air": ("Lame d'air", "#FFFFFF"),
        "pierre": ("Pierre", "#BDB3A1"),
    ]

    struct Composition { let id: String; let name: String; let layers: [WallLayer] }

    private static func L(_ kind: String, _ t: Double) -> WallLayer { WallLayer(kind: kind, name: materials[kind]?.name ?? kind, thickness: t) }

    /// Compositions toutes faites, de l'extérieur (côté normale du mur) vers l'intérieur.
    static let compositions: [Composition] = [
        Composition(id: "brique-isolee", name: "Brique isolée (33 cm)", layers: [L("enduit", 1.5), L("brique", 20), L("isolant", 10), L("placo", 1.5)]),
        Composition(id: "parpaing-isole", name: "Parpaing isolé (33 cm)", layers: [L("enduit", 1.5), L("parpaing", 20), L("isolant", 10), L("placo", 1.5)]),
        Composition(id: "beton-isole", name: "Béton isolé (33,5 cm)", layers: [L("beton", 20), L("isolant", 12), L("placo", 1.5)]),
        Composition(id: "ossature-bois", name: "Ossature bois (22 cm)", layers: [L("bardage", 2), L("air", 2), L("bois", 16.5), L("placo", 1.5)]),
        Composition(id: "pierre", name: "Pierre ancienne (50 cm)", layers: [L("enduit", 2), L("pierre", 45), L("enduit", 3)]),
        Composition(id: "cloison-placo", name: "Cloison placo 72/48 (7 cm)", layers: [L("placo", 1.25), L("isolant", 4.5), L("placo", 1.25)]),
        Composition(id: "cloison-brique", name: "Cloison brique (7 cm)", layers: [L("enduit", 1), L("brique", 5), L("enduit", 1)]),
        Composition(id: "beton", name: "Voile béton (20 cm)", layers: [L("beton", 20)]),
    ]

    static func total(_ layers: [WallLayer]) -> Double { (layers.reduce(0) { $0 + $1.thickness } * 100).rounded() / 100 }

    static func color(_ l: WallLayer) -> NSColor { hexColor(materials[l.kind]?.hex ?? "#9AA1A8") }

    static func hexColor(_ hex: String) -> NSColor {
        var v: UInt64 = 0
        Scanner(string: String(hex.dropFirst())).scanHexInt64(&v)
        return NSColor(calibratedRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    /// Donne une composition à un mur (id inconnu = mur simple). L'épaisseur devient la somme des couches.
    static func setComposition(_ w: inout Wall, _ id: String?) {
        guard let c = compositions.first(where: { $0.id == id }) else { w.layers = nil; w.composition = nil; return }
        w.composition = c.id
        w.layers = c.layers
        w.thickness = total(c.layers)
    }

    /// Devine la matière d'une couche importée (IFC) d'après son nom.
    static func guessKind(_ name: String) -> String {
        let n = name.lowercased()
        let tests: [(String, [String])] = [
            ("isolant", ["isol", "laine", "polystyr", "pse", "pir", "ouate", "insul", "mineral wool"]),
            ("placo", ["plâtre", "platre", "placo", "gypse", "gypsum", "ba13", "plaster"]),
            ("brique", ["brique", "brick"]), ("parpaing", ["parpaing", "bloc", "block", "agglo"]),
            ("beton", ["béton", "beton", "concrete"]), ("bardage", ["bardage", "cladding", "siding"]),
            ("bois", ["bois", "wood", "timber", "ossature"]), ("air", ["air"]),
            ("enduit", ["enduit", "render", "crépi", "crepi", "mortier"]), ("pierre", ["pierre", "stone"]),
        ]
        for (k, words) in tests where words.contains(where: { n.contains($0) }) { return k }
        return "beton"
    }

    // MARK: planchers
    static let slabDefault = 20.0
    /// Épaisseur du plancher sous ce niveau (cm).
    static func slab(of p: Plan) -> Double { p.slab ?? slabDefault }

    // MARK: poteaux et poutres
    static func isStructure(_ f: Furniture) -> Bool { f.shape == .column || f.shape == .beam }

    /// Hauteur du bas d'un meuble (cm) : une poutre est posée sous le plafond.
    static func base(of f: Furniture, in plan: Plan?) -> Double {
        if let e = f.elevation { return e }
        if f.shape == .beam {
            let top = plan.map { $0.walls.isEmpty ? 250 : $0.walls.map(\.height).max()! } ?? 250
            return max(top - f.height, 0)
        }
        return 0
    }

    // MARK: test anti-plantage

    /// Murs en couches, plancher, poteau et poutre : calculs, 3D, façades et aller-retour IFC. nil = OK, sinon l'erreur.
    static func selfTest() -> (ok: Bool, text: String) {
        var p0 = Plan(name: "RDC", type: .maison)
        p0.addPolygon([Pt(x: 0, y: 0), Pt(x: 800, y: 0), Pt(x: 800, y: 600), Pt(x: 0, y: 600)], height: 250)
        p0.level = 0
        for k in p0.walls.indices { setComposition(&p0.walls[k], k % 2 == 0 ? "brique-isolee" : "ossature-bois") }
        guard p0.walls[0].thickness == 33, p0.walls[0].layers?.count == 4 else { return (false, "composition") }
        if let m = Catalog.model("poteau-beton") { p0.furniture.append(Furniture(from: m, at: Pt(x: 400, y: 300))) }
        if let m = Catalog.model("poutre-beton") { p0.furniture.append(Furniture(from: m, at: Pt(x: 400, y: 300))) }
        guard p0.furniture.count == 2, base(of: p0.furniture[1], in: p0) == 220 else { return (false, "poutre sous le plafond") }
        var proj = Project(plans: [p0])
        var p1 = Building.newLevel(from: p0, in: proj, up: true)
        p1.slab = 30
        proj.plans.append(p1)
        guard Building.elevation(of: p1, in: proj) == 280 else { return (false, "plancher de 30 cm : étage à \(Building.elevation(of: p1, in: proj))") }
        guard p1.walls.first?.layers?.isEmpty == false else { return (false, "couches non gardées à l'étage") }
        _ = Scene3D.build(p0, project: proj)
        guard let coupe = Elevation.shapes(proj, p0, view: "coupe"), coupe.shapes.contains(where: { $0.kind == "cut" }) else { return (false, "coupe") }
        let t = Ifc.text(proj, name: "Structure")
        guard t.contains("IFCCOLUMN("), t.contains("IFCBEAM("), t.contains("IFCSLAB("), t.contains("IFCMATERIALLAYERSETUSAGE(") else { return (false, "IFC incomplet") }
        let r = Ifc.importPlans(t)
        guard r.columns == 1, r.beams == 1 else { return (false, "relecture IFC : \(r.columns) poteau(x), \(r.beams) poutre(s)") }
        let rdc = r.plans.first { $0.level == 0 }, up = r.plans.first { $0.level == 1 }
        guard rdc?.walls.first?.layers?.count == 4 else { return (false, "relecture des couches") }
        guard up?.slab == 30 else { return (false, "relecture du plancher : \(up?.slab ?? -1)") }
        guard let d = try? JSONEncoder().encode(proj), let back = try? JSONDecoder().decode(Project.self, from: d),
              back.plans[1].slab == 30, back.plans[0].walls[0].layers == p0.walls[0].layers, back.plans[0].furniture[1].shape == .beam else { return (false, "fichier .volum") }
        return (true, "murs 33 cm en 4 couches, étage à 280 cm, poteau + poutre relus de l'IFC, \(coupe.shapes.count) formes en coupe")
    }
}
