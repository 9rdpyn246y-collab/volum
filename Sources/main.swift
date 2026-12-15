// Volum — faire le plan d'une pièce, d'une maison ou d'un extérieur, puis le voir en 3D.
import Cocoa
import PDFKit
import SceneKit
import UniformTypeIdentifiers

let appName = "Volum"

// MARK: - Arborescence (à gauche, masquée par défaut) : plans › pièces et meubles

/// Int sans risque de plantage (valeur infinie ou NaN = 0).
func safeInt(_ v: Double) -> Int { v.isFinite && abs(v) < 1e9 ? Int(v) : 0 }

final class PlanNode: NSObject {
    enum Kind { case plan(Int), room(String), group(String), element(Selection) }
    let kind: Kind
    /// Clé stable pour garder les groupes ouverts d'un rechargement à l'autre.
    var key = ""
    let title: String
    let subtitle: String
    var children: [PlanNode] = []
    var symbol = ""
    init(_ kind: Kind, _ title: String, _ subtitle: String = "") { self.kind = kind; self.title = title; self.subtitle = subtitle }
}

final class PlansSidebar: NSView, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private let editor = Editor.shared
    private let outline = NSOutlineView()
    private var roots: [PlanNode] = []
    private var reloading = false
    var onNewPlan: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = cg(Palette.panel)

        let header = NSTextField(labelWithString: "Plans et pièces")
        header.font = .systemFont(ofSize: 13, weight: .semibold)
        header.textColor = Palette.ink

        let col = NSTableColumn(identifier: .init("nom"))
        col.resizingMask = .autoresizingMask
        outline.addTableColumn(col)
        outline.outlineTableColumn = col
        outline.headerView = nil
        outline.backgroundColor = .clear
        outline.style = .sourceList
        outline.rowHeight = 30
        outline.indentationPerLevel = 12
        outline.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.doubleAction = #selector(rename)

        let menu = NSMenu()
        let newItem = NSMenuItem(title: "Nouveau plan…", action: #selector(newPlan), keyEquivalent: ""); newItem.target = self
        let renameItem = NSMenuItem(title: "Renommer…", action: #selector(rename), keyEquivalent: ""); renameItem.target = self
        let delItem = NSMenuItem(title: "Supprimer", action: #selector(remove), keyEquivalent: ""); delItem.target = self
        menu.items = [newItem, .separator(), renameItem, delItem]
        outline.menu = menu

        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        let hint = NSTextField(labelWithString: "Clic droit pour ajouter un plan.")
        hint.font = .systemFont(ofSize: 10); hint.textColor = Palette.dim

        for v in [header, scroll, hint] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: hint.topAnchor, constant: -6),
            hint.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            hint.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
        reload()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); layer?.backgroundColor = cg(Palette.panel) }

    private func pointIn(_ p: Pt, _ poly: [Pt]) -> Bool {
        var inside = false
        var j = poly.count - 1
        for i in poly.indices {
            let a = poly[i], b = poly[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    private func build() {
        roots = editor.project.plans.enumerated().map { (i, plan) in
            let node = PlanNode(.plan(i), plan.name, plan.type.label)
            switch plan.type {
            case .piece: node.symbol = "bed.double"
            case .maison: node.symbol = "house"
            case .exterieur: node.symbol = "tree"
            }
            node.key = "p\(i)"
            let rooms = Rooms.find(in: plan)
            // à quelle pièce appartient un point ? (-1 = hors pièce)
            func roomOf(_ p: Pt) -> Int { rooms.firstIndex { pointIn(p, $0.axis) } ?? -1 }
            func roomOfWall(_ w: Wall) -> Int {
                rooms.firstIndex { r in r.axis.contains { $0.dist(w.a) < 1 } && r.axis.contains { $0.dist(w.b) < 1 } } ?? -1
            }
            func m(_ v: Double) -> String { String(format: "%.2f m", v / 100).replacingOccurrences(of: ".", with: ",") }

            var buckets: [Int: [String: [PlanNode]]] = [:]
            func add(_ room: Int, _ group: String, _ n: PlanNode) { buckets[room, default: [:]][group, default: []].append(n) }
            for (k, w) in plan.walls.enumerated() {
                add(roomOfWall(w), "Murs", PlanNode(.element(.wall(w.id)), "Mur \(k + 1)", "\(m(w.length)) · \(safeInt(w.thickness)) cm"))
            }
            for it in plan.items {
                let pos: Pt
                if let w = plan.wall(it.wallID) {
                    let side = it.kind.isOpening ? 1.0 : it.side
                    pos = w.point(at: it.t) + w.normal * (side * (w.thickness / 2 + 5))
                } else { pos = it.pos }
                var r = roomOf(pos)
                if r < 0, it.kind.isOpening, let w = plan.wall(it.wallID) { r = roomOf(w.point(at: it.t) - w.normal * (w.thickness / 2 + 5)) }
                let group: String
                switch it.kind {
                case .door: group = "Portes"
                case .window: group = "Fenêtres"
                case .outlet: group = "Prises"
                case .lightSwitch: group = "Interrupteurs"
                case .lamp: group = "Lampes"
                }
                let sub = it.kind.isOpening ? "\(safeInt(it.width)) × \(safeInt(it.height))" : "à \(safeInt(it.elevation)) cm du sol"
                add(r, group, PlanNode(.element(.item(it.id)), it.kind == .lamp ? Lights.name(it) : it.kind.label, sub))
            }
            for f in plan.furniture {
                add(roomOf(f.pos), "Meubles", PlanNode(.element(.furniture(f.id)), f.name, "\(safeInt(f.width)) × \(safeInt(f.depth))"))
            }
            let order = ["Murs", "Portes", "Fenêtres", "Prises", "Interrupteurs", "Lampes", "Meubles"]
            func groups(_ room: Int) -> [PlanNode] {
                order.compactMap { g in
                    guard let list = buckets[room]?[g], !list.isEmpty else { return nil }
                    let gn = PlanNode(.group(g), g, "\(list.count)")
                    gn.key = "p\(i)/r\(room)/\(g)"
                    gn.children = list
                    return gn
                }
            }
            for (k, r) in rooms.enumerated() {
                let area = String(format: "%.2f m²", r.area).replacingOccurrences(of: ".", with: ",")
                let u = Norms.usage(of: r, in: plan, roomCount: rooms.count)
                let rname = u.guessed && u.0 == .autre ? (rooms.count > 1 ? "Zone \(k + 1)" : "Pièce") : u.0.label
                let rn = PlanNode(.room("\(k)"), rname, area)
                rn.key = "p\(i)/r\(k)"
                rn.children = groups(k)
                node.children.append(rn)
            }
            let outside = groups(-1)
            if !outside.isEmpty {
                if rooms.isEmpty {
                    node.children += outside
                } else {
                    let on = PlanNode(.room("hors"), "Hors des pièces", "")
                    on.key = "p\(i)/r-1"
                    on.children = outside
                    node.children.append(on)
                }
            }
            return node
        }
    }

    private var expanded = Set<String>()
    func outlineViewItemDidExpand(_ n: Notification) {
        if !reloading, let k = (n.userInfo?["NSObject"] as? PlanNode)?.key { expanded.insert(k) }
    }
    func outlineViewItemDidCollapse(_ n: Notification) {
        if !reloading, let k = (n.userInfo?["NSObject"] as? PlanNode)?.key { expanded.remove(k) }
    }

    private func restoreExpansion(_ nodes: [PlanNode]) {
        for n in nodes where !n.children.isEmpty {
            var open = expanded.contains(n.key)
            if case .room = n.kind { open = open || !expanded.contains("ferme:" + n.key) }
            if open { outline.expandItem(n); restoreExpansion(n.children) }
        }
    }

    private func find(_ sel: Selection, in nodes: [PlanNode]) -> PlanNode? {
        for n in nodes {
            if case .element(let s) = n.kind, s == sel { return n }
            if let f = find(sel, in: n.children) { return f }
        }
        return nil
    }

    func reload() {
        reloading = true
        build()
        outline.reloadData()
        if let i = editor.currentIndex, roots.indices.contains(i) {
            outline.expandItem(roots[i])
            restoreExpansion(roots[i].children)
            var target: PlanNode = roots[i]
            if let sel = editor.selection, let n = find(sel, in: roots[i].children) {
                // on ouvre le chemin jusqu'à l'élément choisi sur le plan
                var chain: [PlanNode] = []
                var cur: PlanNode? = outline.parent(forItem: n) as? PlanNode
                while let c = cur { chain.insert(c, at: 0); cur = outline.parent(forItem: c) as? PlanNode }
                chain.forEach { outline.expandItem($0) }
                target = n
            }
            let row = outline.row(forItem: target)
            if row >= 0 { outline.selectRowIndexes([row], byExtendingSelection: false); outline.scrollRowToVisible(row) }
        }
        reloading = false
    }

    func outlineView(_ o: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? PlanNode)?.children.count ?? roots.count
    }
    func outlineView(_ o: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? PlanNode)?.children[index] ?? roots[index]
    }
    func outlineView(_ o: NSOutlineView, isItemExpandable item: Any) -> Bool {
        !((item as? PlanNode)?.children.isEmpty ?? true)
    }

    func outlineView(_ o: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let n = item as? PlanNode else { return nil }
        let symbol: String
        switch n.kind {
        case .plan: symbol = n.symbol.isEmpty ? "doc" : n.symbol
        case .room: symbol = "square.dashed"
        case .group(let g):
            switch g {
            case "Murs": symbol = "square.split.2x2"
            case "Portes": symbol = "door.left.hand.closed"
            case "Fenêtres": symbol = "window.casement"
            case "Prises": symbol = "powerplug"
            case "Interrupteurs": symbol = "lightswitch.on"
            case "Lampes": symbol = "lightbulb"
            default: symbol = "sofa"
            }
        case .element(let e):
            switch e {
            case .wall: symbol = "line.diagonal"
            case .item: symbol = "smallcircle.filled.circle"
            case .furniture: symbol = "cube"
            }
        }
        let cell = NSTableCellView()
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = Palette.accent
        let t = NSTextField(labelWithString: n.title)
        t.font = .systemFont(ofSize: 12, weight: { if case .plan = n.kind { return .semibold }; return .regular }())
        t.textColor = Palette.ink
        t.lineBreakMode = .byTruncatingTail
        let st = NSTextField(labelWithString: n.subtitle)
        st.font = .systemFont(ofSize: 10); st.textColor = Palette.dim
        let h = NSStackView(views: [icon, t, NSView(), st]); h.spacing = 6
        h.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(h)
        NSLayoutConstraint.activate([
            h.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            h.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            h.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private func planIndex(of n: PlanNode) -> Int? {
        var cur: PlanNode? = n
        while let c = cur {
            if case .plan(let i) = c.kind { return i }
            cur = outline.parent(forItem: c) as? PlanNode
        }
        return nil
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !reloading, outline.selectedRow >= 0, let n = outline.item(atRow: outline.selectedRow) as? PlanNode,
              let i = planIndex(of: n), editor.project.plans.indices.contains(i) else { return }
        if i != editor.currentIndex { editor.currentIndex = i }
        if case .element(let sel) = n.kind { editor.tool = .select; editor.selection = sel }
    }

    private var clickedPlan: Int? {
        let row = outline.clickedRow >= 0 ? outline.clickedRow : outline.selectedRow
        guard let n = outline.item(atRow: row) as? PlanNode else { return editor.currentIndex }
        return planIndex(of: n)
    }

    @objc func newPlan() { onNewPlan?() }

    @objc func rename() {
        guard let i = clickedPlan, editor.project.plans.indices.contains(i) else { return }
        let a = NSAlert()
        a.messageText = "Renommer le plan"
        let f = NSTextField(string: editor.project.plans[i].name)
        f.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        a.accessoryView = f
        a.addButton(withTitle: "Renommer"); a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = f
        if a.runModal() == .alertFirstButtonReturn { editor.renamePlan(at: i, to: f.stringValue.trimmingCharacters(in: .whitespaces)) }
    }

    @objc func remove() {
        guard let i = clickedPlan, editor.project.plans.indices.contains(i) else { return }
        let a = NSAlert()
        a.messageText = "Supprimer « \(editor.project.plans[i].name) » ?"
        a.informativeText = "Tu pourras l'annuler avec ⌘Z."
        a.addButton(withTitle: "Supprimer")
        a.addButton(withTitle: "Annuler")
        if a.runModal() == .alertFirstButtonReturn { editor.removePlan(at: i) }
    }
}

// MARK: - Cartes de l'écran d'accueil (voir Home.swift)

/// Une carte cliquable : icône au centre, titre et sous-titre centrés dessous.
final class ChoiceCard: NSView {
    private let action: () -> Void
    private var hovering = false { didSet { updateLook() } }

    init(symbol: String, title: String, subtitle: String, action: @escaping () -> Void) {
        self.action = action
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 14
        layer?.borderWidth = 1
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 200).isActive = true
        heightAnchor.constraint(equalToConstant: 200).isActive = true

        let cfg = NSImage.SymbolConfiguration(pointSize: 44, weight: .light)
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title)?.withSymbolConfiguration(cfg) ?? NSImage())
        icon.contentTintColor = Palette.accent
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.heightAnchor.constraint(equalToConstant: 60).isActive = true
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 15, weight: .semibold); t.textColor = Palette.ink; t.alignment = .center
        let st = NSTextField(labelWithString: subtitle)
        st.font = .systemFont(ofSize: 12); st.textColor = Palette.dim; st.alignment = .center
        let v = NSStackView(views: [icon, t, st])
        v.orientation = .vertical
        v.alignment = .centerX
        v.spacing = 6
        v.setCustomSpacing(16, after: icon)
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        NSLayoutConstraint.activate([v.centerXAnchor.constraint(equalTo: centerXAnchor), v.centerYAnchor.constraint(equalTo: centerYAnchor),
                                     v.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -20)])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil))
        updateLook()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    private func updateLook() {
        layer?.backgroundColor = cg(hovering ? Palette.accent.withAlphaComponent(0.10) : Palette.sheet)
        layer?.borderColor = cg(Palette.accent.withAlphaComponent(hovering ? 1 : 0.25))
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateLook() }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }
    override func mouseDown(with event: NSEvent) { layer?.opacity = 0.8 }
    override func mouseUp(with event: NSEvent) {
        layer?.opacity = 1
        if bounds.contains(convert(event.locationInWindow, from: nil)) { action() }
    }
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}

// MARK: - Fenêtre principale

final class MainController: NSObject, NSToolbarDelegate {
    let editor = Editor.shared
    let root = NSView()
    let sidebar = PlansSidebar()
    var sidebarWidth: NSLayoutConstraint!
    var showingSidebar = false
    private var sidebarReloadScheduled = false
    let planPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    let projectPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    lazy var sidebarButton: NSButton = {
        let b = ActionButton("", symbol: "sidebar.left") { [weak self] in self?.toggleSidebar() }
        b.bezelStyle = .texturedRounded
        b.toolTip = "Afficher les plans et les pièces"
        return b
    }()
    let inspector = Inspector()
    let claudePanel = ClaudePanel()
    let right = NSView()
    var rightWidth: NSLayoutConstraint!
    var showingClaude = false
    let canvas = PlanCanvas()
    let scnView = VolumSCNView()
    let bar3D = View3DBar()
    /// Début d'un mur commencé dans la 3D (clic droit sur le sol).
    var wallStart3D: Pt?
    /// Mode Éditer de la 3D (v1.57) : on attrape et on déplace les objets (voir Move3D.swift).
    var edit3D = false
    var grab3D: Grab3D?
    var dragging3D = false
    var cutawayTimer: Timer?
    var lastCutaway: Set<UUID>?
    let home = HomeView()
    /// L'écran d'accueil est affiché (au lancement, ou menu Fichier → Accueil).
    var showingHome = true {
        didSet { if showingHome != oldValue { updateRightPanel(); refreshVisibility() } }
    }
    let center = NSView()
    /// Faux pendant l'intro (barre du haut vide).
    var chromeVisible = true
    let toolPicker = NSSegmentedControl()
    let modePicker = NSSegmentedControl(labels: ["Plan 2D", "Vue 3D"], trackingMode: .selectOne, target: nil, action: nil)
    var showing3D = false
    private var showing3DBefore = false
    var scenePlanID: UUID?
    /// v1.36 : suit le passage clair / sombre du Mac pour refaire le ciel de la 3D
    private var appearanceObs: NSKeyValueObservation?
    static let furnitureSegment = Tool.allCases.count
    lazy var furnitureMenu = MainController.furnitureMenu(target: self, action: #selector(addFurniture(_:)))
    lazy var fitButton: NSButton = {
        let b = ActionButton("", symbol: "scope") { [weak self] in self?.fit() }
        b.bezelStyle = .texturedRounded
        b.toolTip = "Recentrer le plan"
        return b
    }()

    override init() {
        super.init()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.cgColor

        // barre d'outils du haut
        toolPicker.segmentCount = Tool.allCases.count + 1   // + le bouton Meubles, dans le même groupe
        toolPicker.trackingMode = .selectOne
        for t in Tool.allCases {
            if let img = NSImage(systemSymbolName: t.symbol, accessibilityDescription: t.label) {
                toolPicker.setImage(img, forSegment: t.rawValue)
                toolPicker.setWidth(34, forSegment: t.rawValue)
            } else {
                toolPicker.setLabel(t.label, forSegment: t.rawValue)
            }
            toolPicker.setToolTip("\(t.label) (\(t.shortcut))", forSegment: t.rawValue)
        }
        toolPicker.selectedSegment = 0
        toolPicker.target = self
        toolPicker.action = #selector(toolChanged)
        let fs = MainController.furnitureSegment
        toolPicker.setImage(NSImage(systemSymbolName: "sofa", accessibilityDescription: "Meubles"), forSegment: fs)
        toolPicker.setWidth(34, forSegment: fs)
        toolPicker.setToolTip("Meubles : ajouter un meuble", forSegment: fs)
        modePicker.selectedSegment = 0
        modePicker.target = self
        modePicker.action = #selector(modeChanged)
        fitButton.toolTip = "Recentrer (⌘0)"
        fitButton.bezelStyle = .texturedRounded

        scnView.allowsCameraControl = true
        scnView.autoenablesDefaultLighting = false
        scnView.antialiasingMode = .multisampling4X
        scnView.defaultCameraController.interactionMode = .orbitTurntable
        scnView.backgroundColor = Palette.sheet

        for v in [sidebar, center, right] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        for v in [inspector, claudePanel] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            right.addSubview(v)
            NSLayoutConstraint.activate([
                v.topAnchor.constraint(equalTo: right.topAnchor), v.bottomAnchor.constraint(equalTo: right.bottomAnchor),
                v.leadingAnchor.constraint(equalTo: right.leadingAnchor), v.trailingAnchor.constraint(equalTo: right.trailingAnchor),
            ])
        }
        claudePanel.isHidden = true
        sidebarWidth = sidebar.widthAnchor.constraint(equalToConstant: 0)
        sidebar.isHidden = true
        sidebar.onNewPlan = { [weak self] in self?.newPlanDialog(type: nil) }
        planPicker.target = self
        planPicker.action = #selector(pickPlan)
        planPicker.translatesAutoresizingMaskIntoConstraints = false
        planPicker.widthAnchor.constraint(equalToConstant: 170).isActive = true
        NotificationCenter.default.addObserver(forName: .volumPhotoPlan, object: nil, queue: .main) { [weak self] _ in self?.photoPlan() }
        NotificationCenter.default.addObserver(forName: .volumNewPlan, object: nil, queue: .main) { [weak self] n in
            self?.newPlanDialog(type: (n.object as? String).flatMap(PlanType.init(rawValue:)))
        }
        home.onNewPlan = { [weak self] t in self?.homeNewPlan(type: t) }
        home.onPhotoPlan = { [weak self] in self?.photoPlan(newProject: true) }
        home.onOpenProject = { [weak self] dir in self?.openFromHome(dir) }
        projectPicker.target = self
        projectPicker.action = #selector(pickProject)
        projectPicker.translatesAutoresizingMaskIntoConstraints = false
        projectPicker.widthAnchor.constraint(equalToConstant: 150).isActive = true
        rebuildPlanPicker()
        rightWidth = right.widthAnchor.constraint(equalToConstant: 250)
        for v in [canvas, scnView, home] {
            v.translatesAutoresizingMaskIntoConstraints = false
            center.addSubview(v)
            NSLayoutConstraint.activate([
                v.topAnchor.constraint(equalTo: center.topAnchor), v.bottomAnchor.constraint(equalTo: center.bottomAnchor),
                v.leadingAnchor.constraint(equalTo: center.leadingAnchor), v.trailingAnchor.constraint(equalTo: center.trailingAnchor),
            ])
        }
        // barre de la 3D : visite + heure du jour
        bar3D.translatesAutoresizingMaskIntoConstraints = false
        center.addSubview(bar3D, positioned: .above, relativeTo: scnView)
        NSLayoutConstraint.activate([
            bar3D.trailingAnchor.constraint(equalTo: center.trailingAnchor, constant: -14),
            bar3D.topAnchor.constraint(equalTo: center.topAnchor, constant: 14),
        ])
        bar3D.onWalk = { [weak self] in self?.toggleWalk() }
        bar3D.onHour = { [weak self] _ in self?.scheduleRebuild3D() }
        bar3D.onDrop = { [weak self] p in self?.dropPerson(atWindow: p) }
        scnView.onExitWalk = { [weak self] in self?.toggleWalk() }
        scnView.onContextMenu = { [weak self] v in self?.menu3D(at: v) }
        bar3D.onBrush = { [weak self] b in self?.brushMenu(from: b) }
        bar3D.onLights = { [weak self] b in self?.lightsMenu(from: b) }
        scnView.onClick = { [weak self] v in
            guard let s = self else { return false }
            if s.edit3D { s.editor.selection = nil; return true }   // clic dans le vide : plus rien de choisi
            return s.paint3D(at: v) || s.switch3D(at: v)
        }
        scnView.onEscape = { [weak self] in
            guard let s = self else { return false }
            if s.edit3D { if s.editor.selection != nil { s.editor.selection = nil } else { s.setEdit3D(false) }; return true }
            guard s.brush != nil else { return false }; s.setBrush(nil); return true
        }
        bar3D.onEdit = { [weak self] in guard let s = self else { return }; s.setEdit3D(!s.edit3D) }
        scnView.onEditDown = { [weak self] v in self?.editDown3D(at: v) ?? false }
        scnView.onEditDrag = { [weak self] v, alt in self?.editDrag3D(at: v, alt: alt) }
        scnView.onEditUp = { [weak self] in self?.editUp3D() }
        scnView.onEditKey = { [weak self] k in
            guard let s = self, s.edit3D, k == "r", case .furniture? = s.editor.selection else { return false }
            s.editor.rotateSelection(); return true
        }
        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebarWidth,
            center.topAnchor.constraint(equalTo: root.topAnchor),
            center.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: 1),
            center.trailingAnchor.constraint(equalTo: right.leadingAnchor, constant: -1),
            center.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            right.topAnchor.constraint(equalTo: root.topAnchor),
            right.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            right.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            rightWidth,
        ])

        var lastPlanID = editor.plan?.id
        editor.observers.append { [weak self] _ in
            self?.undoButton.isEnabled = self?.editor.canUndo ?? false
            self?.redoButton.isEnabled = self?.editor.canRedo ?? false
        }
        editor.observers.append { [weak self] structure in
            guard let self = self else { return }
            if structure { self.rebuildPlanPicker() }
            if self.showingSidebar && !self.sidebarReloadScheduled {
                self.sidebarReloadScheduled = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.sidebarReloadScheduled = false; self.sidebar.reload() }
            }
            self.canvas.cancelRoom()
            if self.editor.plan?.id != lastPlanID {
                lastPlanID = self.editor.plan?.id
                if lastPlanID != nil { self.showingHome = false }
                DispatchQueue.main.async { self.canvas.fit() }
            }
            self.inspector.reload()
            self.claudePanel.planChanged()
            self.toolPicker.selectedSegment = self.editor.tool.rawValue
            self.canvas.needsDisplay = true
            self.canvas.window?.invalidateCursorRects(for: self.canvas)
            self.refreshVisibility()
            if self.showing3D { if self.dragging3D { self.scheduleRebuild3D() } else { self.rebuild3D() } }
        }
        NotificationCenter.default.addObserver(forName: .volumFit, object: nil, queue: .main) { [weak self] _ in self?.fit() }
        NotificationCenter.default.addObserver(forName: .volumSaveState, object: nil, queue: .main) { [weak self] _ in self?.refreshSaveState() }
        refreshVisibility()
        updateRightPanel()
    }

    // MARK: barre du haut de la fenêtre (outils intégrés à la barre de titre)

    static let toolsID = NSToolbarItem.Identifier("outils")
    static let fitID = NSToolbarItem.Identifier("recentrer")
    static let modeID = NSToolbarItem.Identifier("mode")
    static let furnitureID = NSToolbarItem.Identifier("meubles")
    static let claudeID = NSToolbarItem.Identifier("claude")
    static let sidebarID = NSToolbarItem.Identifier("barre-laterale")
    static let planID = NSToolbarItem.Identifier("plan")

    @objc func toggleSidebar() {
        showingSidebar.toggle()
        sidebar.isHidden = !showingSidebar
        sidebarWidth.constant = showingSidebar ? 230 : 0
        if showingSidebar { sidebar.reload() }
    }

    static let saveID = NSToolbarItem.Identifier("sauvegarde")
    lazy var saveButton: NSButton = {
        let b = ActionButton("", symbol: "square.and.arrow.down") { [weak self] in self?.saveProject() }
        b.bezelStyle = .texturedRounded
        return b
    }()
    lazy var autoButton: NSButton = {
        let b = ActionButton("Auto", symbol: "arrow.triangle.2.circlepath") { [weak self] in
            Editor.autoSave = self?.autoButton.state == .on
        }
        b.bezelStyle = .texturedRounded
        b.setButtonType(.pushOnPushOff)
        return b
    }()
    lazy var undoButton: NSButton = {
        let b = ActionButton("", symbol: "arrow.uturn.backward") { [weak self] in self?.editor.undo() }
        b.bezelStyle = .texturedRounded
        b.toolTip = "Annuler la dernière modification (⌘Z)"
        return b
    }()
    lazy var redoButton: NSButton = {
        let b = ActionButton("", symbol: "arrow.uturn.forward") { [weak self] in self?.editor.redo() }
        b.bezelStyle = .texturedRounded
        b.toolTip = "Rétablir (⇧⌘Z)"
        return b
    }()
    lazy var saveGroup: NSStackView = {
        let st = NSStackView(views: [saveButton, autoButton, undoButton, redoButton])
        st.orientation = .horizontal
        st.spacing = 6
        return st
    }()

    @objc func saveProject() {
        guard editor.plan != nil || !editor.project.plans.isEmpty else { NSSound.beep(); return }
        editor.saveNow()
        home.reload()
    }

    /// Met à jour le bouton Enregistrer et le bouton Auto (point « non enregistré » compris).
    func refreshSaveState() {
        undoButton.isEnabled = editor.canUndo
        redoButton.isEnabled = editor.canRedo
        let unsaved = editor.unsaved && !Editor.autoSave
        autoButton.state = Editor.autoSave ? .on : .off
        autoButton.contentTintColor = Editor.autoSave ? Palette.accentText : nil
        autoButton.setAccessibilityLabel("Sauvegarde auto"); autoButton.setAccessibilityValue(Editor.autoSave ? "activée" : "désactivée")
        autoButton.toolTip = Editor.autoSave
            ? "Sauvegarde auto activée : chaque changement est enregistré tout de suite. Clique pour passer en manuel."
            : "Sauvegarde auto désactivée : enregistre avec ⌘S. Clique pour la réactiver."
        saveButton.image = NSImage(systemSymbolName: unsaved ? "square.and.arrow.down.fill" : "square.and.arrow.down",
                                   accessibilityDescription: "Enregistrer")
        saveButton.contentTintColor = unsaved ? Palette.accentText : nil
        saveButton.toolTip = unsaved ? "Enregistrer le projet (⌘S) : modifications non enregistrées" : "Enregistrer le projet (⌘S) : tout est enregistré"
        root.window?.isDocumentEdited = unsaved
    }

    static let projectID = NSToolbarItem.Identifier("projet")
    static let homeID = NSToolbarItem.Identifier("accueil")
    lazy var homeButton: NSButton = {
        let b = ActionButton("", symbol: "house") { [weak self] in self?.showHome() }
        b.bezelStyle = .texturedRounded
        b.toolTip = "Accueil : projets récents (⇧⌘H)"
        return b
    }()

    func rebuildProjectPicker() {
        projectPicker.removeAllItems()
        let projects = Store.listProjects()
        for p in projects {
            projectPicker.addItem(withTitle: p.lastPathComponent)
            projectPicker.lastItem?.representedObject = p
            projectPicker.lastItem?.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        }
        projectPicker.menu?.addItem(.separator())
        for (title, tag) in [("Nouveau projet…", -1), ("Renommer le projet…", -3), ("Afficher dans le Finder", -2)] {
            projectPicker.addItem(withTitle: title); projectPicker.lastItem?.tag = tag
        }
        if let i = projects.firstIndex(where: { $0.standardizedFileURL == Store.currentDir.standardizedFileURL }) { projectPicker.selectItem(at: i) }
        projectPicker.toolTip = "Projet : " + Store.currentDir.path
    }

    @objc func pickProject() {
        let item = projectPicker.selectedItem
        switch item?.tag {
        case -1: rebuildProjectPicker(); newProjectDialog()
        case -2: rebuildProjectPicker(); NSWorkspace.shared.activateFileViewerSelecting([Store.currentDir])
        case -3: rebuildProjectPicker(); renameProjectDialog()
        default:
            if let dir = item?.representedObject as? URL, dir.standardizedFileURL != Store.currentDir.standardizedFileURL {
                if showing3D { set3D(false) }
                editor.openProject(dir)
            }
        }
    }

    func newProjectDialog() {
        let a = NSAlert()
        a.messageText = "Nouveau projet"
        a.informativeText = "Un projet regroupe plusieurs plans et leurs photos, dans Documents/Volum."
        let f = NSTextField(string: "")
        f.placeholderString = "ex. Appartement Angoulême"
        f.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        a.accessoryView = f
        a.addButton(withTitle: "Créer"); a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let name = f.stringValue.trimmingCharacters(in: .whitespaces)
        if showing3D { set3D(false) }
        editor.newProject(named: name.isEmpty ? "Nouveau projet" : name)
    }

    func renameProjectDialog() {
        let a = NSAlert()
        a.messageText = "Renommer le projet"
        let f = NSTextField(string: Store.projectName)
        f.frame = NSRect(x: 0, y: 0, width: 280, height: 24)
        a.accessoryView = f
        a.addButton(withTitle: "Renommer"); a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if !editor.renameProject(to: f.stringValue) {
            MarcUpdater.showAlert("Impossible de renommer", "Un projet porte déjà ce nom, ou le nom n'est pas valide.")
        }
    }

    func rebuildPlanPicker() {
        rebuildProjectPicker()
        planPicker.removeAllItems()
        for p in editor.project.plans { planPicker.addItem(withTitle: p.name) }
        if editor.project.plans.isEmpty { planPicker.addItem(withTitle: "Aucun plan") ; planPicker.lastItem?.isEnabled = false }
        planPicker.menu?.addItem(.separator())
        planPicker.addItem(withTitle: "Nouveau plan…")
        planPicker.lastItem?.tag = -1
        if let i = editor.currentIndex { planPicker.selectItem(at: i) }
    }

    @objc func pickPlan() {
        if planPicker.selectedItem?.tag == -1 {
            rebuildPlanPicker()
            newPlanDialog(type: nil)
            return
        }
        let i = planPicker.indexOfSelectedItem
        if editor.project.plans.indices.contains(i) { editor.currentIndex = i }
    }

    /// « Nouveau plan depuis des photos » : Claude dessine le plan à partir des photos.
    @objc func scanPlan() {
        ScanImport.start { [weak self] plan in
            guard let self = self else { return }
            if self.showing3D { self.set3D(false) }
            let ed = self.editor
            ed.editProject { $0.plans.append(plan) }
            ed.currentIndex = ed.project.plans.count - 1
            ed.tool = .select
        }
    }

    @objc func photoPlan() { photoPlan(newProject: false) }

    /// `newProject` : depuis l'accueil, le plan va dans un nouveau projet (sauf si le projet ouvert est vide).
    func photoPlan(newProject: Bool) {
        PhotoPlan.start(in: root.window) { [weak self] plan in
            guard let self = self else { return }
            if self.showing3D { self.set3D(false) }
            let ed = self.editor
            if newProject && !ed.project.plans.isEmpty { ed.openProject(Store.createProject(named: plan.name)) }
            ed.editProject { $0.plans.append(plan) }
            ed.currentIndex = ed.project.plans.count - 1
            ed.tool = .select
            self.root.window?.makeFirstResponder(self.canvas)
        }
    }

    /// Fenêtre « Nouveau plan » : type, forme et mesures. Le plan part vide (que les murs), sans éléments d'exemple (v1.38).
    func newPlanDialog(type: PlanType?) {
        let a = NSAlert()
        a.messageText = "Nouveau plan"
        a.informativeText = "Choisis la forme et les mesures (en cm). Tu pourras tout changer ensuite."
        let typePop = NSPopUpButton(frame: .zero, pullsDown: false)
        typePop.addItems(withTitles: PlanType.allCases.map(\.label))
        typePop.selectItem(at: PlanType.allCases.firstIndex(of: type ?? .piece) ?? 0)
        let shapePop = NSPopUpButton(frame: .zero, pullsDown: false)
        shapePop.addItems(withTitles: ["Rectangle", "En L", "Forme libre (je dessine les coins)"])
        let name = NSTextField(string: "")
        name.placeholderString = "ex. Ma chambre"
        let wf = NSTextField(string: "350"), df = NSTextField(string: "300"), hf = NSTextField(string: "250")
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Nom"), name],
            [NSTextField(labelWithString: "Type"), typePop],
            [NSTextField(labelWithString: "Forme"), shapePop],
            [NSTextField(labelWithString: "Largeur"), wf],
            [NSTextField(labelWithString: "Longueur"), df],
            [NSTextField(labelWithString: "Hauteur"), hf],
        ])
        grid.rowSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        for f in [wf, df, hf] { f.translatesAutoresizingMaskIntoConstraints = false; f.widthAnchor.constraint(equalToConstant: 80).isActive = true }
        name.translatesAutoresizingMaskIntoConstraints = false
        name.widthAnchor.constraint(equalToConstant: 240).isActive = true
        grid.frame = NSRect(x: 0, y: 0, width: 420, height: 200)
        a.accessoryView = grid
        a.addButton(withTitle: "Créer")
        a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = name
        guard a.runModal() == .alertFirstButtonReturn else { return }
        func num(_ f: NSTextField) -> Double? { Double(f.stringValue.replacingOccurrences(of: ",", with: ".")).flatMap { $0 > 10 ? $0 : nil } }
        let t = PlanType.allCases[max(typePop.indexOfSelectedItem, 0)]
        let shape = Editor.RoomShape(rawValue: shapePop.indexOfSelectedItem) ?? .rectangle
        if showing3D { set3D(false) }
        editor.addPlan(type: t, name: name.stringValue.trimmingCharacters(in: .whitespaces), shape: shape,
                       width: num(wf), depth: num(df), height: num(hf))
        root.window?.makeFirstResponder(canvas)
    }
    lazy var claudeButton: NSButton = {
        let b = ActionButton("Claude", symbol: "sparkles") { [weak self] in self?.toggleClaude() }
        b.bezelStyle = .texturedRounded
        b.setButtonType(.pushOnPushOff)
        b.toolTip = "Demander à Claude (⌘K)"
        return b
    }()

    /// Vraies couleurs par claude.ai (sans clé API) : le panneau Claude s'ouvre avec le bouton « Appliquer la réponse ».
    func askColorsOnWeb() {
        if showing3D { set3D(false) }
        if !showingClaude { toggleClaude() }
        claudePanel.askColorsOnWeb()
    }

    @objc func toggleClaude() {
        showingClaude.toggle()
        claudeButton.state = showingClaude ? .on : .off
        updateRightPanel()
        if showingClaude { claudePanel.planChanged() }
    }

    /// Panneau de droite : Claude s'il est ouvert, sinon l'inspecteur, sauf en vue 3D (toute la place pour la 3D).
    func updateRightPanel() {
        claudePanel.isHidden = !showingClaude
        // en 3D, le panneau de réglages revient en mode Éditer (v1.57) : il montre l'objet choisi
        inspector.isHidden = showingClaude || (showing3D && !edit3D)
        let visible = !showingHome && (showingClaude || !showing3D || edit3D)
        right.isHidden = !visible
        rightWidth.constant = showingClaude ? 330 : (visible ? 250 : 0)
    }

    /// Le menu des meubles, rangé par pièce.
    static func furnitureMenu(target: AnyObject?, action: Selector) -> NSMenu {
        let menu = NSMenu(title: "Meubles")
        for cat in Catalog.categories {
            let sub = NSMenu(title: cat)
            sub.autoenablesItems = false
            var fam: String?
            for mdl in Catalog.models where mdl.category == cat {
                fam = Catalog.familyHeader(mdl, after: fam, in: sub)
                let it = NSMenuItem(title: "\(mdl.name)  —  \(Int(mdl.width)) × \(Int(mdl.depth)) cm", action: action, keyEquivalent: "")
                it.representedObject = mdl.id
                it.target = target
                sub.addItem(it)
            }
            let head = NSMenuItem(title: cat, action: nil, keyEquivalent: "")
            head.submenu = sub
            menu.addItem(head)
        }
        menu.addItem(.separator())
        menu.addItem(LibraryMenu.make(target: target, action: action))
        // symboles électriques normalisés (v1.30) : on choisit, puis on clique sur un mur (ou au plafond pour une lampe)
        let symMenu = NSMenu(title: "Symboles électriques")
        for g in ElecSymbols.groups {
            if #available(macOS 14.0, *) { symMenu.addItem(NSMenuItem.sectionHeader(title: g)) }
            else { if symMenu.numberOfItems > 0 { symMenu.addItem(.separator()) }; let h = NSMenuItem(title: g, action: nil, keyEquivalent: ""); h.isEnabled = false; symMenu.addItem(h) }
            for s in ElecSymbols.all where s.group == g {
                let it = NSMenuItem(title: s.name, action: action, keyEquivalent: "")
                it.representedObject = "sym:" + s.id
                it.image = ElecSymbols.image(s.id)
                it.target = target
                symMenu.addItem(it)
            }
        }
        let symHead = NSMenuItem(title: "Symboles électriques", action: nil, keyEquivalent: "")
        symHead.image = ElecSymbols.image("prise")
        symHead.submenu = symMenu
        menu.addItem(symHead)
        return menu
    }

    @objc func showFurnitureMenu() {
        var x: CGFloat = 0
        for i in 0..<MainController.furnitureSegment { x += toolPicker.width(forSegment: i) }
        furnitureMenu.popUp(positioning: nil, at: NSPoint(x: x, y: toolPicker.isFlipped ? toolPicker.bounds.height + 4 : -4), in: toolPicker)
    }

    @objc func addFurniture(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String, id.hasPrefix("sym:"), let s = ElecSymbols.symbol(String(id.dropFirst(4))) {
            if showing3D { set3D(false) }
            editor.selection = nil
            editor.tool = s.itemKind == .lamp ? .lamp : s.itemKind == .lightSwitch ? .lightSwitch : .outlet
            editor.placingSymbol = s.id
            root.window?.makeFirstResponder(canvas)
            return
        }
        guard let id = sender.representedObject as? String, let mdl = Catalog.model(id) else { return }
        if showing3D { set3D(false) }
        editor.addFurniture(mdl)
        root.window?.makeFirstResponder(canvas)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [MainController.homeID, MainController.sidebarID, MainController.saveID, .flexibleSpace, MainController.toolsID, .flexibleSpace, MainController.fitID, MainController.modeID, MainController.claudeID]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        switch id {
        case MainController.toolsID: item.view = toolPicker; item.label = "Outils"
        case MainController.claudeID: item.view = claudeButton; item.label = "Claude"
        case MainController.sidebarID: item.view = sidebarButton; item.label = "Plans"
        case MainController.homeID: item.view = homeButton; item.label = "Accueil"
        case MainController.saveID: item.view = saveGroup; item.label = "Enregistrer"
        case MainController.planID: item.view = planPicker; item.label = "Plan"
        case MainController.projectID: item.view = projectPicker; item.label = "Projet"
        case MainController.fitID: item.view = fitButton; item.label = "Recentrer"
        case MainController.modeID: item.view = modePicker; item.label = "Vue"
        default: return nil
        }
        return item
    }

    /// Cache les commandes de la barre du haut pendant l'intro (tout reste noir).
    func setChromeVisible(_ visible: Bool) {
        chromeVisible = visible
        refreshVisibility()
        root.window?.backgroundColor = visible ? Palette.panel : .black
    }

    func refreshVisibility() {
        let onHome = showingHome || editor.plan == nil
        home.isHidden = !onHome
        canvas.isHidden = onHome || showing3D
        scnView.isHidden = onHome || !showing3D
        bar3D.isHidden = scnView.isHidden
        toolPicker.isEnabled = !showing3D
        // À l'accueil, les outils de travail sont cachés (pas seulement grisés).
        let hideTools = onHome || !chromeVisible
        // À l'accueil, la barre du haut est vide (seulement les boutons de la fenêtre).
        for v in [toolPicker, fitButton, modePicker, claudeButton, saveGroup, homeButton, sidebarButton] as [NSView] { v.isHidden = hideTools }
        if onHome && showingSidebar { toggleSidebar() }
        // macOS 15 et plus (Liquid Glass) : cacher aussi les éléments de la barre, sinon leurs « bulles » vides restent
        if #available(macOS 15.0, *), let items = root.window?.toolbar?.items {
            for it in items where it.itemIdentifier != .flexibleSpace { it.isHidden = hideTools }
        }
        refreshSaveState()
    }

    /// Revient à l'écran d'accueil (projets récents).
    func showHome() {
        if showing3D { set3D(false) }
        guard editor.resolveUnsaved() else { return }
        home.reload()
        showingHome = true
        updateRightPanel(); refreshVisibility()
    }

    /// Clic sur un projet récent : l'ouvre (ou revient simplement dessus s'il est déjà ouvert).
    func openFromHome(_ dir: URL) {
        if dir.standardizedFileURL != Store.currentDir.standardizedFileURL { editor.openProject(dir) }
        showOpenedProject()
    }

    /// Après l'ouverture d'un projet : on passe à l'éditeur. Un projet sans plan s'ouvre aussi
    /// (avant, rien ne se passait) : on propose tout de suite d'y créer le premier plan.
    func showOpenedProject() {
        if editor.plan != nil { showingHome = false; return }
        home.reload()
        showingHome = true
        guard ProcessInfo.processInfo.environment["VOLUM_SMOKE"] == nil else { return }
        DispatchQueue.main.async { [weak self] in self?.offerFirstPlan() }
    }

    func offerFirstPlan() {
        guard editor.project.plans.isEmpty else { return }
        let a = NSAlert()
        a.messageText = "« \(Store.projectName) » n'a pas encore de plan"
        a.informativeText = "Le projet est ouvert. Ajoute un plan pour commencer : dessine-le, ou pars d'un scan iPhone, de photos ou d'une vidéo.\n\nPour reprendre un plan enregistré, ouvre plutôt son fichier .volum (Fichier → Ouvrir un fichier .volum…)."
        a.addButton(withTitle: "Nouveau plan…")
        a.addButton(withTitle: "Depuis un scan iPhone…")
        a.addButton(withTitle: "Depuis des photos ou une vidéo…")
        a.addButton(withTitle: "Plus tard").keyEquivalent = "\u{1b}"
        switch a.runModal() {
        case .alertFirstButtonReturn: newPlanDialog(type: nil)
        case .alertSecondButtonReturn: scanPlan()
        case .alertThirdButtonReturn: photoPlan(newProject: false)
        default: break
        }
    }

    /// Depuis l'accueil, un nouveau plan démarre un nouveau projet (sauf si le projet ouvert est vide).
    /// v1.58 : si on ferme la fenêtre sans créer de plan, le projet vide RESTE (avant, il était supprimé).
    /// Il reste ouvert : le prochain « nouveau plan » de l'accueil ira dedans, sans créer un autre projet.
    func homeNewPlan(type: PlanType) {
        var created = false
        if !editor.project.plans.isEmpty {
            editor.openProject(Store.createProject(named: "Nouveau projet"))
            created = true
        }
        newPlanDialog(type: type)
        if editor.project.plans.isEmpty {
            home.reload()
        } else if created || Store.projectName.hasPrefix("Nouveau projet"), editor.project.plans.count == 1, let name = editor.plan?.name {
            _ = editor.renameProject(to: name)
        }
    }

    // MARK: rendus de présentation (v1.25)

    private var renderPanel: NSPanel?
    func renderMedia(_ kind: String) {
        guard let plan = editor.plan, !plan.walls.isEmpty else { MarcUpdater.showAlert("Rendu", "Dessine d'abord des murs : le rendu se fait depuis la vue 3D."); return }
        if !showing3D { set3D(true) }
        let pov = scnView.pointOfView?.transform
        let walking = scnView.walking
        let aspect = scnView.bounds.width / max(scnView.bounds.height, 1)
        let name = DxfExport.safeName(plan.name)
        let project = editor.project
        switch kind {
        case "image":
            guard let url = Render.save("Image HD", name: name + " - rendu 4K.png", type: .png, message: "Image 3840 × 2160 de la vue 3D, telle que tu la vois.") else { return }
            guard let img = Render.imageHD(plan, project: project, pov: pov, walking: walking, viewAspect: aspect),
                  let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
                MarcUpdater.showAlert("Rendu", "L'image n'a pas pu être fabriquée."); return
            }
            do { try png.write(to: url); NSWorkspace.shared.open(url) } catch { MarcUpdater.showAlert("Rendu", error.localizedDescription) }
        case "pano":
            let msg = walking ? "Panorama depuis l'endroit où tu es dans la visite." : "Panorama depuis le milieu du plan, à 1,60 m. Pour choisir l'endroit, lance la visite et place-toi."
            guard let url = Render.save("Panorama 360°", name: name + " - panorama 360.jpg", type: .jpeg, message: msg) else { return }
            guard let data = Render.panorama(plan, project: project, eye: walking ? scnView.pointOfView?.worldPosition : nil) else {
                MarcUpdater.showAlert("Rendu", "Le panorama n'a pas pu être fabriqué."); return
            }
            do { try data.write(to: url); NSWorkspace.shared.open(url) } catch { MarcUpdater.showAlert("Rendu", error.localizedDescription); return }
            MarcUpdater.showAlert("Panorama 360°", "Le panorama est enregistré. Facebook, Google Photos, Kuula ou Momento360 le reconnaissent comme une photo 360° : on peut regarder tout autour.")
        default:
            guard let url = Render.save("Vidéo du tour", name: name + " - tour 3D.mp4", type: .mpeg4Movie, message: "Vidéo MP4 de 10 secondes : la caméra fait le tour du bâtiment.") else { return }
            guard let (scene, cam) = Render.scene(plan, project: project, walk: false, pov: walking ? nil : pov) else { return }
            Render.refit(cam, plan: plan, from: walking ? 1 : aspect, to: 16 / 9)
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 90), styleMask: [.titled], backing: .buffered, defer: false)
            panel.title = "Vidéo du tour"
            let label = NSTextField(labelWithString: "Le tour du bâtiment est filmé…")
            let bar = NSProgressIndicator(); bar.isIndeterminate = false; bar.minValue = 0; bar.maxValue = 1
            let st = NSStackView(views: [label, bar]); st.orientation = .vertical; st.alignment = .leading
            st.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
            bar.translatesAutoresizingMaskIntoConstraints = false
            bar.widthAnchor.constraint(equalToConstant: 300).isActive = true
            panel.contentView = st
            if let w = scnView.window { w.beginSheet(panel) } else { panel.center(); panel.orderFront(nil) }
            renderPanel = panel
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let err = Render.writeVideo(scene, cam, plan: plan, to: url, seconds: 10, size: CGSize(width: 1920, height: 1080), fps: 30) { k in
                    DispatchQueue.main.async { bar.doubleValue = k; label.stringValue = "Le tour du bâtiment est filmé… \(Int(k * 100)) %" }
                }
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if let p = self.renderPanel { if let w = self.scnView.window { w.endSheet(p) } else { p.orderOut(nil) } }
                    self.renderPanel = nil
                    if let e = err { MarcUpdater.showAlert("Vidéo du tour", "La vidéo n'a pas pu être faite : " + e) } else { NSWorkspace.shared.open(url) }
                }
            }
        }
    }

    func rebuild3D() {
        guard let plan = editor.plan else { return }
        // on garde le point de vue si on reconstruit la même scène
        let pov = scnView.pointOfView?.transform
        let samePlan = scnView.scene != nil && scenePlanID == plan.id
        let scene = Scene3D.build(plan, walk: scnView.walking)
        // v1.36 (règles d'Apple) : en mode sombre, le ciel de jour s'assombrit pour ne pas éblouir (comme sur le site).
        // Seulement à l'écran : les rendus, le PDF et les exports gardent le ciel clair.
        if NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, let sky = scene.background.contents as? NSColor {
            scene.background.contents = View3D.mix(sky, Palette.rgb(0x2C3340), 0.85)
        }
        if appearanceObs == nil {
            appearanceObs = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in DispatchQueue.main.async { self?.rebuild3D() } }
        }
        scenePlanID = plan.id
        scnView.scene = scene
        if samePlan, let t = pov, let cam = scene.rootNode.childNode(withName: "camera", recursively: false) {
            cam.transform = t
        }
        scnView.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
        scnView.refreshWalk(plan)
        decorate3D()
    }

    private var rebuildPending = false
    /// Reconstruit la 3D un peu plus tard (pendant qu'on glisse le curseur de l'heure).
    func scheduleRebuild3D() {
        guard !rebuildPending else { return }
        rebuildPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            self?.rebuildPending = false
            if self?.showing3D == true { self?.rebuild3D() }
        }
    }

    /// Le personnage lâché dans la 3D : la visite commence là, en regardant dans le même sens que la caméra.
    func dropPerson(atWindow wp: NSPoint) {
        guard showing3D, let plan = editor.plan, !scnView.walking else { return }
        let v = scnView.convert(wp, from: nil)
        guard scnView.bounds.contains(v) else { return }
        var spot: Pt?
        switch pick3D(at: v) {
        case let .floor(p)?, let .ceiling(p)?: spot = p
        case let .furniture(id)?: spot = plan.furniture.first { $0.id == id }?.pos
        case let .wall(id, t, _, side)?: if let w = plan.wall(id) { spot = w.point(at: t) + w.normal * (side * (w.thickness / 2 + 40)) }
        case let .item(id)?: if let i = plan.items.first(where: { $0.id == id }) { spot = Norms.point(of: i, in: plan) }
        case nil:
            // rien sous le personnage : on prend le point du sol (hauteur 0) visé par le rayon
            let a = scnView.unprojectPoint(SCNVector3(v.x, v.y, 0)), b = scnView.unprojectPoint(SCNVector3(v.x, v.y, 1))
            if abs(b.y - a.y) > 1e-6 {
                let k = -a.y / (b.y - a.y)
                if k > 0 { spot = Pt(x: Double(a.x + (b.x - a.x) * k) * 100, y: Double(a.z + (b.z - a.z) * k) * 100) }
            }
        }
        guard var p = spot else { bar3D.flash("Lâche le personnage sur le sol de la pièce."); return }
        // lâché dehors : on le pose dans la pièce la plus proche
        let rooms = Rooms.find(in: plan)
        if !rooms.isEmpty && !rooms.contains(where: { Norms.pointIn(p, $0.inner) }) {
            p = rooms.map(\.center).min(by: { $0.dist(p) < $1.dist(p) }) ?? p
        }
        // on regarde dans le sens de la caméra
        var facing: Double?
        if let eye = scnView.pointOfView?.worldPosition {
            let d = p - Pt(x: Double(eye.x) * 100, y: Double(eye.z) * 100)
            if d.length > 1 { facing = atan2(-d.x, -d.y) }
        }
        if edit3D { setEdit3D(false) }
        scnView.scene = nil
        scnView.startWalk(plan, at: p, facing: facing)
        rebuild3D()
        bar3D.setWalking(true)
    }

    /// Entre ou sort de la visite à hauteur d'yeux.
    func toggleWalk() {
        guard showing3D, let plan = editor.plan else { return }
        if scnView.walking {
            scnView.stopWalk()
            scnView.scene = nil
            rebuild3D()
        } else {
            if edit3D { setEdit3D(false) }
            scnView.scene = nil
            scnView.startWalk(plan)        // passe en mode visite avant de construire (plafond, portes ouvertes)
            rebuild3D()
        }
        bar3D.setWalking(scnView.walking)
    }

    @objc func toolChanged() {
        if toolPicker.selectedSegment == MainController.furnitureSegment {
            // Meubles n'est pas un outil : on ouvre la liste et on garde l'outil en cours
            toolPicker.selectedSegment = editor.tool.rawValue
            showFurnitureMenu()
            return
        }
        if let t = Tool(rawValue: toolPicker.selectedSegment) { editor.tool = t }
        canvas.window?.makeFirstResponder(canvas)
    }

    @objc func modeChanged() { set3D(modePicker.selectedSegment == 1) }

    func set3D(_ on: Bool) {
        if !on && scnView.walking { scnView.stopWalk(); bar3D.setWalking(false) }
        if !on && edit3D { setEdit3D(false) }
        showing3D = on
        modePicker.selectedSegment = on ? 1 : 0
        // En entrant dans la 3D depuis le plan : heure par défaut (les réglages de la 3D ne vivent que dans la 3D).
        if on && !showing3DBefore { View3D.hour = View3D.defaultHour; bar3D.syncHour() }
        showing3DBefore = on
        if on { scnView.scene = nil; rebuild3D() }
        updateRightPanel()
        refreshVisibility()
        root.window?.makeFirstResponder(on ? scnView : canvas)
    }

    func fit() {
        if showing3D { scnView.scene = nil; rebuild3D() } else { canvas.fit() }
    }
}

// MARK: - Application

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    /// Test anti-plantage : vrai pendant qu'une étape attend une réponse (page web…), l'étape suivante patiente.
    static var smokeHold = false
    var window: NSWindow!
    var main: MainController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        main = MainController()
        buildMenu()

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = appName
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Palette.panel
        // v1.35 : plus d'apparence forcée : Volum suit le mode clair / sombre du Mac
        window.minSize = NSSize(width: 1180, height: 640)
        // barre d'outils vide : permet de déplacer la fenêtre en la tirant par le haut
        let toolbar = NSToolbar(identifier: "VolumToolbar")
        toolbar.delegate = main
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.showsBaselineSeparator = false
        // Les outils de dessin sont centrés sur la fenêtre (et non entre les groupes de gauche et de droite).
        toolbar.centeredItemIdentifiers = [MainController.toolsID]
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.delegate = self
        window.isMovableByWindowBackground = true
        window.contentView = main.root
        window.center()
        window.setFrameAutosaveName("VolumMainWindow")
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(main.canvas)

        main.setChromeVisible(false)
        VolumIntro.play(in: main.root) { [weak self] in
            guard let self = self else { return }
            self.main.setChromeVisible(true)
            self.window.makeFirstResponder(self.main.canvas)
            let l = self.pendingOpen; self.pendingOpen = []; l.forEach(self.openDocument)
            // tout premier lancement : la présentation (générique, dossier, bibliothèque, IA)
            if ProcessInfo.processInfo.environment["VOLUM_SMOKE"] == nil { WelcomeFlow.start(in: self.window) }
        }
        NSApp.activate(ignoringOtherApps: true)
        // v1.48 : l'intro joue à chaque ouverture et Volum se prépare pendant ce temps.
        // Tout de suite, en arrière-plan : le lien avec l'app Claude (et l'accueil, lu par HomeView).
        VolumBridge.shared.start()
        if ProcessInfo.processInfo.environment["VOLUM_SMOKE"] != nil { VolumIntro.markReady(); runSmokeTest(); return }
        // Quand le dessin de l'intro est fini (image fixe, rien ne saccade) : bibliothèque, meubles et 3D sont préparés,
        // puis l'intro se ferme. Le 1er passage en 3D n'a plus à tout préparer.
        DispatchQueue.main.asyncAfter(deadline: .now() + VolumIntro.minimum) { [weak self] in self?.warmUp() }
        DispatchQueue.main.asyncAfter(deadline: .now() + VolumIntro.duration + 3) { MarcUpdater.check(userInitiated: false) }
    }

    /// Prépare pendant l'intro ce qui rendait lents les premiers clics (v1.48). Ferme l'intro quand c'est prêt (2 s au plus).
    func warmUp() {
        var finished = false
        let ready = { if !finished { finished = true; VolumIntro.markReady() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { ready() }
        for o in Library.objects { _ = Library.image(o.id) }
        _ = main.furnitureMenu
        guard let plan = main.editor.plan, !plan.walls.isEmpty else { ready(); return }
        let scene = Scene3D.build(plan, walk: false)
        main.scnView.prepare([scene]) { _ in DispatchQueue.main.async { ready() } }
    }

    /// Test automatique (seulement sur le serveur de compilation) : on clique partout pour vérifier que rien ne plante.
    func runSmokeTest() {
        let ed = Editor.shared
        var steps: [(String, () -> Void)] = []
        func step(_ name: String, _ f: @escaping () -> Void) { steps.append((name, f)) }
        step("intro") { self.main.setChromeVisible(true) }
        step("accueil") { self.main.home.reload(); self.main.home.display(); guard !self.main.home.isHidden else { print("SMOKE ÉCHEC accueil"); exit(11) } }
        step("arborescence") { self.main.toggleSidebar() }
        step("nouveau projet") { ed.newProject(named: "Test auto") }
        step("plan rectangle") { ed.addPlan(type: .piece, name: "Chambre", shape: .rectangle, width: 350, depth: 300, height: 250, extras: true) }
        step("plan en L") { ed.addPlan(type: .maison, name: "Maison", shape: .lShape, width: 800, depth: 600, height: 250, extras: true) }
        step("plan libre") { ed.addPlan(type: .exterieur, name: "Jardin", shape: .free, width: nil, depth: nil, height: nil, extras: false) }
        step("plan 0") { ed.currentIndex = 0 }
        for m in Catalog.models { step("meuble \(m.id)") { ed.addFurniture(m) } }
        step("sélections") {
            guard let p = ed.plan else { return }
            for w in p.walls { ed.selection = .wall(w.id); self.main.inspector.reload(); self.main.canvas.display() }
            for i in p.items { ed.selection = .item(i.id); self.main.inspector.reload(); self.main.canvas.display() }
            for f in p.furniture { ed.selection = .furniture(f.id); self.main.inspector.reload(); self.main.canvas.display() }
        }
        step("meubles : on en garde 40") {   // v1.60 : 133 meubles posés ralentissent toute la suite du test (3D refaite à chaque étape)
            ed.edit { p in if p.furniture.count > 40 { p.furniture = Array(p.furniture.prefix(40)) } }
        }
        step("arbo après sélection") { self.main.sidebar.reload() }
        step("longueur mur") { if let w = ed.plan?.walls.first { ed.setWallLength(w.id, 500) } }
        step("longueur mur 2") { if let w = ed.plan?.walls.first { ed.setWallLength(w.id, 2) } }
        step("édition qui relit le plan (plantage v1.5.4)") {
            ed.edit(undoable: false) { p in _ = ed.plan?.walls.count; p.walls = p.walls }
            ed.editProject { p in _ = ed.plan?.name; p.plans = p.plans }
        }
        step("cotes") {
            if let w = ed.plan?.walls.first { ed.selection = .wall(w.id) }
            self.main.canvas.perform(Selector(("ctxHideDim")))
            self.main.canvas.ctxToggleAllDims(); self.main.canvas.display()
            self.main.canvas.ctxShowHiddenDims(); self.main.canvas.display()
        }
        step("plan depuis photos (réponse simulée)") {
            let req = PhotoPlan.Request(urls: [], name: "Photo test", type: .piece, source: .room, reference: .longestWall,
                                        referenceValue: 400, ceiling: 250, notes: "")
            let input: [String: Any] = ["coins": [[0, 0], [380, 0], [380, 300], [0, 300]], "epaisseur_murs": 12,
                "elements": [["type": "porte", "mur": 2, "position": 60, "largeur": 83], ["type": "fenetre", "mur": 0, "position": 190],
                             ["type": "prise", "mur": 1, "position": 150], ["type": "lampe", "x": 190, "y": 150], ["type": "porte", "mur": 9]],
                "meubles": [["modele": "lit-140", "x": 190, "y": 105, "rotation": 0], ["modele": "inconnu", "x": 1, "y": 1]],
                "remarques": "test"]
            let (plan, _, err) = PhotoPlan.build(input, req)
            guard let plan = plan, err == nil, plan.walls.count == 4, abs(plan.walls[0].length - 400) < 0.5, plan.items.count == 4, plan.furniture.count == 1 else {
                print("SMOKE ÉCHEC plan depuis photos"); exit(3)
            }
            ed.editProject { $0.plans.append(plan) }
            ed.currentIndex = ed.project.plans.count - 1
        }
        step("import scan iPhone (fichier test)") {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Scan test.usda")
            try? ScanImport.sampleUSDA().write(to: url, atomically: true, encoding: .utf8)
            let (plan, msg) = ScanImport.importFile(url)
            print("SMOKE scan : \(msg)")
            if let plan = plan {
                print("SMOKE scan murs : " + plan.walls.map { String(format: "%.0f", $0.length) }.joined(separator: ", ") + " · pièces : \(Rooms.find(in: plan).count)")
            }
            guard let plan = plan, plan.walls.count == 4, plan.items.filter({ $0.kind.isOpening }).count == 2, plan.furniture.count == 1,
                  plan.walls.allSatisfy({ abs($0.length - 400) < 3 || abs($0.length - 300) < 3 }) else {
                print("SMOKE ÉCHEC import scan"); exit(4)
            }
            ed.editProject { $0.plans.append(plan) }
            ed.currentIndex = ed.project.plans.count - 1
        }
        step("objets perso + .volum + couleurs") {
            let o = CustomObject(id: "perso-test0001", name: "Armoire test", shape: .cabinet, width: 100, depth: 58, height: 201, color: "#C0A080")
            let img = NSImage(size: NSSize(width: 40, height: 40)); img.lockFocus(); NSColor.brown.setFill(); NSRect(x: 0, y: 0, width: 40, height: 40).fill(); img.unlockFocus()
            Library.save(o, image: img)
            guard Catalog.model("perso-test0001") != nil, Library.averageColor(img).hasPrefix("#") else { print("SMOKE ÉCHEC bibliothèque"); exit(5) }
            ed.addFurniture(o.model)
            var ghost = Furniture(from: o.model, at: Pt(x: 50, y: 50)); ghost.model = "perso-absent99"; ghost.name = "Objet absent"
            ed.edit { $0.furniture.append(ghost) }
            self.main.set3D(true); self.main.rebuild3D(); self.main.set3D(false)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("test.volum")
            do { try VolumFormat.save(ed.project, name: "Test fichier", to: url, embedObjects: true) } catch { print("SMOKE ÉCHEC .volum \(error)"); exit(6) }
            guard let d = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(VolumFile.self, from: d), f.objects.count == 1,
                  VolumFormat.missingObjects(f.project) == ["Objet absent"] else { print("SMOKE ÉCHEC relecture .volum"); exit(7) }
            let (_, imgs) = CustomObjectMaker.pageText("<html><head><meta property=\"og:image\" content=\"https://x/y.jpg\"><script>var a=1</script></head><body><p>Largeur 100 cm</p></body></html>")
            guard imgs == ["https://x/y.jpg"] else { print("SMOKE ÉCHEC page"); exit(8) }
            let msg = RealColors.apply(["murs": "#d8c7a8", "sol_type": "parquet-clair", "sol_couleur": "#9A7450", "meubles": [["id": String(o.id.prefix(3)), "couleur": "#112233"]], "remarques": "ok"])
            print("SMOKE couleurs : \(msg)")
            guard ed.plan?.wallColor == "#D8C7A8", ed.plan?.floor == "parquet-clair#9A7450" else { print("SMOKE ÉCHEC couleurs"); exit(9) }
            self.main.set3D(true); self.main.rebuild3D(); self.main.set3D(false)
            Library.remove("perso-test0001")
        }
        step("scan maillage (sans noms, tourné de 20°)") {
            guard let p = MeshRoom.selfTest() else { print("SMOKE ÉCHEC maillage"); exit(10) }
            ed.editProject { $0.plans.append(p) }
            ed.currentIndex = ed.project.plans.count - 1
        }
        step("room.json (2 pièces)") {
            guard let p = ScanImport.roomJSONSelfTest() else { print("SMOKE ÉCHEC room.json"); exit(12) }
            ed.editProject { $0.plans.append(p) }
            ed.currentIndex = ed.project.plans.count - 1
        }
        step("normes NF C 15-100 + spots") {
            guard let p = Norms.selfTest() else { print("SMOKE ÉCHEC normes"); exit(14) }
            ed.editProject { $0.plans.append(p) }
            ed.currentIndex = ed.project.plans.count - 1
            self.main.canvas.showNorms = true
            self.main.canvas.display()
        }
        step("versions + redresser + mètre") {
            guard var p = ed.plan else { exit(16) }
            let n0 = p.walls.count
            p.newVersion(named: "Après travaux", keepingCurrentAs: "Avant travaux")
            p.walls.removeLast()
            // un coin un peu de travers (4 cm) : les murs qui y arrivent ne sont plus droits
            let corner = p.walls[0].b
            for k in p.walls.indices {
                if p.walls[k].a.dist(corner) < 1 { p.walls[k].a.y += 4 }
                if p.walls[k].b.dist(corner) < 1 { p.walls[k].b.y += 4 }
            }
            guard p.versions.count == 1, p.allVersionNames == ["Après travaux", "Avant travaux"] else { print("SMOKE ÉCHEC versions"); exit(16) }
            let fixed = p.straighten()
            let crooked = p.walls.filter { w in let d = w.b - w.a; return abs(d.x) > 0.5 && abs(d.y) > 0.5 }
            print("SMOKE redresser : \(fixed) murs, encore de travers : \(crooked.count)")
            guard crooked.isEmpty else { print("SMOKE ÉCHEC redresser"); exit(16) }
            let before = p.versions[0].id
            p.switchVersion(to: before)
            guard p.versionName == "Avant travaux", p.walls.count == n0, p.versions.first?.name == "Après travaux" else { print("SMOKE ÉCHEC changer de version"); exit(16) }
            ed.edit { $0 = p }
            self.main.canvas.compareVersion = p.versions.first?.id
            ed.tool = .measure
            self.main.canvas.measure = (Pt(x: 0, y: 0), Pt(x: 123, y: 45))
            self.main.canvas.display()
            if let d = try? JSONEncoder().encode(ed.project), let back = try? JSONDecoder().decode(Project.self, from: d), back.plans.last?.versions.count == 1 {} else { print("SMOKE ÉCHEC versions json"); exit(16) }
            self.main.canvas.compareVersion = nil; self.main.canvas.measure = nil; ed.tool = .select
        }
        step("PDF") {
            var st = PdfExport.Settings(); st.options.grid = true; st.allPlans = true
            guard let data = PdfExport.make(ed.project.plans, st), let doc = PDFDocument(data: data), doc.pageCount == ed.project.plans.count else {
                print("SMOKE ÉCHEC PDF"); exit(11)
            }
            let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("volum-test.pdf")
            try? data.write(to: url)
            print("SMOKE PDF : \(doc.pageCount) pages, \(data.count) octets")
        }
        step("PDF dossier pro (garde, légende, électrique, 1/50)") {
            if let err = PdfExport.selfTest(ed.project) { print("SMOKE ÉCHEC dossier PDF : " + err); exit(32) }
        }
        step("outils") { for t in Tool.allCases { ed.tool = t; self.main.canvas.display() }; ed.tool = .select }
        step("menus") {
            for m in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
                self.menuNeedsUpdate(m)
                for it in m.items { if let sub = it.submenu { self.menuNeedsUpdate(sub) } }
            }
        }
        step("3D") { self.main.set3D(true) }
        step("3D panneau") { assert(self.main.right.isHidden) }
        step("3D sélection") { ed.selection = nil; self.main.rebuild3D() }
        step("3D : ajouter au clic droit") {
            guard let p = ed.plan, let w = p.walls.max(by: { $0.length < $1.length }) else { exit(17) }
            let n0 = p.items.count
            let t = 25.0, mid = w.point(at: t)
            let hit = SCNVector3(CGFloat(mid.x / 100), 0.3, CGFloat(mid.y / 100))
            let eye = SCNVector3(CGFloat((mid.x + w.normal.x * 150) / 100), 1.6, CGFloat((mid.y + w.normal.y * 150) / 100))
            guard case let .wall(id, tt, _, side)? = Pick3D.make(name: "wall:" + w.id.uuidString, hit: hit, eye: eye, plan: p), side == 1 else {
                print("SMOKE ÉCHEC 3D : mur non trouvé"); exit(17)
            }
            ed.edit { _ = Pick3D.addItem(.outlet, wall: id, t: tt, side: side, in: &$0) }
            ed.edit { _ = Pick3D.addLamp(spot: true, at: Pt(x: mid.x - w.normal.x * 60, y: mid.y - w.normal.y * 60), in: &$0) }
            guard let p2 = ed.plan, p2.items.count == n0 + 2,
                  case .item? = Pick3D.make(name: "wall:" + w.id.uuidString, hit: hit, eye: eye, plan: p2) else { print("SMOKE ÉCHEC 3D : ajout"); exit(17) }
            self.main.rebuild3D()
            let c = CGPoint(x: self.main.scnView.bounds.midX, y: self.main.scnView.bounds.midY)
            let menu = self.main.menu3D(at: c)
            print("SMOKE 3D clic droit au centre : " + (menu?.items.map(\.title).joined(separator: " | ") ?? "rien"))
            if let item = menu?.items.first(where: { $0.title.hasPrefix("Ajouter") && $0.submenu == nil }) as? BlockMenuItem { item.fire() }
        }
        step("3D couleurs (images de test)") {
            // Rend la 3D à 15 h et à 21 h avec un parquet foncé : images gardées par le test pour vérifier les couleurs.
            ed.edit { $0.floor = "parquet-fonce" }
            for h in [15.0, 21.0] {
                let scene = Scene3D.build(ed.plan!, hour: h)
                let r = SCNRenderer(device: nil, options: nil)
                r.scene = scene
                r.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
                let img = r.snapshot(atTime: 0, with: CGSize(width: 900, height: 600), antialiasingMode: .multisampling4X)
                if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("volum-3d-\(Int(h))h.png")
                    try? png.write(to: url)
                    var sum = 0.0, white = 0
                    let n = 40
                    for i in 0..<n { for j in 0..<n {
                        guard let c = rep.colorAt(x: i * rep.pixelsWide / n, y: j * rep.pixelsHigh / n)?.usingColorSpace(.deviceRGB) else { continue }
                        let l = Double(c.redComponent + c.greenComponent + c.blueComponent) / 3
                        sum += l; if l > 0.97 { white += 1 }
                    } }
                    print("SMOKE 3D \(Int(h)) h : luminosité moyenne \(Int(sum / Double(n * n) * 100)) %, pixels blancs \(white * 100 / (n * n)) %")
                }
            }
        }
        step("3D mode Éditer") {
            if let e = Move3D.selfTest() { print("SMOKE ÉCHEC mode Éditer 3D : " + e); exit(50) }
            self.main.setEdit3D(true)
            guard self.main.edit3D, !self.main.right.isHidden else { print("SMOKE ÉCHEC mode Éditer 3D : panneau"); exit(50) }
            if let f = ed.plan?.furniture.first { ed.selection = .furniture(f.id) } else if let i = ed.plan?.items.first { ed.selection = .item(i.id) }
            self.main.rebuild3D()
            let c = CGPoint(x: self.main.scnView.bounds.midX, y: self.main.scnView.bounds.midY)
            if self.main.editDown3D(at: c) {
                self.main.editDrag3D(at: CGPoint(x: c.x + 40, y: c.y + 20), alt: false)
                self.main.editDrag3D(at: CGPoint(x: c.x + 80, y: c.y + 30), alt: true)
                self.main.editUp3D()
                print("SMOKE 3D mode Éditer : objet déplacé")
            }
            self.main.setEdit3D(false)
        }
        step("3D le soir") { View3D.hour = 21.5; self.main.rebuild3D() }
        step("3D la nuit") { View3D.hour = 22; self.main.rebuild3D() }
        step("3D le matin") { View3D.hour = 8; self.main.rebuild3D(); View3D.hour = 15 }
        step("visite 3D") {
            self.main.toggleWalk()
            guard self.main.scnView.walking, self.main.scnView.walkSelfTest() else { print("SMOKE ÉCHEC visite"); exit(15) }
        }
        step("visite 3D sortie") { self.main.toggleWalk(); guard !self.main.scnView.walking else { exit(15) } }
        step("visite : personnage lâché au centre") {
            let v = self.main.scnView
            self.main.dropPerson(atWindow: v.convert(CGPoint(x: v.bounds.midX, y: v.bounds.midY * 0.6), to: nil))
            print("SMOKE personnage lâché : visite \(v.walking)")
            guard v.walking else { print("SMOKE ÉCHEC personnage"); exit(18) }
            self.main.bar3D.setNote("test"); self.main.bar3D.setNote(nil)
        }
        step("visite : sortie après le personnage") { if self.main.scnView.walking { self.main.toggleWalk() } }
        step("visite puis 2D") { self.main.toggleWalk(); self.main.set3D(false); self.main.set3D(true) }
        step("2D") { self.main.set3D(false) }
        step("Claude") { self.main.toggleClaude() }
        step("Claude off") { self.main.toggleClaude() }
        step("Claude via claude.ai (sans clé)") {
            guard self.main.claudePanel.webSelfTest() else { print("SMOKE ÉCHEC claude.ai"); exit(19) }
        }
        step("clés API ChatGPT / Gemini") {
            if let e = AIKeyChat.selfTest(ClaudeSession()) { print("SMOKE ÉCHEC clés API : " + e); exit(41) }
            let was = AIChoice.current
            for ai in AIChoice.allCases { AIChoice.current = ai; self.main.claudePanel.aiChanged() }
            AIChoice.current = was; self.main.claudePanel.aiChanged()
            print("SMOKE clés API : outils OpenAI et Gemini OK (\(AIKeys.model(.chatgpt)), \(AIKeys.model(.gemini)))")
        }
        step("présentation du premier lancement") {
            guard WelcomeFlow.selfTest(in: self.window) else { print("SMOKE ÉCHEC présentation"); exit(23) }
            for ai in AIChoice.allCases { _ = ai.link(for: "test") }
            guard AIChoice.chatgpt.link(for: "x").url.absoluteString.hasPrefix("https://chatgpt.com/?q="), !AIChoice.gemini.link(for: "x").prefilled else { print("SMOKE ÉCHEC IA"); exit(23) }
        }
        step("dossier des projets") {
            let before = Store.projectsRoot
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("VolumDossierTest-\(UUID().uuidString)/Volum", isDirectory: true)
            self.editorSaveAndMove(to: tmp)
            let ok = Store.projectsRoot.path == tmp.path && ed.project.plans.count > 0 && Store.currentDir.path.hasPrefix(tmp.path)
            print("SMOKE dossier des projets : \(ok) \(Store.listProjects().count) projets")
            UserDefaults.standard.removeObject(forKey: "VolumDossierProjets")
            if before.path != Store.defaultProjectsRoot.path { UserDefaults.standard.set(before.path, forKey: "VolumDossierProjets") }
            ed.openProject(before.appendingPathComponent(Store.projectName, isDirectory: true))
            guard ok, Store.projectsRoot.path == before.path else { print("SMOKE ÉCHEC dossier des projets"); exit(24) }
        }
        step("fenêtre Claude") { ClaudeWindow.shared.load(URL(string: "about:blank")!) }
        step("À propos (Nouveautés, À venir, histoire)") {
            guard let h = AboutWindow.html(), h.contains("mountAbout"), AboutWindow.text("CHANGELOG", "md").contains("## v") else { print("SMOKE ÉCHEC À propos"); exit(47) }
            AboutWindow.show(); AboutWindow.shared?.window.orderOut(nil)
        }
        step("compte et cloud (v1.53)") {
            // mêmes règles que le gardien et le site : nom de fichier propre, empreinte git, .volum toujours identique
            guard Cloud.cleanName(" Ma/chambre:  2 ") == "Ma-chambre- 2", Cloud.cleanName("...") == "Projet",
                  Cloud.gitSha(Data("hello\n".utf8)) == "ce013625030ba8dba906f756967f9e9ca394464a",
                  let a = try? VolumFormat.data(ed.project, name: "Test", photosDir: Store.photosDir, embedObjects: true),
                  let b = try? VolumFormat.data(ed.project, name: "Test", photosDir: Store.photosDir, embedObjects: true), a == b,
                  !Cloud.available, !Cloud.connected else { print("SMOKE ÉCHEC cloud"); exit(48) }
            Cloud.projectSaved()   // sans compte : ne fait rien
            AccountWindow.show(); AccountWindow.shared?.window.orderOut(nil)
        }
        step("entreprises, partage et pages du compte (v1.55)") {
            // les pages du compte sont celles du site (admin.js, copié dans l'app) ; un projet partagé se lit
            let shared = #"{"proprio":"lea","nomProprio":"Léa","nom":"Ma chambre","droit":"voir","taille":12,"sha":"ab"}"#
            guard let js = SchemaWindow.script("admin"), js.contains("function mountAccountPage"), js.contains("function makeApi"),
                  !js.components(separatedBy: "\n").contains(where: { $0.hasPrefix("export ") || $0.hasPrefix("import ") }),
                  let sh = try? JSONDecoder().decode(CloudShared.self, from: Data(shared.utf8)), sh.droit == "voir",
                  AdminWindow.lit("a\"b") == #""a\"b""#, !Cloud.mustChange, Cloud.currentCloudRef == nil,
                  // v1.56 : « entreprise »: null à la connexion faisait planter l'app
                  case .failure = Cloud.decode(CloudCompany.self, .success(Data(#"{"entreprise":null}"#.utf8)), key: "entreprise"),
                  case .success(let ent) = Cloud.decode(CloudCompany.self, .success(Data(#"{"entreprise":{"id":"volum","nom":"Volum","logo":null}}"#.utf8)), key: "entreprise"), ent.id == "volum"
            else { print("SMOKE ÉCHEC pages du compte"); exit(49) }
            let w = AdminWindow(); w.window.orderOut(nil)
        }
        step("vraies couleurs du scan (photos + profondeur)") {
            guard let hex = ScanColors.selfTest() else { print("SMOKE ÉCHEC couleurs du scan"); exit(20) }
            print("SMOKE couleurs du scan : mur \(hex)")
        }
        step("connecteur Claude : outils") {
            let b = VolumBridge.shared
            let call: (String, [String: Any]) -> [String: Any] = { b.perform($0, $1) }
            let ini = VolumMCP.handle(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]], call: call)
            let list = VolumMCP.handle(["jsonrpc": "2.0", "id": 2, "method": "tools/list"], call: call)
            let names = (((list?["result"] as? [String: Any])?["tools"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
            let n0 = ed.plan?.items.count ?? 0
            let wid = ed.plan?.walls.first.map { String($0.id.uuidString.prefix(8)) } ?? ""
            let add = VolumMCP.handle(["jsonrpc": "2.0", "id": 3, "method": "tools/call",
                                       "params": ["name": "ajouter_element", "arguments": ["type": "prise", "wall_id": wid, "t": 40]]], call: call)
            let added = (ed.plan?.items.count ?? 0) == n0 + 1
            let read = b.perform("lire_plan", [:])
            _ = b.perform("annuler", [:])
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("claude-test-\(UUID().uuidString).json")
            try? Data("{\"mcpServers\":{\"autre\":{\"command\":\"x\"}},\"theme\":\"dark\"}".utf8).write(to: tmp)
            let err = VolumMCP.install(executable: "/Applications/Volum.app/Contents/MacOS/Volum", config: tmp)
            let conf = (try? Data(contentsOf: tmp)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let servers = conf?["mcpServers"] as? [String: Any]
            print("SMOKE connecteur : \(names.count) outils, prise ajoutée \(added), réglages \(servers?.keys.sorted() ?? [])")
            guard ini?["result"] != nil, names.contains("lire_plan"), names.contains("couleurs_reelles"), add?["result"] != nil, added,
                  ((read["content"] as? [[String: Any]])?.first?["text"] as? String)?.contains("murs") == true,
                  err == nil, servers?["volum"] != nil, servers?["autre"] != nil, conf?["theme"] as? String == "dark",
                  (ed.plan?.items.count ?? 0) == n0 else { print("SMOKE ÉCHEC connecteur"); exit(21) }
        }
        step("connecteur Claude : connexion locale") { VolumBridge.shared.selfTestStart() }
        step("connecteur Claude : attente 1") {}
        step("connecteur Claude : attente 2") {}
        step("connecteur Claude : attente 3") {}
        step("connecteur Claude : réponse") {
            let r = VolumBridge.shared.selfTestResult ?? "pas de réponse"
            print("SMOKE connexion locale : port \(VolumBridge.shared.port), \(r.prefix(40))")
            guard r.hasPrefix("Plan") else { print("SMOKE ÉCHEC connexion locale"); exit(22) }
        }
        step("lancement avec un plan déjà ouvert (plantage 1.17)") {
            // le panneau de droite est créé avant la fenêtre principale : il ne doit pas la chercher
            let saved = self.main
            self.main = nil
            _ = Inspector()
            self.main = saved
        }
        step("étages + toit") {
            guard let t = Building.selfTest() else { print("SMOKE ÉCHEC étages"); exit(30) }
            print("SMOKE étages : " + t)
            if let m = Catalog.model("escalier-droit") { ed.addFurniture(m) }
            ed.addLevel(up: true)
            ed.edit { $0.roof = "deux-pans" }
            self.main.inspector.reload(); self.main.canvas.display()
            self.main.set3D(true); self.main.set3D(false)
            let n = ed.project.plans.count
            ed.undo(); ed.undo()
            print("SMOKE étages dans le projet : \(n) plans")
        }
        step("structure (couches, planchers, poteaux, poutres)") {
            let t = Structure.selfTest()
            print("SMOKE structure : " + t.text)
            guard t.ok else { print("SMOKE ÉCHEC structure"); exit(35) }
            if let m = Catalog.model("poteau-beton") { ed.addFurniture(m) }
            if let m = Catalog.model("poutre-bois") { ed.addFurniture(m) }
            if let w = ed.plan?.walls.first {
                ed.edit { p in if let k = p.walls.firstIndex(where: { $0.id == w.id }) { Structure.setComposition(&p.walls[k], "parpaing-isole") } }
                ed.selection = .wall(w.id); self.main.inspector.reload(); self.main.canvas.display()
            }
            if let f = ed.plan?.furniture.last { ed.selection = .furniture(f.id); self.main.inspector.reload() }
            ed.selection = nil; self.main.inspector.reload(); self.main.canvas.display()
            self.main.set3D(true); self.main.set3D(false)
            ed.undo(); ed.undo(); ed.undo()
        }
        step("rendu (image HD, panorama 360°, vidéo)") {
            if let p = ed.plan, let err = Render.selfTest(p, project: ed.project) { print("SMOKE ÉCHEC rendu : " + err); exit(37) }
        }
        step("terrain (parcelle, pente, cadastre)") {
            if let p = ed.plan {
                let t = Terrains.selfTest(p)
                print("SMOKE terrain : " + t.text)
                guard t.ok else { print("SMOKE ÉCHEC terrain"); exit(38) }
            }
        }
        step("dessin précis (saisie, accrochages, lignes, arc, décalage)") {
            let errs = Precise.selfTest()
            guard errs.isEmpty else { print("SMOKE ÉCHEC dessin précis : " + errs.joined(separator: ", ")); exit(39) }
            if let p = ed.plan, let w = p.walls.first {
                let arc = Precise.arc(w.a, w.b, w.a + Pt(x: 50, y: 300))
                let (oa, ob) = Precise.offset(w.a, w.b, by: 120)
                ed.edit { pl in
                    pl.guides = (pl.guides ?? []) + [[w.a.x, w.a.y, w.b.x, w.b.y + 50]]
                    for k in 0..<(arc.count - 1) { var nw = Wall(a: arc[k], b: arc[k + 1]); nw.hideDim = true; pl.walls.append(nw) }
                    pl.walls.append(Wall(a: oa, b: ob))
                }
                for t in [Tool.guide, .arc, .wall, .measure] { ed.tool = t; self.main.canvas.display() }
                ed.tool = .select
                self.main.set3D(true); self.main.set3D(false)
                ed.undo()
                print("SMOKE dessin précis : arc en \(arc.count - 1) murs, accrochages OK")
            }
        }
        step("matières depuis une photo") {
            let img = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { r in
                NSColor(calibratedRed: 0.7, green: 0.35, blue: 0.25, alpha: 1).setFill(); r.fill()
                NSColor.white.setStroke()
                for y in stride(from: 0.0, to: 200.0, by: 25.0) { let l = NSBezierPath(); l.move(to: NSPoint(x: 0, y: y)); l.line(to: NSPoint(x: 300, y: y)); l.stroke() }
                return true
            }
            guard let t = Materials.makePhotoTexture(img, name: "Brique test", size: 80) else { print("SMOKE ÉCHEC photo : texture"); exit(40) }
            ed.editProject { $0.textures = ($0.textures ?? []) + [t] }
            ed.edit { $0.floor = "photo:" + t.id; $0.wallColor = "photo:" + t.id }
            guard Materials.floor("photo:" + t.id).pattern == .photo, Materials.photoImage("photo:" + t.id) != nil,
                  let data = try? JSONEncoder().encode(ed.project), let back = try? JSONDecoder().decode(Project.self, from: data),
                  back.textures?.first?.id == t.id else { print("SMOKE ÉCHEC photo : relecture"); exit(40) }
            self.main.inspector.reload(); self.main.canvas.display()
            self.main.set3D(true); self.main.set3D(false)
            print("SMOKE photo : \(t.hex), \(t.data.count) caractères")
            ed.undo(); ed.undo()
        }
        step("schéma électrique") {
            if let e = ElecSymbols.selfTest() { print("SMOKE ÉCHEC schéma : " + e); exit(42) }
            // un lave-linge = un circuit spécialisé à lui ; une prise RJ45 ne va pas au tableau
            guard var p = ed.plan, let w = p.walls.first else { print("SMOKE ÉCHEC schéma : pas de mur"); exit(42) }
            for (sym, t) in [("lave-linge", 40.0), ("rj45", 90.0)] { var i = Item.make(.outlet); i.wallID = w.id; i.t = t; i.symbol = sym; p.items.append(i) }
            Electric.propose(&p)
            let ll = p.items.first { $0.symbol == "lave-linge" }, rj = p.items.first { $0.symbol == "rj45" }
            guard let c = p.circuits.first(where: { $0.id == ll?.circuit }), c.kind == "specialise", c.amps == 20, rj?.circuit == nil,
                  let back = try? JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(p)), back.items.contains(where: { $0.symbol == "lave-linge" })
            else { print("SMOKE ÉCHEC schéma : circuits"); exit(42) }
            ed.edit { $0 = p }
            self.main.canvas.display()
            guard SchemaWindow.html() != nil else { print("SMOKE ÉCHEC schéma : fichiers symbols.js / schema.js absents"); exit(42) }
            SchemaWindow.show()
            AppDelegate.smokeHold = true
            let before = p.circuits.count
            var tries = 0
            func check() {
                tries += 1
                guard let sw = SchemaWindow.shared else { exit(42) }
                sw.evaluate("document.querySelectorAll('.vs-page').length") { r in
                    let pages = (r as? Int) ?? 0
                    if pages == 0 {
                        if tries > 20 { print("SMOKE ÉCHEC schéma : page vide"); exit(42) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { check() }
                        return
                    }
                    // l'éditeur modifie bien le plan de l'app : + Circuit prises
                    sw.evaluate("document.querySelector('[data-act=add-plugs]').click(); 1") { _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                            let n = Editor.shared.plan?.circuits.count ?? 0, rcds = Editor.shared.plan?.panel?.rcds?.count ?? 0
                            guard n == before + 1, rcds >= 2 else { print("SMOKE ÉCHEC schéma : modification (\(n) circuits, \(rcds) différentiels)"); exit(42) }
                            print("SMOKE schéma électrique : \(pages) page(s), \(n) circuits, \(rcds) différentiels, \(ElecSymbols.all.count) symboles")
                            // v1.31 : interrupteur → lampes sur le plan, folios par pièce
                            if let s = Editor.shared.plan?.items.first(where: { $0.kind == .lightSwitch }) {
                                Editor.shared.linking = s.id; self.main.inspector.reload(); self.main.canvas.display()
                                Editor.shared.linking = nil
                            }
                            let f = Editor.shared.plan?.circuits.first(where: { $0.folio != nil })?.folio ?? "aucune pièce fermée"
                            sw.evaluate("(() => { const p = JSON.parse(JSON.stringify(plan)); p.panel.folios = 'piece'; return schemaPages(p, {}).length + '/' + lampsOf(p).length; })()") { r in
                                print("SMOKE schéma folios : \(f) · pages par pièce / lampes = \((r as? String) ?? "?")")
                                guard (r as? String)?.isEmpty == false else { print("SMOKE ÉCHEC schéma : folios"); exit(42) }
                                // v1.33 : longueurs de câble, tableau en modules, devis, dossier PDF avec renvois
                                let js = "(() => { const p = JSON.parse(JSON.stringify(plan)); const e = elecProSelfTest(p); if (e) return 'ÉCHEC ' + e; const r = cableRuns(p); return r.map((x) => x.ref + ' ' + x.length + ' m').join(', ') + ' · tableau ' + panelLayout(p).rows.length + ' rangée(s) · devis ' + Math.round(totals(p).ttc) + ' € TTC · dossier ' + (printHTML(p, {}).match(/<a href/g) || []).length + ' renvois'; })()"
                                sw.evaluate(js) { r2 in
                                    let t = (r2 as? String) ?? "?"
                                    print("SMOKE électricité pro : " + t)
                                    guard !t.hasPrefix("ÉCHEC"), t != "?" else { print("SMOKE ÉCHEC électricité pro"); exit(44) }
                                    for v in ["plan", "panel", "bom", "schema"] { sw.evaluate("document.querySelector('[data-view=\(v)]').click()") { _ in } }
                                    sw.window.orderOut(nil)
                                    AppDelegate.smokeHold = false
                                }
                            }
                        }
                    }
                }
            }
            check()
        }
        step("filtre de l'électricité") {
            guard let p = ed.plan else { exit(44) }
            let ch = Electric.filterChoices(p)
            for (v, _) in ch { ed.elecFilter = v; self.main.canvas.display() }
            ed.elecFilter = ""; self.main.inspector.reload()
            print("SMOKE filtre : \(ch.count) choix")
        }
        step("lumières en 3D") {
            guard var p = ed.plan else { exit(45) }
            if !p.items.contains(where: { $0.kind == .lamp }) { _ = Pick3D.addLamp(spot: false, at: Pt(x: 100, y: 100), in: &p) }
            guard let lamp = p.items.first(where: { $0.kind == .lamp }) else { exit(45) }
            View3D.lampsOff = [lamp.id]
            var lit = 0.0
            Scene3D.build(p).rootNode.enumerateChildNodes { n, _ in if n.name == "item:" + lamp.id.uuidString { lit += Double(n.light?.intensity ?? 0) } }
            guard lit == 0 else { print("SMOKE ÉCHEC lumières : la lampe éteinte éclaire encore"); exit(45) }
            View3D.lampsOff = []
            self.main.set3D(true)
            let list = self.main.lampList(ed.plan ?? p)
            if let l = list.first { self.main.toggleLamps([l.id]); self.main.toggleLamps([l.id]) }
            if let s = ed.plan?.items.first(where: { $0.kind == .lightSwitch }), let pl = ed.plan { _ = self.main.lampsOf(switch: s, in: pl) }
            self.main.set3D(false)
            View3D.lampsOff = []
            print("SMOKE lumières : \(list.count) lampe(s), éteinte = 0 lumière")
        }
        step("types de lampes") {   // v1.59 : chaque type dans le plan, la 3D, le panneau, les métrés et le schéma
            guard var p = ed.plan else { exit(50) }
            var ids: [UUID] = []
            for (k, t) in Lights.types.enumerated() {
                var it = Item.make(.lamp); it.pos = Pt(x: 30 + Double(k) * 40, y: 25)
                Lights.setType(&it, t.id, top: p.wallHeight, remember: false)
                if t.id == "ruban" { it.angle = 90; it.kelvin = 4000; it.watts = 30 }
                guard ElecSymbols.of(it)?.id == t.sym else { print("SMOKE ÉCHEC types de lampes : symbole de \(t.name)"); exit(50) }
                p.items.append(it); ids.append(it.id)
            }
            let parts = p.items.filter { ids.contains($0.id) }.map { Lights.parts(p, $0) }
            guard parts.allSatisfy({ !$0.parts.isEmpty && !$0.lights.isEmpty }) else { print("SMOKE ÉCHEC types de lampes : 3D"); exit(50) }
            _ = Scene3D.build(p)
            ed.edit { $0 = p }
            guard Quantities.tables(ed.project).contains(where: { $0.title == "Luminaires et ampoules" }) else { print("SMOKE ÉCHEC types de lampes : métrés"); exit(50) }
            for id in ids { ed.selection = .item(id); self.main.inspector.reload(); self.main.canvas.display() }
            ed.edit { $0.items.removeAll { ids.contains($0.id) } }
            ed.selection = nil
            print("SMOKE types de lampes : \(Lights.types.count) types")
        }
        step("types de fenêtres, prises, meubles") {   // v1.59
            guard var p = ed.plan, let w = p.walls.first(where: { $0.length > 260 }) else { print("SMOKE types : pas de mur assez long, passé"); return }
            var ids: [UUID] = []
            for t in Windows.types {
                var it = Item.make(.window); it.wallID = w.id; Windows.setType(&it, t.id, remember: false); it.t = min(max(w.length / 2, it.width / 2), w.length - it.width / 2)
                guard !Windows.symbol(w, it).isEmpty, !Windows.parts(w, it, 0, it.width, it.elevation, it.elevation + it.height).isEmpty else { print("SMOKE ÉCHEC types : fenêtre \(t.name)"); exit(51) }
                p.items.append(it); ids.append(it.id); _ = Scene3D.build(p); p.items.removeAll { $0.id == it.id }
            }
            for t in Doors.types {   // v1.60 : chaque type de porte sur le plan et en 3D
                var it = Item.make(.door); it.wallID = w.id; Doors.setType(&it, t.id, remember: false); it.t = min(max(w.length / 2, it.width / 2), w.length - it.width / 2)
                guard !Doors.symbol(w, it).isEmpty, !Doors.parts(w, it, 0, it.width, 0, it.height).isEmpty else { print("SMOKE ÉCHEC types : porte \(t.name)"); exit(51) }
                p.items.append(it); _ = Scene3D.build(p); p.items.removeAll { $0.id == it.id }
            }
            for sym in ElecSymbols.all where sym.itemKind == .outlet || sym.itemKind == .lightSwitch {
                var it = Item.make(sym.itemKind == .outlet ? .outlet : .lightSwitch); it.wallID = w.id; it.t = 30; it.symbol = sym.id
                guard !Fittings.parts(it).isEmpty else { print("SMOKE ÉCHEC types : \(sym.name)"); exit(51) }
                p.items.append(it)
            }
            _ = Scene3D.build(p)
            for m in Catalog.models { var f = Furniture(from: Catalog.models[0], at: Pt(x: 50, y: 50)); Catalog.setModel(&f, m.id); guard f.model == m.id else { exit(51) } }
            print("SMOKE types : \(Doors.types.count) portes, \(Windows.types.count) fenêtres, \(ElecSymbols.all.count) symboles, \(Catalog.models.count) meubles, \(Lights.types.count) lampes")
        }
        step("personnalisation (couleurs)") {
            guard var p = ed.plan else { print("SMOKE ÉCHEC couleurs : pas de plan"); exit(43) }
            if Rooms.find(in: p).isEmpty {   // une pièce fermée de 4 × 3 m pour le test
                let c = [Pt(x: 0, y: 0), Pt(x: 400, y: 0), Pt(x: 400, y: 300), Pt(x: 0, y: 300)]
                for k in 0..<4 { p.walls.append(Wall(a: c[k], b: c[(k + 1) % 4])) }
            }
            guard let w = p.walls.first else { print("SMOKE ÉCHEC couleurs : pas de mur"); exit(43) }
            let rooms = Rooms.find(in: p)
            guard let r = rooms.first else { print("SMOKE ÉCHEC couleurs : pas de pièce"); exit(43) }
            let at = Rooms.centroid(r.inner)
            p.setRoomFloor(at: at, "carrelage-gris")
            if let k = p.walls.firstIndex(where: { $0.id == w.id }) { p.walls[k].colorA = "bleu-nuit"; p.walls[k].colorB = "#C4553A" }
            if let k = p.items.firstIndex(where: { $0.kind == .outlet || $0.kind == .lightSwitch }) { p.items[k].color = "#1E1F22" }
            guard p.roomFloor(r.axis) == "carrelage-gris",
                  let data = try? JSONEncoder().encode(p), let back = try? JSONDecoder().decode(Plan.self, from: data),
                  back.floors?.count == 1, back.walls.first?.colorA == "bleu-nuit", back.walls.first?.sideColor(-1, plan: back) == "#C4553A",
                  back.items.contains(where: { $0.color == "#1E1F22" }) || !p.items.contains(where: { $0.kind == .outlet || $0.kind == .lightSwitch })
            else { print("SMOKE ÉCHEC couleurs : relecture"); exit(43) }
            let scene = Scene3D.build(p)
            var sided = 0
            scene.rootNode.enumerateChildNodes { n, _ in if let g = n.geometry as? SCNBox, g.materials.count == 6 { sided += 1 } }
            guard sided > 0 else { print("SMOKE ÉCHEC couleurs : murs à 2 côtés absents de la 3D"); exit(43) }
            ed.edit { $0 = p }
            Inspector.wallSide = 1; ed.selection = .wall(w.id); self.main.inspector.reload()
            Inspector.wallSide = 0; ed.selection = nil; self.main.inspector.reload()
            self.main.set3D(true)
            self.main.setBrush(Brush(target: .floor, id: "parquet-fonce", name: "test"))
            _ = self.main.paint3D(at: CGPoint(x: self.main.scnView.bounds.midX, y: self.main.scnView.bounds.midY))
            self.main.setBrush(nil)
            self.main.set3D(false)
            print("SMOKE couleurs : \(rooms.count) pièce(s), \(sided) morceaux de mur à 2 côtés, sol \(p.roomFloor(r.axis))")
            ed.undo()
        }
        step("métrés et quantités") {
            if let err = Quantities.selfTest(ed.project) { print("SMOKE ÉCHEC métrés : " + err); exit(36) }
            QuantitiesWindow.show()
            QuantitiesWindow.shared?.window.orderOut(nil)
        }
        step("calques + façades et coupe") {
            for l in PlanCanvas.Layer.allCases { let was = l.isOn; l.isOn = !was; self.main.canvas.display(); l.isOn = was }
            if let p = ed.plan, let err = Elevation.selfTest(ed.project, p) { print("SMOKE ÉCHEC façades : " + err); exit(34) }
            ElevationWindow.show()
            for v in Elevation.views { ElevationWindow.shared?.canvas.view = v.id; ElevationWindow.shared?.canvas.display() }
            ElevationWindow.shared?.window.orderOut(nil)
        }
        step("IFC (BIM)") {
            if let err = Ifc.selfTest(ed.project) { print("SMOKE ÉCHEC IFC : " + err); exit(33) }
        }
        step("export DXF + 3D") {
            if let p = ed.plan, let err = DxfExport.selfTest(p, project: ed.project) { print("SMOKE ÉCHEC export : " + err); exit(31) }
        }
        step("plan électrique") {
            let t = Electric.selfTest()
            print("SMOKE plan électrique : " + t.text)
            guard t.ok else { print("SMOKE ÉCHEC plan électrique"); exit(29) }
            ed.acting(as: Editor.volumAuthor) { ed.edit { _ = Electric.propose(&$0) } }
            if let s = ed.plan?.items.first(where: { $0.kind == .lightSwitch }) { ed.selection = .item(s.id); self.main.inspector.reload() }
            ed.selection = nil
            self.main.canvas.showElectric = true
            self.main.inspector.reload()
            self.main.canvas.display()
            if let d = try? JSONEncoder().encode(ed.project), let back = try? JSONDecoder().decode(Project.self, from: d),
               back.plans[ed.currentIndex ?? 0].circuits.count == ed.plan?.circuits.count {} else { print("SMOKE ÉCHEC circuits json"); exit(29) }
            self.main.canvas.showElectric = false
        }
        step("ce que Claude a changé (liste + surlignage)") {
            guard let before = ed.plan, let m = Catalog.models.first, let w = before.walls.first else { return }
            ed.addFurniture(m)
            ed.edit { p in if let k = p.walls.firstIndex(where: { $0.id == w.id }) { p.walls[k].color = "beige" } }
            let d = PlanDiff.describe(before, ed.plan!)
            print("SMOKE changements :\n" + PlanDiff.text(d.lines))
            guard d.lines.count >= 2, d.changed.count >= 2 else { print("SMOKE ÉCHEC liste des changements"); exit(27) }
            self.main.claudePanel.report("Claude", from: before)
            self.main.canvas.display()
            ed.undo(); ed.undo()
            // journal : un changement de l'utilisateur puis un de Volum
            let n0 = ed.project.journal?.count ?? 0
            ed.flushJournal()
            ed.addFurniture(m)
            ed.acting(as: Editor.volumAuthor) { ed.edit { p in if let k = p.walls.firstIndex(where: { $0.id == w.id }) { p.walls[k].color = "beige" } } }
            let j = ed.project.journal ?? []
            print("SMOKE journal : " + j.suffix(2).map { "\($0.author) : \($0.changes.joined(separator: ", "))" }.joined(separator: " | "))
            guard j.count == n0 + 2, j.last?.author == Editor.volumAuthor, j[j.count - 2].author == Editor.userAuthor else { print("SMOKE ÉCHEC journal"); exit(28) }
            JournalWindow.shared.show(); JournalWindow.shared.window?.close()
            ed.undo(); ed.undo()
        }
        step("sauvegarde manuelle + auto") {
            Editor.autoSave = false
            if let w = ed.plan?.walls.first { ed.setWallLength(w.id, 420) }
            guard ed.unsaved, self.main.saveButton.contentTintColor != nil else { print("SMOKE ÉCHEC sauvegarde : pas marqué non enregistré"); exit(25) }
            self.main.saveProject()
            guard !ed.unsaved else { print("SMOKE ÉCHEC sauvegarde : ⌘S"); exit(25) }
            if let w = ed.plan?.walls.first { ed.setWallLength(w.id, 430) }
            Editor.autoSave = true
            guard !ed.unsaved else { print("SMOKE ÉCHEC sauvegarde : auto"); exit(25) }
            print("SMOKE sauvegarde : manuelle + auto OK")
        }
        step("accueil : outils cachés") {
            self.main.showHome()
            guard self.main.toolPicker.isHidden, self.main.saveGroup.isHidden, self.main.homeButton.isHidden else { print("SMOKE ÉCHEC accueil : outils visibles"); exit(26) }
            self.main.showingHome = false
            guard !self.main.toolPicker.isHidden else { print("SMOKE ÉCHEC outils cachés hors accueil"); exit(26) }
        }
        step("plan 1") { ed.currentIndex = 1 }
        step("plan 2") { ed.currentIndex = 2 }
        step("dupliquer/tourner") { ed.selection = ed.plan?.furniture.first.map { .furniture($0.id) }; ed.duplicateSelection(); ed.rotateSelection() }
        step("supprimer sélection") { ed.deleteSelection() }
        step("supprimer plan") { ed.removePlan(at: 2) }
        step("annuler") { ed.undo() }
        step("rétablir") { ed.redo() }
        step("supprimer tous les plans") { while !ed.project.plans.isEmpty { ed.removePlan(at: 0) } }
        step("annuler tout") { for _ in 0..<5 { ed.undo() } }
        step("autre projet") { if let d = Store.listProjects().first(where: { $0.lastPathComponent != "Test auto" }) { ed.openProject(d) } }
        step("retour projet") { if let d = Store.listProjects().first(where: { $0.lastPathComponent == "Test auto" }) { ed.openProject(d) } }
        step("retour accueil") { self.main.showHome(); self.main.home.display(); guard self.main.right.isHidden, self.main.canvas.isHidden else { print("SMOKE ÉCHEC retour accueil"); exit(12) } }
        // Un projet sans plan doit s'ouvrir (accueil + proposition du 1er plan), sans plantage.
        step("projet sans plan") {
            let d = Store.createProject(named: "Test vide")
            self.main.openFromHome(d)
            guard Store.currentDir.standardizedFileURL == d.standardizedFileURL, ed.project.plans.isEmpty, ed.plan == nil, self.main.showingHome else { print("SMOKE ÉCHEC projet sans plan"); exit(48) }
            self.main.refreshVisibility(); self.main.home.display()
            if let back = Store.listProjects().first(where: { $0.lastPathComponent == "Test auto" }) { ed.openProject(back) }
            try? FileManager.default.removeItem(at: d)
        }
        step("ouvrir depuis l'accueil") {
            if let d = Store.listProjects().first(where: { $0.lastPathComponent == "Test auto" }) { self.main.openFromHome(d) }
            guard !self.main.showingHome else { print("SMOKE ÉCHEC ouvrir depuis l'accueil"); exit(13) }
        }
        step("arbo off") { self.main.toggleSidebar() }
        // v1.37 : panneau en sous-pages + onglets du mur
        step("panneau en pages") {
            ed.selection = nil
            for k in [nil, "pieces", "matieres", "norme", "elec", "etages", "terrain", "version", "guides", "aide", nil] as [String?] {
                self.main.inspector.page = k; self.main.inspector.reload(); self.main.inspector.display()
            }
            if let w = ed.plan?.walls.first {
                ed.selection = .wall(w.id)
                for t in [1, 0] { Inspector.wallTab = t; self.main.inspector.reload(); self.main.inspector.display() }
            }
            ed.selection = nil; self.main.inspector.reload()
        }
        // v1.35 : mode sombre (couleurs qui suivent le Mac) + captures clair / sombre de la fenêtre
        step("mode sombre") {
            var dl: CGFloat = 0, dd: CGFloat = 1
            NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { dl = Palette.sheet.usingColorSpace(.sRGB)?.redComponent ?? 0 }
            NSAppearance(named: .darkAqua)?.performAsCurrentDrawingAppearance { dd = Palette.sheet.usingColorSpace(.sRGB)?.redComponent ?? 1 }
            guard dl > 0.9, dd < 0.2 else { print("SMOKE ÉCHEC mode sombre \(dl) \(dd)"); exit(46) }
            func snap(_ name: String) {
                guard let v = self.window.contentView?.superview ?? self.window.contentView else { return }
                v.layoutSubtreeIfNeeded(); v.display()
                guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: rep)
                let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("volum-3d-ui-\(name).png")
                try? rep.representation(using: .png, properties: [:])?.write(to: url)
            }
            snap("clair")
            NSApp.appearance = NSAppearance(named: .darkAqua)
            AppDelegate.smokeHold = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                snap("sombre")
                NSApp.appearance = nil
                AppDelegate.smokeHold = false
            }
        }
        var k = 0
        func next() {
            if AppDelegate.smokeHold { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { next() }; return }
            guard k < steps.count else { print("SMOKE OK"); fflush(stdout); exit(0) }
            let (name, f) = steps[k]; k += 1
            print("SMOKE étape : \(name)"); fflush(stdout)
            f()
            self.main.canvas.display()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { next() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + VolumIntro.duration + 0.8) { next() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Editor.shared.resolveUnsaved() ? .terminateNow : .terminateCancel
    }
    func applicationWillTerminate(_ notification: Notification) { if Editor.autoSave { Editor.shared.saveNow() } }

    @objc func checkForUpdatesManually() { MarcUpdater.check(userInitiated: true) }
    @objc func undo(_ sender: Any?) { Editor.shared.undo() }
    @objc func redo(_ sender: Any?) { Editor.shared.redo() }
    @objc func show2D() { main.set3D(false) }
    @objc func show3D() { main.set3D(true) }
    @objc func recentrer() { main.fit() }
    @objc func toggleClaudeMenu() { main.toggleClaude() }
    @objc func toggleSidebarMenu() { main.toggleSidebar() }
    @objc func newProjectMenu() { main.newProjectDialog() }
    @objc func saveProjectMenu() { main.saveProject() }
    @objc func toggleLayer(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let l = PlanCanvas.Layer(rawValue: raw) else { return }
        l.isOn = !l.isOn
        main.canvas.needsDisplay = true
    }
    @objc func showElevations() { ElevationWindow.show() }
    @objc func showQuantities() { QuantitiesWindow.show() }
    @objc func showAbout() { AboutWindow.show() }
    @objc func showAccount() { AccountWindow.show() }
    /// v1.55 : fiche du projet ouvert dans le cloud (chef de projet, client, échéance, statut) et son partage.
    @objc func showProjectFiche() {
        guard Cloud.connected, !Cloud.mustChange else { AccountWindow.show(); return }
        guard let ref = Cloud.currentCloudRef else {
            Cloud.flush()
            MarcUpdater.showAlert("Pas encore dans le cloud", "Ce projet part dans ton cloud quelques secondes après son enregistrement. Enregistre-le (⌘S), puis réessaie.")
            return
        }
        AccountWindow.show(page: "fiche", fiche: ref)
    }
    @objc func showSchema() { if Editor.shared.plan != nil { SchemaWindow.show() } }
    @objc func renderImageHD() { main.renderMedia("image") }
    @objc func renderPanorama() { main.renderMedia("pano") }
    @objc func renderVideo() { main.renderMedia("video") }
    @objc func toggleElectric(_ sender: Any?) {
        main.canvas.showElectric.toggle()
        if main.showing3D { main.set3D(false) }
        main.inspector.reload()
    }
    @objc func journalMenu() { Editor.shared.flushJournal(); JournalWindow.shared.show() }
    @objc func toggleAutoSaveMenu() { Editor.autoSave.toggle() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { Editor.shared.resolveUnsaved() }
    @objc func showHomeMenu() { main.showHome() }
    @objc func renameProjectMenu() { main.renameProjectDialog() }
    @objc func revealProject() { NSWorkspace.shared.activateFileViewerSelecting([Store.currentDir]) }
    @objc func openProjectMenu(_ sender: NSMenuItem) {
        guard let dir = sender.representedObject as? URL else { return }
        if main.showing3D { main.set3D(false) }
        Editor.shared.openProject(dir)
        if Store.currentDir.standardizedFileURL == dir.standardizedFileURL { main.showOpenedProject() }
    }
    /// La liste « Ouvrir un projet » est refaite à chaque ouverture du menu.
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu.title == "Plan" { fillPlanMenu(menu); return }
        menu.removeAllItems()
        for p in Store.listProjects() {
            let it = NSMenuItem(title: p.lastPathComponent, action: #selector(openProjectMenu(_:)), keyEquivalent: "")
            it.representedObject = p
            it.state = p.standardizedFileURL == Store.currentDir.standardizedFileURL ? .on : .off
            menu.addItem(it)
        }
    }

    /// Le menu « Plan » est refait à chaque ouverture : nouveaux plans, liste des plans du projet, renommer, supprimer.
    func fillPlanMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        for (k, t) in PlanType.allCases.enumerated() {
            let it = NSMenuItem(title: "Nouveau plan : \(t.label)…", action: #selector(newPlan(_:)), keyEquivalent: k == 0 ? "n" : "")
            it.representedObject = t.rawValue
            menu.addItem(it)
        }
        let ph = NSMenuItem(title: "Nouveau plan depuis des photos ou une vidéo…", action: #selector(photoPlanMenu), keyEquivalent: "n")
        ph.keyEquivalentModifierMask = [.command, .option]
        menu.addItem(ph)
        menu.addItem(NSMenuItem(title: "Nouveau plan depuis un scan iPhone (zip All Data ou USDZ)…", action: #selector(scanPlanMenu), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Reprendre les vraies couleurs (scan ou photos)…", action: Editor.shared.plan == nil ? nil : #selector(realColorsMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Brancher Volum à l'app Claude…", action: #selector(connectClaudeMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Journal des modifications…", action: #selector(journalMenu), keyEquivalent: "j"))
        if let plan = Editor.shared.plan {
            let vm = NSMenuItem(title: "Versions du plan", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            let cur = NSMenuItem(title: plan.versionName ?? "Version 1", action: nil, keyEquivalent: ""); cur.state = .on
            sub.addItem(cur)
            for v in plan.versions {
                let it = NSMenuItem(title: v.name, action: #selector(switchVersionMenu(_:)), keyEquivalent: ""); it.representedObject = v.id
                sub.addItem(it)
            }
            sub.addItem(.separator())
            sub.addItem(NSMenuItem(title: "Nouvelle version (copie de celle-ci)…", action: #selector(newVersionMenu), keyEquivalent: ""))
            sub.addItem(NSMenuItem(title: "Renommer cette version…", action: #selector(renameVersionMenu), keyEquivalent: ""))
            if !plan.versions.isEmpty {
                let cmp = NSMenuItem(title: "Comparer avec", action: nil, keyEquivalent: "")
                let cm = NSMenu()
                let none = NSMenuItem(title: "Ne pas comparer", action: #selector(compareVersionMenu(_:)), keyEquivalent: "")
                none.state = main.canvas.compareVersion == nil ? .on : .off
                cm.addItem(none)
                for v in plan.versions {
                    let it = NSMenuItem(title: v.name, action: #selector(compareVersionMenu(_:)), keyEquivalent: ""); it.representedObject = v.id
                    it.state = main.canvas.compareVersion == v.id ? .on : .off
                    cm.addItem(it)
                }
                cmp.submenu = cm
                sub.addItem(cmp)
                sub.addItem(NSMenuItem(title: "Supprimer cette version…", action: #selector(deleteVersionMenu), keyEquivalent: ""))
            }
            vm.submenu = sub
            menu.addItem(vm)
            menu.addItem(NSMenuItem(title: "Redresser les angles (90°)", action: #selector(straightenMenu), keyEquivalent: ""))
        }
        let nm = NSMenuItem(title: "Vérifier la norme électrique (NF C 15-100)…", action: Editor.shared.plan == nil ? nil : #selector(checkNormsMenu), keyEquivalent: "k")
        nm.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(nm)
        menu.addItem(.separator())
        let ed = Editor.shared
        if ed.project.plans.isEmpty {
            let it = NSMenuItem(title: "Aucun plan dans ce projet", action: nil, keyEquivalent: "")
            it.isEnabled = false
            menu.addItem(it)
        }
        for (i, p) in ed.project.plans.enumerated() {
            let it = NSMenuItem(title: p.name, action: #selector(switchPlan(_:)), keyEquivalent: i < 9 ? "\(i + 1)" : "")
            it.keyEquivalentModifierMask = [.command, .option]
            it.tag = i
            it.state = ed.currentIndex == i ? .on : .off
            menu.addItem(it)
        }
        menu.addItem(.separator())
        let hasPlan = ed.currentIndex != nil
        let r = NSMenuItem(title: "Renommer le plan…", action: hasPlan ? #selector(renamePlanMenu) : nil, keyEquivalent: "")
        menu.addItem(r)
        let d = NSMenuItem(title: "Supprimer le plan…", action: hasPlan ? #selector(deletePlanMenu) : nil, keyEquivalent: "")
        menu.addItem(d)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Afficher / masquer les plans et pièces", action: #selector(toggleSidebarMenu), keyEquivalent: "l")
    }
    @objc func photoPlanMenu() { main.photoPlan() }
    @objc func showWelcomeMenu() { WelcomeFlow.start(in: window, force: true) }
    @objc func chooseAIMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String, let ai = AIChoice(rawValue: id) { AIChoice.current = ai; main.claudePanel.aiChanged() }
    }
    @objc func chooseProjectsFolderMenu() {
        let a = NSAlert()
        a.messageText = "Dossier de mes projets"
        a.informativeText = "Aujourd'hui : " + Store.projectsRoot.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") + "\nSi tu en choisis un autre, tes projets y sont copiés (les originaux restent en place)."
        a.addButton(withTitle: "Choisir un autre dossier…"); a.addButton(withTitle: "Afficher dans le Finder"); a.addButton(withTitle: "Annuler")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            let p = NSOpenPanel(); p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true; p.prompt = "Choisir"
            guard p.runModal() == .OK, let u = p.url else { return }
            let dest = u.lastPathComponent == "Volum" ? u : u.appendingPathComponent("Volum", isDirectory: true)
            editorSaveAndMove(to: dest)
        case .alertSecondButtonReturn: NSWorkspace.shared.activateFileViewerSelecting([Store.projectsRoot])
        default: break
        }
    }
    func editorSaveAndMove(to dest: URL) {
        guard Editor.shared.resolveUnsaved() else { return }
        Store.moveProjectsRoot(to: dest)
        Editor.shared.openProject(Store.currentDir)
        main.home.reload()
    }
    @objc func openClaudeWindowMenu() { ClaudeWindow.shared.load() }
    @objc func connectClaudeMenu() { VolumMCP.connectFromMenu() }
    @objc func realColorsMenu() { if main.showing3D { main.set3D(false) }; RealColors.start(in: window) }
    @objc func newCustomObject() {
        CustomObjectMaker.start(in: window) { [weak self] o in
            if self?.main.showing3D == true { self?.main.set3D(false) }
            Editor.shared.addFurniture(o.model)
        }
    }
    @objc func importCustomObject() { Library.importObjects() }
    @objc func exportCustomObject() { if let o = Library.pick("Exporter un objet", button: "Exporter…") { Library.exportObject(o) } }
    @objc func deleteCustomObject() {
        guard let o = Library.pick("Supprimer un objet de « Mes objets »", button: "Supprimer") else { return }
        Library.remove(o.id)
        Editor.shared.notify()
    }
    @objc func saveVolumFile() { VolumFormat.exportCurrent() }
    @objc func openVolumFile() { if main.showing3D { main.set3D(false) }; VolumFormat.openPanel() }
    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        let u = URL(fileURLWithPath: filename)
        if main == nil { pendingOpen.append(u); return true }
        openDocument(u)
        return true
    }
    var pendingOpen: [URL] = []
    func openDocument(_ u: URL) {
        if u.pathExtension.lowercased() == "volumobjet" {
            if let d = try? Data(contentsOf: u), let f = try? JSONDecoder().decode(CustomObjectFile.self, from: d) {
                Library.install(f); MarcUpdater.showAlert("Objet ajouté à « Mes objets »", f.object.name)
            }
        } else {
            if main.showing3D { main.set3D(false) }
            VolumFormat.open(u)
        }
    }
    @objc func scanPlanMenu() { main.scanPlan() }
    @objc func switchPlan(_ sender: NSMenuItem) {
        let ed = Editor.shared
        if ed.project.plans.indices.contains(sender.tag) { ed.currentIndex = sender.tag }
    }
    @objc func renamePlanMenu() {
        let ed = Editor.shared
        guard let i = ed.currentIndex, ed.project.plans.indices.contains(i) else { return }
        let a = NSAlert()
        a.messageText = "Renommer le plan"
        let f = NSTextField(string: ed.project.plans[i].name)
        f.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        a.accessoryView = f
        a.addButton(withTitle: "Renommer"); a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = f
        if a.runModal() == .alertFirstButtonReturn { ed.renamePlan(at: i, to: f.stringValue.trimmingCharacters(in: .whitespaces)) }
    }
    @objc func deletePlanMenu() {
        let ed = Editor.shared
        guard let i = ed.currentIndex, ed.project.plans.indices.contains(i) else { return }
        let a = NSAlert()
        a.messageText = "Supprimer « \(ed.project.plans[i].name) » ?"
        a.informativeText = "Tu pourras l'annuler avec ⌘Z."
        a.addButton(withTitle: "Supprimer"); a.addButton(withTitle: "Annuler")
        if a.runModal() == .alertFirstButtonReturn { ed.removePlan(at: i) }
    }
    @objc func toggleDims(_ sender: NSMenuItem) { main.canvas.ctxToggleAllDims() }
    @objc func showHiddenDims() { main.canvas.ctxShowHiddenDims() }
    // MARK: versions du plan
    private func ask(_ title: String, _ text: String, value: String, button: String) -> String? {
        let a = NSAlert(); a.messageText = title; a.informativeText = text
        let f = NSTextField(string: value); f.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        a.accessoryView = f; a.addButton(withTitle: button); a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = f
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        let v = f.stringValue.trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }
    @objc func newVersionMenu() {
        guard let plan = Editor.shared.plan else { return }
        if main.showing3D { main.set3D(false) }
        var keep: String? = nil
        if plan.versionName == nil {
            guard let k = ask("Nom de la version actuelle", "Elle reste gardée telle quelle. Par exemple : Avant travaux.", value: "Avant travaux", button: "Continuer") else { return }
            keep = k
        }
        guard let name = ask("Nouvelle version", "Une copie du plan, à modifier sans toucher à « \(keep ?? plan.versionName ?? "") ».", value: plan.versions.isEmpty ? "Après travaux" : "Version \(plan.versions.count + 2)", button: "Créer") else { return }
        let old = keep ?? plan.versionName
        Editor.shared.edit { $0.newVersion(named: name, keepingCurrentAs: keep) }
        if let id = Editor.shared.plan?.versions.first?.id { main.canvas.compareVersion = id }
        MarcUpdater.showAlert("Tu es sur « \(name) »", "« \(old ?? "") » est gardée. Plan → Versions du plan pour passer de l'une à l'autre, ou comparer (en rouge ce qui n'est plus là, en vert ce qui est nouveau).")
    }
    @objc func switchVersionMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        let cur = Editor.shared.plan?.versionName
        Editor.shared.edit { $0.switchVersion(to: id) }
        // on compare avec la version qu'on vient de quitter
        if main.canvas.compareVersion != nil { main.canvas.compareVersion = Editor.shared.plan?.versions.first(where: { $0.name == cur })?.id }
        if main.showing3D { main.rebuild3D() }
    }
    @objc func renameVersionMenu() {
        guard let plan = Editor.shared.plan, let n = ask("Renommer la version", "", value: plan.versionName ?? "Version 1", button: "Renommer") else { return }
        Editor.shared.edit { $0.versionName = n }
    }
    @objc func compareVersionMenu(_ sender: NSMenuItem) {
        if main.showing3D { main.set3D(false) }
        main.canvas.compareVersion = sender.representedObject as? UUID
    }
    @objc func deleteVersionMenu() {
        guard let plan = Editor.shared.plan, !plan.versions.isEmpty else { return }
        let a = NSAlert(); a.messageText = "Supprimer la version « \(plan.versionName ?? "Version 1") » ?"
        a.informativeText = "Tu passes sur « \(plan.versions[0].name) ». Tu pourras annuler avec ⌘Z."
        a.addButton(withTitle: "Supprimer"); a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        main.canvas.compareVersion = nil
        Editor.shared.edit { $0.deleteCurrentVersion() }
    }
    @objc func straightenMenu() {
        var n = 0
        Editor.shared.acting(as: Editor.volumAuthor) { Editor.shared.edit { n = $0.straighten() } }
        MarcUpdater.showAlert(n == 0 ? "Le plan est déjà à l'équerre" : "\(n) mur\(n > 1 ? "s" : "") redressé\(n > 1 ? "s" : "")",
                              n == 0 ? "Les murs presque droits (à 7° près) sont déjà bien droits." : "Les angles presque droits sont maintenant de vrais 90°, les coins restent accrochés. ⌘Z pour annuler.")
    }

    @objc func walkMenu() {
        guard Editor.shared.plan != nil else { return }
        if !main.showing3D { main.set3D(true) }
        main.toggleWalk()
    }
    @objc func toggleNorms(_ sender: NSMenuItem) { main.canvas.showNorms.toggle() }
    @objc func checkNormsMenu() {
        guard let plan = Editor.shared.plan else { return }
        if main.showing3D { main.set3D(false) }
        let issues = Norms.check(plan)
        let a = NSAlert()
        let todo = issues.filter { $0.level > 0 }.count
        a.messageText = todo == 0 ? "Le plan respecte la norme NF C 15-100" : "Norme NF C 15-100 : \(todo) point\(todo > 1 ? "s" : "") à revoir"
        var lines = issues.map { ($0.level == 2 ? "⛔︎ " : $0.level == 1 ? "⚠︎ " : "ℹ︎ ") + $0.text }
        if lines.isEmpty { lines = ["Prises, points lumineux, interrupteurs et hauteurs : tout y est."] }
        a.informativeText = lines.joined(separator: "\n\n") + "\n\nVolum vérifie les minimums du logement (prises par pièce, point de centre, interrupteur à chaque porte, hauteurs, volumes de la salle de bain). Pour le type de chaque pièce : clic droit dans la pièce."
        if todo > 0 { a.addButton(withTitle: "Compléter selon la norme") }
        a.addButton(withTitle: "OK")
        if todo > 0 && a.runModal() == .alertFirstButtonReturn {
            var n = 0
            Editor.shared.acting(as: Editor.volumAuthor) { Editor.shared.edit { n = Norms.complete(&$0) } }
            let left = Norms.check(Editor.shared.plan ?? plan).filter { $0.level > 0 }
            MarcUpdater.showAlert("\(n) élément\(n > 1 ? "s" : "") ajouté\(n > 1 ? "s" : "")",
                                  left.isEmpty ? "Le plan respecte maintenant les minimums. Tu peux déplacer chaque prise ou interrupteur à ta guise (⌘Z pour annuler)."
                                               : "Reste à voir à la main :\n\n" + left.map { "• " + $0.text }.joined(separator: "\n"))
        } else if todo == 0 { a.runModal() }
    }
    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleDims(_:)) { item.state = main.canvas.showDims ? .on : .off }
        if item.action == #selector(toggleNorms(_:)) { item.state = main.canvas.showNorms ? .on : .off }
        if item.action == #selector(toggleElectric(_:)) { item.state = main.canvas.showElectric ? .on : .off }
        if item.action == #selector(toggleLayer(_:)), let raw = item.representedObject as? String, let l = PlanCanvas.Layer(rawValue: raw) { item.state = l.isOn ? .on : .off }
        if item.action == #selector(toggleAutoSaveMenu) { item.state = Editor.autoSave ? .on : .off }
        if item.action == #selector(removeUnderlay) { return !(Editor.shared.plan?.underlay ?? []).isEmpty }
        return true
    }
    @objc func zoomIn() { main.canvas.zoom(by: 1.25) }
    @objc func zoomOut() { main.canvas.zoom(by: 0.8) }
    @objc func deleteSelection() { Editor.shared.deleteSelection() }
    @objc func duplicateFurniture() { Editor.shared.duplicateSelection() }
    @objc func rotateFurniture() { Editor.shared.rotateSelection() }
    @objc func newPlan(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let t = PlanType(rawValue: raw) else { return }
        main.newPlanDialog(type: t)
    }
    @objc func pickTool(_ sender: NSMenuItem) {
        if let t = Tool(rawValue: sender.tag) { Editor.shared.tool = t; main.set3D(false) }
    }

    @objc func exportProject() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Mon projet Volum.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        do { try e.encode(Editor.shared.project).write(to: url, options: .atomic) }
        catch { MarcUpdater.showAlert("Export impossible", error.localizedDescription) }
    }

    @objc func importProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let d = try? Data(contentsOf: url), let p = try? JSONDecoder().decode(Project.self, from: d) else {
            MarcUpdater.showAlert("Ouverture impossible", "Ce fichier n'est pas un projet Volum.")
            return
        }
        let a = NSAlert()
        a.messageText = "Remplacer tes plans par ceux de ce fichier ?"
        a.informativeText = "Tu pourras revenir en arrière avec ⌘Z."
        a.addButton(withTitle: "Remplacer"); a.addButton(withTitle: "Annuler")
        if a.runModal() == .alertFirstButtonReturn { Editor.shared.importProject(p) }
    }

    @objc func exportPDF() { PdfExport.start() }
    @objc func exportDXF() { DxfExport.exportPlan() }
    @objc func export3DFile() { DxfExport.export3D() }
    @objc func importDXF() { DxfExport.importUnderlay() }
    @objc func exportIFC() { Ifc.exportProject() }
    @objc func importIFC() { Ifc.importFile() }
    @objc func removeUnderlay() { Editor.shared.edit { $0.underlay = nil } }

    @objc func exportImage() {
        guard let plan = Editor.shared.plan else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(plan.name) \(main.showing3D ? "3D" : "plan").png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let png: Data?
        if main.showing3D {
            png = main.scnView.snapshot().tiffRepresentation.flatMap { NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }
        } else {
            let v = main.canvas
            v.appearance = NSAppearance(named: .aqua)   // v1.35 : l'image exportée reste claire, même en mode sombre
            defer { v.appearance = nil; v.needsDisplay = true }
            let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)
            if let rep = rep { v.cacheDisplay(in: v.bounds, to: rep) }
            png = rep?.representation(using: .png, properties: [:])
        }
        do { try png?.write(to: url) } catch { MarcUpdater.showAlert("Export impossible", error.localizedDescription) }
    }

    func buildMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem(); mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "À propos de \(appName)", action: #selector(AppDelegate.showAbout), keyEquivalent: "")
        appMenu.addItem(withTitle: "Rechercher des mises à jour…", action: #selector(AppDelegate.checkForUpdatesManually), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Revoir la présentation de Volum…", action: #selector(AppDelegate.showWelcomeMenu), keyEquivalent: "")
        let aiItem = appMenu.addItem(withTitle: "Choisir mon IA", action: nil, keyEquivalent: "")
        let aiMenu = NSMenu()
        for ai in AIChoice.allCases {
            let it = NSMenuItem(title: ai.name + " (" + ai.site + ")", action: #selector(AppDelegate.chooseAIMenu(_:)), keyEquivalent: "")
            it.representedObject = ai.rawValue
            aiMenu.addItem(it)
        }
        aiItem.submenu = aiMenu
        appMenu.addItem(withTitle: "Dossier de mes projets…", action: #selector(AppDelegate.chooseProjectsFolderMenu), keyEquivalent: "")
        appMenu.addItem(withTitle: "Mon compte Volum (cloud)…", action: #selector(AppDelegate.showAccount), keyEquivalent: "")
        appMenu.addItem(withTitle: "Fiche du projet et partage…", action: #selector(AppDelegate.showProjectFiche), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Masquer \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quitter \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let fileItem = NSMenuItem(); mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "Fichier")
        let np = fileMenu.addItem(withTitle: "Nouveau projet…", action: #selector(newProjectMenu), keyEquivalent: "n")
        np.keyEquivalentModifierMask = [.command, .shift]
        let openP = NSMenuItem(title: "Ouvrir un projet", action: nil, keyEquivalent: "")
        let openMenu = NSMenu(title: "Ouvrir un projet")
        openMenu.delegate = self
        openP.submenu = openMenu
        fileMenu.addItem(openP)
        fileMenu.addItem(withTitle: "Renommer le projet…", action: #selector(renameProjectMenu), keyEquivalent: "")
        let homeItem = fileMenu.addItem(withTitle: "Accueil (projets récents)", action: #selector(showHomeMenu), keyEquivalent: "h")
        homeItem.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Enregistrer", action: #selector(saveProjectMenu), keyEquivalent: "s")
        fileMenu.addItem(withTitle: "Sauvegarde automatique", action: #selector(toggleAutoSaveMenu), keyEquivalent: "")
        let sv = fileMenu.addItem(withTitle: "Enregistrer le projet en fichier .volum…", action: #selector(saveVolumFile), keyEquivalent: "s")
        sv.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(withTitle: "Ouvrir un fichier .volum…", action: #selector(openVolumFile), keyEquivalent: "")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Afficher le projet dans le Finder", action: #selector(revealProject), keyEquivalent: "")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Exporter en PDF…", action: #selector(exportPDF), keyEquivalent: "p")
        fileMenu.addItem(withTitle: "Exporter une image…", action: #selector(exportImage), keyEquivalent: "e")
        fileMenu.addItem(withTitle: "Exporter le plan en DXF (AutoCAD…)…", action: #selector(exportDXF), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Exporter la 3D (USDZ, OBJ, STL)…", action: #selector(export3DFile), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Exporter en IFC (BIM : ArchiCAD, Revit…)…", action: #selector(exportIFC), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Importer un IFC (ArchiCAD, Revit…)…", action: #selector(importIFC), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Importer un DXF comme fond de plan…", action: #selector(importDXF), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Retirer le fond de plan DXF", action: #selector(removeUnderlay), keyEquivalent: "")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Fermer", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu

        let planItem = NSMenuItem(); mainMenu.addItem(planItem)
        let planMenu = NSMenu(title: "Plan")
        planMenu.delegate = self
        fillPlanMenu(planMenu)
        planItem.submenu = planMenu

        let editItem = NSMenuItem(); mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Édition")
        editMenu.addItem(withTitle: "Annuler", action: #selector(undo(_:)), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "Rétablir", action: #selector(redo(_:)), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Couper", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copier", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Coller", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Tout sélectionner", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        let del = editMenu.addItem(withTitle: "Supprimer l'élément", action: #selector(deleteSelection), keyEquivalent: "\u{8}")
        del.keyEquivalentModifierMask = [.command]
        editMenu.addItem(withTitle: "Dupliquer le meuble", action: #selector(duplicateFurniture), keyEquivalent: "d")
        editMenu.addItem(withTitle: "Tourner le meuble de 90°", action: #selector(rotateFurniture), keyEquivalent: "r")
        editItem.submenu = editMenu

        let toolsItem = NSMenuItem(); mainMenu.addItem(toolsItem)
        let toolsMenu = NSMenu(title: "Outils")
        for t in Tool.allCases {
            let it = NSMenuItem(title: t.label, action: #selector(pickTool(_:)), keyEquivalent: "")
            it.tag = t.rawValue
            toolsMenu.addItem(it)
        }
        toolsItem.submenu = toolsMenu

        let furnItem = NSMenuItem(); mainMenu.addItem(furnItem)
        furnItem.submenu = MainController.furnitureMenu(target: main, action: #selector(MainController.addFurniture(_:)))

        let viewItem = NSMenuItem(); mainMenu.addItem(viewItem)
        let viewMenu = NSMenu(title: "Présentation")
        viewMenu.addItem(withTitle: "Plan 2D", action: #selector(show2D), keyEquivalent: "1")
        viewMenu.addItem(withTitle: "Vue 3D", action: #selector(show3D), keyEquivalent: "2")
        viewMenu.addItem(withTitle: "Visite 3D à hauteur d'yeux", action: #selector(walkMenu), keyEquivalent: "3")
        viewMenu.addItem(withTitle: "Demander à Claude", action: #selector(toggleClaudeMenu), keyEquivalent: "k")
        viewMenu.addItem(withTitle: "Ouvrir Claude dans une fenêtre de Volum", action: #selector(openClaudeWindowMenu), keyEquivalent: "")
        viewMenu.addItem(.separator())
        let dims = viewMenu.addItem(withTitle: "Afficher les cotes", action: #selector(toggleDims(_:)), keyEquivalent: "d")
        dims.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(withTitle: "Réafficher les cotes masquées", action: #selector(showHiddenDims), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Alertes de la norme sur le plan", action: #selector(toggleNorms(_:)), keyEquivalent: "")
        let el = viewMenu.addItem(withTitle: "Plan électrique (circuits)", action: #selector(toggleElectric(_:)), keyEquivalent: "e")
        el.keyEquivalentModifierMask = [.command, .option]
        let sch = viewMenu.addItem(withTitle: "Schéma électrique (unifilaire)…", action: #selector(showSchema), keyEquivalent: "e")
        sch.keyEquivalentModifierMask = [.command, .option, .shift]
        // calques
        let layersItem = viewMenu.addItem(withTitle: "Calques", action: nil, keyEquivalent: "")
        let layersMenu = NSMenu(title: "Calques")
        for l in PlanCanvas.Layer.allCases {
            let it = layersMenu.addItem(withTitle: l.label, action: #selector(toggleLayer(_:)), keyEquivalent: "")
            it.representedObject = l.rawValue
        }
        layersItem.submenu = layersMenu
        let fac = viewMenu.addItem(withTitle: "Façades et coupe…", action: #selector(showElevations), keyEquivalent: "g")
        fac.keyEquivalentModifierMask = [.command, .option]
        let qty = viewMenu.addItem(withTitle: "Métrés et quantités…", action: #selector(showQuantities), keyEquivalent: "u")
        qty.keyEquivalentModifierMask = [.command, .option]
        let renderItem = viewMenu.addItem(withTitle: "Rendu", action: nil, keyEquivalent: "")
        let renderMenu = NSMenu(title: "Rendu")
        renderMenu.addItem(withTitle: "Image HD (4K) de la vue 3D…", action: #selector(renderImageHD), keyEquivalent: "")
        renderMenu.addItem(withTitle: "Panorama 360°…", action: #selector(renderPanorama), keyEquivalent: "")
        renderMenu.addItem(withTitle: "Vidéo du tour (MP4, 10 s)…", action: #selector(renderVideo), keyEquivalent: "")
        renderItem.submenu = renderMenu
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Recentrer", action: #selector(recentrer), keyEquivalent: "0")
        viewMenu.addItem(withTitle: "Zoom avant", action: #selector(zoomIn), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Zoom arrière", action: #selector(zoomOut), keyEquivalent: "-")
        viewItem.submenu = viewMenu

        let winItem = NSMenuItem(); mainMenu.addItem(winItem)
        let winMenu = NSMenu(title: "Fenêtre")
        let fs = winMenu.addItem(withTitle: "Plein écran", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        winMenu.addItem(withTitle: "Réduire", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winMenu.addItem(withTitle: "Fermer", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "")
        winItem.submenu = winMenu
        NSApp.windowsMenu = winMenu

        NSApp.mainMenu = mainMenu
    }
}

// Lancé par l'app Claude comme connecteur : pas de fenêtre, on fait le lien entre Claude et l'app ouverte.
if CommandLine.arguments.contains("--mcp") { VolumMCP.runStdio() }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
