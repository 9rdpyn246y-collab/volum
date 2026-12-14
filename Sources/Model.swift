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
    /// Couleur d'un seul côté (v1.32) : côté de la normale (colorA) et l'autre côté (colorB). nil = la couleur du mur.
    var colorA: String?
    var colorB: String?
    func sideColor(_ side: Double, plan: Plan) -> String { (side > 0 ? colorA : colorB) ?? color ?? plan.wallColor }
    /// Cote de ce mur masquée sur le plan.
    var hideDim: Bool?
    /// Longueur estimée par l'IA (photos, vidéo) et pas encore vérifiée par l'utilisateur (v1.40) : cote en ambre « ≈ ».
    var estimated: Bool?
    /// Mur en couches (v1.23) : de l'extérieur (côté normale) vers l'intérieur, et la composition choisie.
    var layers: [WallLayer]?
    var composition: String?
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
    /// Variante : pour une lampe, son type (v1.57, voir Lights) : "spot", "plafonnier", "applique"… (nil = suspension) ;
    /// pour une porte, son type (v1.50, voir Doors) : "double", "coulissante", "galandage"… (nil = simple battant).
    var style: String?
    /// Porte (v1.50) : côté des gonds, ou côté où elle se range en coulissant (1 = début du mur, -1 = fin ; nil = 1).
    var hand: Double?
    /// Porte double battant (v1.50) : largeur du vantail principal en cm (nil = la moitié).
    var leaf: Double?
    var isSpot: Bool { kind == .lamp && style == "spot" }
    /// Lampe (v1.57, voir Lights) : culot, puissance LED (W), teinte (K) de l'ampoule (nil = ceux du type),
    /// et sens d'une réglette / d'un ruban LED en degrés (nil = 0).
    var socket: String?
    var watts: Double?
    var kelvin: Int?
    var angle: Double?
    /// Plan électrique : le circuit de l'élément (prises, lampes, interrupteurs).
    var circuit: UUID?
    /// Pour un interrupteur : les lampes qu'il commande.
    var controls: [UUID]?
    /// Finition d'une prise ou d'un interrupteur en 3D (v1.32) : « #RRGGBB » (nil = blanc).
    var color: String?
    /// Symbole électrique normalisé (v1.30, voir ElecSymbols) : "prise-double", "va-et-vient", "four"… nil = symbole de base.
    var symbol: String?
    /// Repère écrit à côté du symbole sur le schéma électrique (pièce…).
    var label: String?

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

/// Une version d'un plan (ex. « Avant travaux »), gardée à côté de la version affichée.
struct PlanVersion: Codable, Equatable {
    var id = UUID()
    var name: String
    /// Date de création (secondes depuis 1970, lisible aussi par le site web).
    var date: Double
    var walls: [Wall]
    var items: [Item]
    var furniture: [Furniture]
    var floor: String
    var wallColor: String
    var rooms: [RoomTag]

    init(name: String, date: Date, walls: [Wall], items: [Item], furniture: [Furniture], floor: String, wallColor: String, rooms: [RoomTag]) {
        self.name = name; self.date = date.timeIntervalSince1970; self.walls = walls; self.items = items
        self.furniture = furniture; self.floor = floor; self.wallColor = wallColor; self.rooms = rooms
    }
    enum CodingKeys: String, CodingKey { case id, name, date, walls, items, furniture, floor, wallColor, rooms }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Version"
        date = try c.decodeIfPresent(Double.self, forKey: .date) ?? 0
        walls = try c.decodeIfPresent([Wall].self, forKey: .walls) ?? []
        items = try c.decodeIfPresent([Item].self, forKey: .items) ?? []
        furniture = try c.decodeIfPresent([Furniture].self, forKey: .furniture) ?? []
        floor = try c.decodeIfPresent(String.self, forKey: .floor) ?? "parquet-clair"
        wallColor = try c.decodeIfPresent(String.self, forKey: .wallColor) ?? "blanc"
        rooms = try c.decodeIfPresent([RoomTag].self, forKey: .rooms) ?? []
    }
}

/// Un circuit du tableau électrique : éclairage (10 A), prises (16 ou 20 A) ou spécialisé (four, lave-linge… 20 à 32 A).
struct Circuit: Codable, Equatable {
    var id = UUID()
    var name: String
    /// "eclairage", "prises" ou "specialise".
    var kind: String
    var amps: Int
    /// Couleur sur le plan (#RRGGBB).
    var color: String
    /// Schéma électrique (v1.30) : l'interrupteur différentiel du circuit (id dans Plan.panel.rcds), la section du câble (mm²)
    /// et les points ajoutés dans le schéma sans être posés sur le plan.
    var rcd: String?
    var section: Double?
    var extras: [CircuitExtra]?
    /// La pièce du circuit : un folio par pièce dans le schéma électrique (v1.31).
    var folio: String?
    /// Pose du câble (v1.33) : "encastre", "tube" ou "apparent" ; nil = celle du tableau.
    var mode: String?
}
extension Circuit {
    enum CodingKeys: String, CodingKey { case id, name, kind, amps, color, rcd, section, extras, folio }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Circuit"
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "prises"
        amps = (try? c.decodeIfPresent(Int.self, forKey: .amps)) ?? Int((try? c.decodeIfPresent(Double.self, forKey: .amps)) ?? 16)
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#E0A100"
        rcd = try? c.decodeIfPresent(String.self, forKey: .rcd)
        section = try? c.decodeIfPresent(Double.self, forKey: .section)
        extras = try? c.decodeIfPresent([CircuitExtra].self, forKey: .extras)
        folio = try? c.decodeIfPresent(String.self, forKey: .folio)
    }
}
/// Un point ajouté dans le schéma électrique (prise, lampe, appareil), × count.
struct CircuitExtra: Codable, Equatable {
    var id: String
    var symbol: String
    var label: String?
    var count: Int?
    /// Pour une commande ajoutée dans le schéma : les lampes qu'elle allume (ids).
    var controls: [String]?
}
/// Le tableau électrique et son arrivée (v1.30). Les valeurs absentes prennent celles d'une maison courante (voir schema.js).
struct ElecPanel: Codable, Equatable {
    var supply: String?
    var power: String?
    var meter: String?
    var mainAmps: Double?
    var mainSens: Double?
    var headCable: String?
    var surge: Bool?
    var earthCable: String?
    var earthOhm: Double?
    var rcds: [RCD]?
    /// "auto" (à la suite, un seul folio si tout tient) ou "piece" (un folio par pièce).
    var folios: String?
    /// v1.33 (voir elecpro.js) : pose des câbles par défaut, place du tableau sur le plan, modules par rangée,
    /// prix du devis modifiés (clé de ligne → prix HT), taux horaire, TVA (%).
    var mode: String?
    var pos: Pt?
    var rowSize: Double?
    var prices: [String: Double]?
    var rate: Double?
    var vat: Double?
    struct RCD: Codable, Equatable {
        var id: String
        var name: String?
        var amps: Double?
        var type: String?
        var sens: Double?
    }
}

/// Le sol d'une pièce (v1.32), posé à un endroit du plan (la pièce fermée qui contient `pos`).
struct FloorTag: Codable, Equatable {
    var pos: Pt
    var floor: String
}
extension Plan {
    /// Le sol de la pièce de contour `poly` : celui posé dedans, sinon le sol du plan.
    func roomFloor(_ poly: [Pt]) -> String {
        (floors ?? []).last { Norms.pointIn($0.pos, poly) }?.floor ?? floor
    }
    /// Change le sol de la pièce qui contient p (ou de tout le plan si p n'est dans aucune pièce). Vrai si une pièce.
    @discardableResult
    mutating func setRoomFloor(at p: Pt, _ id: String) -> Bool {
        guard let r = Rooms.find(in: self).first(where: { Norms.pointIn(p, $0.axis) }) else { floor = id; return false }
        var list = (floors ?? []).filter { !Norms.pointIn($0.pos, r.axis) }
        list.append(FloorTag(pos: Pt(x: p.x.rounded(), y: p.y.rounded()), floor: id))
        floors = list
        return true
    }
}

/// Le type d'une pièce, posé à un endroit du plan (la pièce fermée qui contient `pos`).
struct RoomTag: Codable, Equatable {
    var pos: Pt
    var usage: String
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
    /// Type de chaque pièce (chambre, séjour…), repéré par un point dans la pièce. Sert aux normes NF C 15-100.
    var rooms: [RoomTag] = []
    /// Nom de la version affichée (ex. « Avant travaux ») et les autres versions du même plan, gardées à côté.
    var versionName: String?
    var versions: [PlanVersion] = []
    /// Plan électrique : les circuits du tableau (v1.17).
    var circuits: [Circuit] = []
    /// Bâtiment (v1.18) : niveau du plan (0 = rez-de-chaussée, 1 = 1er étage, -1 = sous-sol). nil = plan seul.
    var level: Int?
    /// Toit posé sur ce plan : "plat", "deux-pans" ou "quatre-pans" (nil = pas de toit). Pente en degrés.
    var roof: String?
    var roofPitch: Double?
    /// Fond de plan DXF importé (traits gris à décalquer) : [x1, y1, x2, y2] en cm.
    var underlay: [[Double]]?
    /// Épaisseur du plancher sous ce niveau (cm, v1.23). nil = 20 cm.
    var slab: Double?
    /// Terrain (v1.26) : la parcelle, son implantation et la pente. Réglé sur le rez-de-chaussée.
    var terrain: Terrain?
    /// Lignes de construction (v1.27) : droites infinies passant par deux points, [x1, y1, x2, y2] en cm. Jamais imprimées.
    var guides: [[Double]]?
    /// Schéma électrique (v1.30) : arrivée, disjoncteur de branchement, terre, interrupteurs différentiels.
    var panel: ElecPanel?
    /// Sol pièce par pièce (v1.32) : un point dans la pièce et son sol (sinon `floor`).
    var floors: [FloorTag]?

    init(name: String, type: PlanType) {
        self.name = name
        self.type = type
        self.floor = type == .exterieur ? "pelouse" : "parquet-clair"
    }

    enum CodingKeys: String, CodingKey { case id, name, type, walls, items, furniture, floor, wallColor, photos, rooms, versionName, versions, circuits, level, roof, roofPitch, underlay, slab, terrain, guides, panel, floors }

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
        rooms = try c.decodeIfPresent([RoomTag].self, forKey: .rooms) ?? []
        versionName = try c.decodeIfPresent(String.self, forKey: .versionName)
        versions = try c.decodeIfPresent([PlanVersion].self, forKey: .versions) ?? []
        circuits = try c.decodeIfPresent([Circuit].self, forKey: .circuits) ?? []
        level = try c.decodeIfPresent(Int.self, forKey: .level)
        roof = try c.decodeIfPresent(String.self, forKey: .roof)
        roofPitch = try c.decodeIfPresent(Double.self, forKey: .roofPitch)
        underlay = try c.decodeIfPresent([[Double]].self, forKey: .underlay)
        slab = try c.decodeIfPresent(Double.self, forKey: .slab)
        terrain = try? c.decodeIfPresent(Terrain.self, forKey: .terrain)
        guides = (try? c.decodeIfPresent([[Double]].self, forKey: .guides))?.filter { $0.count == 4 }
        panel = try? c.decodeIfPresent(ElecPanel.self, forKey: .panel)
        floors = try? c.decodeIfPresent([FloorTag].self, forKey: .floors)
    }

    // MARK: versions (avant / après travaux…)

    /// Ce qui change d'une version à l'autre : murs, éléments, meubles, matières.
    var snapshot: PlanVersion {
        PlanVersion(name: versionName ?? "Version 1", date: Date(), walls: walls, items: items, furniture: furniture, floor: floor, wallColor: wallColor, rooms: rooms)
    }
    mutating func load(_ v: PlanVersion) {
        versionName = v.name; walls = v.walls; items = v.items; furniture = v.furniture
        floor = v.floor; wallColor = v.wallColor; rooms = v.rooms
    }
    /// Toutes les versions, dans l'ordre (la version affichée à sa place).
    var allVersionNames: [String] { ([versionName ?? "Version 1"] + versions.map(\.name)) }
    /// Copie la version affichée en une nouvelle version, et passe dessus. La version d'avant reste gardée.
    mutating func newVersion(named name: String, keepingCurrentAs current: String? = nil) {
        if let c = current { versionName = c }
        var old = snapshot
        old.id = UUID()
        versions.insert(old, at: 0)
        versionName = name
    }
    /// Passe sur une autre version (la version affichée est gardée).
    mutating func switchVersion(to id: UUID) {
        guard let k = versions.firstIndex(where: { $0.id == id }) else { return }
        let target = versions[k]
        var cur = snapshot; cur.id = UUID()
        versions[k] = cur
        load(target)
    }
    /// Supprime la version affichée et passe sur la suivante.
    mutating func deleteCurrentVersion() {
        guard !versions.isEmpty else { return }
        load(versions.removeFirst())
    }
    /// Le plan tel qu'il est dans une autre version (pour comparer).
    func planFor(version id: UUID) -> Plan? {
        guard let v = versions.first(where: { $0.id == id }) else { return nil }
        var p = self; p.load(v); p.versions = []
        return p
    }

    // MARK: redresser

    /// Met à l'équerre les murs presque droits (à `tolerance` degrés près) : les angles deviennent de vrais 90°.
    /// Les coins partagés restent accrochés. Rend le nombre de murs redressés.
    @discardableResult
    mutating func straighten(tolerance: Double = 7) -> Int {
        guard let longest = walls.max(by: { $0.length < $1.length }), longest.length > 1 else { return 0 }
        // orientation de référence : celle du plus long mur, ramenée entre -45° et 45°
        var ref = atan2(longest.b.y - longest.a.y, longest.b.x - longest.a.x)
        while ref > .pi / 4 { ref -= .pi / 2 }
        while ref < -.pi / 4 { ref += .pi / 2 }
        if abs(ref) < tolerance * .pi / 180 { ref = 0 }   // presque aligné sur l'écran : on aligne sur l'écran
        let c = cos(-ref), s = sin(-ref)
        func rot(_ p: Pt, _ c: Double, _ s: Double) -> Pt { Pt(x: p.x * c - p.y * s, y: p.x * s + p.y * c) }
        // sommets fusionnés
        var verts: [Pt] = []
        func vid(_ p: Pt) -> Int {
            if let i = verts.firstIndex(where: { $0.dist(p) < 1 }) { return i }
            verts.append(p); return verts.count - 1
        }
        let ends = walls.map { (vid($0.a), vid($0.b)) }
        var local = verts.map { rot($0, c, s) }
        // groupes de sommets qui doivent partager le même y (murs horizontaux) ou le même x (murs verticaux)
        var px = Array(0..<local.count), py = Array(0..<local.count)
        func find(_ p: inout [Int], _ i: Int) -> Int { var i = i; while p[i] != i { p[i] = p[p[i]]; i = p[i] }; return i }
        let tol = tan(tolerance * .pi / 180)
        var fixed = 0
        for (a, b) in ends where a != b {
            let d = local[b] - local[a]
            if abs(d.y) <= tol * abs(d.x) && abs(d.y) > 0.01 || abs(d.y) <= 0.01 && abs(d.x) > 0.01 {
                let ra = find(&py, a), rb = find(&py, b); if ra != rb { py[ra] = rb }; if abs(d.y) > 0.01 { fixed += 1 }
            } else if abs(d.x) <= tol * abs(d.y) {
                let ra = find(&px, a), rb = find(&px, b); if ra != rb { px[ra] = rb }; if abs(d.x) > 0.01 { fixed += 1 }
            }
        }
        var sumX: [Int: (Double, Int)] = [:], sumY: [Int: (Double, Int)] = [:]
        for i in local.indices {
            let gx = find(&px, i), gy = find(&py, i)
            sumX[gx, default: (0, 0)].0 += local[i].x; sumX[gx, default: (0, 0)].1 += 1
            sumY[gy, default: (0, 0)].0 += local[i].y; sumY[gy, default: (0, 0)].1 += 1
        }
        for i in local.indices {
            let gx = find(&px, i), gy = find(&py, i)
            local[i] = Pt(x: sumX[gx]!.0 / Double(sumX[gx]!.1), y: sumY[gy]!.0 / Double(sumY[gy]!.1))
        }
        let back = local.map { rot($0, cos(ref), sin(ref)) }
        for (k, (a, b)) in ends.enumerated() {
            walls[k].a = back[a]; walls[k].b = back[b]
            // les éléments restent sur le mur
            let L = walls[k].length
            for i in items.indices where items[i].wallID == walls[k].id {
                let half = items[i].kind.isOpening ? items[i].width / 2 : 0
                items[i].t = min(max(items[i].t, half), max(L - half, half))
            }
        }
        return fixed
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
    /// Journal : qui a changé quoi, et quand (Utilisateur / Volum / Assistant IA). Gardé dans le fichier .volum.
    var journal: [JournalEntry]?
    /// Cartouche et page de garde des PDF : client, adresse, auteur, indice… (même champ sur le site).
    var info: ProjectInfo?
    /// Matières depuis une photo (v1.28) : utilisées par les sols et les murs avec l'id « photo:<id> ».
    var textures: [PhotoTexture]?
}

/// Une matière depuis une photo : carré JPEG (base64) qui couvre `size` cm, et sa couleur moyenne. Même format sur le site.
struct PhotoTexture: Codable, Equatable {
    var id: String
    var name: String
    var size: Double
    var hex: String
    var data: String
    init(id: String = UUID().uuidString, name: String, size: Double, hex: String, data: String) {
        self.id = id; self.name = name; self.size = size; self.hex = hex; self.data = data
    }
    enum CodingKeys: String, CodingKey { case id, name, size, hex, data }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Photo"
        size = max((try? c.decodeIfPresent(Double.self, forKey: .size)) ?? 100, 5)
        hex = (try? c.decodeIfPresent(String.self, forKey: .hex)) ?? "#B0B0B0"
        data = (try? c.decodeIfPresent(String.self, forKey: .data)) ?? ""
    }
}

struct ProjectInfo: Codable, Equatable {
    var titre: String?
    var client: String?
    var adresse: String?
    var auteur: String?
    var indice: String?
    var modification: String?
}

/// Une ligne du journal des modifications. `date` en ISO 8601 (même format sur le site).
struct JournalEntry: Codable, Equatable {
    var date: String
    var author: String
    var plan: String
    var changes: [String]
}

/// Garde le projet sur le disque (~/Library/Application Support/Volum/projet.json).
/// Où sont gardés les projets : un dossier par projet dans ~/Documents/Volum/<nom>/,
/// avec projet.json (les plans) et Photos/ (les photos des pièces).
enum Store {
    static let fm = FileManager.default

    /// ~/Library/Application Support/Volum (réglages, clé API, ancien emplacement des plans).
    static var supportDir: URL {
        let d = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Volum", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// Le dossier par défaut de tous les projets : ~/Documents/Volum.
    static var defaultProjectsRoot: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Volum", isDirectory: true)
    }

    /// Le dossier de tous les projets (choisi au premier lancement, sinon ~/Documents/Volum).
    static var projectsRoot: URL {
        var d = defaultProjectsRoot
        if let p = UserDefaults.standard.string(forKey: "VolumDossierProjets"), !p.isEmpty { d = URL(fileURLWithPath: p, isDirectory: true) }
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// Change le dossier des projets : les projets déjà faits y sont copiés (les originaux restent en place).
    /// Rend le nombre de projets copiés.
    @discardableResult
    static func moveProjectsRoot(to newRoot: URL) -> Int {
        let old = projectsRoot
        guard newRoot.standardizedFileURL != old.standardizedFileURL else { return 0 }
        try? fm.createDirectory(at: newRoot, withIntermediateDirectories: true)
        var n = 0
        let openName = _current?.lastPathComponent ?? UserDefaults.standard.string(forKey: "VolumProjetOuvert").map { ($0 as NSString).lastPathComponent }
        for p in listProjects() {
            let dest = newRoot.appendingPathComponent(p.lastPathComponent, isDirectory: true)
            if !fm.fileExists(atPath: dest.path), (try? fm.copyItem(at: p, to: dest)) != nil { n += 1 }
        }
        UserDefaults.standard.set(newRoot.path, forKey: "VolumDossierProjets")
        if let name = openName, fm.fileExists(atPath: newRoot.appendingPathComponent(name).appendingPathComponent("projet.json").path) {
            currentDir = newRoot.appendingPathComponent(name, isDirectory: true)
        } else {
            _current = nil
            UserDefaults.standard.removeObject(forKey: "VolumProjetOuvert")
        }
        return n
    }

    private static var _current: URL?
    /// Le dossier du projet ouvert.
    static var currentDir: URL {
        get {
            if let c = _current { return c }
            migrateIfNeeded()
            if let path = UserDefaults.standard.string(forKey: "VolumProjetOuvert"), fm.fileExists(atPath: path) {
                _current = URL(fileURLWithPath: path, isDirectory: true)
            } else if let first = listProjects().first {
                _current = first
            } else {
                _current = createProject(named: "Mon projet")
            }
            return _current!
        }
        set {
            _current = newValue
            UserDefaults.standard.set(newValue.path, forKey: "VolumProjetOuvert")
        }
    }

    static var projectName: String { currentDir.lastPathComponent }
    static var url: URL { currentDir.appendingPathComponent("projet.json") }

    /// Dossier des photos de pièces du projet ouvert.
    static var photosDir: URL {
        let d = currentDir.appendingPathComponent("Photos", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func listProjects() -> [URL] {
        let items = (try? fm.contentsOfDirectory(at: projectsRoot, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        return items.filter { fm.fileExists(atPath: $0.appendingPathComponent("projet.json").path) }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func cleanName(_ name: String) -> String {
        let n = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "Projet" : n
    }

    /// Crée un dossier de projet vide (nom rendu unique) et le rend.
    @discardableResult
    static func createProject(named name: String) -> URL {
        let base = cleanName(name)
        var dir = projectsRoot.appendingPathComponent(base, isDirectory: true)
        var k = 2
        while fm.fileExists(atPath: dir.path) { dir = projectsRoot.appendingPathComponent("\(base) \(k)", isDirectory: true); k += 1 }
        try? fm.createDirectory(at: dir.appendingPathComponent("Photos"), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(Project()).write(to: dir.appendingPathComponent("projet.json"))
        return dir
    }

    /// Les plans de la v1.4 et avant étaient dans Application Support : on les déplace dans « Mon projet ».
    private static func migrateIfNeeded() {
        let old = supportDir.appendingPathComponent("projet.json")
        guard fm.fileExists(atPath: old.path) else { return }
        let dir = createProject(named: "Mon projet")
        try? fm.removeItem(at: dir.appendingPathComponent("projet.json"))
        try? fm.copyItem(at: old, to: dir.appendingPathComponent("projet.json"))
        let oldPhotos = supportDir.appendingPathComponent("Photos")
        if let photos = try? fm.contentsOfDirectory(at: oldPhotos, includingPropertiesForKeys: nil) {
            for p in photos { try? fm.copyItem(at: p, to: dir.appendingPathComponent("Photos").appendingPathComponent(p.lastPathComponent)) }
        }
        // on garde une copie de l'ancien fichier, renommée, au cas où
        try? fm.moveItem(at: old, to: supportDir.appendingPathComponent("projet-ancien-v1.4.json"))
        UserDefaults.standard.set(dir.path, forKey: "VolumProjetOuvert")
    }

    static func rename(to name: String) -> Bool {
        let target = projectsRoot.appendingPathComponent(cleanName(name), isDirectory: true)
        guard !fm.fileExists(atPath: target.path) else { return false }
        let old = currentDir.lastPathComponent
        do { try fm.moveItem(at: currentDir, to: target); currentDir = target; Cloud.renamed(from: old, to: target.lastPathComponent); return true } catch { return false }
    }

    static func load() -> Project {
        guard let d = try? Data(contentsOf: url) else { return Project() }
        guard let p = try? JSONDecoder().decode(Project.self, from: d) else {
            // Fichier abîmé : le projet s'ouvre vide, mais on garde une copie du fichier pour ne rien perdre.
            if !d.isEmpty {
                let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH-mm-ss"
                try? d.write(to: currentDir.appendingPathComponent("projet illisible \(f.string(from: Date())).json"))
            }
            return Project()
        }
        return p
    }
    static func save(_ p: Project) {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? e.encode(p) { try? d.write(to: url, options: .atomic) }
        Cloud.projectSaved()   // v1.53 : une copie part dans le cloud quelques secondes après (si on est connecté)
    }
}
