// Welcome — le premier lancement après l'installation, juste après l'intro :
// un petit générique qui présente Volum, puis le dossier des fichiers, la bibliothèque d'objets et le choix de l'IA.
// Chaque étape peut être passée. On peut la revoir : menu Volum → « Revoir la présentation ».
import Cocoa

final class WelcomeFlow: NSObject {
    static let seenKey = "VolumBienvenueVue"
    static var seen: Bool { UserDefaults.standard.bool(forKey: seenKey) }
    private static var current: WelcomeFlow?

    private let panel: NSPanel
    private weak var parent: NSWindow?
    private let content = NSView()
    private let dots = NSStackView()
    private let back = NSButton(title: "Retour", target: nil, action: nil)
    private let next = NSButton(title: "Suivant", target: nil, action: nil)
    private let skip = NSButton(title: "Passer", target: nil, action: nil)
    private(set) var page = 0
    private var chosen = AIChoice.current
    private var pathLabel: NSTextField?
    private var libraryNote: NSTextField?
    private var timer: Timer?

    struct Slide { let symbol: String; let title: String; let text: String }
    static let slides: [Slide] = [
        Slide(symbol: "square.dashed", title: "Bienvenue dans Volum",
              text: "Dessine le plan de ta chambre, d'une pièce, de toute la maison ou de l'extérieur, avec les vraies cotes. Volum s'occupe des surfaces et des hauteurs."),
        Slide(symbol: "cube.transparent", title: "Ton plan en 3D",
              text: "Passe en 3D d'un clic. Lâche le petit personnage dans la pièce pour la visiter à hauteur d'yeux, à l'heure que tu veux. Clic droit pour ajouter une prise, une fenêtre ou un meuble."),
        Slide(symbol: "iphone.gen3.radiowaves.left.and.right", title: "Scanne avec ton iPhone",
              text: "Importe le scan de 3d Scanner App (zip « All Data ») : murs, portes, fenêtres, meubles et vraies couleurs arrivent tout seuls. Ou pars de photos de la pièce. Demande à Claude « Comment je fais un plan avec mon iPhone ? » : il te donne l'appli et les étapes."),
        Slide(symbol: "bolt.badge.checkmark", title: "Prises, lampes, norme",
              text: "Place prises, interrupteurs, lampes et spots. Volum vérifie la norme électrique NF C 15-100, garde des versions avant / après, et exporte un PDF propre."),
        Slide(symbol: "sparkles", title: "Une IA pour t'aider",
              text: "Demande à Claude, ChatGPT ou Gemini d'aménager la pièce : elle voit ton plan et le modifie pour toi. On la choisit dans deux étapes."),
    ]
    static var pageCount: Int { slides.count + 4 }   // générique + dossier + bibliothèque + IA + fin

    init(parent: NSWindow?) {
        self.parent = parent
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 470), styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        let root = NSView()
        root.wantsLayer = true
        root.layer?.backgroundColor = root.cg(Palette.sheet)
        dots.spacing = 6
        for b in [back, next, skip] { b.target = self; b.bezelStyle = .rounded }
        back.action = #selector(goBack); next.action = #selector(goNext); skip.action = #selector(skipIntro)
        next.keyEquivalent = "\r"
        let bar = NSStackView(views: [skip, NSView(), dots, NSView(), back, next])
        for v in [content, bar] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(v) }
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: 30),
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 44),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -44),
            content.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -16),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            bar.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),
        ])
        panel.contentView = root
        show(0)
    }

    /// Au premier lancement (une seule fois), ou à la demande.
    static func start(in window: NSWindow?, force: Bool = false) {
        guard force || !seen, current == nil else { return }
        let f = WelcomeFlow(parent: window)
        current = f
        if let w = window { w.beginSheet(f.panel) } else { f.panel.center(); f.panel.makeKeyAndOrderFront(nil) }
    }

    // MARK: pages

    private func label(_ s: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = Palette.text) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.alignment = .center
        l.preferredMaxLayoutWidth = 550
        return l
    }

    private func button(_ title: String, symbol: String? = nil, _ h: @escaping () -> Void) -> NSButton {
        let b = ActionButton(title, symbol: symbol, h)
        b.controlSize = .large
        return b
    }

    func show(_ p: Int) {
        page = max(0, min(p, Self.pageCount - 1))
        timer?.invalidate()
        content.subviews.forEach { $0.removeFromSuperview() }
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 14
        let s = Self.slides.count
        if page < s {
            let sl = Self.slides[page]
            let icon = NSImageView(image: NSImage(systemSymbolName: sl.symbol, accessibilityDescription: nil) ?? NSImage())
            icon.symbolConfiguration = .init(pointSize: 64, weight: .light)
            icon.contentTintColor = Palette.accent
            stack.addArrangedSubview(icon)
            stack.setCustomSpacing(22, after: icon)
            stack.addArrangedSubview(label(sl.title, size: 26, weight: .bold, color: Palette.ink))
            stack.addArrangedSubview(label(sl.text, size: 15))
            // le générique avance tout seul ; un clic sur Suivant va plus vite
            timer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
                guard let self = self, self.page < Self.slides.count - 1 else { return }
                self.fade { self.show(self.page + 1) }
            }
        } else if page == s {
            stack.addArrangedSubview(icon("folder"))
            stack.addArrangedSubview(label("Où ranger tes projets ?", size: 24, weight: .bold, color: Palette.ink))
            stack.addArrangedSubview(label("Chaque projet est un dossier avec ses plans et ses photos. Choisis un dossier que tu sauvegardes (iCloud Drive, par exemple) pour ne rien perdre.", size: 14))
            let path = label(Store.projectsRoot.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), size: 13, weight: .medium, color: Palette.accent)
            pathLabel = path
            stack.addArrangedSubview(path)
            stack.addArrangedSubview(button("Choisir un autre dossier…", symbol: "folder.badge.plus") { [weak self] in self?.chooseFolder() })
        } else if page == s + 1 {
            stack.addArrangedSubview(icon("books.vertical"))
            stack.addArrangedSubview(label("Tes objets et ta bibliothèque", size: 24, weight: .bold, color: Palette.ink))
            stack.addArrangedSubview(label("Volum a déjà un catalogue de meubles. Tu peux y ajouter tes propres objets (fichiers .volumobjet, par exemple envoyés par un ami ou un client), un par un ou tout un dossier d'un coup. Tu pourras aussi le faire plus tard, menu Meubles.", size: 14))
            let row = NSStackView(views: [
                button("Importer des objets…", symbol: "square.and.arrow.down") { [weak self] in Library.importObjects(); self?.updateLibraryNote() },
                button("Importer un dossier…", symbol: "folder") { [weak self] in _ = Library.importFolder(); self?.updateLibraryNote() },
            ])
            row.spacing = 12
            stack.addArrangedSubview(row)
            let note = label("", size: 12, color: Palette.dim)
            libraryNote = note
            stack.addArrangedSubview(note)
            updateLibraryNote()
        } else if page == s + 2 {
            stack.spacing = 10
            stack.addArrangedSubview(label("Choisis ton IA", size: 24, weight: .bold, color: Palette.ink))
            stack.addArrangedSubview(label("Elle voit ton plan (pièces, cotes, portes, prises, meubles) et tes photos. Elle conseille l'aménagement, propose des meubles aux bonnes dimensions, vérifie les passages, relève les vraies couleurs… et modifie le plan pour toi (ça s'annule en un clic). Tu l'utilises avec ton propre compte, sans clé API.", size: 13))
            let options: [(AIChoice, String)] = [
                (.claude, "Claude (Anthropic) : le plus intégré. Avec l'app Claude pour Mac, il voit et modifie le plan en direct."),
                (.chatgpt, "ChatGPT (OpenAI) : Volum ouvre chatgpt.com avec ta question et le plan."),
                (.gemini, "Gemini (Google) : Volum ouvre Gemini, tu colles la question (déjà copiée)."),
            ]
            for (ai, text) in options {
                let r = NSButton(radioButtonWithTitle: text, target: self, action: #selector(pickAI(_:)))
                r.identifier = NSUserInterfaceItemIdentifier(ai.rawValue)
                r.state = ai == chosen ? .on : .off
                r.font = .systemFont(ofSize: 13)
                stack.addArrangedSubview(r)
            }
            let row = NSStackView(views: [
                button("Brancher à l'app Claude…", symbol: "link") { VolumMCP.connectFromMenu() },
                button("Clé API Claude (option payante)…", symbol: "key") {
                    if let d = NSApp.delegate as? AppDelegate { d.main.claudePanel.askKey() }
                },
            ])
            row.spacing = 10
            stack.setCustomSpacing(16, after: stack.arrangedSubviews.last!)
            stack.addArrangedSubview(row)
            stack.addArrangedSubview(label("Clé API de ChatGPT ou Gemini : pas encore. Leurs sites, avec ton compte, font la même chose.", size: 11, color: Palette.dim))
        } else {
            stack.addArrangedSubview(icon("checkmark.circle"))
            stack.addArrangedSubview(label("C'est parti !", size: 26, weight: .bold, color: Palette.ink))
            stack.addArrangedSubview(label("Crée ton premier plan depuis l'accueil : une pièce, toute la maison, un scan iPhone ou des photos. Pour revoir cette présentation : menu Volum → « Revoir la présentation ». Demander à \(chosen.name) : ⌘K.", size: 14))
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        ])
        for v in stack.arrangedSubviews where v is NSTextField { v.widthAnchor.constraint(lessThanOrEqualTo: content.widthAnchor).isActive = true }
        dots.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for k in 0..<Self.pageCount {
            let d = NSView()
            d.wantsLayer = true
            d.layer?.cornerRadius = 3.5
            d.layer?.backgroundColor = (k == page ? Palette.accent : Palette.dim.withAlphaComponent(0.3)).cgColor
            d.translatesAutoresizingMaskIntoConstraints = false
            d.widthAnchor.constraint(equalToConstant: k == page ? 18 : 7).isActive = true
            d.heightAnchor.constraint(equalToConstant: 7).isActive = true
            dots.addArrangedSubview(d)
        }
        back.isHidden = page == 0
        next.title = page == Self.pageCount - 1 ? "Commencer" : "Suivant"
        skip.isHidden = page >= s
        skip.title = "Passer le générique"
    }

    private func icon(_ name: String) -> NSImageView {
        let v = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage())
        v.symbolConfiguration = .init(pointSize: 44, weight: .light)
        v.contentTintColor = Palette.accent
        return v
    }

    private func fade(_ change: @escaping () -> Void) {
        // v1.36 : « Réduire les animations » du Mac → on change de page sans fondu
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { change(); return }
        NSAnimationContext.runAnimationGroup({ c in c.duration = 0.2; content.animator().alphaValue = 0 }, completionHandler: {
            change()
            NSAnimationContext.runAnimationGroup { c in c.duration = 0.25; self.content.animator().alphaValue = 1 }
        })
    }

    private func updateLibraryNote() {
        let n = Library.objects.count
        libraryNote?.stringValue = n == 0 ? "Aucun objet perso pour l'instant." : "\(n) objet\(n > 1 ? "s" : "") dans « Mes objets »."
    }

    private func chooseFolder() {
        let p = NSOpenPanel()
        p.canChooseFiles = false; p.canChooseDirectories = true; p.canCreateDirectories = true
        p.prompt = "Choisir"
        p.message = "Choisis le dossier où Volum range tes projets"
        p.directoryURL = Store.projectsRoot.deletingLastPathComponent()
        guard p.runModal() == .OK, let u = p.url else { return }
        let dest = u.lastPathComponent == "Volum" ? u : u.appendingPathComponent("Volum", isDirectory: true)
        apply(folder: dest)
    }

    /// Change le dossier des projets et rouvre le projet depuis ce dossier.
    func apply(folder dest: URL) {
        Editor.shared.saveNow()
        let n = Store.moveProjectsRoot(to: dest)
        Editor.shared.openProject(Store.currentDir)
        pathLabel?.stringValue = Store.projectsRoot.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            + (n > 0 ? "\n(\(n) projet\(n > 1 ? "s copiés" : " copié") ici)" : "")
        (NSApp.delegate as? AppDelegate)?.main.home.reload()
    }

    @objc private func pickAI(_ sender: NSButton) {
        if let id = sender.identifier?.rawValue, let ai = AIChoice(rawValue: id) { chosen = ai; AIChoice.current = ai }
        (NSApp.delegate as? AppDelegate)?.main.claudePanel.aiChanged()
    }

    @objc func goNext() {
        if page >= Self.pageCount - 1 { finish(); return }
        fade { self.show(self.page + 1) }
    }
    @objc func goBack() { fade { self.show(self.page - 1) } }

    /// « Passer le générique » : directement aux réglages (chacun se passe avec « Suivant »).
    @objc func skipIntro() { timer?.invalidate(); fade { self.show(Self.slides.count) } }

    @objc func finish() {
        timer?.invalidate()
        AIChoice.current = chosen
        UserDefaults.standard.set(true, forKey: Self.seenKey)
        if let w = parent, panel.sheetParent != nil { w.endSheet(panel) } else { panel.orderOut(nil) }
        Self.current = nil
        (NSApp.delegate as? AppDelegate)?.main.claudePanel.aiChanged()
    }

    // MARK: test anti-plantage

    static func selfTest(in window: NSWindow?) -> Bool {
        let f = WelcomeFlow(parent: nil)
        for p in 0..<pageCount { f.show(p) }
        f.show(pageCount - 1)
        let ok = f.page == pageCount - 1 && f.next.title == "Commencer"
        f.timer?.invalidate()
        f.panel.orderOut(nil)
        return ok
    }
}
