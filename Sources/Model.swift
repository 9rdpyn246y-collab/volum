// Model — les données d'un projet Volum : des plans, chacun avec ses murs et ses éléments.
// Toutes les mesures sont en centimètres. x va vers la droite, y vers le bas (comme sur une feuille).
import Foundation

struct Pt: Codable, Equatable {
    var x: Double
    var y: Double
    static func + (a: Pt, b: Pt) -> Pt { Pt(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: Pt, b: Pt) -> Pt { Pt(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: Pt, k: Double) -> Pt { Pt(x: a.x * k, y: a.y * k) }
    var length: Double { (x * x + y * y).squareRoot() }
    func dist(_ o: Pt) -> Double { (self - o).length }
}

enum PlanType: String, Codable, CaseIterable {
    case piece, maison, exterieur
    var label: String {
        switch self {
        case .piece: return "Une pièce"
        case .maison: return "Maison complète"
        case .exterieur: return "Extérieur"
        }
    }
    /// Hauteur des murs proposée pour ce type de plan.
    var defaultHeight: Double { self == .exterieur ? 120 : 250 }
    var defaultThickness: Double {
        switch self {
        case .piece: return 10
        case .maison: return 20
        case .exterieur: return 15
        }
    }
}

enum ItemKind: String, Codable, CaseIterable {
    case door, window, outlet, lightSwitch, lamp
    var label: String {
        switch self {
        case .door: return "Porte"
        case .window: return "Fenêtre"
        case .outlet: return "Prise"
        case .lightSwitch: return "Interrupteur"
        case .lamp: return "Lampe"
        }
    }
    /// Vrai si l'élément se pose sur un mur (tout sauf la lampe, qui va au plafond).
    var onWall: Bool { self != .lamp }
    /// Vrai si l'élément perce le mur (porte, fenêtre).
    var isOpening: Bool { self == .door || self == .window }
}

struct Wall: Codable, Equatable {
    var id = UUID()
    var a: Pt
    var b: Pt
    var thickness: Double = 10
    var height: Double = 250
    /// Couleur propre à ce mur (nil = celle du plan).
    var color: String?
    var length: Double { a.dist(b) }
    var dir: Pt { let l = max(length, 0.0001); return (b - a) * (1 / l) }
    /// Normale (perpendiculaire) du mur, côté « gauche » quand on va de a vers b.
    var normal: Pt { Pt(x: dir.y, y: -dir.x) }
    func point(at t: Double) -> Pt { a + dir * t }
    /// Distance le long du mur (depuis a) du point le plus proche de p, et l'écart au mur.
    func project(_ p: Pt) -> (t: Double, dist: Double) {
        let d = p - a
        let t = min(max(d.x * dir.x + d.y * dir.y, 0), length)
        return (t, point(at: t).dist(p))
    }
}

struct Item: Codable, Equatable {
    var id = UUID()
    var kind: ItemKind
    var wallID: UUID?
    /// Position du centre le long du mur (cm depuis le début du mur).
    var t: Double = 0
    /// Position au plafond (lampes).
    var pos = Pt(x: 0, y: 0)
    var width: Double = 80
    var height: Double = 200
    /// Hauteur depuis le sol (allège d'une fenêtre, hauteur d'une prise…).
    var elevation: Double = 0
    /// Côté du mur où l'élément est posé (prise, interrupteur) : 1 ou -1.
    var side: Double = 1

    static func make(_ kind: ItemKind) -> Item {
        var i = Item(kind: kind)
        switch kind {
        case .door: i.width = 83; i.height = 204; i.elevation = 0
        case .window: i.width = 100; i.height = 115; i.elevation = 95
        case .outlet: i.width = 8; i.height = 8; i.elevation = 30
        case .lightSwitch: i.width = 8; i.height = 8; i.elevation = 110
        case .lamp: i.width = 30; i.height = 20; i.elevation = 230
        }
        return i
    }
}

struct Plan: Codable, Equatable {
    var id = UUID()
    var name: String
    var type: PlanType
    var walls: [Wall] = []
    var items: [Item] = []
    var furniture: [Furniture] = []
    /// Matière du sol (voir Materials.floors) et couleur des murs (voir Materials.walls).
    var floor: String = ""
    var wallColor: String = "blanc"
    /// Photos de la pièce (noms de fichiers dans le dossier Photos de Volum).
    var photos: [String] = []

    init(name: String, type: PlanType) {
        self.name = name
        self.type = type
        self.floor = type == .exterieur ? "pelouse" : "parquet-clair"
    }

    enum CodingKeys: String, CodingKey { case id, name, type, walls, items, furniture, floor, wallColor, photos }

    // Les anciens fichiers (v1.0) n'ont pas les nouveaux champs : on met des valeurs par défaut.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Plan"
        type = try c.decodeIfPresent(PlanType.self, forKey: .type) ?? .piece
        walls = try c.decodeIfPresent([Wall].self, forKey: .walls) ?? []
        items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
        furniture = try c.decodeIfPresent([Furniture].self, forKey: .furniture) ?? []
        floor = try c.decodeIfPresent(String.self, forKey: .floor) ?? (type == .exterieur ? "pelouse" : "parquet-clair")
        wallColor = try c.decodeIfPresent(String.self, forKey: .wallColor) ?? "blanc"
        photos = try c.decodeIfPresent([String].self, forKey: .photos) ?? []
    }

    func wall(_ id: UUID?) -> Wall? { walls.first { $0.id == id } }
    var wallHeight: Double { walls.map(\.height).max() ?? type.defaultHeight }

    /// Pose une pièce rectangulaire de largeur × longueur (cm), coin en haut à gauche en (0, 0).
    mutating func addRectangle(width w: Double, depth d: Double, origin o: Pt = Pt(x: 0, y: 0)) {
        let c = [o, o + Pt(x: w, y: 0), o + Pt(x: w, y: d), o + Pt(x: 0, y: d)]
        for k in 0..<4 {
            walls.append(Wall(a: c[k], b: c[(k + 1) % 4], thickness: type.defaultThickness, height: type.defaultHeight))
        }
    }

    /// Pose une pièce fermée à partir de ses coins (dans l'ordre).
    mutating func addPolygon(_ pts: [Pt], height: Double? = nil, thickness: Double? = nil) {
        guard pts.count >= 3 else { return }
        for k in pts.indices {
            walls.append(Wall(a: pts[k], b: pts[(k + 1) % pts.count], thickness: thickness ?? type.defaultThickness, height: height ?? type.defaultHeight))
        }
    }

    /// Coupe un mur en deux au point situé à t cm de son début (les éléments suivent la bonne moitié).
    mutating func split(wall id: UUID, at t: Double) -> Pt? {
        guard let k = walls.firstIndex(where: { $0.id == id }) else { return nil }
        let w = walls[k]
        guard t > 5, t < w.length - 5 else { return nil }
        let p = w.point(at: t)
        var first = w; first.b = p
        var second = w; second.id = UUID(); second.a = p
        walls[k] = first
        walls.insert(second, at: k + 1)
        for i in items.indices where items[i].wallID == id && items[i].t > t {
            items[i].wallID = second.id
            items[i].t -= t
        }
        return p
    }

    /// Les coins de l'ensemble (pour centrer la vue).
    var bounds: (min: Pt, max: Pt)? {
        var pts = walls.flatMap { [$0.a, $0.b] }
        pts += items.filter { !$0.kind.onWall }.map(\.pos)
        pts += furniture.flatMap { $0.corners }
        guard let f = pts.first else { return nil }
        var lo = f, hi = f
        for p in pts { lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y); hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y) }
        return (lo, hi)
    }
}

struct Project: Codable {
    var plans: [Plan] = []
}

/// Garde le projet sur le disque (~/Library/Application Support/Volum/projet.json).
enum Store {
    static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Volum", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("projet.json")
    }
    static func load() -> Project {
        guard let d = try? Data(contentsOf: url), let p = try? JSONDecoder().decode(Project.self, from: d) else { return Project() }
        return p
    }
    /// Dossier des photos de pièces.
    static var photosDir: URL {
        let d = url.deletingLastPathComponent().appendingPathComponent("Photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func save(_ p: Project) {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? e.encode(p) { try? d.write(to: url, options: .atomic) }
    }
}
