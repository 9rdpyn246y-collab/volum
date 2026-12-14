// ElecSymbols — les symboles électriques normalisés (NF EN 60617), v1.30, comme le site (web/js/symbols.js).
// Les données viennent de SymbolsData.swift (écrit par scripts/gen-symbols.mjs). Chaque symbole est dessiné dans un
// carré de −12 à 12 (y vers le bas) ; le raccordement (le mur, ou la ligne du circuit) arrive par le bas (y = 12).
import Cocoa

struct ElecSymbol {
    enum Op {
        case line(Double, Double, Double, Double)
        case circle(Double, Double, Double, filled: Bool)
        case arc(Double, Double, Double, Double, Double)
        case rect(Double, Double, Double, Double)
        case text(Double, Double, Double, String)
    }
    let id: String
    let name: String
    let group: String
    /// "outlet", "lamp" ou "lightSwitch" : l'élément du plan qui porte ce symbole.
    let kind: String
    let amps: Int
    let typeA: Bool
    let weak: Bool
    let ops: [Op]

    var itemKind: ItemKind { kind == "lamp" ? .lamp : kind == "lightSwitch" ? .lightSwitch : .outlet }
}

enum ElecSymbols {
    static let all: [ElecSymbol] = SymbolsData.lines.compactMap(parse)
    static var groups: [String] {
        var out: [String] = []
        for s in all where !out.contains(s.group) { out.append(s.group) }
        return out
    }

    static func parse(_ line: String) -> ElecSymbol? {
        let f = line.components(separatedBy: "|")
        guard f.count == 8 else { return nil }
        var ops: [ElecSymbol.Op] = []
        for o in f[7].components(separatedBy: ";") {
            let t = o.components(separatedBy: " ")
            guard let k = t.first else { continue }
            let v = t.dropFirst().map { Double($0) ?? 0 }
            switch k {
            case "l" where v.count >= 4: ops.append(.line(v[0], v[1], v[2], v[3]))
            case "c" where v.count >= 3: ops.append(.circle(v[0], v[1], v[2], filled: false))
            case "C" where v.count >= 3: ops.append(.circle(v[0], v[1], v[2], filled: true))
            case "a" where v.count >= 5: ops.append(.arc(v[0], v[1], v[2], v[3], v[4]))
            case "r" where v.count >= 4: ops.append(.rect(v[0], v[1], v[2], v[3]))
            case "t" where t.count >= 5: ops.append(.text(v[0], v[1], v[2], t[4...].joined(separator: " ")))
            default: break
            }
        }
        return ElecSymbol(id: f[0], name: f[1], group: f[2], kind: f[3], amps: Int(f[4]) ?? 0, typeA: f[5] == "1", weak: f[6] == "1", ops: ops)
    }

    static func symbol(_ id: String?) -> ElecSymbol? {
        guard let id = id else { return nil }
        return all.first { $0.id == id }
    }
    /// Le symbole d'un élément du plan (avec ceux d'avant la v1.30).
    static func of(_ i: Item) -> ElecSymbol? {
        if let s = symbol(i.symbol), s.itemKind == i.kind { return s }
        switch i.kind {
        case .lamp: return symbol(Lights.type(i).sym) ?? symbol("point")   // le symbole du type de lampe (v1.57)
        case .lightSwitch: return symbol("interrupteur")
        case .outlet: return symbol("prise")
        default: return nil
        }
    }

    /// Dessine le symbole dans la vue (coordonnées retournées, y vers le bas) : centre, échelle (points par unité),
    /// rotation en radians.
    static func draw(_ ops: [ElecSymbol.Op], at c: CGPoint, scale k: CGFloat, rotation: CGFloat, color: NSColor, width: CGFloat = 1.5) {
        guard let ctx = NSGraphicsContext.current else { return }
        ctx.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: c.x, yBy: c.y); t.rotate(byRadians: rotation); t.scaleX(by: k, yBy: k)
        t.concat()
        color.setStroke(); color.setFill()
        let lw = width / k
        for o in ops {
            switch o {
            case let .line(x1, y1, x2, y2):
                let p = NSBezierPath(); p.move(to: CGPoint(x: x1, y: y1)); p.line(to: CGPoint(x: x2, y: y2))
                p.lineWidth = lw; p.lineCapStyle = .round; p.stroke()
            case let .circle(x, y, r, filled):
                let p = NSBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                if filled { p.fill() } else { p.lineWidth = lw; p.stroke() }
            case let .arc(x, y, r, a0, a1):
                // angles comme sur le site (y vers le bas, sens des aiguilles d'une montre) : la vue est retournée, donc même rendu
                let p = NSBezierPath()
                p.appendArc(withCenter: CGPoint(x: x, y: y), radius: CGFloat(r), startAngle: CGFloat(a0), endAngle: CGFloat(a1), clockwise: false)
                p.lineWidth = lw; p.lineCapStyle = .round; p.stroke()
            case let .rect(x, y, w, h):
                let p = NSBezierPath(rect: CGRect(x: x, y: y, width: w, height: h)); p.lineWidth = lw; p.stroke()
            case let .text(x, y, size, s):
                let a = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: CGFloat(size), weight: .semibold), .foregroundColor: color])
                let sz = a.size()
                // texte toujours à l'endroit, même quand le symbole est tourné
                NSGraphicsContext.saveGraphicsState()
                let r = NSAffineTransform(); r.translateX(by: CGFloat(x), yBy: CGFloat(y)); r.rotate(byRadians: -rotation); r.concat()
                a.draw(at: CGPoint(x: -sz.width / 2, y: -sz.height / 2))
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        ctx.restoreGraphicsState()
    }

    /// Petite image du symbole (menus, listes).
    static func image(_ id: String, size: CGFloat = 18) -> NSImage? {
        guard let s = symbol(id) else { return nil }
        let img = NSImage(size: NSSize(width: size, height: size), flipped: true) { r in
            draw(s.ops, at: CGPoint(x: r.midX, y: r.midY + size * 0.03), scale: size / 30, rotation: 0, color: .labelColor, width: 1.1)
            return true
        }
        img.isTemplate = true
        return img
    }

    /// Vérifie les données (test anti-plantage) : nil si tout va bien.
    static func selfTest() -> String? {
        guard all.count == SymbolsData.lines.count, all.count >= 30 else { return "symboles illisibles (\(all.count)/\(SymbolsData.lines.count))" }
        for s in all where s.ops.isEmpty { return "symbole vide : " + s.id }
        for id in ["prise", "point", "spot", "interrupteur", "va-et-vient", "plaque", "rj45"] where symbol(id) == nil { return "symbole manquant : " + id }
        return nil
    }
}
