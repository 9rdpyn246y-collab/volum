// Editor — l'état partagé : le projet, le plan ouvert, la sélection, l'outil, et l'annulation.
import Cocoa

enum Selection: Equatable {
    case wall(UUID)
    case item(UUID)
    case furniture(UUID)
}

enum Tool: Int, CaseIterable {
    case select, wall, door, window, outlet, lightSwitch, lamp
    var label: String {
        switch self {
        case .select: return "Sélection"
        case .wall: return "Mur"
        case .door: return "Porte"
        case .window: return "Fenêtre"
        case .outlet: return "Prise"
        case .lightSwitch: return "Interrupteur"
        case .lamp: return "Lampe"
        }
    }
    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .wall: return "line.diagonal"
        case .door: return "door.left.hand.open"
        case .window: return "window.casement"
        case .outlet: return "poweroutlet.type.e"
        case .lightSwitch: return "lightswitch.on"
        case .lamp: return "lightbulb"
        }
    }
    var shortcut: String {
        switch self {
        case .select: return "V"
        case .wall: return "M"
        case .door: return "P"
        case .window: return "F"
        case .outlet: return "E"
        case .lightSwitch: return "I"
        case .lamp: return "L"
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
        didSet { selection = nil; notify(structure: true) }
    }
    var selection: Selection? {
        didSet { if oldValue != selection { notify() } }
    }
    var tool: Tool = .select {
        didSet { notify() }
    }

    /// Appelé à chaque changement. `structure` = la liste des plans a changé.
    var observers: [(Bool) -> Void] = []
    private var undoStack: [Project] = []
    private var redoStack: [Project] = []
    private var saveScheduled = false

    init() {
        if !project.plans.isEmpty { currentIndex = 0 }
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
        change(&project.plans[i])
        changed()
    }

    func editProject(_ change: (inout Project) -> Void) {
        snapshot()
        change(&project)
        changed(structure: true)
    }

    private func changed(structure: Bool = false) {
        notify(structure: structure)
        if !saveScheduled {
            saveScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self = self else { return }
                self.saveScheduled = false
                Store.save(self.project)
            }
        }
    }

    func saveNow() { Store.save(project) }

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
        project = p
        if let id = keepID, let i = project.plans.firstIndex(where: { $0.id == id }) {
            currentIndex = i
        } else {
            currentIndex = project.plans.isEmpty ? nil : 0
        }
        changed(structure: true)
    }

    // MARK: plans

    func addPlan(type: PlanType, name: String? = nil, withRoom: Bool = true) {
        let n = name ?? nextName(for: type)
        var p = Plan(name: n, type: type)
        if withRoom {
            switch type {
            case .piece: p.addRectangle(width: 350, depth: 300)
            case .maison: p.addRectangle(width: 1000, depth: 800)
            case .exterieur: p.addRectangle(width: 1500, depth: 1200)
            }
        }
        editProject { $0.plans.append(p) }
        currentIndex = project.plans.count - 1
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
