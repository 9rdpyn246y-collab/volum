// PdfExport — « Exporter en PDF » : on choisit ce qui figure sur le plan (cotes, meubles, prises…),
// puis Volum fait un PDF propre (une page par plan), avec cartouche et légende.
import Cocoa
import PDFKit

enum PdfExport {
    struct Settings {
        var options = PlanCanvas.PrintOptions()
        var allPlans = false
        var landscape = true
        var a3 = false
        var title = ""
    }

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
        return s
    }
    static func saveSettings(_ s: Settings) {
        let d = UserDefaults.standard
        let o = s.options
        for (k, v) in [("cotes", o.dims), ("surfaces", o.areas), ("meubles", o.furniture), ("nomsMeubles", o.furnitureNames),
                       ("ouvertures", o.openings), ("prises", o.outlets), ("interrupteurs", o.switches), ("lampes", o.lamps),
                       ("quadrillage", o.grid), ("sols", o.floorColor), ("paysage", s.landscape), ("a3", s.a3)] {
            d.set(v, forKey: keyPrefix + k)
        }
    }

    // MARK: la fenêtre « Ce que tu veux sur le PDF »

    static func ask() -> Settings? {
        var s = loadSettings()
        let a = NSAlert()
        a.messageText = "Exporter en PDF"
        a.informativeText = "Coche ce que tu veux voir sur le plan."
        func box(_ title: String, _ on: Bool) -> NSButton { let b = NSButton(checkboxWithTitle: title, target: nil, action: nil); b.state = on ? .on : .off; return b }
        let o = s.options
        let dims = box("Cotes des murs", o.dims), areas = box("Surfaces des pièces", o.areas)
        let furn = box("Meubles", o.furniture), names = box("Noms des meubles", o.furnitureNames)
        let open = box("Portes et fenêtres", o.openings), outlets = box("Prises", o.outlets)
        let sw = box("Interrupteurs", o.switches), lamps = box("Lampes", o.lamps)
        let grid = box("Quadrillage", o.grid), floors = box("Couleur des sols", o.floorColor)
        let which = NSPopUpButton(frame: .zero, pullsDown: false)
        which.addItems(withTitles: ["Le plan ouvert", "Tous les plans du projet (une page chacun)"])
        let paper = NSPopUpButton(frame: .zero, pullsDown: false)
        paper.addItems(withTitles: ["A4 paysage", "A4 portrait", "A3 paysage", "A3 portrait"])
        paper.selectItem(at: (s.a3 ? 2 : 0) + (s.landscape ? 0 : 1))
        let title = NSTextField(string: ""); title.placeholderString = "Titre (facultatif)"
        title.translatesAutoresizingMaskIntoConstraints = false
        title.widthAnchor.constraint(equalToConstant: 260).isActive = true
        let grid1 = NSGridView(views: [
            [NSTextField(labelWithString: "Sur le plan"), dims, areas],
            [NSGridCell.emptyContentView, open, floors],
            [NSGridCell.emptyContentView, furn, names],
            [NSTextField(labelWithString: "Électricité"), outlets, sw],
            [NSGridCell.emptyContentView, lamps, grid],
            [NSTextField(labelWithString: "Plans"), which, NSGridCell.emptyContentView],
            [NSTextField(labelWithString: "Papier"), paper, NSGridCell.emptyContentView],
            [NSTextField(labelWithString: "Titre"), title, NSGridCell.emptyContentView],
        ])
        grid1.rowSpacing = 8; grid1.columnSpacing = 14
        grid1.column(at: 0).xPlacement = .trailing
        for k in 5...7 { grid1.row(at: k).mergeCells(in: NSRange(location: 1, length: 2)) }
        grid1.frame = NSRect(x: 0, y: 0, width: 470, height: 270)
        a.accessoryView = grid1
        a.addButton(withTitle: "Exporter…")
        a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        func on(_ b: NSButton) -> Bool { b.state == .on }
        s.options = PlanCanvas.PrintOptions(dims: on(dims), areas: on(areas), furniture: on(furn), furnitureNames: on(names),
                                            openings: on(open), outlets: on(outlets), switches: on(sw), lamps: on(lamps),
                                            grid: on(grid), floorColor: on(floors))
        s.allPlans = which.indexOfSelectedItem == 1
        s.a3 = paper.indexOfSelectedItem >= 2
        s.landscape = paper.indexOfSelectedItem % 2 == 0
        s.title = title.stringValue.trimmingCharacters(in: .whitespaces)
        saveSettings(s)
        return s
    }

    // MARK: fabriquer le PDF

    static func pageSize(_ s: Settings) -> NSSize {
        let short: CGFloat = s.a3 ? 842 : 595, long: CGFloat = s.a3 ? 1191 : 842
        return s.landscape ? NSSize(width: long, height: short) : NSSize(width: short, height: long)
    }

    static func make(_ plans: [Plan], _ s: Settings) -> Data? {
        let doc = PDFDocument()
        for plan in plans {
            let page = PrintPage(frame: NSRect(origin: .zero, size: pageSize(s)), plan: plan, settings: s)
            let data = page.dataWithPDF(inside: page.bounds)
            if let one = PDFDocument(data: data), let p = one.page(at: 0) { doc.insert(p, at: doc.pageCount) }
        }
        return doc.pageCount > 0 ? doc.dataRepresentation() : nil
    }

    static func start() {
        let ed = Editor.shared
        guard let current = ed.plan else { MarcUpdater.showAlert("Exporter en PDF", "Ouvre d'abord un plan."); return }
        guard let s = ask() else { return }
        let plans = s.allPlans ? ed.project.plans : [current]
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = (s.allPlans ? Store.projectName : current.name) + ".pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = make(plans, s) else { MarcUpdater.showAlert("Export impossible", "Le PDF n'a pas pu être fabriqué."); return }
        do { try data.write(to: url, options: .atomic); NSWorkspace.shared.open(url) }
        catch { MarcUpdater.showAlert("Export impossible", error.localizedDescription) }
    }
}

/// Une page du PDF : cartouche en haut, le plan au milieu, la légende en bas.
final class PrintPage: NSView {
    let plan: Plan
    let settings: PdfExport.Settings
    private let canvas = PlanCanvas()
    override var isFlipped: Bool { true }

    init(frame: NSRect, plan: Plan, settings: PdfExport.Settings) {
        self.plan = plan
        self.settings = settings
        super.init(frame: frame)
        canvas.planOverride = plan
        canvas.printing = settings.options
        canvas.frame = NSRect(x: 28, y: 64, width: frame.width - 56, height: frame.height - 64 - 52)
        addSubview(canvas)
        canvas.fit(margin: 24)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill(); bounds.fill()
        let W = bounds.width, H = bounds.height
        // cartouche
        let title = settings.title.isEmpty ? plan.name : settings.title
        (title as NSString).draw(at: CGPoint(x: 28, y: 20), withAttributes: [.font: NSFont.systemFont(ofSize: 18, weight: .bold), .foregroundColor: Palette.ink])
        let rooms = Rooms.find(in: plan)
        let area = rooms.map(\.area).reduce(0, +)
        let df = DateFormatter(); df.locale = Locale(identifier: "fr_FR"); df.dateStyle = .long
        var sub = "\(Store.projectName) · \(plan.type.label)"
        if area > 0 { sub += " · " + String(format: "%.2f m²", area).replacingOccurrences(of: ".", with: ",") }
        sub += " · \(df.string(from: Date())) · cotes en cm"
        (sub as NSString).draw(at: CGPoint(x: 28, y: 44), withAttributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: Palette.dim])
        let logo = "VOLUM" as NSString
        let la: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 16, weight: .black), .foregroundColor: Palette.ink, .kern: 2]
        let ls = logo.size(withAttributes: la)
        logo.draw(at: CGPoint(x: W - 28 - ls.width, y: 20), withAttributes: la)
        Palette.accent.setFill(); NSRect(x: W - 28 - ls.width, y: 22 + ls.height, width: ls.width, height: 3).fill()
        Palette.dim.withAlphaComponent(0.4).setFill(); NSRect(x: 28, y: 60, width: W - 56, height: 0.5).fill()

        // légende
        var x: CGFloat = 28
        let y = H - 34
        let font: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9), .foregroundColor: Palette.text]
        Palette.dim.withAlphaComponent(0.4).setFill(); NSRect(x: 28, y: H - 48, width: W - 56, height: 0.5).fill()
        func entry(_ text: String, _ symbol: (CGPoint) -> Void) {
            symbol(CGPoint(x: x + 6, y: y + 6))
            (text as NSString).draw(at: CGPoint(x: x + 16, y: y), withAttributes: font)
            x += 16 + (text as NSString).size(withAttributes: font).width + 18
        }
        let o = settings.options
        entry("Mur") { c in Palette.ink.setFill(); NSRect(x: c.x - 6, y: c.y - 2, width: 12, height: 4).fill() }
        if o.openings {
            entry("Porte / fenêtre") { c in
                let p = NSBezierPath(); p.move(to: CGPoint(x: c.x - 5, y: c.y + 4)); p.line(to: CGPoint(x: c.x - 5, y: c.y - 5))
                p.appendArc(withCenter: CGPoint(x: c.x - 5, y: c.y + 4), radius: 9, startAngle: 270, endAngle: 0)
                Palette.ink.setStroke(); p.lineWidth = 1; p.stroke()
            }
        }
        if o.outlets {
            entry("Prise") { c in
                let p = NSBezierPath(); p.appendArc(withCenter: c, radius: 4, startAngle: 180, endAngle: 0); p.close()
                Palette.electric.setFill(); p.fill()
            }
        }
        if o.switches {
            entry("Interrupteur") { c in
                Palette.electric.setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)).fill()
                let p = NSBezierPath(); p.move(to: c); p.line(to: CGPoint(x: c.x + 5, y: c.y - 5)); Palette.electric.setStroke(); p.stroke()
            }
        }
        if o.lamps {
            entry("Lampe") { c in
                let r = NSRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10)
                Palette.electric.setStroke(); let p = NSBezierPath(ovalIn: r); p.lineWidth = 1.2; p.stroke()
                let xp = NSBezierPath(); xp.move(to: CGPoint(x: r.minX + 1.5, y: r.minY + 1.5)); xp.line(to: CGPoint(x: r.maxX - 1.5, y: r.maxY - 1.5))
                xp.move(to: CGPoint(x: r.minX + 1.5, y: r.maxY - 1.5)); xp.line(to: CGPoint(x: r.maxX - 1.5, y: r.minY + 1.5)); xp.stroke()
            }
        }
        if o.lamps && plan.items.contains(where: \.isSpot) {
            entry("Spot encastré") { c in
                Palette.electric.setStroke(); let p = NSBezierPath(ovalIn: NSRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)); p.lineWidth = 1.2; p.stroke()
                Palette.electric.setFill(); NSBezierPath(ovalIn: NSRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)).fill()
            }
        }
        if o.furniture {
            entry("Meuble") { c in
                let r = NSRect(x: c.x - 6, y: c.y - 4, width: 12, height: 8)
                Palette.ink.withAlphaComponent(0.15).setFill(); r.fill(); Palette.ink.withAlphaComponent(0.7).setStroke(); NSBezierPath(rect: r).stroke()
            }
        }
        let made = "Fait avec Volum" as NSString
        let ms = made.size(withAttributes: font)
        made.draw(at: CGPoint(x: W - 28 - ms.width, y: y), withAttributes: font)
    }
}
