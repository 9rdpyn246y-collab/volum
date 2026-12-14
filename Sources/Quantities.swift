// Quantities — v1.24 : métrés et quantités de tout le projet (pièces, menuiseries, murs, matériaux, structure,
// électricité, mobilier). Même calcul que le site (web/js/quantities.js). Sortie : des tableaux + un CSV pour Excel / Numbers.
import Cocoa
import WebKit
import UniformTypeIdentifiers

enum Quantities {
    struct Table { var title: String; var cols: [String]; var rows: [[String]]; var total: [String]?; var note: String? }

    static func f2(_ v: Double) -> String { String(format: "%.2f", (v * 100).rounded() / 100).replacingOccurrences(of: ".", with: ",") }
    static func f3(_ v: Double) -> String { String(format: "%.3f", (v * 1000).rounded() / 1000).replacingOccurrences(of: ".", with: ",") }
    static func cm(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(r).replacingOccurrences(of: ".", with: ",")
    }
    static func levelLabel(_ p: Plan) -> String { p.level.map { Building.levelName($0) } ?? p.name }
    static func sortedPlans(_ project: Project) -> [Plan] {
        project.plans.enumerated().sorted { a, b in
            let la = a.element.level ?? Int.max, lb = b.element.level ?? Int.max
            return la != lb ? la < lb : a.offset < b.offset
        }.map(\.element)
    }
    static func size(_ f: Furniture) -> String { "\(Int(f.width.rounded())) × \(Int(f.depth.rounded())) × \(Int(f.height.rounded()))" }

    struct MeasuredRoom { var name: String; var area: Double; var perimeter: Double; var wallArea: Double; var height: Double }

    /// Les pièces d'un plan (m², m), avec leur nom (« Chambre 2 » s'il y en a plusieurs).
    static func rooms(_ plan: Plan) -> [MeasuredRoom] {
        let rs = Rooms.find(in: plan)
        var list = rs.map { r in
            MeasuredRoom(name: Norms.usage(of: r, in: plan, roomCount: rs.count).0.short, area: r.area, perimeter: r.perimeter, wallArea: r.wallArea, height: r.minHeight)
        }
        var seen: [String: Int] = [:]
        let counts = Dictionary(grouping: list, by: \.name).mapValues(\.count)
        for k in list.indices where (counts[list[k].name] ?? 0) > 1 {
            let n = (seen[list[k].name] ?? 0) + 1
            seen[list[k].name] = n
            list[k].name += " \(n)"
        }
        return list
    }

    static func tables(_ project: Project) -> [Table] {
        let plans = sortedPlans(project)
        var out: [Table] = []
        out.append(roomTable(plans))
        out.append(openingTable(plans))
        out += wallTables(plans)
        out.append(structureTable(plans))
        out.append(electricTable(plans))
        if let lt = lampTable(plans) { out.append(lt) }   // v1.58
        out.append(terrainTable(plans))
        out.append(furnitureTable(plans))
        return out
    }

    private static func roomTable(_ plans: [Plan]) -> Table {
        var rows: [[String]] = []
        var sol = 0.0, murs = 0.0, hab = 0.0
        for p in plans where p.type != .exterieur {
            for r in rooms(p).sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
                let h = r.height >= 180 ? r.area : 0
                sol += r.area; murs += r.wallArea; hab += h
                rows.append([levelLabel(p), r.name, f2(r.area), f2(r.perimeter), f2(r.height / 100), f2(r.wallArea), f2(r.area), f2(h)])
            }
        }
        return Table(title: "Pièces et surfaces",
                     cols: ["Niveau", "Pièce", "Sol (m²)", "Périmètre (m)", "Hauteur (m)", "Murs à peindre (m²)", "Plafond (m²)", "Habitable / Carrez (m²)"],
                     rows: rows, total: rows.isEmpty ? nil : ["Total", "", f2(sol), "", "", f2(murs), f2(sol), f2(hab)],
                     note: "Surfaces au nu intérieur des murs. Murs à peindre : portes et fenêtres déduites. Habitable / Carrez : pièces de 1,80 m de haut ou plus (Volum ne dessine pas encore les plafonds en pente).")
    }

    private static func openingTable(_ plans: [Plan]) -> Table {
        struct G { var item: Item; var n: Int; var levels: [String] }
        var groups: [String: G] = [:], order: [String] = []
        for p in plans {
            for i in p.items where i.kind.isOpening {
                let win = i.kind == .window
                let k = "\(win ? "window" : "door|" + (i.style ?? ""))|\(Int(i.width.rounded()))|\(Int(i.height.rounded()))|\(win ? Int(i.elevation.rounded()) : 0)"
                if groups[k] == nil { groups[k] = G(item: i, n: 0, levels: []); order.append(k) }
                groups[k]!.n += 1
                let l = levelLabel(p)
                if !groups[k]!.levels.contains(l) { groups[k]!.levels.append(l) }
            }
        }
        let list = order.compactMap { groups[$0] }.sorted { a, b in
            a.item.kind == b.item.kind ? a.item.width > b.item.width : a.item.kind == .door
        }
        var n = 0, s = 0.0
        var rows: [[String]] = []
        for g in list {
            let area = Double(g.n) * g.item.width * g.item.height
            n += g.n; s += area
            let win = g.item.kind == .window
            rows.append([win ? Windows.label(g.item) : Doors.label(g.item), "\(Int(g.item.width.rounded())) × \(Int(g.item.height.rounded()))",
                         win ? cm(g.item.elevation) : "—", String(g.n), f2(area / 10000), g.levels.joined(separator: ", ")])
        }
        return Table(title: "Portes et fenêtres", cols: ["Type", "Largeur × hauteur (cm)", "Allège (cm)", "Quantité", "Surface (m²)", "Niveaux"],
                     rows: rows, total: rows.isEmpty ? nil : ["Total", "", "", String(n), f2(s / 10000), ""], note: nil)
    }

    private static func wallTables(_ plans: [Plan]) -> [Table] {
        struct T { var len = 0.0; var face = 0.0; var thick = 0.0; var n = 0 }
        var types: [String: T] = [:]
        var mats: [String: (face: Double, vol: Double)] = [:]
        for p in plans {
            for w in p.walls {
                let L = w.length
                guard L >= 1 else { continue }
                var face = L * w.height
                for i in p.items where i.wallID == w.id && i.kind.isOpening { face -= min(i.width, L) * i.height }
                face = max(face, 0)
                let simple = "Mur simple \(cm(w.thickness)) cm"
                var comp = simple
                if let ls = w.layers, !ls.isEmpty {
                    comp = Structure.compositions.first { $0.id == w.composition }?.name ?? "Mur en couches importé"
                }
                var t = types[comp] ?? T(thick: w.thickness)
                t.len += L; t.face += face; t.n += 1
                types[comp] = t
                let layers = (w.layers?.isEmpty == false) ? w.layers! : [WallLayer(kind: "", name: simple, thickness: w.thickness)]
                for l in layers {
                    let name = l.kind.isEmpty ? l.name : (Structure.materials[l.kind]?.name ?? l.name)
                    let m = mats[name] ?? (0, 0)
                    mats[name] = (m.face + face, m.vol + face * l.thickness)
                }
            }
        }
        var tl = 0.0, tf = 0.0, tv = 0.0
        var rows: [[String]] = []
        for (name, t) in types.sorted(by: { $0.value.len > $1.value.len }) {
            tl += t.len; tf += t.face; tv += t.face * t.thick
            rows.append([name, String(t.n), f2(t.len / 100), cm(t.thick), f2(t.face / 10000), f3(t.face * t.thick / 1e6)])
        }
        let walls = Table(title: "Murs", cols: ["Composition", "Nombre", "Longueur (m)", "Épaisseur (cm)", "Surface (m²)", "Volume (m³)"],
                          rows: rows, total: rows.isEmpty ? nil : ["Total", "", f2(tl / 100), "", f2(tf / 10000), f3(tv / 1e6)],
                          note: "Longueur sur l'axe des murs, surface d'une face, portes et fenêtres déduites.")
        let mrows = mats.sorted { $0.value.vol > $1.value.vol }.map { [$0.key, f2($0.value.face / 10000), f3($0.value.vol / 1e6)] }
        return [walls, Table(title: "Matériaux des murs", cols: ["Matière", "Surface (m²)", "Volume (m³)"], rows: mrows, total: nil, note: nil)]
    }

    private static func structureTable(_ plans: [Plan]) -> Table {
        var rows: [[String]] = []
        var tv = 0.0
        for p in plans {
            guard let l = p.level, p.type != .exterieur else { continue }
            let s = rooms(p).reduce(0) { $0 + $1.area }
            guard s > 0 else { continue }
            let t = Structure.slab(of: p)
            tv += s * t / 100
            rows.append([l == 0 ? "Dalle" : "Plancher", levelLabel(p), "1", f2(s), cm(t), f3(s * t / 100)])
        }
        struct G { var f: Furniture; var n: Int }
        var groups: [String: G] = [:], order: [String] = []
        for p in plans {
            for f in p.furniture where Structure.isStructure(f) {
                let k = f.name + "|" + size(f)
                if groups[k] == nil { groups[k] = G(f: f, n: 0); order.append(k) }
                groups[k]!.n += 1
            }
        }
        for k in order {
            guard let g = groups[k] else { continue }
            let v = g.f.width * g.f.depth * g.f.height / 1e6 * Double(g.n)
            tv += v
            rows.append([g.f.shape == .column ? "Poteau" : "Poutre", g.f.name, String(g.n), "", size(g.f), f3(v)])
        }
        return Table(title: "Structure", cols: ["Élément", "Niveau / nom", "Quantité", "Surface (m²)", "Épaisseur ou taille (cm)", "Volume (m³)"],
                     rows: rows, total: rows.isEmpty ? nil : ["Total", "", "", "", "", f3(tv)],
                     note: "Planchers : un par niveau, sous les pièces. Pour un plan seul, choisis un niveau (panneau du plan → Étages) pour compter sa dalle.")
    }

    private static func electricTable(_ plans: [Plan]) -> Table {
        var rows: [[String]] = []
        var tot = [0, 0, 0, 0, 0]
        for p in plans {
            let c = [p.items.filter { $0.kind == .outlet }.count, p.items.filter { $0.kind == .lightSwitch }.count,
                     p.items.filter { $0.kind == .lamp && !$0.isSpot }.count, p.items.filter { $0.isSpot }.count, p.circuits.count]
            guard c.contains(where: { $0 > 0 }) else { continue }
            for k in c.indices { tot[k] += c[k] }
            rows.append([levelLabel(p)] + c.map(String.init))
        }
        return Table(title: "Électricité", cols: ["Niveau", "Prises", "Interrupteurs", "Points lumineux", "Spots", "Circuits"],
                     rows: rows, total: rows.count > 1 ? ["Total"] + tot.map(String.init) : nil, note: nil)
    }

    /// Luminaires et ampoules, par type (v1.58) : de quoi faire la liste des achats.
    private static func lampTable(_ plans: [Plan]) -> Table? {
        var order: [String] = [], groups: [String: (i: Item, n: Int, len: Double)] = [:]
        for p in plans { for i in p.items where i.kind == .lamp {
            let k = [Lights.name(i), Lights.socket(i), Lights.wattsText(Lights.watts(i)), String(Lights.kelvin(i))].joined(separator: "|")
            if groups[k] == nil { order.append(k); groups[k] = (i, 0, 0) }
            groups[k]!.n += 1
            if Lights.isLinear(i) { groups[k]!.len += i.width }
        } }
        guard !order.isEmpty else { return nil }
        let rows = order.map { k -> [String] in
            let g = groups[k]!
            return [Lights.name(g.i), Lights.socket(g.i), Lights.wattsText(Lights.watts(g.i)) + " W", "\(Lights.kelvin(g.i)) K", String(g.n),
                    g.len > 0 ? String(format: "%.2f", g.len / 100).replacingOccurrences(of: ".", with: ",") + " m" : ""]
        }
        return Table(title: "Luminaires et ampoules", cols: ["Type", "Culot", "Puissance (LED)", "Teinte", "Quantité", "Longueur"], rows: rows, total: nil, note: nil)
    }

    private static func terrainTable(_ plans: [Plan]) -> Table {
        var rows: [[String]] = []
        if let base = plans.first(where: { $0.terrain != nil }), let t = base.terrain {
            let pts = t.points, area = Terrains.area(pts) / 10000, emp = Terrains.footprint(base), c = Terrains.center(base)
            let hs = pts.map { t.height(at: $0, center: c) }, sb = Terrains.setbacks(base, t).map(\.d)
            rows.append(["Parcelle", t.ref ?? "Parcelle", f2(area) + (t.area.map { " (cadastre : \(cm($0)))" } ?? "")])
            rows.append(["Emprise au sol (murs compris)", levelLabel(base), f2(emp)])
            rows.append(["Coefficient d'emprise au sol (CES)", "", f2(area > 0 ? emp / area * 100 : 0) + " %"])
            rows.append(["Espace libre", "", f2(max(area - emp, 0))])
            if let m = sb.min() { rows.append(["Plus petit recul aux limites", "", f2(m / 100) + " m"]) }
            if t.slope != 0, let hi = hs.max(), let lo = hs.min() { rows.append(["Pente / dénivelé de la parcelle", cm(t.slope) + " %", f2((hi - lo) / 100) + " m"]) }
        }
        return Table(title: "Terrain", cols: ["Mesure", "Détail", "Valeur (m²)"], rows: rows, total: nil,
                     note: rows.isEmpty ? "Pas de parcelle : panneau du plan → Terrain et parcelle." : "Emprise : pièces et murs du rez-de-chaussée (sans débords de toit ni terrasses).")
    }

    private static func furnitureTable(_ plans: [Plan]) -> Table {
        var groups: [String: (f: Furniture, n: Int)] = [:]
        for p in plans {
            for f in p.furniture where !Structure.isStructure(f) {
                let g = groups[f.name] ?? (f, 0)
                groups[f.name] = (g.f, g.n + 1)
            }
        }
        let rows = groups.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }.map { [$0.key, size($0.value.f), String($0.value.n)] }
        let n = groups.values.reduce(0) { $0 + $1.n }
        return Table(title: "Mobilier et escaliers", cols: ["Élément", "Taille (cm)", "Quantité"], rows: rows, total: rows.isEmpty ? nil : ["Total", "", String(n)], note: nil)
    }

    /// CSV pour Excel / Numbers en français : séparateur « ; », BOM UTF-8.
    static func csv(_ tables: [Table], title: String) -> String {
        func esc(_ v: String) -> String { v.contains(";") || v.contains("\"") || v.contains("\n") ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v }
        var lines = [esc("Métrés — " + title), ""]
        for t in tables {
            lines.append(esc(t.title))
            lines.append(t.cols.map(esc).joined(separator: ";"))
            for r in t.rows { lines.append(r.map(esc).joined(separator: ";")) }
            if let tot = t.total { lines.append(tot.map(esc).joined(separator: ";")) }
            if t.rows.isEmpty { lines.append("(rien)") }
            lines.append("")
        }
        return "\u{FEFF}" + lines.joined(separator: "\r\n")
    }

    /// Les tableaux en HTML (fenêtre Métrés).
    static func html(_ tables: [Table]) -> String {
        func h(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;") }
        func isNum(_ v: String) -> Bool { !v.isEmpty && v.allSatisfy { "0123456789 ,×—-".contains($0) } }
        func cells(_ r: [String]) -> String { r.map { "<td class=\"\(isNum($0) ? "n" : "")\">\(h($0))</td>" }.joined() }
        var body = ""
        for t in tables {
            body += "<h4>\(h(t.title))</h4>"
            if t.rows.isEmpty { body += "<p class=\"m\">Rien pour l'instant.</p>" } else {
                body += "<table><thead><tr>" + t.cols.map { "<th>\(h($0))</th>" }.joined() + "</tr></thead><tbody>"
                for r in t.rows { body += "<tr>" + cells(r) + "</tr>" }
                body += "</tbody>"
                if let tot = t.total { body += "<tfoot><tr>" + cells(tot) + "</tr></tfoot>" }
                body += "</table>"
            }
            if let n = t.note { body += "<p class=\"m\">\(h(n))</p>" }
        }
        let css = """
        body{font:12px -apple-system,sans-serif;color:#1D2433;margin:10px 16px;background:#fff}
        h4{margin:16px 0 6px;font-size:13px}table{width:100%;border-collapse:collapse;font-variant-numeric:tabular-nums}
        th{text-align:left;font-weight:600;color:#6B7280;border-bottom:1px solid #E3E5EA;padding:4px 6px}
        td{border-bottom:1px solid #F0F1F4;padding:4px 6px}td.n{text-align:right}
        tfoot td{font-weight:700;border-top:1px solid #1D2433;border-bottom:none}p.m{color:#6B7280;font-size:11px;margin:4px 0 0}
        """
        return "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><style>\(css)</style></head><body>\(body)</body></html>"
    }

    /// Test anti-plantage : tableaux, CSV et HTML du projet.
    static func selfTest(_ project: Project) -> String? {
        let t = tables(project)
        let want = 8 + (project.plans.contains { $0.items.contains { $0.kind == .lamp } } ? 1 : 0)   // + luminaires (v1.58)
        guard t.count == want else { return "\(t.count) tableaux au lieu de \(want)" }
        let c = csv(t, title: "Test")
        guard c.hasPrefix("\u{FEFF}Métrés"), c.contains("Pièces et surfaces"), html(t).contains("<table>") || t.allSatisfy({ $0.rows.isEmpty }) else { return "CSV / HTML" }
        print("SMOKE métrés : " + t.map { "\($0.title) \($0.rows.count)" }.joined(separator: ", ") + " · CSV \(c.count) caractères")
        return nil
    }
}

/// La fenêtre « Métrés et quantités » : les tableaux, et « Exporter en CSV ».
final class QuantitiesWindow: NSObject {
    static var shared: QuantitiesWindow?
    let window: NSWindow
    let web = WKWebView()

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 640), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = "Métrés et quantités"
        window.isReleasedWhenClosed = false
        let info = NSTextField(labelWithString: "Tout le projet, étage par étage. Le CSV s'ouvre dans Excel ou Numbers.")
        info.textColor = .secondaryLabelColor; info.font = .systemFont(ofSize: 11)
        let csvButton = NSButton(title: "Exporter en CSV…", target: self, action: #selector(exportCSV))
        let bar = NSStackView(views: [info, NSView(), csvButton])
        bar.orientation = .horizontal
        let stack = NSStackView(views: [bar, web])
        stack.orientation = .vertical; stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 12, right: 12)
        web.translatesAutoresizingMaskIntoConstraints = false
        web.setContentHuggingPriority(.defaultLow, for: .vertical)
        window.contentView = stack
        bar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        web.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        window.center()
        Editor.shared.observers.append { [weak self] _ in
            guard let self = self, self.window.isVisible else { return }
            self.reload()
        }
    }

    func reload() { web.loadHTMLString(Quantities.html(Quantities.tables(Editor.shared.project)), baseURL: nil) }

    @objc func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "csv") ?? .commaSeparatedText]
        panel.nameFieldStringValue = DxfExport.safeName(Store.projectName) + " - métrés.csv"
        panel.message = "Les métrés de tout le projet, pour Excel ou Numbers."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = Quantities.csv(Quantities.tables(Editor.shared.project), title: Store.projectName)
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { MarcUpdater.showAlert("Métrés", "Je n'ai pas pu enregistrer le fichier.") }
    }

    static func show() {
        if shared == nil { shared = QuantitiesWindow() }
        shared?.reload()
        shared?.window.makeKeyAndOrderFront(nil)
    }
}
