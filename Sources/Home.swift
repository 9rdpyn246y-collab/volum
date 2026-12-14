// Home — l'écran d'accueil de Volum : en haut, les grands carrés pour commencer un plan ;
// en dessous, les projets récents en grands carrés avec un mini aperçu du plan.
import Cocoa

/// Un projet du dossier Documents/Volum, lu pour l'accueil.
struct RecentProject {
    let dir: URL
    let project: Project
    let modified: Date

    var name: String { dir.lastPathComponent }

    /// Projets déjà lus, gardés tant que leur fichier ne change pas (v1.48 : l'accueil ne relit que ce qui a changé).
    private static var cache: [String: RecentProject] = [:]
    private static let lock = NSLock()

    /// Les projets, du plus récemment modifié au plus ancien.
    /// v1.48 : on trie d'abord par date (lecture rapide), puis on ne lit que les `limit` premiers, en parallèle.
    /// Peut être appelé hors du fil principal.
    static func list(limit: Int = 12) -> [RecentProject] {
        let dated = Store.listProjects().map { dir -> (URL, Date) in
            let file = dir.appendingPathComponent("projet.json")
            return (dir, (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }
        let top = Array(dated.sorted { $0.1 > $1.1 }.prefix(limit))
        var out = [RecentProject?](repeating: nil, count: top.count)
        let outLock = NSLock()
        DispatchQueue.concurrentPerform(iterations: top.count) { i in
            let (dir, date) = top[i]
            let key = dir.standardizedFileURL.path
            lock.lock(); let hit = cache[key]; lock.unlock()
            let r: RecentProject
            if let h = hit, h.modified == date {
                r = h
            } else {
                let file = dir.appendingPathComponent("projet.json")
                let p = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Project.self, from: $0) } ?? Project()
                r = RecentProject(dir: dir, project: p, modified: date)
                lock.lock(); cache[key] = r; lock.unlock()
            }
            outLock.lock(); out[i] = r; outLock.unlock()
        }
        return out.compactMap { $0 }
    }
}

/// Mini aperçu d'un plan : murs couleur encre et meubles, cadrés dans le carré.
final class PlanThumbnail: NSView {
    var plan: Plan? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        // quadrillage léger, comme la feuille de plan
        g.setStrokeColor(Palette.accent.withAlphaComponent(0.07).cgColor); g.setLineWidth(1)
        var x: CGFloat = 0; while x < bounds.width { g.move(to: CGPoint(x: x, y: 0)); g.addLine(to: CGPoint(x: x, y: bounds.height)); x += 16 }
        var y: CGFloat = 0; while y < bounds.height { g.move(to: CGPoint(x: 0, y: y)); g.addLine(to: CGPoint(x: bounds.width, y: y)); y += 16 }
        g.strokePath()

        guard let plan = plan, !plan.walls.isEmpty || !plan.furniture.isEmpty else {
            let cfg = NSImage.SymbolConfiguration(pointSize: 34, weight: .ultraLight)
            if let img = NSImage(systemSymbolName: "square.dashed", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
                let tinted = img.copy() as! NSImage
                tinted.lockFocus(); Palette.dim.withAlphaComponent(0.6).set(); NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop); tinted.unlockFocus()
                tinted.draw(in: NSRect(x: bounds.midX - tinted.size.width / 2, y: bounds.midY - tinted.size.height / 2, width: tinted.size.width, height: tinted.size.height))
            }
            return
        }

        // cadrage : tous les murs et meubles du plan
        var pts = plan.walls.flatMap { [$0.a, $0.b] }
        for f in plan.furniture {
            let r = max(f.width, f.depth) / 2
            pts += [Pt(x: f.pos.x - r, y: f.pos.y - r), Pt(x: f.pos.x + r, y: f.pos.y + r)]
        }
        let minX = pts.map(\.x).min()!, maxX = pts.map(\.x).max()!
        let minY = pts.map(\.y).min()!, maxY = pts.map(\.y).max()!
        let pad: CGFloat = 22
        let sc = min((bounds.width - 2 * pad) / CGFloat(max(maxX - minX, 50)), (bounds.height - 2 * pad) / CGFloat(max(maxY - minY, 50)))
        let ox = bounds.midX - CGFloat(minX + maxX) / 2 * sc, oy = bounds.midY - CGFloat(minY + maxY) / 2 * sc
        func P(_ p: Pt) -> CGPoint { CGPoint(x: ox + CGFloat(p.x) * sc, y: oy + CGFloat(p.y) * sc) }

        // meubles
        for f in plan.furniture {
            g.saveGState()
            g.translateBy(x: P(f.pos).x, y: P(f.pos).y)
            g.rotate(by: CGFloat(f.rotation) * .pi / 180)
            let r = CGRect(x: -CGFloat(f.width) * sc / 2, y: -CGFloat(f.depth) * sc / 2, width: CGFloat(f.width) * sc, height: CGFloat(f.depth) * sc)
            g.setFillColor(Palette.accent.withAlphaComponent(0.14).cgColor)
            g.setStrokeColor(Palette.accent.withAlphaComponent(0.7).cgColor)
            g.setLineWidth(1)
            g.addPath(CGPath(roundedRect: r, cornerWidth: min(3, r.width / 2), cornerHeight: min(3, r.height / 2), transform: nil))
            g.drawPath(using: .fillStroke)
            g.restoreGState()
        }
        // murs
        g.setStrokeColor(Palette.ink.cgColor); g.setLineCap(.square)
        for w in plan.walls {
            g.setLineWidth(max(1.5, CGFloat(w.thickness) * sc))
            g.move(to: P(w.a)); g.addLine(to: P(w.b)); g.strokePath()
        }
    }
}

/// Un projet récent : grand carré avec l'aperçu, le nom et la date dessous.
final class ProjectTile: NSView {
    private let action: () -> Void
    private let box = NSView()
    private var hovering = false { didSet { updateLook() } }
    static let size: CGFloat = 200

    init(_ r: RecentProject, isOpen: Bool, action: @escaping () -> Void) {
        self.action = action
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: ProjectTile.size).isActive = true

        box.wantsLayer = true
        box.layer?.cornerRadius = 14
        box.layer?.borderWidth = 1
        box.layer?.masksToBounds = true
        box.translatesAutoresizingMaskIntoConstraints = false
        let thumb = PlanThumbnail()
        thumb.plan = r.project.plans.first { !$0.walls.isEmpty } ?? r.project.plans.first
        thumb.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(thumb)

        let name = NSTextField(labelWithString: r.name)
        name.font = .systemFont(ofSize: 14, weight: .semibold); name.textColor = Palette.ink
        name.lineBreakMode = .byTruncatingTail
        let n = r.project.plans.count
        let fmt = RelativeDateTimeFormatter(); fmt.locale = Locale(identifier: "fr_FR"); fmt.unitsStyle = .full
        let when = r.modified == .distantPast ? "" : " · " + fmt.localizedString(for: r.modified, relativeTo: Date())
        let info = NSTextField(labelWithString: (n == 0 ? "aucun plan" : n == 1 ? "1 plan" : "\(n) plans") + when)
        info.font = .systemFont(ofSize: 12); info.textColor = Palette.dim
        info.lineBreakMode = .byTruncatingTail
        for v in [box, name, info] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }

        var cons = [
            box.topAnchor.constraint(equalTo: topAnchor), box.leadingAnchor.constraint(equalTo: leadingAnchor),
            box.trailingAnchor.constraint(equalTo: trailingAnchor), box.heightAnchor.constraint(equalToConstant: ProjectTile.size),
            thumb.topAnchor.constraint(equalTo: box.topAnchor), thumb.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            thumb.leadingAnchor.constraint(equalTo: box.leadingAnchor), thumb.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            name.topAnchor.constraint(equalTo: box.bottomAnchor, constant: 8), name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            name.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            info.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 1), info.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            info.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor), info.bottomAnchor.constraint(equalTo: bottomAnchor),
        ]
        if isOpen {
            let tag = NSTextField(labelWithString: "Ouvert")
            tag.font = .systemFont(ofSize: 11, weight: .semibold); tag.textColor = .white
            tag.wantsLayer = true; tag.drawsBackground = true; tag.backgroundColor = Palette.accent
            tag.layer?.cornerRadius = 4; tag.layer?.masksToBounds = true
            tag.translatesAutoresizingMaskIntoConstraints = false
            box.addSubview(tag)
            cons += [tag.topAnchor.constraint(equalTo: box.topAnchor, constant: 10), tag.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -10)]
        }
        NSLayoutConstraint.activate(cons)
        toolTip = r.dir.path
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil))
        updateLook()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateLook() }
    private func updateLook() {
        box.layer?.backgroundColor = cg(hovering ? Palette.accent.withAlphaComponent(0.06) : Palette.sheet)
        box.layer?.borderColor = cg(Palette.accent.withAlphaComponent(hovering ? 1 : 0.25))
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

private final class FlippedView: NSView { override var isFlipped: Bool { true } }

/// L'écran d'accueil (après l'intro, ou menu Fichier → Accueil).
final class HomeView: NSView {
    var onNewPlan: ((PlanType) -> Void)?
    var onPhotoPlan: (() -> Void)?
    var onOpenProject: ((URL) -> Void)?

    private let scroll = NSScrollView()
    private let doc = FlippedView()
    private let stack = NSStackView()
    private let recentTitle = NSTextField(labelWithString: "Projets récents")
    private let recentGrid = NSStackView()
    // v1.53 : compte et projets du cloud
    private let accountButton = NSButton(title: "Se connecter", target: nil, action: nil)
    private let cloudTitle = NSTextField(labelWithString: "Dans le cloud")
    private let cloudNote = NSTextField(labelWithString: "Tes projets du cloud qui ne sont pas sur ce Mac, et ceux que ton équipe partage avec toi. Clique pour les ouvrir ici.")
    private let cloudGrid = NSStackView()
    static let columns = 4
    static let gap: CGFloat = 16

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = cg(Palette.sheet)

        let title = NSTextField(labelWithString: "Qu'est-ce que tu veux dessiner ?")
        title.font = .systemFont(ofSize: 26, weight: .bold)
        title.textColor = Palette.ink
        let sub = NSTextField(labelWithString: "Choisis un type de plan pour commencer un nouveau projet, ou reprends un projet récent.")
        sub.textColor = Palette.dim

        let cards = NSStackView()
        cards.spacing = HomeView.gap
        let choices: [(PlanType, String, String, String)] = [
            (.piece, "bed.double", "Une pièce", "ta chambre, un bureau…"),
            (.maison, "house", "Maison complète", "toutes les pièces"),
            (.exterieur, "tree", "Extérieur", "jardin, terrasse, clôtures"),
        ]
        for (type, symbol, t, st) in choices {
            cards.addArrangedSubview(ChoiceCard(symbol: symbol, title: t, subtitle: st) { [weak self] in self?.onNewPlan?(type) })
        }
        cards.addArrangedSubview(ChoiceCard(symbol: "camera.viewfinder", title: "Depuis des photos", subtitle: "Claude dessine le plan") { [weak self] in
            self?.onPhotoPlan?()
        })

        recentTitle.font = .systemFont(ofSize: 17, weight: .bold)
        recentTitle.textColor = Palette.ink
        recentGrid.orientation = .vertical
        recentGrid.alignment = .leading
        recentGrid.spacing = 22

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        accountButton.bezelStyle = .rounded
        accountButton.image = NSImage(systemSymbolName: "person.crop.circle", accessibilityDescription: nil)
        accountButton.imagePosition = .imageLeading
        accountButton.target = self
        accountButton.action = #selector(openAccount)
        let spacer = NSView(); spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let titleRow = NSStackView(views: [title, spacer, accountButton])
        titleRow.alignment = .centerY
        titleRow.translatesAutoresizingMaskIntoConstraints = false
        titleRow.widthAnchor.constraint(equalToConstant: CGFloat(HomeView.columns) * ProjectTile.size + CGFloat(HomeView.columns - 1) * HomeView.gap).isActive = true
        cloudTitle.font = .systemFont(ofSize: 17, weight: .bold)
        cloudTitle.textColor = Palette.ink
        cloudNote.textColor = Palette.dim
        cloudGrid.orientation = .vertical
        cloudGrid.alignment = .leading
        cloudGrid.spacing = HomeView.gap

        for v in [titleRow, sub, cards, recentTitle, recentGrid, cloudTitle, cloudNote, cloudGrid] as [NSView] { stack.addArrangedSubview(v) }
        stack.setCustomSpacing(30, after: sub)
        stack.setCustomSpacing(44, after: cards)
        stack.setCustomSpacing(16, after: recentTitle)
        stack.setCustomSpacing(44, after: recentGrid)
        stack.setCustomSpacing(4, after: cloudTitle)
        stack.setCustomSpacing(16, after: cloudNote)
        NotificationCenter.default.addObserver(forName: Cloud.changed, object: nil, queue: .main) { [weak self] _ in self?.showCloud() }
        stack.translatesAutoresizingMaskIntoConstraints = false

        doc.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        scroll.documentView = doc
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        let clip = scroll.contentView
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            doc.topAnchor.constraint(equalTo: clip.topAnchor), doc.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            doc.widthAnchor.constraint(equalTo: clip.widthAnchor),
            doc.heightAnchor.constraint(greaterThanOrEqualTo: clip.heightAnchor),
            stack.centerXAnchor.constraint(equalTo: doc.centerXAnchor),
            stack.topAnchor.constraint(greaterThanOrEqualTo: doc.topAnchor, constant: 56),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: doc.bottomAnchor, constant: -48),
        ])
        // centré verticalement quand il y a de la place, sinon collé en haut
        let mid = stack.centerYAnchor.constraint(equalTo: doc.centerYAnchor)
        mid.priority = .defaultLow
        mid.isActive = true
        reload()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); layer?.backgroundColor = cg(Palette.sheet) }

    /// Relit les projets du disque et refait la grille des projets récents.
    /// v1.48 : les projets sont lus en arrière-plan, la grille est faite quand ils sont prêts.
    private var loadGeneration = 0
    func reload() {
        loadGeneration += 1
        let gen = loadGeneration
        showCloud()
        if Cloud.connected { Cloud.listProjects { _ in }; Cloud.flush() }
        if ProcessInfo.processInfo.environment["VOLUM_SMOKE"] != nil { show(RecentProject.list()); return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let recents = RecentProject.list()
            DispatchQueue.main.async { guard let self = self, gen == self.loadGeneration else { return }; self.show(recents) }
        }
    }

    @objc private func openAccount() { AccountWindow.show() }

    /// v1.53 : bouton du compte et projets du cloud qui ne sont pas sur cet ordi.
    private var cloudShown: [String] = []
    private func showCloud() {
        accountButton.isHidden = !Cloud.available
        accountButton.title = Cloud.account.map { Cloud.connected ? $0.nom : "Se connecter" } ?? "Se connecter"
        let only = Cloud.connected ? Cloud.cloudOnly : []
        let shared = Cloud.connected ? Cloud.sharedList : []   // v1.55 : partagés avec moi
        cloudTitle.isHidden = only.isEmpty && shared.isEmpty
        cloudNote.isHidden = only.isEmpty && shared.isEmpty
        cloudGrid.isHidden = only.isEmpty && shared.isEmpty
        let names = only.map(\.nom) + shared.map { "@" + $0.proprio + "/" + $0.nom + "/" + $0.droit }
        guard names != cloudShown else { return }
        cloudShown = names
        cloudGrid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        var row: NSStackView?
        for (i, c) in only.enumerated() {
            if i % HomeView.columns == 0 {
                let s = NSStackView(); s.spacing = HomeView.gap; s.alignment = .top
                cloudGrid.addArrangedSubview(s); row = s
            }
            let size = c.taille.map { $0 > 1_000_000 ? String(format: "%.1f Mo", Double($0) / 1e6).replacingOccurrences(of: ".", with: ",") : "\(max(1, $0 / 1000)) ko" } ?? ""
            let card = ChoiceCard(symbol: "icloud.and.arrow.down", title: c.nom, subtitle: "Dans le cloud" + (size.isEmpty ? "" : " · " + size)) { Cloud.openFromCloud(c.nom) }
            let menu = NSMenu()
            let del = menu.addItem(withTitle: "Supprimer du cloud…", action: #selector(deleteCloud(_:)), keyEquivalent: "")
            del.target = self; del.representedObject = c.nom
            card.menu = menu
            card.toolTip = "Clic : ouvrir sur ce Mac. Clic droit : supprimer du cloud."
            row?.addArrangedSubview(card)
        }
        for (j, c) in shared.enumerated() {
            let i = only.count + j
            if i % HomeView.columns == 0 {
                let s = NSStackView(); s.spacing = HomeView.gap; s.alignment = .top
                cloudGrid.addArrangedSubview(s); row = s
            }
            let card = ChoiceCard(symbol: "person.2", title: c.nom, subtitle: "Partagé par " + (c.nomProprio ?? c.proprio) + (c.droit == "modifier" ? " · tu peux modifier" : " · lecture seule")) { Cloud.openFromCloud(c.nom, owner: c.proprio) }
            card.toolTip = "Projet partagé avec toi. Clic : ouvrir sur ce Mac."
            row?.addArrangedSubview(card)
        }
    }
    @objc private func deleteCloud(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        let a = NSAlert()
        a.messageText = "Supprimer « \(name) » du cloud ?"
        a.informativeText = "Le projet sera retiré de ton cloud Volum (une copie reste dans l'historique : Marc peut la retrouver)."
        a.addButton(withTitle: "Supprimer"); a.addButton(withTitle: "Annuler")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        Cloud.deleteProject(name) { e in if let e = e { MarcUpdater.showAlert("Suppression impossible", e.message) } }
    }

    private func show(_ recents: [RecentProject]) {
        recentGrid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        recentTitle.isHidden = recents.isEmpty
        recentGrid.isHidden = recents.isEmpty
        let open = Store.currentDir.standardizedFileURL
        var row: NSStackView?
        for (i, r) in recents.enumerated() {
            if i % HomeView.columns == 0 {
                let s = NSStackView(); s.spacing = HomeView.gap; s.alignment = .top
                recentGrid.addArrangedSubview(s); row = s
            }
            let isOpen = r.dir.standardizedFileURL == open   // un projet vide ouvert est marqué « Ouvert » aussi
            row?.addArrangedSubview(ProjectTile(r, isOpen: isOpen) { [weak self] in self?.onOpenProject?(r.dir) })
        }
        scroll.contentView.scroll(to: .zero)
    }
}
