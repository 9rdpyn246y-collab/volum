// PlanCanvas — la feuille de plan en 2D : grille, murs avec leurs cotes, portes, fenêtres, prises, interrupteurs, lampes.
import Cocoa

enum Palette {
    // Thème clair minimaliste (façon SketchUp) : blanc, traits encre, accent bleu de la charte.
    // v1.35 (règles d'Apple) : chaque couleur a sa version sombre (suit le réglage du Mac) et un contraste ≥ 4,5:1.
    // Le PDF, les façades et les exports d'image restent toujours clairs (vues en apparence « aqua »).
    static func dyn(_ light: NSColor, _ dark: NSColor) -> NSColor {
        NSColor(name: nil) { a in a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }
    static func rgb(_ h: Int) -> NSColor {
        NSColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
    }
    static let accent = dyn(rgb(0x0071E3), rgb(0x0A84FF))          // bleu plan (charte) ; blanc dessus 4,7:1
    static let accentText = dyn(rgb(0x0066CC), rgb(0x409CFF))      // texte bleu sur fond clair / sombre
    static let accentLight = dyn(rgb(0x94C4FC), rgb(0x409CFF))
    static let electric = dyn(rgb(0xC77700), rgb(0xFF9F0A))        // ambre
    static let warnText = dyn(rgb(0x9A6700), rgb(0xFFB340))        // texte d'alerte (norme)
    static let sheet = dyn(.white, rgb(0x1C1C1E))
    static let panel = dyn(rgb(0xF6F7F9), rgb(0x232325))
    static let ink = dyn(rgb(0x1F242B), rgb(0xE5E5EA))             // murs, titres
    static let text = dyn(rgb(0x333B45), rgb(0xD1D1D6))
    static let dim = dyn(rgb(0x6E6E73), rgb(0x98989D))             // gris secondaire 5,1:1 sur blanc
}

extension NSView {
    /// Couleur de calque (CALayer) résolue pour l'apparence de la vue (clair ou sombre).
    func cg(_ c: NSColor) -> CGColor {
        var r = c.cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { r = c.cgColor }
        return r
    }
    /// Donne un nom VoiceOver aux boutons-icônes (celui de leur bulle d'aide).
    func labelIconButtons() {
        for v in subviews {
            if let b = v as? NSButton, b.title.isEmpty, (b.accessibilityLabel() ?? "").isEmpty, let t = b.toolTip, !t.isEmpty { b.setAccessibilityLabel(t) }
            v.labelIconButtons()
        }
    }
}

final class PlanCanvas: NSView {
    private let editor = Editor.shared
    /// Pixels par centimètre.
    private var scale: CGFloat = 1.5
    /// Position (dans la vue) du point (0, 0) du plan.
    private var offset = CGPoint(x: 80, y: 80)
    private var didFitOnce = false

    private enum Drag {
        case none
        case pan(start: CGPoint, orig: CGPoint)
        case drawWall(from: Pt, to: Pt)
        case moveWall(id: UUID, start: Pt, a: Pt, b: Pt, linked: [(UUID, Bool, Pt)])
        case moveEnd(linked: [(UUID, Bool)])
        case moveItem(id: UUID)
        case moveFurniture(id: UUID, grab: Pt)
        case measure
    }
    /// Mesure en cours avec l'outil Mètre (pas gardée dans le plan).
    var measure: (Pt, Pt)?
    /// Éléments que l'IA vient d'ajouter ou de modifier : entourés en bleu quelques secondes.
    var highlight = Set<UUID>()
    private var highlightToken = 0
    func highlightIDs(_ ids: Set<UUID>) {
        highlight = ids
        highlightToken += 1
        let token = highlightToken
        needsDisplay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self = self, self.highlightToken == token else { return }
            self.highlight = []; self.needsDisplay = true
        }
    }
    private func drawHighlights(_ plan: Plan) {
        guard !highlight.isEmpty else { return }
        var spots: [(Pt, Double)] = []
        for f in plan.furniture where highlight.contains(f.id) { spots.append((f.pos, max(f.width, f.depth) / 2 + 15)) }
        for i in plan.items where highlight.contains(i.id) {
            if let wid = i.wallID, let w = plan.wall(wid) { spots.append((w.point(at: i.t), max(i.width / 2, 20) + 10)) }
            else { spots.append((i.pos, 30)) }
        }
        for w in plan.walls where highlight.contains(w.id) { spots.append(((w.a + w.b) * 0.5, w.length / 2 + 10)) }
        for (p, r) in spots {
            let v = toView(p), rr = CGFloat(r) * scale
            let c = NSBezierPath(ovalIn: CGRect(x: v.x - rr, y: v.y - rr, width: rr * 2, height: rr * 2))
            Palette.accent.withAlphaComponent(0.12).setFill(); c.fill()
            Palette.accent.setStroke(); c.lineWidth = 2.5
            c.setLineDash([6, 4], count: 2, phase: 0); c.stroke()
        }
    }
    /// Version du plan affichée en fantôme pour comparer (avant / après travaux).
    var compareVersion: UUID? { didSet { needsDisplay = true } }
    private var drag: Drag = .none
    private var hover: Pt?
    var showAreas = true
    /// Alertes de la norme NF C 15-100 affichées sur le plan (réglage gardé).
    /// Plan électrique affiché (circuits en couleur, liens interrupteur → lampes).
    var showElectric: Bool = UserDefaults.standard.bool(forKey: "VolumPlanElectrique") {
        didSet { UserDefaults.standard.set(showElectric, forKey: "VolumPlanElectrique"); needsDisplay = true }
    }
    var showNorms: Bool = !UserDefaults.standard.bool(forKey: "VolumNormesMasquees") {
        didSet { UserDefaults.standard.set(!showNorms, forKey: "VolumNormesMasquees"); needsDisplay = true }
    }
    /// Réglages de l'export PDF : quand ils sont là, on dessine pour l'impression (pas de sélection, pas d'aide).
    struct PrintOptions {
        var dims = true, areas = true, furniture = true, furnitureNames = true, openings = true
        var outlets = true, switches = true, lamps = true, grid = false, floorColor = true
        /// Plan électrique (circuits en couleur + tableau) sur cette page.
        var electric = false
        var hatch = false
        var chain = false
        var couches = true
        var terrain = true
    }

    /// Calques du plan (réglages gardés) : meubles, électricité, fond DXF, murs hachurés, cotes en chaîne.
    enum Layer: String, CaseIterable {
        case furniture = "meubles", items = "electricite", underlay = "fond", hatch = "hachures", chain = "chaine", couches = "couches", terrain = "terrain", guides = "guides"
        var label: String {
            switch self {
            case .furniture: return "Meubles"
            case .items: return "Prises, interrupteurs, lampes"
            case .underlay: return "Fond de plan DXF"
            case .hatch: return "Murs hachurés"
            case .chain: return "Cotes des portes et fenêtres (en chaîne)"
            case .couches: return "Couches des murs"
            case .terrain: return "Terrain et parcelle"
            case .guides: return "Lignes de construction"
            }
        }
        var isOn: Bool {
            get { let d = UserDefaults.standard; return d.object(forKey: "VolumCalque." + rawValue) == nil ? !(self == .hatch || self == .chain) : d.bool(forKey: "VolumCalque." + rawValue) }
            nonmutating set { UserDefaults.standard.set(newValue, forKey: "VolumCalque." + rawValue) }
        }
    }
    var printing: PrintOptions?
    /// Plan à dessiner à la place du plan ouvert (export PDF de tous les plans).
    var planOverride: Plan?
    private var shownPlan: Plan? { planOverride ?? editor.plan }
    private var sel: Selection? { printing == nil ? editor.selection : nil }
    /// Toutes les cotes visibles ou non (réglage gardé d'une ouverture à l'autre).
    var showDims: Bool = !UserDefaults.standard.bool(forKey: "VolumCotesMasquees") {
        didSet { UserDefaults.standard.set(!showDims, forKey: "VolumCotesMasquees"); needsDisplay = true }
    }
    /// Coins posés avec l'outil Pièce (forme libre), en attente de fermeture.
    private var roomPoints: [Pt] = []
    /// Chaîne de traits en cours avec le crayon (chaque trait est déjà un mur).
    private var penPoints: [Pt] = []
    /// Longueur tapée au clavier pendant le tracé.
    private var typed = ""
    /// Lignes de repère (pointillés) de l'aimantation.
    private var guides: [(Pt, Pt)] = []
    /// Dessin précis (v1.27) : 1er point de la ligne de construction, points de l'arc, accrochage visé.
    private var guideA: Pt?
    private var arcPts: [Pt] = []
    private var snapHit: (p: Pt, kind: SnapKind)?
    private var downView: CGPoint?
    /// Où sont écrites les cotes des murs (pour cliquer dessus et taper la longueur).
    private var dimLabels: [(CGRect, UUID)] = []
    private var lengthEditor: NSTextField?
    private var contextPoint = Pt(x: 0, y: 0)

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame: NSRect) {
        super.init(frame: frame)
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited], owner: self, userInfo: nil)
        addTrackingArea(area)
        editor.dropPoint = { [weak self] in
            guard let self = self else { return Pt(x: 175, y: 150) }
            return self.toPlan(CGPoint(x: self.bounds.midX, y: self.bounds.midY))
        }
        NotificationCenter.default.addObserver(forName: Notification.Name("VolumFitPlan"), object: nil, queue: .main) { [weak self] _ in
            self?.fit(); self?.needsDisplay = true
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    // MARK: conversions

    func toView(_ p: Pt) -> CGPoint { CGPoint(x: offset.x + CGFloat(p.x) * scale, y: offset.y + CGFloat(p.y) * scale) }
    func toPlan(_ v: CGPoint) -> Pt { Pt(x: Double((v.x - offset.x) / scale), y: Double((v.y - offset.y) / scale)) }
    private func px(_ cm: Double) -> CGFloat { CGFloat(cm) * scale }
    private func cm(_ px: CGFloat) -> Double { Double(px / scale) }

    /// Recentre le plan dans la fenêtre.
    func fit(margin: CGFloat = 80) {
        var ub: (min: Pt, max: Pt)?
        if let u = shownPlan?.underlay, !u.isEmpty {
            let xs = u.flatMap { [$0[0], $0[2]] }, ys = u.flatMap { [$0[1], $0[3]] }
            ub = (Pt(x: xs.min()!, y: ys.min()!), Pt(x: xs.max()!, y: ys.max()!))
        }
        guard let plan = shownPlan, var b = plan.bounds ?? ub, bounds.width > 50 else {
            scale = 1.5; offset = CGPoint(x: 80, y: 80); needsDisplay = true; return
        }
        // la parcelle compte dans le cadrage
        if Layer.terrain.isOn, let t = Terrains.of(plan, in: editor.project) {
            let tp = t.points
            if !tp.isEmpty { b = (Pt(x: min(b.min.x, tp.map(\.x).min()!), y: min(b.min.y, tp.map(\.y).min()!)), Pt(x: max(b.max.x, tp.map(\.x).max()!), y: max(b.max.y, tp.map(\.y).max()!))) }
        }
        let w = max(b.max.x - b.min.x, 100), h = max(b.max.y - b.min.y, 100)
        scale = min((bounds.width - 2 * margin) / CGFloat(w), (bounds.height - 2 * margin) / CGFloat(h))
        scale = min(max(scale, 0.1), 8)
        offset = CGPoint(x: bounds.midX - CGFloat((b.min.x + b.max.x) / 2) * scale,
                         y: bounds.midY - CGFloat((b.min.y + b.max.y) / 2) * scale)
        needsDisplay = true
    }

    /// Impression à l'échelle : `ptPerCm` points du papier pour 1 cm réel, centré sur `center`.
    func setPrintScale(_ ptPerCm: CGFloat, center: Pt) {
        didFitOnce = true
        scale = ptPerCm
        offset = CGPoint(x: bounds.midX - CGFloat(center.x) * scale, y: bounds.midY - CGFloat(center.y) * scale)
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        if !didFitOnce && bounds.width > 50 { didFitOnce = true; fit() }
    }

    func zoom(by f: CGFloat, around v: CGPoint? = nil) {
        let c = v ?? CGPoint(x: bounds.midX, y: bounds.midY)
        let p = toPlan(c)
        scale = min(max(scale * f, 0.1), 8)
        offset = CGPoint(x: c.x - CGFloat(p.x) * scale, y: c.y - CGFloat(p.y) * scale)
        needsDisplay = true
    }

    // MARK: aimantation

    /// Aimante un point : d'abord aux extrémités des murs, sinon à la grille de 5 cm.
    private func snap(_ p: Pt, excluding: Set<UUID> = []) -> Pt {
        if let plan = editor.plan {
            let r = cm(10)
            var best: (Pt, Double)?
            for w in plan.walls where !excluding.contains(w.id) {
                for e in [w.a, w.b] {
                    let d = e.dist(p)
                    if d < r && d < (best?.1 ?? .infinity) { best = (e, d) }
                }
            }
            if let b = best { return b.0 }
        }
        return Pt(x: (p.x / 5).rounded() * 5, y: (p.y / 5).rounded() * 5)
    }

    /// Redresse un mur en horizontal / vertical s'il en est proche (ou toujours avec Maj).
    private func straighten(from a: Pt, to b: Pt, force: Bool) -> Pt {
        let d = b - a
        let ang = abs(atan2(d.y, d.x)) * 180 / .pi
        let nearH = ang < 6 || ang > 174
        let nearV = abs(ang - 90) < 6
        if force { return abs(d.x) > abs(d.y) ? Pt(x: b.x, y: a.y) : Pt(x: a.x, y: b.y) }
        if nearH { return Pt(x: b.x, y: a.y) }
        if nearV { return Pt(x: a.x, y: b.y) }
        return b
    }

    /// Aimantation façon SketchUp : coins existants, grille, axes depuis le point précédent,
    /// puis alignement sur les coins (avec une ligne de repère en pointillés).
    private func infer(_ raw: Pt, from last: Pt?, shift: Bool) -> Pt {
        guides = []
        snapHit = nil
        var q = snap(raw)
        let vertices = (editor.plan?.walls.flatMap { [$0.a, $0.b] } ?? []) + penPoints + roomPoints
        if let v = vertices.first(where: { $0.dist(raw) < cm(10) }) { snapHit = (v, .end); return v }
        // dessin précis (v1.27) : milieu, intersection, perpendiculaire, sur le mur, lignes de construction
        if [Tool.wall, .arc, .guide, .measure].contains(editor.tool), let plan = editor.plan,
           let s = Precise.snap(plan, raw, radius: cm(10), from: last) {
            snapHit = s
            return s.p
        }
        var lockX = false, lockY = false
        if let l = last {
            let s = straighten(from: l, to: q, force: shift)
            lockY = s.y == l.y
            lockX = s.x == l.x
            q = s
        }
        let tol = cm(8)
        var gx: Pt?, gy: Pt?
        for v in vertices where v != last {
            if !lockX && abs(q.x - v.x) < tol && (gx == nil || abs(q.y - v.y) < abs(q.y - gx!.y)) { gx = v }
            if !lockY && abs(q.y - v.y) < tol && (gy == nil || abs(q.x - v.x) < abs(q.x - gy!.x)) { gy = v }
        }
        if let v = gx { q.x = v.x }
        if let v = gy { q.y = v.y }
        if let v = gx { guides.append((v, q)) }
        if let v = gy { guides.append((v, q)) }
        return q
    }

    /// Ajoute un trait (un mur) depuis le dernier point du crayon.
    private func addPenSegment(to q: Pt) {
        guard let last = penPoints.last, last.dist(q) >= 2 else { return }
        let w = Wall(a: last, b: q, thickness: editor.penThickness, height: editor.effectivePenHeight)
        editor.edit { $0.walls.append(w) }
        if penPoints.count >= 2, q.dist(penPoints[0]) < 0.5 {
            endPen()   // contour fermé : c'est une pièce
        } else {
            penPoints.append(q)
        }
        typed = ""
    }

    /// Ouvre un petit champ sur la cote pour taper la nouvelle longueur du mur.
    private func editLength(of id: UUID, in r: CGRect) {
        lengthEditor?.removeFromSuperview()
        guard let w = editor.plan?.wall(id) else { return }
        let f = NSTextField(frame: CGRect(x: r.midX - 40, y: r.midY - 12, width: 80, height: 24))
        f.stringValue = NumberField.text(w.length)
        f.alignment = .center
        f.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        f.bezelStyle = .roundedBezel
        f.focusRingType = .none
        f.cell?.sendsActionOnEndEditing = true
        f.target = self
        f.action = #selector(commitLength(_:))
        f.identifier = NSUserInterfaceItemIdentifier(id.uuidString)
        f.toolTip = "Nouvelle longueur en cm, puis Entrée"
        addSubview(f)
        lengthEditor = f
        window?.makeFirstResponder(f)
        f.currentEditor()?.selectAll(nil)
    }

    @objc private func commitLength(_ sender: NSTextField) {
        guard sender.superview != nil else { return }
        let s = sender.stringValue.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "cm", with: "").trimmingCharacters(in: .whitespaces)
        if let v = Double(s), let raw = sender.identifier?.rawValue, let id = UUID(uuidString: raw) { editor.setWallLength(id, v) }
        sender.removeFromSuperview()
        lengthEditor = nil
        window?.makeFirstResponder(self)
        needsDisplay = true
    }

    func endPen() { penPoints = []; typed = ""; guides = []; needsDisplay = true }

    /// Applique la longueur tapée dans la direction de la souris.
    private func applyTyped() -> Bool {
        let text = typed
        typed = ""
        guard let last = (editor.tool == .wall ? penPoints.last : roomPoints.last) else { return false }
        let toward = hover.map { infer($0, from: last, shift: NSEvent.modifierFlags.contains(.shift)) }
        guard let t0 = Precise.parse(text, from: last, toward: toward) else { return false }
        let target = Pt(x: (t0.x * 10).rounded() / 10, y: (t0.y * 10).rounded() / 10)
        if editor.tool == .wall { addPenSegment(to: target) } else { roomPoints.append(target) }
        needsDisplay = true
        return true
    }

    // MARK: dessin

    override func draw(_ dirtyRect: NSRect) {
        Palette.sheet.setFill()
        bounds.fill()
        dimLabels = []
        if printing?.grid ?? true { drawGrid() }
        guard let plan = shownPlan else { return }
        let pr = printing

        // sol des pièces fermées, avec leur surface
        let rooms = Rooms.find(in: plan)
        for r in rooms {
            let floorColor = Materials.floor(plan.roomFloor(r.axis)).base   // sol de cette pièce (v1.32)
            let path = NSBezierPath()
            for (k, p) in r.inner.enumerated() { if k == 0 { path.move(to: toView(p)) } else { path.line(to: toView(p)) } }
            path.close()
            if pr?.floorColor ?? true { floorColor.withAlphaComponent(0.16).setFill(); path.fill() }
        }
        if pr == nil, Layer.underlay.isOn, let u = plan.underlay, !u.isEmpty { drawUnderlay(u) }
        if (pr?.terrain ?? Layer.terrain.isOn), (plan.level ?? 0) == 0, let t = Terrains.of(plan, in: Editor.shared.project) { drawTerrain(plan, t) }
        if pr == nil, Layer.guides.isOn { drawGuides(plan) }
        if pr == nil, let id = compareVersion, let other = plan.planFor(version: id) { drawGhost(other, current: plan) }
        if pr == nil, let below = Building.below(plan, in: Editor.shared.project) { drawLevelBelow(below) }
        // poteaux et poutres : structure, toujours dessinés (même sans le calque Meubles)
        let showFurn = pr?.furniture ?? Layer.furniture.isOn
        for f in plan.furniture where showFurn || Structure.isStructure(f) { drawFurniture(f) }
        let hatch = pr?.hatch ?? Layer.hatch.isOn, chain = pr?.chain ?? Layer.chain.isOn
        let couches = pr?.couches ?? Layer.couches.isOn
        for w in plan.walls { drawWall(w, plan: plan, hatch: hatch, couches: couches) }
        if pr?.openings ?? true { for w in plan.walls { drawOpenings(on: w, plan: plan) } }
        for w in plan.walls where (pr?.dims ?? showDims) && w.hideDim != true {
            // cote estimée par l'IA (v1.40) : en ambre, en pointillés, « ≈ … ? », tant qu'on ne l'a pas vérifiée
            let est = w.estimated == true && pr == nil
            if let r = drawDimension(a: w.a, b: w.b, side: 1, gap: w.thickness / 2, color: est ? Palette.warnText : Palette.text, estimated: est) { dimLabels.append((r, w.id)) }
            // cotes en chaîne : bouts du mur et bords des portes / fenêtres, sur une 2e ligne
            if chain {
                var ts: [Double] = [0, w.length]
                for i in plan.items where i.wallID == w.id && i.kind.isOpening { ts += [max(i.t - i.width / 2, 0), min(i.t + i.width / 2, w.length)] }
                let u = Array(Set(ts.map { ($0 * 10).rounded() / 10 })).sorted()
                if u.count > 2 {
                    for k in 0..<(u.count - 1) { _ = drawDimension(a: w.point(at: u[k]), b: w.point(at: u[k + 1]), side: 1, gap: w.thickness / 2 + cm(24), color: Palette.dim) }
                }
            }
        }
        for i in plan.items {
            if let pr = pr {
                if i.kind == .outlet && !pr.outlets { continue }
                if i.kind == .lightSwitch && !pr.switches { continue }
                if i.kind == .lamp && !pr.lamps { continue }
            } else if !i.kind.isOpening && !Layer.items.isOn && !showElectric { continue }
            // filtre de l'électricité (v1.33) : le reste est estompé
            if pr == nil, !Electric.matches(i, editor.elecFilter, in: plan, rooms: rooms) {
                NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current?.cgContext.setAlpha(0.13)
                drawItem(i, plan: plan)
                NSGraphicsContext.restoreGraphicsState()
                continue
            }
            drawItem(i, plan: plan)
        }
        for r in rooms where pr?.areas ?? showAreas {
            let u = Norms.usage(of: r, in: plan, roomCount: rooms.count)
            drawRoomLabel(r, usage: u.guessed && u.0 == .autre ? nil : u.0.label)
        }
        if pr == nil { drawRoof(plan) }
        if pr.map({ $0.electric }) ?? showElectric { drawElectric(plan) }
        else if pr == nil {
            var sid: UUID? = editor.linking
            if sid == nil, case .item(let id)? = editor.selection { sid = id }
            if let sid = sid, let s = plan.items.first(where: { $0.id == sid }), s.kind == .lightSwitch { drawLinks(plan, s) }
        }
        if pr != nil { drawScaleBar(); return }
        if showNorms { drawNormMarks(plan) }

        if case let .drawWall(from, to) = drag {
            let w = Wall(a: from, b: to, thickness: plan.type.defaultThickness)
            drawWall(w, plan: plan, preview: true)
            drawDimension(a: from, b: to, side: 1, gap: w.thickness / 2, color: Palette.electric)
        }
        // coins : on voit qu'on peut les tirer
        if editor.tool == .select {
            var seen: [Pt] = []
            for w in plan.walls { for e in [w.a, w.b] where !seen.contains(where: { $0.dist(e) < 0.5 }) { seen.append(e) } }
            for e in seen {
                let v = toView(e)
                let c = NSBezierPath(ovalIn: CGRect(x: v.x - 3.5, y: v.y - 3.5, width: 7, height: 7))
                Palette.sheet.setFill(); c.fill()
                Palette.ink.setStroke(); c.lineWidth = 1.5; c.stroke()
            }
        }
        drawRoomPreview(plan)
        drawPrecise(plan)
        if printing == nil { drawHighlights(plan) }
        drawMeasure()
        drawScaleBar()
        drawHint(plan)
    }

    private func drawPenPreview(_ plan: Plan) {
        guard editor.tool == .wall || editor.tool == .room else { return }
        let chain = editor.tool == .wall ? penPoints : roomPoints
        guard let h = hover else { return }
        let q = infer(h, from: chain.last, shift: NSEvent.modifierFlags.contains(.shift))
        // lignes de repère
        for (a, b) in guides {
            let g = NSBezierPath(); g.move(to: toView(a)); g.line(to: toView(b))
            g.setLineDash([5, 4], count: 2, phase: 0); g.lineWidth = 1
            Palette.electric.withAlphaComponent(0.8).setStroke(); g.stroke()
        }
        // point visé
        let v = toView(q)
        let dot = NSBezierPath(ovalIn: CGRect(x: v.x - 4, y: v.y - 4, width: 8, height: 8))
        Palette.electric.setFill(); dot.fill()
        if editor.tool == .wall, let last = penPoints.last {
            let end = Precise.parse(typed, from: last, toward: q) ?? q
            let w = Wall(a: last, b: end, thickness: editor.penThickness)
            drawWall(w, plan: plan, preview: true)
            drawDimension(a: last, b: end, side: 1, gap: w.thickness / 2, color: Palette.electric)
            for (k, p) in penPoints.enumerated() {
                let pv = toView(p), r: CGFloat = k == 0 && penPoints.count >= 3 ? 7 : 4
                Palette.electric.setFill(); NSBezierPath(ovalIn: CGRect(x: pv.x - r, y: pv.y - r, width: 2 * r, height: 2 * r)).fill()
            }
        }
        // longueur tapée
        if !typed.isEmpty || !chain.isEmpty {
            let txt = Precise.label(typed)
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: typed.isEmpty ? .regular : .bold),
                                                        .foregroundColor: typed.isEmpty ? Palette.dim : Palette.ink]
            let sz = (txt as NSString).size(withAttributes: attrs)
            let r = CGRect(x: v.x + 14, y: v.y + 14, width: sz.width + 12, height: sz.height + 6)
            (typed.isEmpty ? Palette.panel.withAlphaComponent(0.9) : Palette.electric).setFill()
            NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4).fill()
            (txt as NSString).draw(at: CGPoint(x: r.minX + 6, y: r.minY + 3), withAttributes: attrs)
        }
    }

    private func drawRoomPreview(_ plan: Plan) {
        drawPenPreview(plan)
        guard editor.tool == .room else { return }
        var pts = roomPoints
        if let h = hover {
            pts.append(infer(h, from: pts.last, shift: NSEvent.modifierFlags.contains(.shift)))
        }
        for k in 0..<max(pts.count - 1, 0) {
            let w = Wall(a: pts[k], b: pts[k + 1], thickness: plan.type.defaultThickness)
            drawWall(w, plan: plan, preview: true)
            drawDimension(a: pts[k], b: pts[k + 1], side: 1, gap: w.thickness / 2, color: Palette.electric)
        }
        for (k, p) in pts.enumerated() {
            let v = toView(p)
            let r: CGFloat = k == 0 && roomPoints.count >= 3 ? 7 : 4
            let c = NSBezierPath(ovalIn: CGRect(x: v.x - r, y: v.y - r, width: 2 * r, height: 2 * r))
            Palette.electric.setFill(); c.fill()
        }
    }

    /// Une aide en haut du plan, selon ce qu'on est en train de faire.
    private func drawHint(_ plan: Plan) {
        let text: String
        if editor.tool == .room {
            text = roomPoints.count < 3
                ? "Clique chaque coin de la pièce. Maj = mur bien droit. Échap pour annuler."
                : "Reclique sur le premier point (ou Entrée, ou double-clic) pour fermer la pièce."
        } else if plan.walls.isEmpty {
            text = "Le plan est vide : outil Pièce (N) et clique chaque coin, ou clic droit → Pièce rectangulaire."
        } else if editor.tool == .wall {
            text = penPoints.isEmpty
                ? "Crayon (\(Editor.penStyles[editor.penStyle].name)) : clique le point de départ."
                : "Clique le point suivant, ou tape 350, 350<30 (angle) ou 120;-40 puis Entrée. Échap pour arrêter."
        } else if editor.tool.itemKind != nil && editor.tool != .lamp {
            text = "Clique sur un mur pour poser l'élément. Échap pour revenir à la sélection."
        } else if editor.tool == .lamp {
            text = "Clique où tu veux la lampe au plafond."
        } else if editor.tool == .arc {
            text = ["Arc : clique le point de départ.", "Clique le point d'arrivée.", "Clique un point du milieu de la courbe. Échap pour annuler."][min(arcPts.count, 2)]
        } else if editor.tool == .guide {
            text = guideA == nil ? "Ligne de construction : clique un premier point. Les murs s'accrochent aux lignes et à leurs croisements."
                                 : "Clique un deuxième point pour la direction. Échap pour annuler."
        } else if editor.tool == .measure {
            text = "Mètre : clique-glisse d'un point à un autre. Il s'accroche aux coins et aux murs. Maj = bien droit. Échap pour effacer."
        } else if plan.furniture.isEmpty {
            text = "Tire les coins pour donner sa forme à la pièce · double-clic sur un mur = nouveau coin · clic droit = ajouter un meuble"
        } else {
            return
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: Palette.text]
        let size = (text as NSString).size(withAttributes: attrs)
        let r = CGRect(x: bounds.midX - size.width / 2 - 14, y: 12, width: size.width + 28, height: size.height + 12)
        Palette.sheet.withAlphaComponent(0.96).setFill()
        NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        Palette.accent.withAlphaComponent(0.6).setStroke()
        let border = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: r.height / 2, yRadius: r.height / 2)
        border.lineWidth = 1; border.stroke()
        (text as NSString).draw(at: CGPoint(x: r.minX + 14, y: r.minY + 6), withAttributes: attrs)
    }

    /// L'autre version du plan, en pointillés rouges : ce qui a été enlevé ou déplacé saute aux yeux.
    /// L'étage du dessous, en gris clair, pour caler les murs et l'escalier.
    /// Fond de plan DXF importé : traits gris fins, à décalquer.
    /// Lignes de construction (v1.27) : droites infinies en tirets fins violets, jamais imprimées.
    private func drawGuides(_ plan: Plan) {
        let gs = Precise.guides(plan)
        guard !gs.isEmpty else { return }
        let violet = NSColor(calibratedRed: 0.55, green: 0.36, blue: 0.96, alpha: 0.7)
        let far = Double((bounds.width + bounds.height) / scale) * 2
        let c = toPlan(CGPoint(x: bounds.midX, y: bounds.midY))
        for (a, b) in gs {
            let u = (b - a) * (1 / a.dist(b))
            let t = (c.x - a.x) * u.x + (c.y - a.y) * u.y
            let path = NSBezierPath()
            path.move(to: toView(a + u * (t - far)))
            path.line(to: toView(a + u * (t + far)))
            let dash: [CGFloat] = [8, 3, 2, 3]
            path.setLineDash(dash, count: 4, phase: 0)
            path.lineWidth = 1
            violet.setStroke(); path.stroke()
        }
    }

    /// Repère d'accrochage (carré, triangle, croix…) avec son nom, et aperçus des outils Arc et Ligne de construction.
    private func drawPrecise(_ plan: Plan) {
        let tool = editor.tool
        guard [Tool.wall, .arc, .guide, .measure].contains(tool), let h = hover else { return }
        let shift = NSEvent.modifierFlags.contains(.shift)
        var from: Pt? = nil
        if tool == .guide { from = guideA } else if tool == .arc { from = arcPts.last } else if tool == .wall { from = penPoints.last }
        let q = infer(h, from: from, shift: shift)
        let violet = NSColor(calibratedRed: 0.55, green: 0.36, blue: 0.96, alpha: 1)
        if tool == .guide, let a = guideA {
            let path = NSBezierPath(); path.move(to: toView(a)); path.line(to: toView(q))
            let dash: [CGFloat] = [8, 3, 2, 3]
            path.setLineDash(dash, count: 4, phase: 0); path.lineWidth = 1.2
            violet.setStroke(); path.stroke()
        }
        if tool == .arc, !arcPts.isEmpty {
            let pts = arcPts.count == 1 ? [arcPts[0], q] : Precise.arc(arcPts[0], q, arcPts[1])
            let path = NSBezierPath()
            for (k, p) in pts.enumerated() { if k == 0 { path.move(to: toView(p)) } else { path.line(to: toView(p)) } }
            path.lineWidth = max(CGFloat(editor.penThickness) * scale, 2)
            path.lineCapStyle = .round; path.lineJoinStyle = .round
            Palette.accent.withAlphaComponent(0.45).setStroke(); path.stroke()
            for p in arcPts {
                let v = toView(p)
                Palette.accent.setFill(); NSBezierPath(ovalIn: CGRect(x: v.x - 4, y: v.y - 4, width: 8, height: 8)).fill()
            }
        }
        if tool == .arc || tool == .guide {
            let v = toView(q)
            Palette.accent.setFill(); NSBezierPath(ovalIn: CGRect(x: v.x - 3.5, y: v.y - 3.5, width: 7, height: 7)).fill()
        }
        guard let k = snapHit else { return }
        if k.kind == .end && tool == .wall { return }
        drawSnapMark(k.p, k.kind)
    }

    private func drawSnapMark(_ p: Pt, _ kind: SnapKind) {
        let v = toView(p)
        let red = NSColor(calibratedRed: 0.90, green: 0.28, blue: 0.30, alpha: 1)
        let m = NSBezierPath()
        switch kind {
        case .end:
            m.appendRect(CGRect(x: v.x - 5, y: v.y - 5, width: 10, height: 10))
        case .mid:
            m.move(to: CGPoint(x: v.x, y: v.y - 6))
            m.line(to: CGPoint(x: v.x + 6, y: v.y + 5))
            m.line(to: CGPoint(x: v.x - 6, y: v.y + 5))
            m.close()
        case .inter:
            m.move(to: CGPoint(x: v.x - 5, y: v.y - 5)); m.line(to: CGPoint(x: v.x + 5, y: v.y + 5))
            m.move(to: CGPoint(x: v.x + 5, y: v.y - 5)); m.line(to: CGPoint(x: v.x - 5, y: v.y + 5))
        case .perp:
            m.move(to: CGPoint(x: v.x - 6, y: v.y + 5)); m.line(to: CGPoint(x: v.x + 6, y: v.y + 5))
            m.move(to: CGPoint(x: v.x - 2, y: v.y + 5)); m.line(to: CGPoint(x: v.x - 2, y: v.y - 6))
        case .on, .guide:
            m.appendOval(in: CGRect(x: v.x - 5, y: v.y - 5, width: 10, height: 10))
        }
        m.lineWidth = 1.6
        red.setStroke(); m.stroke()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: red]
        let txt = kind.label as NSString
        let sz = txt.size(withAttributes: attrs)
        Palette.sheet.withAlphaComponent(0.92).setFill()
        CGRect(x: v.x + 9, y: v.y - 18, width: sz.width + 8, height: sz.height + 2).fill()
        txt.draw(at: CGPoint(x: v.x + 13, y: v.y - 17), withAttributes: attrs)
    }

    /// Parcelle (tirets verts, longueur des côtés), reculs de la maison, pente du terrain et nord (v1.26).
    private func drawTerrain(_ plan: Plan, _ t: Terrain) {
        let pts = t.points
        guard pts.count >= 3 else { return }
        let green = NSColor(calibratedRed: 0.18, green: 0.55, blue: 0.34, alpha: 1)
        let path = NSBezierPath()
        for (k, p) in pts.enumerated() { if k == 0 { path.move(to: toView(p)) } else { path.line(to: toView(p)) } }
        path.close()
        NSColor(calibratedRed: 0.5, green: 0.69, blue: 0.41, alpha: 0.10).setFill(); path.fill()
        path.setLineDash([10, 4, 2, 4], count: 4, phase: 0); path.lineWidth = 1.6; green.setStroke(); path.stroke()
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        func text(_ s: String, at v: CGPoint, color: NSColor = green, box: Bool = false) {
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            let sz = (s as NSString).size(withAttributes: attrs)
            if box { Palette.sheet.withAlphaComponent(0.9).setFill(); NSBezierPath(roundedRect: CGRect(x: v.x - sz.width / 2 - 3, y: v.y - sz.height / 2 - 1, width: sz.width + 6, height: sz.height + 2), xRadius: 3, yRadius: 3).fill() }
            (s as NSString).draw(at: CGPoint(x: v.x - sz.width / 2, y: v.y - sz.height / 2), withAttributes: attrs)
        }
        func fr(_ v: Double) -> String { String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") }
        let n = Double(pts.count)
        let c = Pt(x: pts.map(\.x).reduce(0, +) / n, y: pts.map(\.y).reduce(0, +) / n)
        for i in pts.indices {
            let a = pts[i], b = pts[(i + 1) % pts.count], L = a.dist(b)
            guard CGFloat(L) * scale >= 40 else { continue }
            let mid = Pt(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), nn = Pt(x: (b.y - a.y) / L, y: -(b.x - a.x) / L)
            let out: Double = (mid.x - c.x) * nn.x + (mid.y - c.y) * nn.y >= 0 ? 1 : -1
            text(fr(L / 100) + " m", at: toView(mid + nn * (out * 14 / Double(scale))))
        }
        for s in Terrains.setbacks(plan, t) where s.d >= 1 && CGFloat(s.d) * scale >= 26 {
            let a = toView(s.from), b = toView(s.to)
            let l = NSBezierPath(); l.move(to: a); l.line(to: b); l.setLineDash([3, 3], count: 2, phase: 0); l.lineWidth = 1
            green.withAlphaComponent(0.8).setStroke(); l.stroke()
            for q in [a, b] { green.setFill(); NSBezierPath(ovalIn: CGRect(x: q.x - 2.2, y: q.y - 2.2, width: 4.4, height: 4.4)).fill() }
            text("recul " + fr(s.d / 100) + " m", at: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), box: true)
        }
        let top = pts.min { $0.y < $1.y }!, tv = toView(c)
        let area = t.area ?? Terrains.area(pts) / 10000
        let ly = toView(Pt(x: c.x, y: top.y)).y + 16
        text((t.ref ?? "Parcelle") + " · \(Int(area.rounded())) m²", at: CGPoint(x: tv.x, y: ly))
        if t.slope != 0 {
            let a = t.slopeDir * .pi / 180, d = CGPoint(x: sin(a), y: -cos(a)), L: CGFloat = 46
            let p0 = CGPoint(x: tv.x - d.x * L / 2, y: ly + 40 - d.y * L / 2), p1 = CGPoint(x: p0.x + d.x * L, y: p0.y + d.y * L)
            let ar = NSBezierPath(); ar.move(to: p0); ar.line(to: p1); ar.lineWidth = 2; green.setStroke(); ar.stroke()
            let head = NSBezierPath(); head.move(to: p1)
            head.line(to: CGPoint(x: p1.x - d.x * 9 - d.y * 5, y: p1.y - d.y * 9 + d.x * 5)); head.line(to: CGPoint(x: p1.x - d.x * 9 + d.y * 5, y: p1.y - d.y * 9 - d.x * 5)); head.close()
            green.setFill(); head.fill()
            text("pente " + NumberField.text(t.slope) + " %", at: CGPoint(x: (p0.x + p1.x) / 2, y: max(p0.y, p1.y) + 12))
        }
        // nord
        let nx = bounds.maxX - 34, ny: CGFloat = 40
        let north = NSBezierPath(); north.move(to: CGPoint(x: nx, y: ny - 16)); north.line(to: CGPoint(x: nx + 7, y: ny + 6)); north.line(to: CGPoint(x: nx, y: ny + 1)); north.line(to: CGPoint(x: nx - 7, y: ny + 6)); north.close()
        Palette.ink.setFill(); north.fill()
        text("N", at: CGPoint(x: nx, y: ny - 24), color: Palette.ink)
    }

    private func drawUnderlay(_ segs: [[Double]]) {
        let path = NSBezierPath()
        for q in segs where q.count == 4 { path.move(to: toView(Pt(x: q[0], y: q[1]))); path.line(to: toView(Pt(x: q[2], y: q[3]))) }
        Palette.dim.withAlphaComponent(0.55).setStroke(); path.lineWidth = 1; path.stroke()
    }

    private func drawLevelBelow(_ below: Plan) {
        for w in below.walls {
            let n = w.normal * (w.thickness / 2)
            let path = NSBezierPath()
            path.move(to: toView(w.a + n)); path.line(to: toView(w.b + n)); path.line(to: toView(w.b - n)); path.line(to: toView(w.a - n)); path.close()
            Palette.dim.withAlphaComponent(0.12).setFill(); path.fill()
            Palette.dim.withAlphaComponent(0.45).setStroke(); path.lineWidth = 1; path.setLineDash([4, 3], count: 2, phase: 0); path.stroke()
        }
        for f in below.furniture where f.shape == .stairs {
            let path = NSBezierPath()
            for (k, c) in f.corners.enumerated() { if k == 0 { path.move(to: toView(c)) } else { path.line(to: toView(c)) } }
            path.close()
            Palette.accent.withAlphaComponent(0.6).setStroke(); path.lineWidth = 1.5; path.setLineDash([4, 3], count: 2, phase: 0); path.stroke()
        }
        let t = "Étage du dessous : \(below.name)" as NSString
        t.draw(at: CGPoint(x: 14, y: bounds.maxY - 40), withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: Palette.dim])
    }

    /// Le toit vu de dessus : débord en pointillés et faîtage.
    private func drawRoof(_ plan: Plan) {
        guard let kind = plan.roof, let b = plan.bounds else { return }
        let over = 30.0 + (plan.walls.map(\.thickness).max() ?? 15) / 2
        let x0 = b.min.x - over, x1 = b.max.x + over, y0 = b.min.y - over, y1 = b.max.y + over
        let rect = NSBezierPath()
        rect.move(to: toView(Pt(x: x0, y: y0))); rect.line(to: toView(Pt(x: x1, y: y0))); rect.line(to: toView(Pt(x: x1, y: y1))); rect.line(to: toView(Pt(x: x0, y: y1))); rect.close()
        let roofColor = NSColor(calibratedRed: 0.61, green: 0.29, blue: 0.20, alpha: 1)
        roofColor.withAlphaComponent(0.7).setStroke(); rect.lineWidth = 1.2; rect.setLineDash([8, 4], count: 2, phase: 0); rect.stroke()
        guard kind != "plat" else { return }
        let alongX = (x1 - x0) >= (y1 - y0)
        let half = alongX ? (y1 - y0) / 2 : (x1 - x0) / 2
        let inset = kind == "quatre-pans" ? half : 0
        let cx = (x0 + x1) / 2, cy = (y0 + y1) / 2
        let r1 = alongX ? Pt(x: x0 + inset, y: cy) : Pt(x: cx, y: y0 + inset)
        let r2 = alongX ? Pt(x: x1 - inset, y: cy) : Pt(x: cx, y: y1 - inset)
        let ridge = NSBezierPath(); ridge.lineWidth = 1.2
        ridge.move(to: toView(r1)); ridge.line(to: toView(r2))
        if inset > 0 {
            for (c, r) in [(Pt(x: x0, y: y0), r1), (Pt(x: x0, y: y1), r1), (Pt(x: x1, y: y0), r2), (Pt(x: x1, y: y1), r2)] {
                ridge.move(to: toView(c)); ridge.line(to: toView(r))
            }
        }
        ridge.setLineDash([8, 4], count: 2, phase: 0); ridge.stroke()
    }

    private func drawGhost(_ other: Plan, current: Plan) {
        let red = NSColor.systemRed
        for w in other.walls {
            // un mur identique dans la version affichée n'est pas redessiné
            if current.walls.contains(where: { ($0.a.dist(w.a) < 1 && $0.b.dist(w.b) < 1) || ($0.a.dist(w.b) < 1 && $0.b.dist(w.a) < 1) }) { continue }
            let n = w.normal * (w.thickness / 2)
            let path = NSBezierPath()
            path.move(to: toView(w.a + n)); path.line(to: toView(w.b + n)); path.line(to: toView(w.b - n)); path.line(to: toView(w.a - n)); path.close()
            red.withAlphaComponent(0.08).setFill(); path.fill()
            red.withAlphaComponent(0.8).setStroke(); path.lineWidth = 1.5; path.setLineDash([6, 4], count: 2, phase: 0); path.stroke()
        }
        for f in other.furniture where !current.furniture.contains(where: { $0.pos.dist(f.pos) < 1 && $0.model == f.model }) {
            let path = NSBezierPath()
            for (k, p) in f.corners.enumerated() { if k == 0 { path.move(to: toView(p)) } else { path.line(to: toView(p)) } }
            path.close()
            red.withAlphaComponent(0.6).setStroke(); path.lineWidth = 1; path.setLineDash([4, 3], count: 2, phase: 0); path.stroke()
        }
        // nouveaux murs de la version affichée : soulignés en vert
        for w in current.walls where !other.walls.contains(where: { ($0.a.dist(w.a) < 1 && $0.b.dist(w.b) < 1) || ($0.a.dist(w.b) < 1 && $0.b.dist(w.a) < 1) }) {
            let n = w.normal * (w.thickness / 2 + cm(3))
            let path = NSBezierPath()
            path.move(to: toView(w.a + n)); path.line(to: toView(w.b + n)); path.line(to: toView(w.b - n)); path.line(to: toView(w.a - n)); path.close()
            NSColor.systemGreen.withAlphaComponent(0.25).setFill(); path.fill()
        }
        let name = other.versionName ?? "autre version"
        let text = "Comparaison avec « \(name) » : en rouge ce qui n'est plus là, en vert ce qui est nouveau" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: red]
        let sz = text.size(withAttributes: attrs)
        let r = CGRect(x: 14, y: 12, width: sz.width + 16, height: sz.height + 8)
        Palette.sheet.withAlphaComponent(0.92).setFill(); NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
        text.draw(at: CGPoint(x: r.minX + 8, y: r.minY + 4), withAttributes: attrs)
    }

    /// Le mètre : un trait avec la distance, et l'angle s'il n'est pas droit.
    private func drawMeasure() {
        guard let (a, b) = measure, a.dist(b) > 0.5 else { return }
        let va = toView(a), vb = toView(b)
        let line = NSBezierPath(); line.move(to: va); line.line(to: vb)
        Palette.accent.setStroke(); line.lineWidth = 2; line.stroke()
        for v in [va, vb] { let d = NSBezierPath(ovalIn: CGRect(x: v.x - 4, y: v.y - 4, width: 8, height: 8)); Palette.sheet.setFill(); d.fill(); Palette.accent.setStroke(); d.lineWidth = 2; d.stroke() }
        var text = format(a.dist(b))
        let ang = atan2(b.y - a.y, b.x - a.x) * 180 / .pi
        let r90 = (ang / 90).rounded() * 90
        if abs(ang - r90) > 0.3 { text += String(format: " · %.1f°", abs(ang)).replacingOccurrences(of: ".", with: ",") }
        let dx = abs(b.x - a.x), dy = abs(b.y - a.y)
        if dx > 1 && dy > 1 { text += "  (↔ \(format(dx)) · ↕ \(format(dy)))" }
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold), .foregroundColor: NSColor.white]
        let sz = (text as NSString).size(withAttributes: attrs)
        let mid = CGPoint(x: (va.x + vb.x) / 2, y: (va.y + vb.y) / 2 - 16)
        let r = CGRect(x: mid.x - sz.width / 2 - 7, y: mid.y - sz.height / 2 - 3, width: sz.width + 14, height: sz.height + 6)
        Palette.accent.setFill(); NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
        (text as NSString).draw(at: CGPoint(x: r.minX + 7, y: r.minY + 3), withAttributes: attrs)
    }

    /// Un petit triangle d'alerte là où la norme n'est pas respectée (le texte s'affiche au survol).
    private func drawNormMarks(_ plan: Plan) {
        normMarks = []
        var placed: [CGPoint] = []
        for issue in Norms.check(plan) where issue.level > 0 {
            guard let at = issue.at else { continue }
            var v = toView(at)
            v.x += 24; v.y -= 30
            while placed.contains(where: { $0.distance(to: v) < 16 }) { v.x += 18 }
            placed.append(v)
            let tri = NSBezierPath()
            tri.move(to: CGPoint(x: v.x, y: v.y - 8)); tri.line(to: CGPoint(x: v.x + 8, y: v.y + 6)); tri.line(to: CGPoint(x: v.x - 8, y: v.y + 6)); tri.close()
            (issue.level == 2 ? NSColor.systemRed : NSColor.systemOrange).setFill(); tri.fill()
            let bang: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .heavy), .foregroundColor: NSColor.white]
            ("!" as NSString).draw(at: CGPoint(x: v.x - 2, y: v.y - 5), withAttributes: bang)
            normMarks.append((CGRect(x: v.x - 9, y: v.y - 9, width: 18, height: 17), issue.text))
        }
    }
    /// Où sont les alertes des normes (pour afficher leur texte au survol).
    private(set) var normMarks: [(CGRect, String)] = []

    private func drawRoomLabel(_ r: Room, usage: String? = nil) {
        let c = toView(r.center)
        if let u = usage {
            // v1.35 : nom de la pièce en casse normale, couleur encre (le bleu reste pour la sélection et les actions)
            let ua: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: Palette.ink,
                                                     .strokeColor: Palette.sheet, .strokeWidth: NSNumber(value: -3)]
            let us = (u as NSString).size(withAttributes: ua)
            (u as NSString).draw(at: CGPoint(x: c.x - us.width / 2, y: c.y - 15 - us.height - 2), withAttributes: ua)
        }
        let a = String(format: "%.2f m²", r.area).replacingOccurrences(of: ".", with: ",")
        let p = String(format: "%.2f m", r.perimeter).replacingOccurrences(of: ".", with: ",")
        let big: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .bold), .foregroundColor: Palette.ink.withAlphaComponent(0.85)]
        let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: Palette.dim]
        let s1 = (a as NSString).size(withAttributes: big)
        let s2 = ("périmètre \(p)" as NSString).size(withAttributes: small)
        (a as NSString).draw(at: CGPoint(x: c.x - s1.width / 2, y: c.y - s1.height), withAttributes: big)
        ("périmètre \(p)" as NSString).draw(at: CGPoint(x: c.x - s2.width / 2, y: c.y + 1), withAttributes: small)
    }

    private func drawFurniture(_ f: Furniture) {
        let selected = sel == .furniture(f.id)
        let col = Materials.color(f.color).color
        func poly(_ pts: [Pt]) -> NSBezierPath {
            let path = NSBezierPath()
            for (k, p) in pts.enumerated() { if k == 0 { path.move(to: toView(p)) } else { path.line(to: toView(p)) } }
            path.close(); return path
        }
        func rect(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) -> NSBezierPath {
            poly([f.world(x0, y0), f.world(x1, y0), f.world(x1, y1), f.world(x0, y1)])
        }
        let w = f.width / 2, d = f.depth / 2
        let body = poly(f.corners)
        if f.shape == .column || f.shape == .beam {
            if f.shape == .column {
                // poteau : plein, comme un mur coupé
                (selected ? Palette.accent : Palette.ink.withAlphaComponent(0.88)).setFill(); body.fill()
                (selected ? Palette.accentLight : Palette.ink).setStroke()
            } else {
                // poutre : au-dessus du plan de coupe → contour en tirets
                col.withAlphaComponent(0.12).setFill(); body.fill()
                (selected ? Palette.accent : Palette.ink).setStroke()
                body.setLineDash([7, 4], count: 2, phase: 0)
            }
            body.lineWidth = selected ? 2 : 1.2
            body.stroke()
            return
        }
        (f.shape == .rug ? col.withAlphaComponent(0.35) : col.withAlphaComponent(0.55)).setFill()
        body.fill()
        let line = selected ? Palette.accent : Palette.ink.withAlphaComponent(0.7)
        line.setStroke()
        body.lineWidth = selected ? 2 : 1
        if f.shape == .rug { body.setLineDash([4, 3], count: 2, phase: 0) }
        body.stroke()
        // petits détails pour reconnaître le meuble
        let detail = NSBezierPath(); detail.lineWidth = 1
        switch f.shape {
        case .bed:
            let pw = min(f.width * 0.42, 70), ph = min(f.depth * 0.13, 30)
            if f.width > 110 {
                detail.append(rect(-w + 8, -d + 6, -w + 8 + pw, -d + 6 + ph))
                detail.append(rect(w - 8 - pw, -d + 6, w - 8, -d + 6 + ph))
            } else {
                detail.append(rect(-pw / 2 - 10, -d + 6, pw / 2 + 10, -d + 6 + ph))
            }
            detail.move(to: toView(f.world(-w, -d + f.depth * 0.3))); detail.line(to: toView(f.world(w, -d + f.depth * 0.3)))
        case .sofa, .armchair:
            detail.append(rect(-w, -d, w, -d + f.depth * 0.25))
            detail.append(rect(-w, -d, -w + 12, d)); detail.append(rect(w - 12, -d, w, d))
        case .cabinet, .fridge, .nightstand:
            detail.move(to: toView(f.world(-w, d - 4))); detail.line(to: toView(f.world(w, d - 4)))
        case .bathtub, .sink, .shower:
            detail.append(rect(-w + 6, -d + 6, w - 6, d - 6))
        case .toilet:
            detail.append(rect(-w, -d, w, -d + f.depth * 0.25))
        case .stairs:
            // une ligne par marche + flèche « monte » vers le haut de l'escalier (côté -y)
            let n = max(2, Int((f.height / 18).rounded()))
            for k in 1..<n {
                let y = d - f.depth * Double(k) / Double(n)
                detail.move(to: toView(f.world(-w, y))); detail.line(to: toView(f.world(w, y)))
            }
            detail.move(to: toView(f.world(0, d - 10))); detail.line(to: toView(f.world(0, -d + 12)))
            detail.move(to: toView(f.world(-10, -d + 26))); detail.line(to: toView(f.world(0, -d + 12))); detail.line(to: toView(f.world(10, -d + 26)))
        case .desk, .table:
            detail.append(rect(-w + 3, -d + 3, w - 3, d - 3))
        default: break
        }
        detail.stroke()
        // nom au centre
        guard px(min(f.width, f.depth)) > 26, printing?.furnitureNames ?? true else { return }
        let c = toView(f.pos)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .semibold), .foregroundColor: Palette.ink]
        let label = (f.name.components(separatedBy: " ").first ?? f.name) as NSString
        let sz = label.size(withAttributes: attrs)
        if sz.width < px(max(f.width, f.depth)) { label.draw(at: CGPoint(x: c.x - sz.width / 2, y: c.y - sz.height / 2), withAttributes: attrs) }
        if selected {
            drawDimension(a: f.corners[0], b: f.corners[1], side: 1, gap: 0, color: Palette.electric)
            drawDimension(a: f.corners[1], b: f.corners[2], side: 1, gap: 0, color: Palette.electric)
        }
    }

    private func drawGrid() {
        let lo = toPlan(.zero), hi = toPlan(CGPoint(x: bounds.maxX, y: bounds.maxY))
        func lines(every step: Double, color: NSColor) {
            guard px(step) >= 6 else { return }
            let path = NSBezierPath()
            var x = (lo.x / step).rounded(.down) * step
            while x <= hi.x { let v = toView(Pt(x: x, y: 0)).x; path.move(to: CGPoint(x: v, y: 0)); path.line(to: CGPoint(x: v, y: bounds.maxY)); x += step }
            var y = (lo.y / step).rounded(.down) * step
            while y <= hi.y { let v = toView(Pt(x: 0, y: y)).y; path.move(to: CGPoint(x: 0, y: v)); path.line(to: CGPoint(x: bounds.maxX, y: v)); y += step }
            color.setStroke(); path.lineWidth = 1; path.stroke()
        }
        lines(every: 10, color: Palette.accent.withAlphaComponent(0.05))
        lines(every: 100, color: Palette.accent.withAlphaComponent(0.16))
    }

    private func wallPolygon(_ w: Wall, from t0: Double, to t1: Double, extend: Bool) -> NSBezierPath {
        let e = extend ? w.thickness / 2 : 0
        let s = w.point(at: t0) - w.dir * (t0 <= 0 ? e : 0)
        let f = w.point(at: t1) + w.dir * (t1 >= w.length ? e : 0)
        let n = w.normal * (w.thickness / 2)
        let path = NSBezierPath()
        path.move(to: toView(s + n)); path.line(to: toView(f + n)); path.line(to: toView(f - n)); path.line(to: toView(s - n)); path.close()
        return path
    }

    private func drawWall(_ w: Wall, plan: Plan, preview: Bool = false, hatch: Bool = false, couches: Bool = false) {
        let selected = sel == .wall(w.id)
        let path = wallPolygon(w, from: 0, to: w.length, extend: true)
        if couches, let layers = w.layers, !layers.isEmpty, !preview, !selected {
            // mur en couches (v1.23) : une bande de couleur par matière, de l'extérieur vers l'intérieur
            Palette.sheet.setFill(); path.fill()
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            let d = w.dir, n = w.normal, ext = w.thickness * 2
            let tot = Structure.total(layers), k = tot > 0 ? w.thickness / tot : 1
            let a = w.a - d * ext, b = w.b + d * ext
            var o = w.thickness / 2
            for l in layers {
                let o2 = o - l.thickness * k
                let band = NSBezierPath()
                band.move(to: toView(a + n * o)); band.line(to: toView(b + n * o))
                band.line(to: toView(b + n * o2)); band.line(to: toView(a + n * o2)); band.close()
                Structure.color(l).setFill(); band.fill()
                Palette.ink.withAlphaComponent(0.45).setStroke(); band.lineWidth = 0.6; band.stroke()
                o = o2
            }
            NSGraphicsContext.restoreGraphicsState()
            Palette.ink.setStroke(); path.lineWidth = 1.2; path.stroke()
            return
        }
        if hatch && !preview && !selected {
            // murs hachurés (convention des plans de pro) : fond blanc, traits à 45°, contour
            Palette.sheet.setFill(); path.fill()
            NSGraphicsContext.saveGraphicsState()
            path.addClip()
            let b = path.bounds
            let lines = NSBezierPath()
            var c = b.minX - b.height
            while c < b.maxX { lines.move(to: CGPoint(x: c, y: b.maxY)); lines.line(to: CGPoint(x: c + b.height, y: b.minY)); c += 5 }
            Palette.ink.setStroke(); lines.lineWidth = 0.7; lines.stroke()
            NSGraphicsContext.restoreGraphicsState()
            Palette.ink.setStroke(); path.lineWidth = 1.2; path.stroke()
            return
        }
        (preview ? Palette.accent.withAlphaComponent(0.5) : (selected ? Palette.accent : Palette.ink)).setFill()
        path.fill()
        if selected {
            Palette.accentLight.setStroke(); path.lineWidth = 2; path.stroke()
            for e in [w.a, w.b] {
                let v = toView(e)
                let r = NSBezierPath(ovalIn: CGRect(x: v.x - 5, y: v.y - 5, width: 10, height: 10))
                Palette.accent.setFill(); r.fill()
            }
            // le côté choisi dans le panneau pour la couleur (v1.32) : une bande orange de ce côté
            if Inspector.wallSide != 0 {
                let n = w.normal * (Inspector.wallSide * (w.thickness / 2 + 6))
                let band = NSBezierPath(); band.move(to: toView(w.a + n)); band.line(to: toView(w.b + n))
                NSColor(calibratedRed: 0.94, green: 0.55, blue: 0, alpha: 1).setStroke(); band.lineWidth = 4; band.lineCapStyle = .round; band.stroke()
            }
        }
    }

    private func drawOpenings(on w: Wall, plan: Plan) {
        for i in plan.items where i.wallID == w.id && i.kind.isOpening {
            let t0 = max(i.t - i.width / 2, 0), t1 = min(i.t + i.width / 2, w.length)
            let gap = wallPolygon(w, from: t0, to: t1, extend: false)
            Palette.sheet.setFill(); gap.fill()
            let selected = sel == .item(i.id)
            let color = selected ? Palette.accent : Palette.ink
            color.setStroke()
            let n = w.normal * (w.thickness / 2)
            if i.kind == .window {
                // fenêtre : symbole selon son type (battante, oscillo, soufflet, coulissante, fixe, porte-fenêtre, baie), v1.58
                _ = n
                for part in Windows.symbol(w, i) {
                    let path = NSBezierPath()
                    for (k, q) in part.pts.enumerated() { if k == 0 { path.move(to: toView(q)) } else { path.line(to: toView(q)) } }
                    path.lineWidth = part.style == .frame ? 1.5 : 1
                    if part.style == .arc { path.setLineDash([4, 3], count: 2, phase: 0) }
                    if part.style == .hidden { path.setLineDash([3, 3], count: 2, phase: 0) }
                    color.setStroke(); path.stroke()
                }
            } else {
                // porte : symbole selon son type (battant, double, coulissante, galandage, pliante, garage), v1.50
                for part in Doors.symbol(w, i) {
                    let path = NSBezierPath()
                    for (k, q) in part.pts.enumerated() { if k == 0 { path.move(to: toView(q)) } else { path.line(to: toView(q)) } }
                    if part.style == .cut { path.close(); Palette.sheet.setFill(); path.fill(); continue }
                    path.lineWidth = part.style == .leaf ? 2 : 1
                    if part.style == .arc { path.setLineDash([4, 3], count: 2, phase: 0) }
                    if part.style == .hidden { path.setLineDash([6, 4], count: 2, phase: 0) }
                    color.setStroke(); path.stroke()
                }
            }
            if selected { drawDimension(a: w.point(at: t0), b: w.point(at: t1), side: -1, gap: w.thickness / 2, color: Palette.electric) }
        }
    }

    private func drawItem(_ i: Item, plan: Plan) {
        let selected = sel == .item(i.id)
        let color = selected ? Palette.accent : Palette.electric
        // symboles électriques normalisés (NF EN 60617), v1.30, comme sur le site
        guard i.kind != .door, i.kind != .window, let sym = ElecSymbols.of(i) else { return }
        let lw: CGFloat = selected ? 2 : 1.6
        if i.kind == .lamp {
            // type de lampe (v1.58) : réglette et ruban à leur longueur, applique et hublot tournés vers leur mur
            if let ln = Lights.planLine(i) {
                let a = toView(ln.a), b = toView(ln.b)
                let halo = NSBezierPath(); halo.move(to: a); halo.line(to: b); halo.lineWidth = 9; halo.lineCapStyle = .round
                Palette.electric.withAlphaComponent(0.18).setStroke(); halo.stroke()
                let bar = NSBezierPath(); bar.move(to: a); bar.line(to: b); bar.lineWidth = selected ? 2.5 : 2; bar.lineCapStyle = .round
                if ln.dashed { bar.setLineDash([5, 4], count: 2, phase: 0) }
                color.setStroke(); bar.stroke()
            }
            if let wf = Lights.wallOf(plan, i) {
                let v = toView(wf.face), o = toView(wf.face + wf.n)
                let dx = o.x - v.x, dy = o.y - v.y, l = max((dx * dx + dy * dy).squareRoot(), 0.001)
                let nx = dx / l, ny = dy / l, k: CGFloat = 0.8
                ElecSymbols.draw(sym.ops, at: CGPoint(x: v.x + nx * 12 * k, y: v.y + ny * 12 * k), scale: k, rotation: atan2(nx, -ny), color: color, width: lw)
                return
            }
            let v = toView(i.pos)
            let k: CGFloat = sym.id == "spot" && i.isSpot ? 0.75 : 0.95
            let r: CGFloat = (sym.id == "spot" ? 6 : 9) * k
            Palette.electric.withAlphaComponent(0.16).setFill()
            NSBezierPath(ovalIn: CGRect(x: v.x - r, y: v.y - r, width: 2 * r, height: 2 * r)).fill()
            ElecSymbols.draw(sym.ops, at: v, scale: k, rotation: 0, color: color, width: lw)
            return
        }
        guard let w = plan.wall(i.wallID) else { return }
        let base = w.point(at: i.t) + w.normal * (i.side * w.thickness / 2)
        let v = toView(base)
        let out = toView(base + w.normal * (i.side * 1))
        let dx = out.x - v.x, dy = out.y - v.y
        let l = max((dx * dx + dy * dy).squareRoot(), 0.001)
        let nx = dx / l, ny = dy / l, k: CGFloat = 0.8
        // le raccordement du symbole (en bas, y = 12) touche la face du mur
        ElecSymbols.draw(sym.ops, at: CGPoint(x: v.x + nx * 12 * k, y: v.y + ny * 12 * k), scale: k, rotation: atan2(nx, -ny), color: color, width: lw)
    }

    /// Une cote : trait parallèle au mur, petits traits aux bouts, et la longueur en cm.
    @discardableResult
    private func drawDimension(a: Pt, b: Pt, side: Double, gap: Double, color: NSColor, estimated: Bool = false) -> CGRect? {
        let len = a.dist(b)
        guard len > 1 else { return nil }
        let dir = (b - a) * (1 / len)
        let n = Pt(x: dir.y, y: -dir.x) * side
        let off = gap + cm(16)
        let p1 = toView(a + n * off), p2 = toView(b + n * off)
        let path = NSBezierPath()
        path.move(to: p1); path.line(to: p2)
        for (p, q) in [(a, p1), (b, p2)] {
            let s = toView(p + n * (gap + cm(4)))
            path.move(to: s); path.line(to: CGPoint(x: q.x + (q.x - s.x) * 0.3, y: q.y + (q.y - s.y) * 0.3))
        }
        color.withAlphaComponent(0.7).setStroke(); path.lineWidth = estimated ? 1.5 : 1
        if estimated { path.setLineDash([4, 3], count: 2, phase: 0) }
        path.stroke()
        guard px(len) > 30 else { return nil }
        let text = estimated ? "≈ " + format(len) + " ?" : format(len)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: color]
        let size = (text as NSString).size(withAttributes: attrs)
        let mid = CGPoint(x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2)
        let nv = toView(a + n * (off + 1)), base = toView(a + n * off)
        let push = CGPoint(x: (nv.x - base.x), y: (nv.y - base.y))
        let pl = max((push.x * push.x + push.y * push.y).squareRoot(), 0.001)
        let c = CGPoint(x: mid.x + push.x / pl * 10, y: mid.y + push.y / pl * 10)
        let r = CGRect(x: c.x - size.width / 2 - 3, y: c.y - size.height / 2, width: size.width + 6, height: size.height)
        Palette.sheet.withAlphaComponent(0.85).setFill(); NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3).fill()
        (text as NSString).draw(at: CGPoint(x: r.minX + 3, y: r.minY), withAttributes: attrs)
        return r
    }

    private func format(_ cm: Double) -> String {
        let v = (cm * 10).rounded() / 10
        return v == v.rounded() ? "\(safeInt(v)) cm" : String(format: "%.1f cm", v)
    }

    /// Plan électrique : chaque élément entouré de la couleur de son circuit, les interrupteurs reliés
    /// à leurs lampes (pointillés), et la légende des circuits en haut à gauche.
    /// Les lampes qu'allume un interrupteur (et, en mode « relier », les lampes à cliquer).
    private func drawLinks(_ plan: Plan, _ s: Item) {
        let a = toView(Norms.point(of: s, in: plan))
        for l in plan.items where l.kind == .lamp {
            let on = (s.controls ?? []).contains(l.id)
            let b = toView(Norms.point(of: l, in: plan))
            if on {
                let mid = CGPoint(x: (a.x + b.x) / 2 - (b.y - a.y) * 0.15, y: (a.y + b.y) / 2 + (b.x - a.x) * 0.15)
                let p = NSBezierPath(); p.move(to: a); p.curve(to: b, controlPoint1: mid, controlPoint2: mid)
                Palette.accent.setStroke(); p.lineWidth = 1.8; p.setLineDash([5, 3], count: 2, phase: 0); p.stroke()
            }
            if editor.linking != nil {
                let r: CGFloat = 13
                let ring = NSBezierPath(ovalIn: CGRect(x: b.x - r, y: b.y - r, width: 2 * r, height: 2 * r))
                ring.lineWidth = 2
                if !on { ring.setLineDash([3, 3], count: 2, phase: 0) }
                (on ? Palette.accent : Palette.dim).setStroke(); ring.stroke()
            }
        }
        if editor.linking != nil, let h = hover {
            let p = NSBezierPath(); p.move(to: a); p.line(to: toView(h))
            Palette.accent.setStroke(); p.lineWidth = 1.2; p.setLineDash([2, 4], count: 2, phase: 0); p.stroke()
        }
    }

    private func drawElectric(_ plan: Plan) {
        func col(_ id: UUID?) -> NSColor {
            guard let c = plan.circuits.first(where: { $0.id == id }), let n = Materials.hex(c.color) else { return Palette.dim }
            return n
        }
        // liens interrupteur → lampes
        for s in plan.items where s.kind == .lightSwitch {
            let a = toView(Norms.point(of: s, in: plan))
            for lid in s.controls ?? [] {
                guard let l = plan.items.first(where: { $0.id == lid }) else { continue }
                let b = toView(Norms.point(of: l, in: plan))
                let mid = CGPoint(x: (a.x + b.x) / 2 - (b.y - a.y) * 0.15, y: (a.y + b.y) / 2 + (b.x - a.x) * 0.15)
                let p = NSBezierPath()
                p.move(to: a); p.curve(to: b, controlPoint1: mid, controlPoint2: mid)
                col(l.circuit ?? s.circuit).withAlphaComponent(0.85).setStroke()
                p.lineWidth = 1.5; p.setLineDash([5, 3], count: 2, phase: 0); p.stroke()
            }
        }
        // anneau de couleur autour de chaque élément électrique
        let ef = printing == nil ? editor.elecFilter : ""
        let roomsF = ef.isEmpty ? [] : Rooms.find(in: plan)
        for i in plan.items where i.kind == .outlet || i.kind == .lamp || i.kind == .lightSwitch {
            if !Electric.matches(i, ef, in: plan, rooms: roomsF) { continue }
            let v = toView(Norms.point(of: i, in: plan))
            let r: CGFloat = 11
            let ring = NSBezierPath(ovalIn: CGRect(x: v.x - r, y: v.y - r, width: r * 2, height: r * 2))
            ring.lineWidth = 2.5
            if i.circuit == nil { ring.setLineDash([3, 3], count: 2, phase: 0) }
            col(i.circuit).setStroke(); ring.stroke()
        }
        // légende
        guard !plan.circuits.isEmpty else { return }
        let font = NSFont.systemFont(ofSize: 11, weight: .medium)
        let lines = plan.circuits.map { c -> (Circuit, String) in
            let n = Electric.count(of: c, in: plan)
            return (c, "\(c.name) · \(c.amps) A · \(n)/\(Electric.maxPoints(c))")
        }
        let w = (lines.map { ($0.1 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 100) + 34
        let box = CGRect(x: 12, y: 12, width: w, height: CGFloat(lines.count) * 18 + 30)
        Palette.sheet.withAlphaComponent(0.94).setFill()
        let bg = NSBezierPath(roundedRect: box, xRadius: 8, yRadius: 8); bg.fill()
        Palette.dim.withAlphaComponent(0.3).setStroke(); bg.lineWidth = 1; bg.stroke()
        ("Tableau électrique" as NSString).draw(at: CGPoint(x: box.minX + 10, y: box.minY + 7),
            withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: Palette.ink])
        for (k, l) in lines.enumerated() {
            let y = box.minY + 26 + CGFloat(k) * 18
            (Materials.hex(l.0.color) ?? Palette.dim).setFill()
            NSBezierPath(ovalIn: CGRect(x: box.minX + 10, y: y + 3, width: 10, height: 10)).fill()
            let over = Electric.count(of: l.0, in: plan) > Electric.maxPoints(l.0)
            (l.1 as NSString).draw(at: CGPoint(x: box.minX + 26, y: y), withAttributes: [.font: font, .foregroundColor: over ? NSColor.systemRed : Palette.ink])
        }
    }

    private func drawScaleBar() {
        var step = 100.0
        while px(step) < 60 { step *= 2 }
        while px(step) > 160 && step > 10 { step /= 2 }
        let x0: CGFloat = 16, y0 = bounds.maxY - 18
        let p = NSBezierPath()
        p.move(to: CGPoint(x: x0, y: y0 - 4)); p.line(to: CGPoint(x: x0, y: y0))
        p.line(to: CGPoint(x: x0 + px(step), y: y0)); p.line(to: CGPoint(x: x0 + px(step), y: y0 - 4))
        Palette.dim.setStroke(); p.lineWidth = 1; p.stroke()
        (format(step) as NSString).draw(at: CGPoint(x: x0 + px(step) + 6, y: y0 - 12),
            withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: Palette.dim])
    }

    // MARK: recherche sous la souris

    private func hitItem(_ p: Pt, plan: Plan) -> Item? {
        let r = cm(12)
        var best: (Item, Double)?
        for i in plan.items {
            let c: Pt
            if i.kind.onWall {
                guard let w = plan.wall(i.wallID) else { continue }
                c = i.kind.isOpening ? w.point(at: i.t) : w.point(at: i.t) + w.normal * (i.side * (w.thickness / 2 + cm(12)))
                if i.kind.isOpening {
                    let pr = w.project(p)
                    if abs(pr.t - i.t) <= i.width / 2 && pr.dist <= w.thickness / 2 + cm(4) { return i }
                    continue
                }
            } else { c = i.pos }
            let d = c.dist(p)
            if d < r && d < (best?.1 ?? .infinity) { best = (i, d) }
        }
        return best?.0
    }

    private func hitWall(_ p: Pt, plan: Plan) -> Wall? {
        var best: (Wall, Double)?
        for w in plan.walls {
            let d = w.project(p).dist
            if d <= w.thickness / 2 + cm(5) && d < (best?.1 ?? .infinity) { best = (w, d) }
        }
        return best?.0
    }

    /// Les extrémités de murs qui touchent le point p.
    private func ends(at p: Pt, plan: Plan) -> [(UUID, Bool)] {
        var r: [(UUID, Bool)] = []
        for w in plan.walls {
            if w.a.dist(p) < 0.5 { r.append((w.id, true)) }
            if w.b.dist(p) < 0.5 { r.append((w.id, false)) }
        }
        return r
    }

    // MARK: souris et clavier

    override func mouseMoved(with event: NSEvent) {
        let mv = convert(event.locationInWindow, from: nil)
        hover = toPlan(mv)
        let tip = normMarks.first { $0.0.insetBy(dx: -3, dy: -3).contains(mv) }?.1
        if toolTip != tip { toolTip = tip }
        if [Tool.wall, .room, .arc, .guide, .measure].contains(editor.tool) || editor.linking != nil { needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { hover = nil; needsDisplay = true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let v = convert(event.locationInWindow, from: nil)
        let p = toPlan(v)
        guard let plan = editor.plan else { return }

        if event.clickCount == 2, editor.tool == .wall { editor.tool = .select; return }
        // double-clic sur un mur : on y ajoute un coin
        if event.clickCount == 2, editor.tool == .select, let w = hitWall(p, plan: plan) {
            addCorner(on: w, at: p); return
        }

        // relier un interrupteur à des lampes (v1.31)
        if let sid = editor.linking {
            let it = hitItem(p, plan: plan)
            if let it = it, it.kind == .lamp {
                editor.edit { pl in
                    guard let k = pl.items.firstIndex(where: { $0.id == sid }) else { return }
                    var c = pl.items[k].controls ?? []
                    if let j = c.firstIndex(of: it.id) { c.remove(at: j) } else { c.append(it.id) }
                    pl.items[k].controls = c
                    if pl.items[k].circuit == nil { pl.items[k].circuit = it.circuit }
                }
            } else if it?.id != sid { editor.linking = nil }
            needsDisplay = true
            return
        }

        switch editor.tool {
        case .select:
            if let (r, id) = dimLabels.first(where: { $0.0.insetBy(dx: -4, dy: -4).contains(v) }) {
                editor.selection = .wall(id)
                editLength(of: id, in: r)
                return
            }
            if let i = hitItem(p, plan: plan) {
                editor.selection = .item(i.id)
                editor.snapshot()
                drag = .moveItem(id: i.id)
            } else if let w = hitWall(p, plan: plan), !plan.furniture.contains(where: { $0.contains(p) }) || w.project(p).dist <= w.thickness / 2 {
                editor.selection = .wall(w.id)
                editor.snapshot()
                let near = cm(9)
                if w.a.dist(p) < max(near, w.thickness / 2) {
                    drag = .moveEnd(linked: ends(at: w.a, plan: plan))
                } else if w.b.dist(p) < max(near, w.thickness / 2) {
                    drag = .moveEnd(linked: ends(at: w.b, plan: plan))
                } else {
                    var linked: [(UUID, Bool, Pt)] = []
                    for (id, isA) in ends(at: w.a, plan: plan) + ends(at: w.b, plan: plan) where id != w.id {
                        if let o = plan.wall(id) { linked.append((id, isA, isA ? o.a : o.b)) }
                    }
                    drag = .moveWall(id: w.id, start: p, a: w.a, b: w.b, linked: linked)
                }
            } else if let f = plan.furniture.last(where: { $0.contains(p) }) {
                editor.selection = .furniture(f.id)
                editor.snapshot()
                drag = .moveFurniture(id: f.id, grab: p - f.pos)
            } else {
                editor.selection = nil
                drag = .pan(start: v, orig: offset)
            }
        case .room:
            let q = infer(p, from: roomPoints.last, shift: event.modifierFlags.contains(.shift))
            if roomPoints.count >= 3 && (toView(q).distance(to: toView(roomPoints[0])) < 14 || event.clickCount == 2) {
                finishRoom()
            } else if roomPoints.last.map({ $0.dist(q) > 4 }) ?? true {
                roomPoints.append(q)
            }
        case .measure:
            let q = infer(p, from: nil, shift: false)
            measure = (q, q)
            drag = .measure
        case .guide:
            let q = infer(p, from: guideA, shift: event.modifierFlags.contains(.shift))
            if let a = guideA {
                guard a.dist(q) >= 1 else { return }
                guideA = nil
                let g = [a.x, a.y, q.x, q.y].map { ($0 * 10).rounded() / 10 }
                editor.edit { $0.guides = ($0.guides ?? []) + [g] }
            } else { guideA = q }
        case .arc:
            let q = infer(p, from: arcPts.last, shift: event.modifierFlags.contains(.shift))
            arcPts.append(q)
            if arcPts.count == 3 {
                let pts = Precise.arc(arcPts[0], arcPts[2], arcPts[1])
                arcPts = []
                if pts.count > 2 {
                    let t = editor.penThickness, h = editor.effectivePenHeight
                    editor.edit { plan in
                        for k in 0..<(pts.count - 1) {
                            var w = Wall(a: pts[k], b: pts[k + 1], thickness: t, height: h)
                            w.hideDim = true
                            plan.walls.append(w)
                        }
                    }
                } else { NSSound.beep() }
            }
        case .wall:
            downView = v
            let q = infer(p, from: penPoints.last, shift: event.modifierFlags.contains(.shift))
            if penPoints.isEmpty { penPoints = [q] }
            else if event.clickCount == 2 { endPen() }
            else { addPenSegment(to: q) }
        default:
            guard let kind = editor.tool.itemKind else { return }
            var item = Item.make(kind)
            if kind == .door { Doors.applyLast(&item) }   // le dernier type de porte choisi (v1.50)
            if kind == .window { Windows.applyLast(&item) }   // et de fenêtre (v1.58)
            if kind.onWall {
                guard let w = plan.walls.min(by: { $0.project(p).dist < $1.project(p).dist }),
                      w.project(p).dist < w.thickness / 2 + cm(30) else { NSSound.beep(); return }
                let pr = w.project(p)
                item.wallID = w.id
                item.t = clampT((pr.t / 5).rounded() * 5, item: item, wall: w)
                // côté du mur où on a cliqué
                let d = p - w.point(at: pr.t)
                item.side = (d.x * w.normal.x + d.y * w.normal.y) >= 0 ? 1 : -1
            } else {
                item.pos = snap(p)
                item.elevation = max(plan.wallHeight - 20, 10)
                if kind == .lamp { Lights.applyLast(&item, top: plan.wallHeight) }   // le dernier type de lampe choisi (v1.58)
            }
            if let s = ElecSymbols.symbol(editor.placingSymbol), s.itemKind == kind {
                // symbole de la bibliothèque : pour une lampe, le type qui va avec (v1.58)
                if kind == .lamp, let t = Lights.typeFor(symbol: s.id) { Lights.setType(&item, t.id, top: plan.wallHeight, remember: false) }
                else { item.symbol = s.id }
            }
            editor.edit { $0.items.append(item) }
            editor.selection = .item(item.id)
            drag = .moveItem(id: item.id)
        }
        needsDisplay = true
    }

    private func clampT(_ t: Double, item: Item, wall: Wall) -> Double {
        let half = item.kind.isOpening ? item.width / 2 : 0
        return min(max(t, half), max(wall.length - half, half))
    }

    override func mouseDragged(with event: NSEvent) {
        let v = convert(event.locationInWindow, from: nil)
        let p = toPlan(v)
        let shift = event.modifierFlags.contains(.shift)
        switch drag {
        case .none: return
        case .measure:
            if let m = measure { measure = (m.0, infer(p, from: m.0, shift: shift)) }
        case let .pan(start, orig):
            offset = CGPoint(x: orig.x + v.x - start.x, y: orig.y + v.y - start.y)
        case let .drawWall(from, _):
            let to = straighten(from: from, to: snap(p), force: shift)
            drag = .drawWall(from: from, to: to)
        case let .moveEnd(linked):
            let ids = Set(linked.map(\.0))
            let target = snap(p, excluding: ids)
            editor.edit(undoable: false) { plan in
                for (id, isA) in linked {
                    guard let k = plan.walls.firstIndex(where: { $0.id == id }) else { continue }
                    if isA { plan.walls[k].a = target } else { plan.walls[k].b = target }
                }
                self.reclamp(&plan)
            }
        case let .moveWall(id, start, a, b, linked):
            var d = p - start
            d = Pt(x: (d.x / 5).rounded() * 5, y: (d.y / 5).rounded() * 5)
            editor.edit(undoable: false) { plan in
                if let k = plan.walls.firstIndex(where: { $0.id == id }) { plan.walls[k].a = a + d; plan.walls[k].b = b + d }
                for (oid, isA, orig) in linked {
                    guard let k = plan.walls.firstIndex(where: { $0.id == oid }) else { continue }
                    if isA { plan.walls[k].a = orig + d } else { plan.walls[k].b = orig + d }
                }
                self.reclamp(&plan)
            }
        case let .moveFurniture(id, grab):
            editor.edit(undoable: false) { plan in
                guard let k = plan.furniture.firstIndex(where: { $0.id == id }) else { return }
                let c = p - grab
                plan.furniture[k].pos = Pt(x: (c.x / 5).rounded() * 5, y: (c.y / 5).rounded() * 5)
            }
        case let .moveItem(id):
            let snapped = snap(p)
            editor.edit(undoable: false) { plan in
                guard let k = plan.items.firstIndex(where: { $0.id == id }) else { return }
                var it = plan.items[k]
                if it.kind.onWall {
                    // on peut changer de mur en glissant
                    if let w = plan.walls.min(by: { $0.project(p).dist < $1.project(p).dist }) {
                        let pr = w.project(p)
                        it.wallID = w.id
                        it.t = self.clampT((pr.t / 5).rounded() * 5, item: it, wall: w)
                        if !it.kind.isOpening {
                            let dd = p - w.point(at: pr.t)
                            if pr.dist > w.thickness / 2 { it.side = (dd.x * w.normal.x + dd.y * w.normal.y) >= 0 ? 1 : -1 }
                        }
                    }
                } else {
                    it.pos = snapped
                }
                plan.items[k] = it
            }
        }
        needsDisplay = true
    }

    /// Garde les portes et fenêtres dans leur mur quand le mur change de longueur.
    private func reclamp(_ plan: inout Plan) {
        for k in plan.items.indices {
            guard let w = plan.wall(plan.items[k].wallID) else { continue }
            plan.items[k].t = clampT(plan.items[k].t, item: plan.items[k], wall: w)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if editor.tool == .wall, let dv = downView {
            let v = convert(event.locationInWindow, from: nil)
            if v.distance(to: dv) > 12, !penPoints.isEmpty {
                addPenSegment(to: infer(toPlan(v), from: penPoints.last, shift: event.modifierFlags.contains(.shift)))
            }
            downView = nil
        }
        if case let .drawWall(from, to) = drag, from.dist(to) >= 5, let plan = editor.plan {
            let w = Wall(a: from, b: to, thickness: plan.type.defaultThickness, height: plan.walls.last?.height ?? plan.type.defaultHeight)
            editor.edit { $0.walls.append(w) }
            editor.selection = .wall(w.id)
        }
        drag = .none
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.command) || !event.hasPreciseScrollingDeltas {
            let f = pow(1.0015, event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 10))
            zoom(by: f, around: convert(event.locationInWindow, from: nil))
        } else {
            offset.x += event.scrollingDeltaX
            offset.y += event.scrollingDeltaY
            needsDisplay = true
        }
    }

    override func magnify(with event: NSEvent) {
        zoom(by: 1 + event.magnification, around: convert(event.locationInWindow, from: nil))
    }

    override func keyDown(with event: NSEvent) {
        let drawing = (editor.tool == .wall && !penPoints.isEmpty) || (editor.tool == .room && !roomPoints.isEmpty)
        if drawing, let ch = event.characters, !ch.isEmpty, ch.allSatisfy({ Precise.entryChars.contains($0) }) {
            typed += ch; needsDisplay = true; return
        }
        switch event.keyCode {
        case 51, 117:  // Effacer / Suppr
            if drawing && !typed.isEmpty { typed.removeLast() } else { editor.deleteSelection() }
        case 53:  // Échap
            if editor.linking != nil { editor.linking = nil }
            else if guideA != nil || !arcPts.isEmpty { guideA = nil; arcPts = [] }
            else if measure != nil { measure = nil }
            else if !penPoints.isEmpty { endPen() }
            else if !roomPoints.isEmpty { roomPoints = []; typed = "" }
            else { editor.tool = .select; editor.selection = nil }
            drag = .none
        case 36, 76:  // Entrée : longueur tapée, sinon fin du tracé
            if !typed.isEmpty { _ = applyTyped() }
            else if editor.tool == .wall { endPen() }
            else { finishRoom() }
        default:
            switch event.charactersIgnoringModifiers {
            case "v": editor.tool = .select
            case "n": editor.tool = .room
            case "m": editor.tool = .wall
            case "a": editor.tool = .arc
            case "c": editor.tool = .guide
            case "p": editor.tool = .door
            case "f": editor.tool = .window
            case "e": editor.tool = .outlet
            case "i": editor.tool = .lightSwitch
            case "l": editor.tool = .lamp
            case "t": editor.tool = .measure
            case "r": editor.rotateSelection(by: event.modifierFlags.contains(.shift) ? -90 : 90)
            case "+", "=": zoom(by: 1.25)
            case "-": zoom(by: 0.8)
            default: super.keyDown(with: event)
            }
        }
        needsDisplay = true
    }

    /// Ferme la pièce dessinée coin par coin : un mur entre chaque coin.
    func finishRoom() {
        let pts = roomPoints
        roomPoints = []
        typed = ""; guides = []
        needsDisplay = true
        guard pts.count >= 3 else { return }
        let h = editor.effectivePenHeight, t = editor.penThickness
        editor.edit { $0.addPolygon(pts, height: h, thickness: t) }
        editor.tool = .select
        editor.selection = nil
    }

    func cancelRoom() {
        if editor.tool != .guide { guideA = nil }
        if editor.tool != .arc { arcPts = [] }
        if editor.tool != .room && !roomPoints.isEmpty { roomPoints = []; needsDisplay = true }
        if editor.tool != .wall && !penPoints.isEmpty { endPen() }
    }

    private func addCorner(on w: Wall, at p: Pt) {
        let t = (w.project(p).t / 5).rounded() * 5
        var newPoint: Pt?
        editor.edit { newPoint = $0.split(wall: w.id, at: t) }
        if newPoint != nil, let nw = editor.plan?.walls.first(where: { $0.id == w.id }) { editor.selection = .wall(nw.id) }
        needsDisplay = true
    }

    // MARK: clic droit

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let plan = editor.plan else { return nil }
        let p = toPlan(convert(event.locationInWindow, from: nil))
        contextPoint = p
        let menu = NSMenu()
        func add(_ title: String, _ sel: Selector, _ tag: Int = 0) {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            it.target = self; it.tag = tag
            menu.addItem(it)
        }
        // clic droit sur une cote : la masquer
        let v = convert(event.locationInWindow, from: nil)
        if let hit = dimLabels.first(where: { $0.0.insetBy(dx: -3, dy: -3).contains(v) }) {
            editor.selection = .wall(hit.1)
            add("Masquer cette cote", #selector(ctxHideDim))
            add("Masquer toutes les cotes", #selector(ctxToggleAllDims))
            needsDisplay = true
            return menu
        }
        if let f = plan.furniture.last(where: { $0.contains(p) }) {
            editor.selection = .furniture(f.id)
            add("Tourner de 90°", #selector(ctxRotate))
            add("Dupliquer", #selector(ctxDuplicate))
            add("Supprimer", #selector(ctxDelete))
        } else if let w = hitWall(p, plan: plan) {
            editor.selection = .wall(w.id)
            add("Ajouter un coin ici", #selector(ctxCorner))
            add(w.hideDim == true ? "Afficher la cote de ce mur" : "Masquer la cote de ce mur", #selector(ctxHideDim))
            menu.addItem(.separator())
            for k in [ItemKind.door, .window, .outlet, .lightSwitch] { add("Ajouter : \(k.label)", #selector(ctxItem(_:)), ItemKind.allCases.firstIndex(of: k)!) }
            menu.addItem(.separator())
            add("Supprimer le mur", #selector(ctxDelete))
        } else {
            add("Dessiner une pièce (forme libre)", #selector(ctxFreeRoom))
            add("Pièce rectangulaire ici…", #selector(ctxRect))
            add("Ajouter une lampe ici", #selector(ctxItem(_:)), ItemKind.allCases.firstIndex(of: .lamp)!)
            add("Ajouter un spot encastré ici", #selector(ctxSpot))
            let rooms = Rooms.find(in: plan)
            if let r = rooms.first(where: { Norms.pointIn(p, $0.inner) }) {
                menu.addItem(.separator())
                let cur = Norms.usage(of: r, in: plan, roomCount: rooms.count)
                let tm = NSMenuItem(title: "Type de pièce", action: nil, keyEquivalent: "")
                let sub = NSMenu()
                for (k, u) in RoomUsage.allCases.enumerated() {
                    let it = NSMenuItem(title: u.label, action: #selector(ctxUsage(_:)), keyEquivalent: "")
                    it.target = self; it.tag = k
                    it.state = !cur.guessed && cur.0 == u ? .on : (cur.guessed && cur.0 == u ? .mixed : .off)
                    sub.addItem(it)
                }
                tm.submenu = sub
                menu.addItem(tm)
                add("Poser des spots dans toute la pièce", #selector(ctxSpotGrid))
            }
        }
        if !showDims { add("Afficher toutes les cotes", #selector(ctxToggleAllDims)) }
        if plan.walls.contains(where: { $0.hideDim == true }) { add("Réafficher les cotes masquées", #selector(ctxShowHiddenDims)) }
        menu.addItem(.separator())
        let furn = NSMenuItem(title: "Ajouter un meuble ici", action: nil, keyEquivalent: "")
        furn.submenu = MainController.furnitureMenu(target: self, action: #selector(ctxFurniture(_:)))
        menu.addItem(furn)
        needsDisplay = true
        return menu
    }

    @objc private func ctxHideDim() {
        guard case .wall(let id)? = editor.selection else { return }
        editor.edit { p in
            if let k = p.walls.firstIndex(where: { $0.id == id }) { p.walls[k].hideDim = p.walls[k].hideDim == true ? nil : true }
        }
    }
    @objc func ctxToggleAllDims() { showDims.toggle() }
    @objc func ctxShowHiddenDims() {
        showDims = true
        editor.edit { p in for k in p.walls.indices { p.walls[k].hideDim = nil } }
    }
    @objc private func ctxRotate() { editor.rotateSelection() }
    @objc private func ctxDuplicate() { editor.duplicateSelection() }
    @objc private func ctxDelete() { editor.deleteSelection() }
    @objc private func ctxFreeRoom() { editor.selection = nil; editor.tool = .room; roomPoints = [snap(contextPoint)] }
    @objc private func ctxCorner() {
        guard case .wall(let id)? = editor.selection, let w = editor.plan?.wall(id) else { return }
        addCorner(on: w, at: contextPoint)
    }
    @objc private func ctxItem(_ sender: NSMenuItem) {
        let kind = ItemKind.allCases[sender.tag]
        guard let plan = editor.plan else { return }
        var item = Item.make(kind)
        if kind == .door { Doors.applyLast(&item) }
        if kind == .window { Windows.applyLast(&item) }
        let p = contextPoint
        if kind.onWall {
            guard let w = plan.walls.min(by: { $0.project(p).dist < $1.project(p).dist }) else { return }
            item.wallID = w.id
            item.t = clampT((w.project(p).t / 5).rounded() * 5, item: item, wall: w)
            let d = p - w.point(at: w.project(p).t)
            item.side = (d.x * w.normal.x + d.y * w.normal.y) >= 0 ? 1 : -1
        } else {
            item.pos = snap(p)
            item.elevation = max(plan.wallHeight - 20, 10)
            if kind == .lamp { Lights.applyLast(&item, top: plan.wallHeight) }
        }
        editor.edit { $0.items.append(item) }
        editor.selection = .item(item.id)
    }
    @objc private func ctxSpot() {
        guard let plan = editor.plan else { return }
        var s = Item.make(.lamp); Lights.setType(&s, "spot", top: plan.wallHeight, remember: false)
        s.pos = snap(contextPoint)
        editor.edit { $0.items.append(s) }
        editor.selection = .item(s.id)
    }
    @objc private func ctxUsage(_ sender: NSMenuItem) {
        let u = RoomUsage.allCases[sender.tag], at = contextPoint
        editor.edit { Norms.setUsage(u, at: at, in: &$0) }
    }
    @objc private func ctxSpotGrid() {
        let at = contextPoint
        editor.edit { _ = Norms.spotGrid(at: at, in: &$0) }
    }
    @objc private func ctxRect() {
        let a = NSAlert()
        a.messageText = "Pièce rectangulaire"
        a.informativeText = "Largeur et longueur, en cm."
        let wf = NSTextField(string: "350"), df = NSTextField(string: "300")
        for f in [wf, df] { f.translatesAutoresizingMaskIntoConstraints = false; f.widthAnchor.constraint(equalToConstant: 80).isActive = true }
        let row = NSStackView(views: [NSTextField(labelWithString: "Largeur"), wf, NSTextField(labelWithString: "Longueur"), df])
        row.frame = NSRect(x: 0, y: 0, width: 320, height: 24)
        a.accessoryView = row
        a.addButton(withTitle: "Ajouter"); a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn,
              let w = Double(wf.stringValue.replacingOccurrences(of: ",", with: ".")),
              let d = Double(df.stringValue.replacingOccurrences(of: ",", with: ".")), w > 10, d > 10 else { return }
        let o = snap(contextPoint)
        editor.edit { $0.addPolygon([o, o + Pt(x: w, y: 0), o + Pt(x: w, y: d), o + Pt(x: 0, y: d)], height: $0.walls.last?.height) }
    }
    @objc private func ctxFurniture(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let m = Catalog.model(id) else { return }
        let keep = editor.dropPoint
        let at = contextPoint
        editor.dropPoint = { at }
        editor.addFurniture(m)
        editor.dropPoint = keep
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: editor.tool == .select ? .arrow : .crosshair)
    }
}

extension CGPoint {
    func distance(to o: CGPoint) -> CGFloat { hypot(x - o.x, y - o.y) }
}
