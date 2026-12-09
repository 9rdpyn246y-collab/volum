// PdfExport — « Exporter en PDF » : un dossier de plans de pro.
// On choisit les plans (étages), le contenu (plan de la maison, plan électrique ou les deux), l'échelle (1/20 à 1/200
// ou ajustée à la page), le papier, et si on veut la page de garde et la légende / nomenclature.
// Chaque page porte un cadre avec repères et un cartouche (projet, client, auteur, date, indice, échelle, page).
import Cocoa
import PDFKit
import SceneKit

enum PdfExport {
    struct Settings {
        var options = PlanCanvas.PrintOptions()
        var allPlans = false
        /// Plans choisis (vide = le plan ouvert, ou tous si allPlans).
        var planIDs: [UUID] = []
        /// 0 plan de la maison, 1 plan électrique, 2 les deux (une page chacun).
        var content = 0
        /// 0 = ajustée à la page, sinon 1/échelle (20, 50, 100, 200).
        var scale = 0
        var landscape = true
        var a3 = false
        var title = ""
        var cover = false
        var legend = false
        var elevations = false
        var info = ProjectInfo()
    }

    static let scales = [0, 20, 50, 100, 200]
    static let scaleLabels = ["Ajustée à la page", "1/20", "1/50", "1/100", "1/200"]

    private static let keyPrefix = "VolumPDF."
    static func loadSettings() -> Settings {
        var s = Settings()
        let d = UserDefaults.standard
        func b(_ k: String, _ def: Bool) -> Bool { d.object(forKey: keyPrefix + k) == nil ? def : d.bool(forKey: keyPrefix + k) }
        s.options.dims = b("cotes", true); s.options.areas = b("surfaces", true); s.options.furniture = b("meubles", true)
        s.options.furnitureNames = b("nomsMeubles", true); s.options.openings = b("ouvertures", true)
        s.options.outlets = b("prises", true); s.options.switches = b("interrupteurs", true); s.options.lamps = b("lampes", true)
        s.options.grid = b("quadrillage", false); s.options.floorColor = b("sols", true)
        s.landscape = b("paysage", true); s.a3 = b("a3", false)
        s.cover = b("garde", true); s.legend = b("legende", true); s.elevations = b("facades", false)
        s.options.hatch = b("hachures", false); s.options.chain = b("chaine", false)
        s.content = d.integer(forKey: keyPrefix + "contenu")
        s.scale = d.object(forKey: keyPrefix + "echelle") == nil ? 2 : d.integer(forKey: keyPrefix + "echelle")
        return s
    }
    static func saveSettings(_ s: Settings) {
        let d = UserDefaults.standard
        let o = s.options
        for (k, v) in [("cotes", o.dims), ("surfaces", o.areas), ("meubles", o.furniture), ("nomsMeubles", o.furnitureNames),
                       ("ouvertures", o.openings), ("prises", o.outlets), ("interrupteurs", o.switches), ("lampes", o.lamps),
                       ("quadrillage", o.grid), ("sols", o.floorColor), ("paysage", s.landscape), ("a3", s.a3),
                       ("garde", s.cover), ("legende", s.legend), ("facades", s.elevations), ("hachures", o.hatch), ("chaine", o.chain)] {
            d.set(v, forKey: keyPrefix + k)
        }
        d.set(s.content, forKey: keyPrefix + "contenu")
        d.set(s.scale, forKey: keyPrefix + "echelle")
        if let a = s.info.auteur, !a.isEmpty { d.set(a, forKey: keyPrefix + "auteur") }
    }

    static func planLabel(_ p: Plan) -> String {
        p.level.map { "\(p.name) (\(Building.levelName($0)))" } ?? p.name
    }

    // MARK: la fenêtre « Ce que tu veux dans le PDF »

    static func ask(project: Project, current: Plan) -> Settings? {
        var s = loadSettings()
        var info = project.info ?? ProjectInfo()
        if (info.auteur ?? "").isEmpty { info.auteur = UserDefaults.standard.string(forKey: keyPrefix + "auteur") }
        if (info.indice ?? "").isEmpty { info.indice = "A" }
        let a = NSAlert()
        a.messageText = "Exporter en PDF"
        a.informativeText = "Choisis les plans, ce qu'on y voit et l'échelle. Les infos du cartouche sont gardées dans le projet."
        func box(_ title: String, _ on: Bool) -> NSButton { let b = NSButton(checkboxWithTitle: title, target: nil, action: nil); b.state = on ? .on : .off; return b }
        func field(_ v: String?, _ ph: String) -> NSTextField {
            let t = NSTextField(string: v ?? ""); t.placeholderString = ph
            t.translatesAutoresizingMaskIntoConstraints = false
            t.widthAnchor.constraint(equalToConstant: 300).isActive = true
            return t
        }
        let o = s.options
        let dims = box("Cotes des murs", o.dims), areas = box("Surfaces des pièces", o.areas)
        let furn = box("Meubles", o.furniture), names = box("Noms des meubles", o.furnitureNames)
        let open = box("Portes et fenêtres", o.openings), outlets = box("Prises", o.outlets)
        let sw = box("Interrupteurs", o.switches), lamps = box("Lampes", o.lamps)
        let grid = box("Quadrillage", o.grid), floors = box("Couleur des sols", o.floorColor)
        let cover = box("Page de garde", s.cover), legend = box("Légende et nomenclature", s.legend)
        let elev = box("Façades et coupe", s.elevations)
        let hatch = box("Murs hachurés", o.hatch), chain = box("Cotes en chaîne", o.chain)
        let content = NSPopUpButton(frame: .zero, pullsDown: false)
        content.addItems(withTitles: ["Plan de la maison", "Plan électrique", "Les deux (une page chacun)"])
        content.selectItem(at: min(max(s.content, 0), 2))
        let scale = NSPopUpButton(frame: .zero, pullsDown: false)
        scale.addItems(withTitles: scaleLabels)
        scale.selectItem(at: min(max(s.scale, 0), scales.count - 1))
        let paper = NSPopUpButton(frame: .zero, pullsDown: false)
        paper.addItems(withTitles: ["A4 paysage", "A4 portrait", "A3 paysage", "A3 portrait"])
        paper.selectItem(at: (s.a3 ? 2 : 0) + (s.landscape ? 0 : 1))
        // les plans du projet, rangés par étage
        let plans = project.plans
        let planBoxes = plans.map { box(planLabel($0), $0.id == current.id) }
        let planStack = NSStackView(views: planBoxes); planStack.orientation = .vertical; planStack.alignment = .leading; planStack.spacing = 4
        let scroll = NSScrollView(); scroll.documentView = planStack; scroll.hasVerticalScroller = plans.count > 5; scroll.drawsBackground = false
        planStack.frame = NSRect(x: 0, y: 0, width: 300, height: CGFloat(plans.count) * 22)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalToConstant: 310).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: CGFloat(min(plans.count, 5)) * 22 + 4).isActive = true
        let titre = field(info.titre ?? s.title, "Titre du projet (sinon le nom du projet)")
        let client = field(info.client, "Client"), adresse = field(info.adresse, "Adresse du chantier")
        let auteur = field(info.auteur, "Dessiné par"), indice = field(info.indice, "Indice (A, B, C…)")
        let modif = field(info.modification, "Modification (ex. Première diffusion)")
        let L = { (t: String) in NSTextField(labelWithString: t) }
        let e = NSGridCell.emptyContentView
        let g = NSGridView(views: [
            [L("Plans"), scroll, e],
            [L("Contenu"), content, e],
            [L("Échelle"), scale, e],
            [L("Papier"), paper, e],
            [L("Pages en plus"), cover, legend],
            [e, elev, e],
            [L("Sur le plan"), dims, areas],
            [e, open, floors],
            [e, furn, names],
            [L("Électricité"), outlets, sw],
            [e, lamps, grid],
            [L("Dessin"), hatch, chain],
            [L("Titre"), titre, e],
            [L("Client"), client, e],
            [L("Adresse"), adresse, e],
            [L("Dessiné par"), auteur, e],
            [L("Indice"), indice, e],
            [L("Modification"), modif, e],
        ])
        g.rowSpacing = 7; g.columnSpacing = 14
        g.column(at: 0).xPlacement = .trailing
        for k in [0, 1, 2, 3, 12, 13, 14, 15, 16, 17] { g.row(at: k).mergeCells(in: NSRange(location: 1, length: 2)) }
        g.frame = NSRect(x: 0, y: 0, width: 480, height: CGFloat(min(plans.count, 5)) * 22 + 530)
        a.accessoryView = g
        a.addButton(withTitle: "Exporter…")
        a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        func on(_ b: NSButton) -> Bool { b.state == .on }
        s.options = PlanCanvas.PrintOptions(dims: on(dims), areas: on(areas), furniture: on(furn), furnitureNames: on(names),
                                            openings: on(open), outlets: on(outlets), switches: on(sw), lamps: on(lamps),
                                            grid: on(grid), floorColor: on(floors))
        s.options.hatch = on(hatch); s.options.chain = on(chain)
        s.planIDs = zip(plans, planBoxes).filter { on($0.1) }.map { $0.0.id }
        if s.planIDs.isEmpty { s.planIDs = [current.id] }
        s.content = content.indexOfSelectedItem
        s.scale = scale.indexOfSelectedItem
        s.a3 = paper.indexOfSelectedItem >= 2
        s.landscape = paper.indexOfSelectedItem % 2 == 0
        s.cover = on(cover); s.legend = on(legend); s.elevations = on(elev)
        func v(_ t: NSTextField) -> String? { let x = t.stringValue.trimmingCharacters(in: .whitespaces); return x.isEmpty ? nil : x }
        s.info = ProjectInfo(titre: v(titre), client: v(client), adresse: v(adresse), auteur: v(auteur), indice: v(indice), modification: v(modif))
        s.title = s.info.titre ?? ""
        saveSettings(s)
        return s
    }

    // MARK: fabriquer le PDF

    static func pageSize(_ s: Settings) -> NSSize {
        let short: CGFloat = s.a3 ? 842 : 595, long: CGFloat = s.a3 ? 1191 : 842
        return s.landscape ? NSSize(width: long, height: short) : NSSize(width: short, height: long)
    }

    /// Une page du dossier.
    enum PageKind { case cover, legend, plan(Plan, electric: Bool), facades(Plan), coupe(Plan) }

    static func pages(_ plans: [Plan], _ s: Settings) -> [PageKind] {
        var out: [PageKind] = []
        if s.cover { out.append(.cover) }
        if s.legend { out.append(.legend) }
        for p in plans {
            if s.content != 1 { out.append(.plan(p, electric: false)) }
            if s.content >= 1 { out.append(.plan(p, electric: true)) }
        }
        if s.elevations, let p = plans.first { out.append(.facades(p)); out.append(.coupe(p)) }
        return out
    }

    static func make(_ plans: [Plan], _ s: Settings, projectName: String = Store.projectName) -> Data? {
        let doc = PDFDocument()
        let list = pages(plans, s)
        for (k, kind) in list.enumerated() {
            let page = DossierPage(frame: NSRect(origin: .zero, size: pageSize(s)), kind: kind, plans: plans, settings: s,
                                   number: k + 1, total: list.count, projectName: projectName, pageList: list)
            let data = page.dataWithPDF(inside: page.bounds)
            if let one = PDFDocument(data: data), let p = one.page(at: 0) { doc.insert(p, at: doc.pageCount) }
        }
        return doc.pageCount > 0 ? doc.dataRepresentation() : nil
    }

    static func start() {
        let ed = Editor.shared
        guard let current = ed.plan else { MarcUpdater.showAlert("Exporter en PDF", "Ouvre d'abord un plan."); return }
        guard let s = ask(project: ed.project, current: current) else { return }
        ed.setProjectInfo(s.info)
        let plans = ed.project.plans.filter { s.planIDs.contains($0.id) }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = (plans.count > 1 ? Store.projectName : current.name) + ".pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = make(plans, s) else { MarcUpdater.showAlert("Export impossible", "Le PDF n'a pas pu être fabriqué."); return }
        do { try data.write(to: url, options: .atomic); NSWorkspace.shared.open(url) }
        catch { MarcUpdater.showAlert("Export impossible", error.localizedDescription) }
    }

    /// Image 3D du bâtiment pour la page de garde (rendu sans fenêtre).
    static func render3D(_ plan: Plan, project: Project, size: CGSize) -> NSImage? {
        guard !plan.walls.isEmpty else { return nil }
        let scene = Scene3D.build(plan, walk: false, hour: View3D.defaultHour, building: true, project: project)
        let r = SCNRenderer(device: nil, options: nil)
        r.scene = scene
        r.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
        return r.snapshot(atTime: 0, with: size, antialiasingMode: .multisampling4X)
    }

    /// Test anti-plantage : dossier complet (garde + légende + maison + électrique) à 1/50.
    static func selfTest(_ project: Project) -> String? {
        guard let first = project.plans.first else { return "pas de plan" }
        var s = Settings(); s.cover = true; s.legend = true; s.content = 2; s.scale = 2; s.elevations = true; s.options.hatch = true; s.options.chain = true
        s.info = ProjectInfo(titre: "Test", client: "Client", adresse: "1 rue du Test", auteur: "Volum", indice: "A", modification: "Première diffusion")
        let plans = [first]
        guard let data = make(plans, s, projectName: "Test"), let doc = PDFDocument(data: data) else { return "PDF vide" }
        guard doc.pageCount == 6 else { return "\(doc.pageCount) pages au lieu de 6" }
        let text = doc.string ?? ""
        for w in ["Client", "Légende", "1/", "Plan électrique", "Façade nord", "Coupe A-A"] where !text.contains(w) { return "il manque « \(w) »" }
        print("SMOKE dossier PDF : \(doc.pageCount) pages, \(data.count) octets")
        return nil
    }
}

/// Une page du dossier : cadre avec repères, contenu, cartouche en bas.
final class DossierPage: NSView {
    let kind: PdfExport.PageKind
    let plans: [Plan]
    let settings: PdfExport.Settings
    let number: Int, total: Int
    let projectName: String
    let pageList: [PdfExport.PageKind]
    private var canvas: PlanCanvas?
    /// Échelle réellement utilisée (0 = ajustée).
    private var usedScale = 0
    override var isFlipped: Bool { true }

    static let margin: CGFloat = 20
    static let band: CGFloat = 12        // bande des repères en haut
    static let block: CGFloat = 62       // hauteur du cartouche

    var planArea: NSRect {
        let m = Self.margin
        return NSRect(x: m + 6, y: m + Self.band + 6, width: bounds.width - 2 * m - 12, height: bounds.height - 2 * m - Self.band - Self.block - 12)
    }

    init(frame: NSRect, kind: PdfExport.PageKind, plans: [Plan], settings: PdfExport.Settings, number: Int, total: Int, projectName: String, pageList: [PdfExport.PageKind]) {
        self.kind = kind; self.plans = plans; self.settings = settings
        self.number = number; self.total = total; self.projectName = projectName; self.pageList = pageList
        super.init(frame: frame)
        if case let .plan(plan, electric) = kind {
            let c = PlanCanvas()
            c.planOverride = plan
            var o = settings.options
            o.electric = electric
            if electric { o.furniture = false; o.furnitureNames = false; o.floorColor = false; o.outlets = true; o.switches = true; o.lamps = true }
            c.printing = o
            c.frame = planArea
            addSubview(c)
            canvas = c
            placePlan(plan, in: c)
        }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    /// À l'échelle choisie si le plan tient dans la page, sinon l'échelle suivante (1/50 → 1/100…), sinon ajustée.
    private func placePlan(_ plan: Plan, in c: PlanCanvas) {
        let want = PdfExport.scales[min(max(settings.scale, 0), PdfExport.scales.count - 1)]
        guard want > 0, let b = plan.bounds else { c.fit(margin: 24); return }
        let w = b.max.x - b.min.x + 160, h = b.max.y - b.min.y + 160   // place pour les cotes
        let area = c.bounds
        for den in PdfExport.scales where den >= want {
            let pt = 72.0 / 2.54 / Double(den)    // points pour 1 cm réel
            if w * pt <= Double(area.width), h * pt <= Double(area.height) {
                usedScale = den
                c.setPrintScale(CGFloat(pt), center: Pt(x: (b.min.x + b.max.x) / 2, y: (b.min.y + b.max.y) / 2))
                return
            }
        }
        c.fit(margin: 24)
    }

    var info: ProjectInfo { settings.info }
    var projectTitle: String { (info.titre?.isEmpty == false ? info.titre : nil) ?? (settings.title.isEmpty ? projectName : settings.title) }
    static var dateText: String {
        let df = DateFormatter(); df.locale = Locale(identifier: "fr_FR"); df.dateFormat = "dd/MM/yyyy"
        return df.string(from: Date())
    }

    func pageTitle(_ k: PdfExport.PageKind) -> String {
        switch k {
        case .cover: return "Page de garde"
        case .legend: return "Légende et nomenclature"
        case let .plan(p, electric): return (electric ? "Plan électrique — " : "Plan — ") + PdfExport.planLabel(p)
        case .facades: return "Façades"
        case .coupe: return "Coupe A-A"
        }
    }

    // MARK: dessin

    private func text(_ s: String, _ p: CGPoint, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = Palette.text, maxWidth: CGFloat? = nil) {
        var str = s
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color]
        if let mw = maxWidth { while str.count > 3, (str as NSString).size(withAttributes: attrs).width > mw { str = String(str.dropLast(2)) + "…" } }
        (str as NSString).draw(at: p, withAttributes: attrs)
    }
    private func line(_ a: CGPoint, _ b: CGPoint, _ w: CGFloat = 0.5, _ c: NSColor = Palette.ink) {
        let p = NSBezierPath(); p.move(to: a); p.line(to: b); p.lineWidth = w; c.setStroke(); p.stroke()
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill(); bounds.fill()
        let m = Self.margin, W = bounds.width, H = bounds.height
        // cadre + repères de colonnes (1, 2, 3…) comme sur les plans de pro
        let frameRect = NSRect(x: m, y: m, width: W - 2 * m, height: H - 2 * m)
        Palette.ink.setStroke(); let fr = NSBezierPath(rect: frameRect); fr.lineWidth = 1; fr.stroke()
        line(CGPoint(x: m, y: m + Self.band), CGPoint(x: W - m, y: m + Self.band))
        let cols = settings.a3 ? 12 : 8
        let cw = (W - 2 * m) / CGFloat(cols)
        for k in 0..<cols {
            if k > 0 { line(CGPoint(x: m + cw * CGFloat(k), y: m), CGPoint(x: m + cw * CGFloat(k), y: m + Self.band)) }
            let t = "\(k + 1)" as NSString
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 7), .foregroundColor: Palette.dim]
            t.draw(at: CGPoint(x: m + cw * (CGFloat(k) + 0.5) - t.size(withAttributes: a).width / 2, y: m + 2), withAttributes: a)
        }
        switch kind {
        case .cover: drawCover()
        case .legend: drawLegend()
        case .plan(_, let electric): drawPlanLegend(electric)
        case .facades(let p):
            let a = planArea, w = a.width / 2, h = a.height / 2
            for (k, v) in Elevation.views.prefix(4).enumerated() {
                let r = CGRect(x: a.minX + CGFloat(k % 2) * w + 4, y: a.minY + CGFloat(k / 2) * h + 4, width: w - 8, height: h - 8)
                Elevation.draw(Elevation.shapes(Editor.shared.project, p, view: v.id), in: r, title: v.label)
            }
        case .coupe(let p):
            Elevation.draw(Elevation.shapes(Editor.shared.project, p, view: "coupe"), in: planArea.insetBy(dx: 4, dy: 4), title: "Coupe A-A")
        }
        drawTitleBlock()
    }

    /// Cartouche : indice / modification / date · projet + titre de page · client + adresse · dessiné par, date, échelle · Volum + page.
    private func drawTitleBlock() {
        let m = Self.margin, W = bounds.width, H = bounds.height
        let top = H - m - Self.block, bottom = H - m
        line(CGPoint(x: m, y: top), CGPoint(x: W - m, y: top), 1)
        let full = W - 2 * m
        let widths: [CGFloat] = [0.24, 0.30, 0.21, 0.15, 0.10].map { $0 * full }
        var xs: [CGFloat] = [m]
        for w in widths { xs.append(xs.last! + w) }
        for x in xs.dropFirst().dropLast() { line(CGPoint(x: x, y: top), CGPoint(x: x, y: bottom)) }
        let rowH = Self.block / 4
        // 1. révisions
        let c0 = xs[0], c0w = widths[0]
        for r in 1..<4 { line(CGPoint(x: c0, y: top + rowH * CGFloat(r)), CGPoint(x: c0 + c0w, y: top + rowH * CGFloat(r)), 0.3, Palette.dim) }
        let sub = [c0w * 0.16, c0w * 0.56, c0w * 0.28]
        line(CGPoint(x: c0 + sub[0], y: top), CGPoint(x: c0 + sub[0], y: bottom), 0.3, Palette.dim)
        line(CGPoint(x: c0 + sub[0] + sub[1], y: top), CGPoint(x: c0 + sub[0] + sub[1], y: bottom), 0.3, Palette.dim)
        text("Ind.", CGPoint(x: c0 + 3, y: top + 3), size: 7, weight: .semibold)
        text("Modification", CGPoint(x: c0 + sub[0] + 3, y: top + 3), size: 7, weight: .semibold)
        text("Date", CGPoint(x: c0 + sub[0] + sub[1] + 3, y: top + 3), size: 7, weight: .semibold)
        text(info.indice ?? "A", CGPoint(x: c0 + 3, y: top + rowH + 3), size: 7.5)
        text(info.modification ?? "Première diffusion", CGPoint(x: c0 + sub[0] + 3, y: top + rowH + 3), size: 7.5, maxWidth: sub[1] - 6)
        text(Self.dateText, CGPoint(x: c0 + sub[0] + sub[1] + 3, y: top + rowH + 3), size: 7.5)
        // 2. projet + titre de la page
        let c1 = xs[1] + 6, c1w = widths[1] - 12
        text("PROJET", CGPoint(x: c1, y: top + 4), size: 6.5, weight: .semibold, color: Palette.dim)
        text(projectTitle, CGPoint(x: c1, y: top + 13), size: 12, weight: .bold, color: Palette.ink, maxWidth: c1w)
        text(pageTitle(kind), CGPoint(x: c1, y: top + 33), size: 9, weight: .medium, maxWidth: c1w)
        // 3. client
        let c2 = xs[2] + 6, c2w = widths[2] - 12
        text("CLIENT", CGPoint(x: c2, y: top + 4), size: 6.5, weight: .semibold, color: Palette.dim)
        text(info.client ?? "—", CGPoint(x: c2, y: top + 14), size: 9, weight: .medium, maxWidth: c2w)
        text(info.adresse ?? "", CGPoint(x: c2, y: top + 28), size: 7.5, maxWidth: c2w)
        // 4. dessiné par, date, échelle
        let c3 = xs[3] + 6, c3w = widths[3] - 12
        text("Dessiné par : " + (info.auteur ?? "—"), CGPoint(x: c3, y: top + 5), size: 7.5, maxWidth: c3w)
        text("Date : " + Self.dateText, CGPoint(x: c3, y: top + 20), size: 7.5)
        let sc: String
        if case .plan = kind { sc = usedScale > 0 ? "1/\(usedScale)" : "Ajustée (voir barre)" } else { sc = "—" }
        text("Échelle : " + sc, CGPoint(x: c3, y: top + 35), size: 7.5, weight: .semibold)
        text("Cotes en cm", CGPoint(x: c3, y: top + 48), size: 6.5, color: Palette.dim)
        // 5. Volum + page
        let c4 = xs[4], c4w = widths[4]
        let la: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .black), .foregroundColor: Palette.ink, .kern: 1.5]
        let logo = "VOLUM" as NSString, ls = logo.size(withAttributes: la)
        logo.draw(at: CGPoint(x: c4 + (c4w - ls.width) / 2, y: top + 6), withAttributes: la)
        Palette.accent.setFill(); NSRect(x: c4 + (c4w - ls.width) / 2, y: top + 8 + ls.height, width: ls.width, height: 2).fill()
        let pa: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 7), .foregroundColor: Palette.dim]
        let pl = "Page" as NSString, pls = pl.size(withAttributes: pa)
        pl.draw(at: CGPoint(x: c4 + (c4w - pls.width) / 2, y: top + 30), withAttributes: pa)
        let pn = "\(number) / \(total)" as NSString
        let pna: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: Palette.ink]
        pn.draw(at: CGPoint(x: c4 + (c4w - pn.size(withAttributes: pna).width) / 2, y: top + 40), withAttributes: pna)
    }

    // MARK: page de garde

    private func drawCover() {
        let a = planArea
        let leftW = a.width * 0.45
        text("DOSSIER DE PLANS", CGPoint(x: a.minX + 10, y: a.minY + 20), size: 10, weight: .semibold, color: Palette.accent)
        text(projectTitle, CGPoint(x: a.minX + 10, y: a.minY + 36), size: 26, weight: .bold, color: Palette.ink, maxWidth: leftW)
        Palette.accent.setFill(); NSRect(x: a.minX + 10, y: a.minY + 74, width: 60, height: 3).fill()
        var y = a.minY + 96
        for (k, v) in [("Client", info.client), ("Adresse", info.adresse), ("Dessiné par", info.auteur), ("Date", Self.dateText), ("Indice", info.indice)] {
            guard let v = v, !v.isEmpty else { continue }
            text(k.uppercased(), CGPoint(x: a.minX + 10, y: y), size: 7, weight: .semibold, color: Palette.dim)
            text(v, CGPoint(x: a.minX + 10, y: y + 10), size: 11, weight: .medium, maxWidth: leftW)
            y += 32
        }
        // sommaire
        y += 8
        text("SOMMAIRE", CGPoint(x: a.minX + 10, y: y), size: 7, weight: .semibold, color: Palette.dim); y += 13
        for (k, p) in pageList.enumerated() where y < a.maxY - 12 {
            text("\(k + 1)", CGPoint(x: a.minX + 10, y: y), size: 8.5, weight: .semibold)
            text(pageTitle(p), CGPoint(x: a.minX + 30, y: y), size: 8.5, maxWidth: leftW - 20)
            y += 13
        }
        // image 3D du premier plan
        let imgRect = NSRect(x: a.minX + leftW + 20, y: a.minY + 10, width: a.width - leftW - 30, height: a.height - 20)
        Palette.panel.setFill(); NSBezierPath(roundedRect: imgRect, xRadius: 6, yRadius: 6).fill()
        if let p = plans.first, let img = PdfExport.render3D(p, project: Editor.shared.project, size: CGSize(width: imgRect.width * 2, height: imgRect.height * 2)) {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: imgRect, xRadius: 6, yRadius: 6).addClip()
            img.draw(in: imgRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    // MARK: légende et nomenclature

    private func drawLegend() {
        let a = planArea
        var y = a.minY + 8
        text("Légende des symboles", CGPoint(x: a.minX + 6, y: y), size: 13, weight: .bold, color: Palette.ink)
        y += 24
        let items = plans.flatMap(\.items)
        let count = { (k: ItemKind, spot: Bool?) in items.filter { $0.kind == k && (spot == nil || $0.isSpot == spot!) }.count }
        let rows: [(String, String, Int, (CGPoint) -> Void)] = [
            ("Porte", "Bloc-porte, sens d'ouverture", count(.door, nil), { c in
                let p = NSBezierPath(); p.move(to: CGPoint(x: c.x - 6, y: c.y + 5)); p.line(to: CGPoint(x: c.x - 6, y: c.y - 6))
                p.appendArc(withCenter: CGPoint(x: c.x - 6, y: c.y + 5), radius: 11, startAngle: 270, endAngle: 0)
                Palette.ink.setStroke(); p.lineWidth = 1; p.stroke() }),
            ("Fenêtre", "Menuiserie dans le mur", count(.window, nil), { c in
                Palette.ink.setStroke()
                for dy in [-2.0, 2.0] { let p = NSBezierPath(); p.move(to: CGPoint(x: c.x - 8, y: c.y + dy)); p.line(to: CGPoint(x: c.x + 8, y: c.y + dy)); p.lineWidth = 0.8; p.stroke() } }),
            ("Prise de courant", "Prise 2P+T 16 A", count(.outlet, nil), { c in
                let p = NSBezierPath(); p.appendArc(withCenter: c, radius: 5, startAngle: 180, endAngle: 0); p.close(); Palette.electric.setFill(); p.fill() }),
            ("Interrupteur", "Commande d'éclairage", count(.lightSwitch, nil), { c in
                Palette.electric.setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)).fill()
                let p = NSBezierPath(); p.move(to: c); p.line(to: CGPoint(x: c.x + 6, y: c.y - 6)); Palette.electric.setStroke(); p.stroke() }),
            ("Point lumineux", "Plafonnier / applique", count(.lamp, false), { c in
                let r = NSRect(x: c.x - 6, y: c.y - 6, width: 12, height: 12)
                Palette.electric.setStroke(); let p = NSBezierPath(ovalIn: r); p.lineWidth = 1.2; p.stroke()
                let xp = NSBezierPath(); xp.move(to: CGPoint(x: r.minX + 2, y: r.minY + 2)); xp.line(to: CGPoint(x: r.maxX - 2, y: r.maxY - 2))
                xp.move(to: CGPoint(x: r.minX + 2, y: r.maxY - 2)); xp.line(to: CGPoint(x: r.maxX - 2, y: r.minY + 2)); xp.stroke() }),
            ("Spot encastré", "Spot LED au plafond", count(.lamp, true), { c in
                Palette.electric.setStroke(); let p = NSBezierPath(ovalIn: NSRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)); p.lineWidth = 1.2; p.stroke()
                Palette.electric.setFill(); NSBezierPath(ovalIn: NSRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)).fill() }),
        ]
        // tableau : symbole | désignation | description | quantité
        let x0 = a.minX + 6, colX: [CGFloat] = [x0, x0 + 40, x0 + 150, x0 + 300], tableW: CGFloat = 340
        func header(_ titles: [String], _ xs: [CGFloat], _ w: CGFloat) {
            Palette.panel.setFill(); NSRect(x: x0, y: y, width: w, height: 16).fill()
            for (t, x) in zip(titles, xs) { text(t, CGPoint(x: x + 4, y: y + 3), size: 7.5, weight: .semibold) }
            y += 16
        }
        header(["Symbole", "Désignation", "Description", "Qté"], colX, tableW)
        for (name, desc, n, sym) in rows {
            sym(CGPoint(x: colX[0] + 20, y: y + 9))
            text(name, CGPoint(x: colX[1] + 4, y: y + 4), size: 8.5, weight: .medium)
            text(desc, CGPoint(x: colX[2] + 4, y: y + 4), size: 8)
            text("\(n)", CGPoint(x: colX[3] + 4, y: y + 4), size: 8.5, weight: .semibold)
            y += 18
            line(CGPoint(x: x0, y: y), CGPoint(x: x0 + tableW, y: y), 0.3, Palette.dim)
        }

        // tableau électrique (circuits)
        let rx = a.minX + a.width * 0.5
        var ry = a.minY + 8
        text("Tableau électrique", CGPoint(x: rx, y: ry), size: 13, weight: .bold, color: Palette.ink)
        ry += 24
        let circuits = plans.flatMap { p in p.circuits.map { (p, $0) } }
        let cx: [CGFloat] = [rx, rx + 22, rx + 150, rx + 225, rx + 270, rx + 310]
        let cw: CGFloat = min(a.maxX - rx - 6, 360)
        Palette.panel.setFill(); NSRect(x: rx, y: ry, width: cw, height: 16).fill()
        for (t, x) in zip(["", "Circuit", "Type", "Calibre", "Points", "Plan"], cx) { text(t, CGPoint(x: x + 4, y: ry + 3), size: 7.5, weight: .semibold) }
        ry += 16
        if circuits.isEmpty {
            text("Aucun circuit : « Proposer les circuits » dans le panneau de droite les crée.", CGPoint(x: rx + 4, y: ry + 5), size: 8, color: Palette.dim, maxWidth: cw - 8)
            ry += 20
        }
        for (p, c) in circuits where ry < a.maxY - 120 {
            (Materials.hex(c.color) ?? Palette.electric).setFill(); NSRect(x: cx[0] + 6, y: ry + 4, width: 10, height: 10).fill()
            text(c.name, CGPoint(x: cx[1] + 4, y: ry + 4), size: 8, weight: .medium, maxWidth: 124)
            text(Electric.kindLabel(c.kind), CGPoint(x: cx[2] + 4, y: ry + 4), size: 8, maxWidth: 72)
            text("\(c.amps) A", CGPoint(x: cx[3] + 4, y: ry + 4), size: 8)
            let n = Electric.points(of: c, in: p).count, lim = Electric.maxPoints(c)
            text("\(n) / \(lim)", CGPoint(x: cx[4] + 4, y: ry + 4), size: 8, weight: n > lim ? .bold : .regular, color: n > lim ? .systemRed : Palette.text)
            text(p.name, CGPoint(x: cx[5] + 4, y: ry + 4), size: 8, maxWidth: max(cw - (cx[5] - rx) - 8, 20))
            ry += 18
            line(CGPoint(x: rx, y: ry), CGPoint(x: rx + cw, y: ry), 0.3, Palette.dim)
        }

        // pièces et surfaces
        ry += 16
        text("Pièces et surfaces", CGPoint(x: rx, y: ry), size: 13, weight: .bold, color: Palette.ink)
        ry += 24
        var total = 0.0
        for p in plans {
            let rooms = Rooms.find(in: p)
            for r in rooms where ry < a.maxY - 24 {
                let u = Norms.usage(of: r, in: p, roomCount: rooms.count).0
                text("\(u.short) — \(PdfExport.planLabel(p))", CGPoint(x: rx + 4, y: ry), size: 8, maxWidth: cw - 80)
                text(String(format: "%.2f m²", r.area).replacingOccurrences(of: ".", with: ","), CGPoint(x: rx + cw - 60, y: ry), size: 8, weight: .medium)
                total += r.area
                ry += 14
            }
        }
        if total > 0 {
            line(CGPoint(x: rx, y: ry), CGPoint(x: rx + cw, y: ry), 0.5)
            text("Total", CGPoint(x: rx + 4, y: ry + 3), size: 8.5, weight: .bold)
            text(String(format: "%.2f m²", total).replacingOccurrences(of: ".", with: ","), CGPoint(x: rx + cw - 60, y: ry + 3), size: 8.5, weight: .bold)
        }
    }

    // MARK: petite légende sous le plan

    private func drawPlanLegend(_ electric: Bool) {
        let a = planArea
        let y = a.maxY - 4
        let t = electric ? "Plan électrique : chaque élément porte la couleur de son circuit ; pointillés = interrupteur → lampes. Légende complète : page « Légende et nomenclature »."
                         : "Cotes en centimètres. Légende complète : page « Légende et nomenclature »."
        text(t, CGPoint(x: a.minX, y: y), size: 7, color: Palette.dim)
    }
}
