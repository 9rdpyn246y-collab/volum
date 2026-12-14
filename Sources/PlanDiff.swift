// PlanDiff — ce qui a changé entre deux états d'un plan, écrit en français simple.
// Sert à montrer dans le panneau Claude ce que l'IA a vraiment fait (et à le surligner sur le plan).
import Foundation

enum PlanDiff {
    private static func cm(_ v: Double) -> String { String(Int(v.rounded())) }
    private static func colorName(_ id: String) -> String {
        Materials.hex(id) != nil ? id.uppercased() : Materials.color(id).name.lowercased()
    }
    private static func wallColorName(_ id: String?) -> String {
        guard let id = id else { return "couleur du plan" }
        return Materials.hex(id) != nil ? id.uppercased() : Materials.wall(id).name.lowercased()
    }
    /// « Mur 2 (350 cm) » : numéro dans la liste du plan, et longueur.
    private static func wallName(_ w: Wall, in p: Plan) -> String {
        let n = (p.walls.firstIndex { $0.id == w.id } ?? 0) + 1
        return "mur \(n) (\(cm(w.length)) cm)"
    }

    /// Lignes lisibles (« Ajouté : Bureau 120×60 cm », « Mur 2 : couleur → beige »…) et ids des éléments ajoutés ou modifiés.
    static func describe(_ a: Plan, _ b: Plan) -> (lines: [String], changed: Set<UUID>) {
        var lines: [String] = []
        var changed = Set<UUID>()

        // meubles
        for f in b.furniture {
            guard let old = a.furniture.first(where: { $0.id == f.id }) else {
                lines.append("Ajouté : \(f.name)" + (f.name.contains("×") ? "" : " \(cm(f.width))×\(cm(f.depth)) cm")); changed.insert(f.id); continue
            }
            var parts: [String] = []
            if old.pos.dist(f.pos) > 0.5 { parts.append("déplacé de \(cm(old.pos.dist(f.pos))) cm") }
            if abs(old.rotation - f.rotation) > 0.5 { parts.append("tourné à \(cm(f.rotation))°") }
            if abs(old.width - f.width) > 0.5 || abs(old.depth - f.depth) > 0.5 || abs(old.height - f.height) > 0.5 {
                parts.append("taille \(cm(f.width))×\(cm(f.depth))×\(cm(f.height)) cm")
            }
            if old.color != f.color { parts.append("couleur → \(colorName(f.color))") }
            if old.name != f.name { parts.append("renommé « \(f.name) »") }
            if !parts.isEmpty { lines.append("\(f.name) : " + parts.joined(separator: ", ")); changed.insert(f.id) }
        }
        for f in a.furniture where !b.furniture.contains(where: { $0.id == f.id }) { lines.append("Enlevé : \(f.name)") }

        // portes, fenêtres, prises, interrupteurs, lampes
        for i in b.items {
            let label = i.kind == .lamp ? Lights.name(i) : i.kind.label
            let whereText: String = {
                guard let wid = i.wallID, let w = b.walls.first(where: { $0.id == wid }) else { return "" }
                return " sur le \(wallName(w, in: b)), à \(cm(i.t)) cm du début"
            }()
            guard let old = a.items.first(where: { $0.id == i.id }) else {
                lines.append("Ajouté : \(label.lowercased())\(whereText)"); changed.insert(i.id); continue
            }
            if old != i { lines.append("Modifié : \(label.lowercased())\(whereText)"); changed.insert(i.id) }
        }
        for i in a.items where !b.items.contains(where: { $0.id == i.id }) {
            lines.append("Enlevé : \((i.kind == .lamp ? Lights.name(i) : i.kind.label).lowercased())")
        }

        // murs
        for w in b.walls {
            guard let old = a.walls.first(where: { $0.id == w.id }) else {
                lines.append("Ajouté : \(wallName(w, in: b))"); changed.insert(w.id); continue
            }
            var parts: [String] = []
            if old.color != w.color { parts.append("couleur → \(wallColorName(w.color))") }
            if abs(old.length - w.length) > 0.5 { parts.append("longueur \(cm(old.length)) → \(cm(w.length)) cm") }
            if abs(old.height - w.height) > 0.5 { parts.append("hauteur → \(cm(w.height)) cm") }
            if abs(old.thickness - w.thickness) > 0.5 { parts.append("épaisseur → \(cm(w.thickness)) cm") }
            if !parts.isEmpty { lines.append("Mur \((b.walls.firstIndex { $0.id == w.id } ?? 0) + 1) : " + parts.joined(separator: ", ")); changed.insert(w.id) }
        }
        let removedWalls = a.walls.filter { w in !b.walls.contains { $0.id == w.id } }.count
        if removedWalls > 0 { lines.append("Enlevé : \(removedWalls) mur\(removedWalls > 1 ? "s" : "")") }

        // le plan lui-même
        if a.floor != b.floor { lines.append("Sol → \(Materials.floor(b.floor).name.lowercased())") }
        if a.wallColor != b.wallColor { lines.append("Couleur des murs → \(wallColorName(b.wallColor))") }
        if a.name != b.name { lines.append("Plan renommé « \(b.name) »") }
        if a.circuits != b.circuits {
            lines.append(b.circuits.isEmpty ? "Circuits électriques enlevés" : "Circuits électriques : " + b.circuits.map { "\($0.name) (\($0.amps) A)" }.joined(separator: ", "))
        }
        return (lines, changed)
    }

    /// Texte pour le panneau : une puce par changement (au plus 25 lignes).
    static func text(_ lines: [String]) -> String {
        guard !lines.isEmpty else { return "Rien n'a changé sur le plan." }
        let shown = lines.prefix(25).map { "• " + $0 }.joined(separator: "\n")
        return lines.count > 25 ? shown + "\n• … et \(lines.count - 25) autre(s)" : shown
    }
}
