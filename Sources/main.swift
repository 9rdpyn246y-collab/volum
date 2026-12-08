// Volum — faire le plan d'une pièce, d'une maison ou d'un extérieur, puis le voir en 3D.
import Cocoa
import SceneKit
import UniformTypeIdentifiers

let appName = "Volum"

// MARK: - Liste des plans (à gauche)

final class PlansSidebar: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private let editor = Editor.shared
    private let table = NSTableView()
    private var reloading = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = Palette.panel.cgColor

        let header = NSTextField(labelWithString: "MES PLANS")
        header.font = .systemFont(ofSize: 11, weight: .bold)
        header.textColor = Palette.dim

        let col = NSTableColumn(identifier: .init("nom"))
        col.resizingMask = .autoresizingMask
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.addTableColumn(col)
        table.headerView = nil
        table.backgroundColor = .clear
        table.rowHeight = 40
        table.style = .sourceList
        table.dataSource = self
        table.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true

        let add = NSButton(image: NSImage(systemSymbolName: "plus", accessibilityDescription: "Nouveau plan")!, target: self, action: #selector(addMenu(_:)))
        add.bezelStyle = .texturedRounded
        add.toolTip = "Nouveau plan"
        let del = NSButton(image: NSImage(systemSymbolName: "minus", accessibilityDescription: "Supprimer le plan")!, target: self, action: #selector(remove))
        del.bezelStyle = .texturedRounded
        del.toolTip = "Supprimer le plan"
        let buttons = NSStackView(views: [add, del])

        for v in [header, scroll, buttons] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -8),
            buttons.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            buttons.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
        reload()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    func reload() {
        reloading = true
        table.reloadData()
        if let i = editor.currentIndex { table.selectRowIndexes([i], byExtendingSelection: false) } else { table.deselectAll(nil) }
        reloading = false
    }

    func numberOfRows(in tableView: NSTableView) -> Int { editor.project.plans.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let plan = editor.project.plans[row]
        let cell = NSTableCellView()
        let symbol: String
        switch plan.type {
        case .piece: symbol = "bed.double"
        case .maison: symbol = "house"
        case .exterieur: symbol = "tree"
        }
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = Palette.accentLight
        let name = NSTextField(string: plan.name)
        name.isBordered = false; name.drawsBackground = false
        name.font = .systemFont(ofSize: 13, weight: .medium); name.textColor = .white
        name.tag = row; name.delegate = self
        let sub = NSTextField(labelWithString: plan.type.label)
        sub.font = .systemFont(ofSize: 10); sub.textColor = Palette.dim
        let texts = NSStackView(views: [name, sub]); texts.orientation = .vertical; texts.alignment = .leading; texts.spacing = 0
        let h = NSStackView(views: [icon, texts]); h.spacing = 8
        h.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(h)
        NSLayoutConstraint.activate([
            h.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            h.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            h.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !reloading else { return }
        let r = table.selectedRow
        if r >= 0 && r != editor.currentIndex { editor.currentIndex = r }
    }

    // renommer en double-cliquant sur le nom
    func controlTextDidEndEditing(_ obj: Notification) {
        guard let f = obj.object as? NSTextField else { return }
        editor.renamePlan(at: f.tag, to: f.stringValue.trimmingCharacters(in: .whitespaces))
    }

    @objc func addMenu(_ sender: NSButton) {
        let menu = NSMenu()
        for t in PlanType.allCases {
            let item = NSMenuItem(title: t.label, action: #selector(addPlan(_:)), keyEquivalent: "")
            item.representedObject = t.rawValue
            item.target = self
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc func addPlan(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let t = PlanType(rawValue: raw) else { return }
        editor.addPlan(type: t)
    }

    @objc func remove() {
        guard let i = editor.currentIndex, let plan = editor.plan else { return }
        let a = NSAlert()
        a.messageText = "Supprimer « \(plan.name) » ?"
        a.informativeText = "Tu pourras l'annuler avec ⌘Z."
        a.addButton(withTitle: "Supprimer")
        a.addButton(withTitle: "Annuler")
        if a.runModal() == .alertFirstButtonReturn { editor.removePlan(at: i) }
    }
}

// MARK: - Écran d'accueil : choisir le type de plan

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
        icon.contentTintColor = Palette.accentLight
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.heightAnchor.constraint(equalToConstant: 60).isActive = true
        let t = NSTextField(labelWithString: title)
        t.font = .systemFont(ofSize: 15, weight: .semibold); t.textColor = .white; t.alignment = .center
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
        layer?.backgroundColor = (hovering ? Palette.accent.withAlphaComponent(0.18) : Palette.panel).cgColor
        layer?.borderColor = Palette.accent.withAlphaComponent(hovering ? 1 : 0.5).cgColor
    }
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

final class WelcomeView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = Palette.sheet.cgColor

        let title = NSTextField(labelWithString: "Qu'est-ce que tu veux dessiner ?")
        title.font = .systemFont(ofSize: 26, weight: .bold)
        title.textColor = .white
        let sub = NSTextField(labelWithString: "Choisis un type de plan. Tu pourras en ajouter d'autres à gauche (pièce par pièce).")
        sub.textColor = Palette.dim

        let cards = NSStackView()
        cards.spacing = 16
        let choices: [(PlanType, String, String)] = [
            (.piece, "bed.double", "Une pièce\nta chambre, un bureau…"),
            (.maison, "house", "Maison complète\ntoutes les pièces"),
            (.exterieur, "tree", "Extérieur\njardin, terrasse, clôtures"),
        ]
        for (type, symbol, text) in choices {
            let lines = text.components(separatedBy: "\n")
            let card = ChoiceCard(symbol: symbol, title: lines[0], subtitle: lines.count > 1 ? lines[1] : "") {
                Editor.shared.addPlan(type: type)
            }
            cards.addArrangedSubview(card)
        }

        let v = NSStackView(views: [title, sub, cards])
        v.orientation = .vertical
        v.spacing = 14
        v.setCustomSpacing(30, after: sub)
        v.translatesAutoresizingMaskIntoConstraints = false
        addSubview(v)
        NSLayoutConstraint.activate([v.centerXAnchor.constraint(equalTo: centerXAnchor), v.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }
}

// MARK: - Fenêtre principale

/// La vue 3D : tirer dedans fait tourner la caméra, pas la fenêtre.
final class VolumSCNView: SCNView {
    override var mouseDownCanMoveWindow: Bool { false }
}

final class MainController: NSObject, NSToolbarDelegate {
    let editor = Editor.shared
    let root = NSView()
    let sidebar = PlansSidebar()
    let inspector = Inspector()
    let claudePanel = ClaudePanel()
    let right = NSView()
    var rightWidth: NSLayoutConstraint!
    var showingClaude = false
    let canvas = PlanCanvas()
    let scnView = VolumSCNView()
    let welcome = WelcomeView()
    let center = NSView()
    let toolPicker = NSSegmentedControl()
    let modePicker = NSSegmentedControl(labels: ["Plan 2D", "Vue 3D"], trackingMode: .selectOne, target: nil, action: nil)
    var showing3D = false
    var scenePlanID: UUID?
    weak var furnitureItem: NSMenuToolbarItem?
    lazy var fitButton = ActionButton("", symbol: "scope") { [weak self] in self?.fit() }

    override init() {
        super.init()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.black.cgColor

        // barre d'outils du haut
        toolPicker.segmentCount = Tool.allCases.count
        toolPicker.trackingMode = .selectOne
        for t in Tool.allCases {
            toolPicker.setLabel(t.label, forSegment: t.rawValue)
            toolPicker.setToolTip("\(t.label) (\(t.shortcut))", forSegment: t.rawValue)
        }
        toolPicker.selectedSegment = 0
        toolPicker.target = self
        toolPicker.action = #selector(toolChanged)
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
        rightWidth = right.widthAnchor.constraint(equalToConstant: 250)
        for v in [canvas, scnView, welcome] {
            v.translatesAutoresizingMaskIntoConstraints = false
            center.addSubview(v)
            NSLayoutConstraint.activate([
                v.topAnchor.constraint(equalTo: center.topAnchor), v.bottomAnchor.constraint(equalTo: center.bottomAnchor),
                v.leadingAnchor.constraint(equalTo: center.leadingAnchor), v.trailingAnchor.constraint(equalTo: center.trailingAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 200),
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
        editor.observers.append { [weak self] structure in
            guard let self = self else { return }
            if structure { self.sidebar.reload() }
            if self.editor.plan?.id != lastPlanID { lastPlanID = self.editor.plan?.id; DispatchQueue.main.async { self.canvas.fit() } }
            self.inspector.reload()
            self.claudePanel.planChanged()
            self.toolPicker.selectedSegment = self.editor.tool.rawValue
            self.canvas.needsDisplay = true
            self.canvas.window?.invalidateCursorRects(for: self.canvas)
            self.refreshVisibility()
            if self.showing3D { self.rebuild3D() }
        }
        NotificationCenter.default.addObserver(forName: .volumFit, object: nil, queue: .main) { [weak self] _ in self?.fit() }
        refreshVisibility()
    }

    // MARK: barre du haut de la fenêtre (outils intégrés à la barre de titre)

    static let toolsID = NSToolbarItem.Identifier("outils")
    static let fitID = NSToolbarItem.Identifier("recentrer")
    static let modeID = NSToolbarItem.Identifier("mode")
    static let furnitureID = NSToolbarItem.Identifier("meubles")
    static let claudeID = NSToolbarItem.Identifier("claude")
    lazy var claudeButton: NSButton = {
        let b = ActionButton("Claude", symbol: "sparkles") { [weak self] in self?.toggleClaude() }
        b.bezelStyle = .texturedRounded
        b.setButtonType(.pushOnPushOff)
        b.toolTip = "Demander à Claude (⌘K)"
        return b
    }()

    @objc func toggleClaude() {
        showingClaude.toggle()
        claudeButton.state = showingClaude ? .on : .off
        claudePanel.isHidden = !showingClaude
        inspector.isHidden = showingClaude
        rightWidth.constant = showingClaude ? 330 : 250
        if showingClaude { claudePanel.planChanged() }
    }

    /// Le menu des meubles, rangé par pièce.
    static func furnitureMenu(target: AnyObject?, action: Selector) -> NSMenu {
        let menu = NSMenu(title: "Meubles")
        for cat in Catalog.categories {
            let sub = NSMenu(title: cat)
            for mdl in Catalog.models where mdl.category == cat {
                let it = NSMenuItem(title: "\(mdl.name)  —  \(Int(mdl.width)) × \(Int(mdl.depth)) cm", action: action, keyEquivalent: "")
                it.representedObject = mdl.id
                it.target = target
                sub.addItem(it)
            }
            let head = NSMenuItem(title: cat, action: nil, keyEquivalent: "")
            head.submenu = sub
            menu.addItem(head)
        }
        return menu
    }

    @objc func addFurniture(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let mdl = Catalog.model(id) else { return }
        if showing3D { set3D(false) }
        editor.addFurniture(mdl)
        root.window?.makeFirstResponder(canvas)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, MainController.toolsID, MainController.furnitureID, .flexibleSpace, MainController.fitID, MainController.modeID, MainController.claudeID]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        switch id {
        case MainController.toolsID: item.view = toolPicker; item.label = "Outils"
        case MainController.furnitureID:
            let mi = NSMenuToolbarItem(itemIdentifier: id)
            mi.menu = MainController.furnitureMenu(target: self, action: #selector(addFurniture(_:)))
            mi.title = "Meubles"
            mi.label = "Meubles"
            mi.image = NSImage(systemSymbolName: "sofa", accessibilityDescription: "Meubles")
            mi.showsIndicator = true
            furnitureItem = mi
            return mi
        case MainController.claudeID: item.view = claudeButton; item.label = "Claude"
        case MainController.fitID: item.view = fitButton; item.label = "Recentrer"
        case MainController.modeID: item.view = modePicker; item.label = "Vue"
        default: return nil
        }
        return item
    }

    /// Cache les commandes de la barre du haut pendant l'intro (tout reste noir).
    func setChromeVisible(_ visible: Bool) {
        for v in [toolPicker, fitButton, modePicker, claudeButton] as [NSView] { v.isHidden = !visible }
        furnitureItem?.isEnabled = visible
        root.window?.backgroundColor = visible ? Palette.panel : .black
    }

    func refreshVisibility() {
        let hasPlan = editor.plan != nil
        welcome.isHidden = hasPlan
        canvas.isHidden = !hasPlan || showing3D
        scnView.isHidden = !hasPlan || !showing3D
        toolPicker.isEnabled = hasPlan && !showing3D
        furnitureItem?.isEnabled = hasPlan
        modePicker.isEnabled = hasPlan
    }

    func rebuild3D() {
        guard let plan = editor.plan else { return }
        // on garde le point de vue si on reconstruit la même scène
        let pov = scnView.pointOfView?.transform
        let samePlan = scnView.scene != nil && scenePlanID == plan.id
        let scene = Scene3D.build(plan)
        scenePlanID = plan.id
        scnView.scene = scene
        if samePlan, let t = pov, let cam = scene.rootNode.childNode(withName: "camera", recursively: false) {
            cam.transform = t
        }
        scnView.pointOfView = scene.rootNode.childNode(withName: "camera", recursively: false)
    }

    @objc func toolChanged() {
        if let t = Tool(rawValue: toolPicker.selectedSegment) { editor.tool = t }
        canvas.window?.makeFirstResponder(canvas)
    }

    @objc func modeChanged() { set3D(modePicker.selectedSegment == 1) }

    func set3D(_ on: Bool) {
        showing3D = on
        modePicker.selectedSegment = on ? 1 : 0
        if on { scnView.scene = nil; rebuild3D() }
        refreshVisibility()
        root.window?.makeFirstResponder(on ? scnView : canvas)
    }

    func fit() {
        if showing3D { scnView.scene = nil; rebuild3D() } else { canvas.fit() }
    }
}

// MARK: - Application

final class AppDelegate: NSObject, NSApplicationDelegate {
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
        window.appearance = NSAppearance(named: .darkAqua)
        window.minSize = NSSize(width: 1180, height: 640)
        // barre d'outils vide : permet de déplacer la fenêtre en la tirant par le haut
        let toolbar = NSToolbar(identifier: "VolumToolbar")
        toolbar.delegate = main
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.isMovableByWindowBackground = true
        window.contentView = main.root
        window.center()
        window.setFrameAutosaveName("VolumMainWindow")
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(main.canvas)

        main.setChromeVisible(false)
        MarcIntro.play(in: main.root, appName: "\(appName)  ·  v\(currentVersion)") { [weak self] in
            self?.main.setChromeVisible(true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + MarcIntro.duration + 1) { MarcUpdater.check(userInitiated: false) }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { Editor.shared.saveNow() }

    @objc func checkForUpdatesManually() { MarcUpdater.check(userInitiated: true) }
    @objc func undo(_ sender: Any?) { Editor.shared.undo() }
    @objc func redo(_ sender: Any?) { Editor.shared.redo() }
    @objc func show2D() { main.set3D(false) }
    @objc func show3D() { main.set3D(true) }
    @objc func recentrer() { main.fit() }
    @objc func toggleClaudeMenu() { main.toggleClaude() }
    @objc func zoomIn() { main.canvas.zoom(by: 1.25) }
    @objc func zoomOut() { main.canvas.zoom(by: 0.8) }
    @objc func deleteSelection() { Editor.shared.deleteSelection() }
    @objc func duplicateFurniture() { Editor.shared.duplicateSelection() }
    @objc func rotateFurniture() { Editor.shared.rotateSelection() }
    @objc func newPlan(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let t = PlanType(rawValue: raw) else { return }
        Editor.shared.addPlan(type: t)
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
        appMenu.addItem(withTitle: "À propos de \(appName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(withTitle: "Rechercher des mises à jour…", action: #selector(AppDelegate.checkForUpdatesManually), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Masquer \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quitter \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let fileItem = NSMenuItem(); mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "Fichier")
        for (k, t) in PlanType.allCases.enumerated() {
            let it = NSMenuItem(title: "Nouveau plan : \(t.label)", action: #selector(newPlan(_:)), keyEquivalent: k == 0 ? "n" : "")
            it.representedObject = t.rawValue
            fileMenu.addItem(it)
        }
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Ouvrir un projet…", action: #selector(importProject), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Exporter le projet…", action: #selector(exportProject), keyEquivalent: "s")
        fileMenu.addItem(withTitle: "Exporter une image…", action: #selector(exportImage), keyEquivalent: "e")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Fermer", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu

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
        viewMenu.addItem(withTitle: "Demander à Claude", action: #selector(toggleClaudeMenu), keyEquivalent: "k")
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

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
