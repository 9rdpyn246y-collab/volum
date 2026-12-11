// Editor — l'état partagé : le projet, le plan ouvert, la sélection, l'outil, et l'annulation.
import Cocoa

enum Selection: Equatable {
    case wall(UUID)
    case item(UUID)
    case furniture(UUID)
}

enum Tool: Int, CaseIterable {
    case select, room, wall, door, window, outlet, lightSwitch, lamp, measure, arc, guide
    var label: String {
        switch self {
        case .select: return "Sélection"
        case .room: return "Pièce"
        case .wall: return "Crayon"
        case .door: return "Porte"
        case .window: return "Fenêtre"
        case .outlet: return "Prise"
        case .lightSwitch: return "Interrupteur"
        case .lamp: return "Lampe"
        case .measure: return "Mètre"
        case .arc: return "Arc (mur courbe)"
        case .guide: return "Ligne de construction"
        }
    }
    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .room: return "skew"
        case .wall: return "pencil"
        case .door: return "door.left.hand.open"
        case .window: return "window.casement"
        case .outlet: return "poweroutlet.type.e"
        case .lightSwitch: return "lightswitch.on"
        case .lamp: return "lightbulb"
        case .measure: return "ruler"
        case .arc: return "point.topleft.down.curvedto.point.bottomright.up"
        case .guide: return "line.diagonal"
        }
    }
    var shortcut: String {
        switch self {
        case .select: return "V"
        case .room: return "N"
        case .wall: return "M"
        case .door: return "P"
        case .window: return "F"
        case .outlet: return "E"
        case .lightSwitch: return "I"
        case .lamp: return "L"
        case .measure: return "T"
        case .arc: return "A"
        case .guide: return "C"
        }
    }
    var itemKind: ItemKind? {
        switch self {
        case .door: return .door
        case .window: return .window
        case .outlet: return .outlet
        case .lightSwitch: return .lightSwitch
        case .lamp: return .lamp
        default: return nil
        }
    }
}

final class Editor {
    static let shared = Editor()

    private(set) var project = Store.load()
    var currentIndex: Int? {
        willSet { if journalBase != nil { flushJournal() } }
        didSet { journalBase = plan; selection = nil; notify(structure: true) }
    }
    var selection: Selection? {
        didSet { if oldValue != selection { notify() } }
    }
    /// Filtre de l'électricité sur le plan (v1.33) : "c:<circuit>", "r:<x>,<y>" (une pièce), "t:outlet|lamp|lightSwitch|special" ; "" = tout.
    var elecFilter = "" { didSet { if oldValue != elecFilter { notify() } } }
    var tool: Tool = .select {
        didSet {
            if let s = ElecSymbols.symbol(placingSymbol), tool.itemKind != s.itemKind { placingSymbol = nil }
            linking = nil
            notify()
        }
    }
    /// Symbole électrique choisi dans « Meubles → Symboles électriques » : posé avec l'outil Prise, Interrupteur ou Lampe (v1.30).
    var placingSymbol: String?
    /// Relier un interrupteur à des lampes sur le plan (v1.31) : l'interrupteur, ou nil. Chaque clic sur une lampe l'ajoute ou l'enlève.
    var linking: UUID? {
        didSet { if oldValue != linking { if let l = linking { selection = .item(l) }; notify() } }
    }

    // MARK: type de trait du crayon
    struct PenStyle { let name: String; let thickness: Double; let height: Double? }
    static let penStyles = [
        PenStyle(name: "Mur porteur", thickness: 20, height: nil),
        PenStyle(name: "Mur", thickness: 15, height: nil),
        PenStyle(name: "Cloison", thickness: 7, height: nil),
        PenStyle(name: "Muret", thickness: 15, height: 100),
        PenStyle(name: "Clôture", thickness: 5, height: 150),
    ]
    var penStyle = 1 { didSet { penThickness = Editor.penStyles[penStyle].thickness; penHeight = Editor.penStyles[penStyle].height; notify() } }
    var penThickness: Double = 15
    /// nil = hauteur des murs du plan.
    var penHeight: Double?
    var effectivePenHeight: Double { penHeight ?? plan?.wallHeight ?? 250 }

    /// Appelé à chaque changement. `structure` = la liste des plans a changé.
    var observers: [(Bool) -> Void] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    private var undoStack: [Project] = []
    private var redoStack: [Project] = []
    private var saveScheduled = false

    init() {
        if !project.plans.isEmpty { currentIndex = 0 }
        journalBase = plan
    }

    var plan: Plan? {
        guard let i = currentIndex, project.plans.indices.contains(i) else { return nil }
        return project.plans[i]
    }

    func notify(structure: Bool = false) {
        for o in observers { o(structure) }
    }

    /// À appeler une fois avant une modification (pour pouvoir l'annuler).
    func snapshot() {
        undoStack.append(project)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
    }

    /// Modifie le plan ouvert. `undoable` = enregistre un point d'annulation avant.
    func edit(undoable: Bool = true, _ change: (inout Plan) -> Void) {
        guard let i = currentIndex, project.plans.indices.contains(i) else { return }
        if undoable { snapshot() }
        // On modifie une copie puis on la remet : le code appelé pendant la modification
        // peut relire editor.plan sans provoquer de plantage (conflit d'accès Swift).
        var copy = project.plans[i]
        change(&copy)
        guard project.plans.indices.contains(i) else { return }
        project.plans[i] = copy
        changed()
    }

    func editProject(_ change: (inout Project) -> Void) {
        snapshot()
        var copy = project
        change(&copy)
        project = copy
        changed(structure: true)
    }

    // MARK: journal des modifications (qui a fait quoi)

    static let userAuthor = "Utilisateur"
    static let volumAuthor = "Volum"
    static func aiAuthor(_ name: String = AIChoice.current.name) -> String { "Assistant IA (\(name))" }
    /// État du plan au dernier passage dans le journal.
    private var journalBase: Plan?
    private var journalToken = 0

    /// Note dans le journal ce qui a changé depuis le dernier passage, au nom de `author`.
    func flushJournal(_ author: String = Editor.userAuthor) {
        journalToken += 1
        defer { journalBase = plan }
        guard let a = journalBase, let b = plan, a.id == b.id else { return }
        let lines = PlanDiff.describe(a, b).lines
        guard !lines.isEmpty else { return }
        let iso = ISO8601DateFormatter()
        var j = project.journal ?? []
        j.append(JournalEntry(date: iso.string(from: Date()), author: author, plan: b.name, changes: lines))
        if j.count > 500 { j.removeFirst(j.count - 500) }
        project.journal = j
        unsaved = true
        if Editor.autoSave { Store.save(project); unsaved = false }
    }

    /// Fait `body` au nom de `author` (Volum ou l'IA) : ce qui précède est noté pour l'utilisateur, puis le reste pour `author`.
    func acting(as author: String, _ body: () -> Void) {
        flushJournal()
        body()
        flushJournal(author)
    }

    /// Les changements de l'utilisateur sont regroupés : notés 3 s après le dernier.
    private func scheduleJournal() {
        journalToken += 1
        let token = journalToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self = self, self.journalToken == token else { return }
            self.flushJournal()
        }
    }

    // MARK: sauvegarde (auto ou manuelle)

    static let autoSaveKey = "VolumSauvegardeAuto"
    static let isSmoke = ProcessInfo.processInfo.environment["VOLUM_SMOKE"] != nil
    /// Sauvegarde auto (par défaut) : chaque changement est écrit tout de suite. Sinon : ⌘S.
    static var autoSave: Bool {
        get { UserDefaults.standard.object(forKey: autoSaveKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: autoSaveKey)
            if newValue && shared.unsaved { shared.saveNow() }
            NotificationCenter.default.post(name: .volumSaveState, object: nil)
        }
    }
    /// Des changements pas encore enregistrés sur le disque.
    private(set) var unsaved = false {
        didSet { if oldValue != unsaved { NotificationCenter.default.post(name: .volumSaveState, object: nil) } }
    }

    /// Avant de quitter le projet (autre projet, accueil, quitter) : en mode manuel, demande s'il faut enregistrer.
    /// Rend false si on annule.
    func resolveUnsaved() -> Bool {
        guard unsaved else { return true }
        if Editor.autoSave || Editor.isSmoke { saveNow(); return true }
        let a = NSAlert()
        a.messageText = "Enregistrer les modifications de « \(Store.projectName) » ?"
        a.informativeText = "La sauvegarde auto est désactivée. Si tu n'enregistres pas, tes derniers changements seront perdus."
        a.addButton(withTitle: "Enregistrer")
        a.addButton(withTitle: "Ne pas enregistrer")
        a.addButton(withTitle: "Annuler")
        switch a.runModal() {
        case .alertFirstButtonReturn: saveNow(); return true
        case .alertSecondButtonReturn: revertToSaved(); return true
        default: return false
        }
    }

    /// Oublie les changements non enregistrés (relit le projet sur le disque).
    func revertToSaved() {
        journalBase = nil
        let keepID = plan?.id
        project = Store.load()
        undoStack.removeAll(); redoStack.removeAll()
        selection = nil
        if let id = keepID, let i = project.plans.firstIndex(where: { $0.id == id }) { currentIndex = i }
        else { currentIndex = project.plans.isEmpty ? nil : 0 }
        unsaved = false
        notify(structure: true)
    }

    private func changed(structure: Bool = false) {
        notify(structure: structure)
        unsaved = true
        scheduleJournal()
        guard Editor.autoSave else { return }
        if !saveScheduled {
            saveScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self else { return }
                self.saveScheduled = false
                if Editor.autoSave { Store.save(self.project); self.unsaved = false }
            }
        }
    }

    func saveNow() { flushJournal(); Store.save(project); unsaved = false }

    /// Infos du cartouche des PDF (client, adresse, auteur, indice…), gardées dans le projet.
    func setProjectInfo(_ i: ProjectInfo) {
        guard project.info != i else { return }
        project.info = i
        unsaved = true
        if Editor.autoSave { Store.save(project); unsaved = false }
    }

    /// Change la longueur d'un mur (son bout b bouge ; les murs accrochés à ce bout suivent).
    func setWallLength(_ id: UUID, _ v: Double) {
        guard v > 1 else { return }
        edit { p in
            guard let k = p.walls.firstIndex(where: { $0.id == id }) else { return }
            p.walls[k].estimated = nil   // la vraie mesure tapée : plus « à vérifier » (v1.40)
            let old = p.walls[k].b
            let nb = p.walls[k].a + p.walls[k].dir * v
            p.walls[k].b = nb
            for j in p.walls.indices where j != k {
                if p.walls[j].a.dist(old) < 0.5 { p.walls[j].a = nb }
                if p.walls[j].b.dist(old) < 0.5 { p.walls[j].b = nb }
            }
            for i in p.items.indices where p.items[i].wallID == id {
                let half = p.items[i].kind.isOpening ? p.items[i].width / 2 : 0
                p.items[i].t = min(max(p.items[i].t, half), max(v - half, half))
            }
        }
    }

    // MARK: projets

    /// Ouvre un autre projet (le projet en cours est enregistré avant).
    func openProject(_ dir: URL) {
        flushJournal()
        guard resolveUnsaved() else { return }
        journalBase = nil
        Store.currentDir = dir
        project = Store.load()
        undoStack.removeAll(); redoStack.removeAll()
        selection = nil
        unsaved = false
        currentIndex = project.plans.isEmpty ? nil : 0
        notify(structure: true)
    }

    func newProject(named name: String) {
        openProject(Store.createProject(named: name))
    }

    func renameProject(to name: String) -> Bool {
        if Editor.autoSave { saveNow() }
        let ok = Store.rename(to: name)
        notify(structure: true)
        return ok
    }

    func undo() {
        guard let p = undoStack.popLast() else { NSSound.beep(); return }
        redoStack.append(project)
        restore(p)
    }

    func redo() {
        guard let p = redoStack.popLast() else { NSSound.beep(); return }
        undoStack.append(project)
        restore(p)
    }

    private func restore(_ p: Project) {
        let keepID = plan?.id
        var p = p
        p.journal = project.journal   // annuler ne retire pas les lignes du journal
        project = p
        if let id = keepID, let i = project.plans.firstIndex(where: { $0.id == id }) {
            currentIndex = i
        } else {
            currentIndex = project.plans.isEmpty ? nil : 0
        }
        changed(structure: true)
    }

    // MARK: plans

    enum RoomShape: Int { case rectangle, lShape, free }

        /// Ajoute un étage au-dessus (ou un sous-sol) du plan ouvert, et l'ouvre.
    func addLevel(up: Bool) {
        guard plan != nil, let i = currentIndex else { return }
        editProject { pr in
            if pr.plans[i].level == nil { pr.plans[i].level = 0 }
            pr.plans.append(Building.newLevel(from: pr.plans[i], in: pr, up: up))
        }
        currentIndex = project.plans.count - 1
    }

    /// Ajoute des plans (import IFC) et ouvre le premier. Un niveau déjà pris dans le projet est enlevé.
    func addPlans(_ list: [Plan]) {
        guard !list.isEmpty else { return }
        let first = project.plans.count
        editProject { pr in
            let used = Set(pr.plans.compactMap(\.level))
            for var p in list { if let l = p.level, used.contains(l) { p.level = nil }; pr.plans.append(p) }
        }
        currentIndex = first
    }

    /// Crée un plan. Une forme (rectangle ou en L) est posée avec ses mesures, sans rien dedans.
    /// `extras` (porte, fenêtre, lampe, prise, interrupteur) ne sert qu'au test anti-plantage : l'app ne le propose plus (v1.38).
    func addPlan(type: PlanType, name: String? = nil, shape: RoomShape = .rectangle,
                 width: Double? = nil, depth: Double? = nil, height: Double? = nil, extras: Bool = false) {
        let n = (name?.isEmpty == false ? name! : nextName(for: type))
        var p = Plan(name: n, type: type)
        let w = width ?? (type == .piece ? 350 : type == .maison ? 1000 : 1500)
        let d = depth ?? (type == .piece ? 300 : type == .maison ? 800 : 1200)
        let h = height ?? type.defaultHeight
        var pts: [Pt] = []
        switch shape {
        case .rectangle: pts = [Pt(x: 0, y: 0), Pt(x: w, y: 0), Pt(x: w, y: d), Pt(x: 0, y: d)]
        case .lShape: pts = [Pt(x: 0, y: 0), Pt(x: w, y: 0), Pt(x: w, y: d / 2), Pt(x: w / 2, y: d / 2), Pt(x: w / 2, y: d), Pt(x: 0, y: d)]
        case .free: pts = []
        }
        p.addPolygon(pts, height: h)
        if extras && !pts.isEmpty && type != .exterieur {
            // porte sur le mur du bas (le dernier mur avant le mur de gauche), fenêtre en haut, lampe au centre
            let bottom = p.walls[p.walls.count - 2]
            var door = Item.make(.door); door.wallID = bottom.id
            door.t = min(bottom.length - door.width / 2 - 10, max(door.width / 2 + 10, bottom.length - 30 - door.width / 2))
            var win = Item.make(.window); win.wallID = p.walls[0].id; win.t = p.walls[0].length / 2
            win.width = min(120, p.walls[0].length * 0.4)
            var lamp = Item.make(.lamp); lamp.pos = Rooms.centroid(Array(pts.prefix(shape == .lShape ? 6 : 4)))
            if shape == .lShape { lamp.pos = Pt(x: w / 4, y: d / 4) }
            lamp.elevation = max(h - 20, 10)
            var outlet = Item.make(.outlet); outlet.wallID = p.walls[1].id; outlet.t = p.walls[1].length / 2; outlet.side = -1
            var sw = Item.make(.lightSwitch); sw.wallID = bottom.id; sw.t = max(door.t - door.width / 2 - 15, 5); sw.side = -1
            p.items += [door, win, lamp, outlet, sw]
        }
        editProject { $0.plans.append(p) }
        currentIndex = project.plans.count - 1
        tool = shape == .free ? .room : .select
    }

    func nextName(for type: PlanType) -> String {
        let base: String
        switch type {
        case .piece: base = "Pièce"
        case .maison: base = "Maison"
        case .exterieur: base = "Extérieur"
        }
        var k = 1
        while project.plans.contains(where: { $0.name == "\(base) \(k)" }) { k += 1 }
        return "\(base) \(k)"
    }

    func removePlan(at i: Int) {
        guard project.plans.indices.contains(i) else { return }
        editProject { $0.plans.remove(at: i) }
        currentIndex = project.plans.isEmpty ? nil : min(i, project.plans.count - 1)
    }

    func renamePlan(at i: Int, to name: String) {
        guard project.plans.indices.contains(i), !name.isEmpty, project.plans[i].name != name else { return }
        editProject { $0.plans[i].name = name }
    }

    func importProject(_ p: Project) {
        editProject { $0 = p }
        currentIndex = project.plans.isEmpty ? nil : 0
    }

    // MARK: sélection

    func deleteSelection() {
        guard let s = selection else { return }
        edit { p in
            switch s {
            case .wall(let id):
                p.walls.removeAll { $0.id == id }
                p.items.removeAll { $0.wallID == id }
            case .item(let id):
                p.items.removeAll { $0.id == id }
            case .furniture(let id):
                p.furniture.removeAll { $0.id == id }
            }
        }
        selection = nil
    }

    // MARK: meubles

    /// Où poser un nouveau meuble (le centre de la vue du plan, fourni par la feuille).
    var dropPoint: () -> Pt = { Pt(x: 175, y: 150) }

    func addFurniture(_ m: FurnitureModel) {
        guard plan != nil else { return }
        let p = dropPoint()
        let f = Furniture(from: m, at: Pt(x: (p.x / 5).rounded() * 5, y: (p.y / 5).rounded() * 5))
        edit { $0.furniture.append(f) }
        tool = .select
        selection = .furniture(f.id)
    }

    func duplicateSelection() {
        guard case .furniture(let id)? = selection, let f = plan?.furniture.first(where: { $0.id == id }) else { return }
        var c = f
        c.id = UUID()
        c.pos = f.pos + Pt(x: 30, y: 30)
        edit { $0.furniture.append(c) }
        selection = .furniture(c.id)
    }

    func rotateSelection(by deg: Double = 90) {
        guard case .furniture(let id)? = selection else { return }
        edit { p in
            guard let k = p.furniture.firstIndex(where: { $0.id == id }) else { return }
            p.furniture[k].rotation = (p.furniture[k].rotation + deg).truncatingRemainder(dividingBy: 360)
        }
    }
}
