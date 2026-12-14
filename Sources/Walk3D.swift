// Walk3D — la visite 3D à la première personne (on marche dans la pièce à hauteur d'yeux) et la lumière selon l'heure.
import Cocoa
import SceneKit

enum View3D {
    /// Heure du jour choisie pour la 3D (6 h à 22 h), gardée d'une ouverture à l'autre.
    /// Heure par défaut : chaque passage en 3D repart de là (le plan n'a qu'un seul éclairage par défaut).
    static let defaultHour = 15.0
    /// Lampes éteintes dans la 3D (v1.34) : un clic sur un interrupteur, ou le bouton Lumières.
    static var lampsOff = Set<UUID>()
    static var hour: Double = defaultHour {
        didSet { hour = min(max(hour, 6), 22) }
    }

    struct Sun {
        var elevation: CGFloat, azimuth: CGFloat
        var intensity: CGFloat, color: NSColor
        var ambient: CGFloat, ambientColor: NSColor
        var sky: NSColor, lampBoost: CGFloat
    }

    static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        let a = a.usingColorSpace(.deviceRGB) ?? a, b = b.usingColorSpace(.deviceRGB) ?? b
        let t = min(max(t, 0), 1)
        return NSColor(calibratedRed: a.redComponent + (b.redComponent - a.redComponent) * t,
                       green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
                       blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t, alpha: 1)
    }

    /// Le soleil se lève à l'est (droite du plan) vers 7 h, passe au sud (bas du plan) à midi et demi, se couche à l'ouest vers 20 h.
    static func sun(hour h: Double) -> Sun {
        let t = (h - 7) / 13
        let night = NSColor(calibratedRed: 0.10, green: 0.13, blue: 0.22, alpha: 1)
        let day = NSColor(calibratedRed: 0.93, green: 0.95, blue: 0.98, alpha: 1)
        let dusk = NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.62, alpha: 1)
        guard t > 0, t < 1 else {
            return Sun(elevation: 0, azimuth: 0, intensity: 0, color: .white, ambient: 90,
                       ambientColor: NSColor(calibratedRed: 0.55, green: 0.62, blue: 0.85, alpha: 1), sky: night, lampBoost: 1.8)
        }
        let s = CGFloat(sin(Double.pi * t))            // 0 au lever/coucher, 1 à midi
        let elev = s * 58 * .pi / 180
        let az = CGFloat(Double.pi / 2 - Double.pi * t)
        let warm = NSColor(calibratedRed: 1, green: 0.72, blue: 0.48, alpha: 1)
        let white = NSColor(calibratedRed: 1, green: 0.97, blue: 0.92, alpha: 1)
        let low = 1 - min(s * 2.2, 1)                  // 1 près de l'horizon
        let sky = low > 0.6 ? mix(day, dusk, (low - 0.6) / 0.4) : day
        return Sun(elevation: max(elev, 0.08), azimuth: az, intensity: 250 + 900 * s, color: mix(white, warm, low),
                   ambient: 140 + 220 * s, ambientColor: mix(NSColor(white: 0.92, alpha: 1), NSColor(calibratedRed: 0.95, green: 0.85, blue: 0.78, alpha: 1), low),
                   sky: sky, lampBoost: low > 0.7 ? 1.3 : 1)
    }

    static func hourText(_ h: Double) -> String {
        let hh = Int(h), mm = Int(((h - Double(hh)) * 60).rounded())
        return mm == 0 ? "\(hh) h" : String(format: "%d h %02d", hh, mm)
    }
}

/// Les règles de la marche : où commencer, et ne pas traverser les murs (sauf par les portes).
enum Walk {
    static let eye = 160.0      // cm
    static let radius = 22.0    // cm : on garde cette distance aux murs

    /// Départ : juste derrière la première porte, sinon au centre de la plus grande pièce. Rend la position et l'angle (radians).
    static func start(in plan: Plan) -> (Pt, Double) {
        let rooms = Rooms.find(in: plan).sorted { $0.area > $1.area }
        if let door = plan.items.first(where: { $0.kind == .door }), let w = plan.wall(door.wallID) {
            for side in [1.0, -1.0] {
                let p = w.point(at: door.t) + w.normal * (side * (w.thickness / 2 + 60))
                if rooms.contains(where: { Norms.pointIn(p, $0.inner) }) {
                    let look = w.normal * side
                    return (p, atan2(-look.x, -look.y))
                }
            }
        }
        if let r = rooms.first { return (r.center, 0) }
        if let b = plan.bounds { return (Pt(x: (b.min.x + b.max.x) / 2, y: (b.min.y + b.max.y) / 2), 0) }
        return (Pt(x: 0, y: 0), 0)
    }

    /// Vrai si on peut aller de a à b sans traverser un mur (une porte se traverse).
    static func canMove(in plan: Plan, from a: Pt, to b: Pt) -> Bool {
        for w in plan.walls where w.length > 1 {
            let pr = w.project(b)
            let limit = w.thickness / 2 + radius
            // trop près du mur à l'arrivée, ou on le traverse
            let crosses = segmentsCross(a, b, w.a, w.b)
            guard pr.dist < limit || crosses else { continue }
            // dans l'ouverture d'une porte ? (on garde un peu de marge aux montants)
            let inDoor = plan.items.contains { $0.kind == .door && $0.wallID == w.id && abs(pr.t - $0.t) < $0.width / 2 - 8 }
            if inDoor { continue }
            // on a le droit de s'éloigner d'un mur dont on est déjà trop près
            if !crosses && w.project(a).dist < limit && pr.dist > w.project(a).dist { continue }
            return false
        }
        return true
    }

    static func segmentsCross(_ p1: Pt, _ p2: Pt, _ q1: Pt, _ q2: Pt) -> Bool {
        func orient(_ a: Pt, _ b: Pt, _ c: Pt) -> Double { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        let d1 = orient(q1, q2, p1), d2 = orient(q1, q2, p2), d3 = orient(p1, p2, q1), d4 = orient(p1, p2, q2)
        return (d1 > 0) != (d2 > 0) && (d3 > 0) != (d4 > 0)
    }
}

/// La vue 3D : tirer dedans fait tourner la caméra, pas la fenêtre. En visite : on marche au clavier, on regarde à la souris.
final class VolumSCNView: SCNView {
    override var mouseDownCanMoveWindow: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    private(set) var walking = false
    private var plan: Plan?
    private var pos = Pt(x: 0, y: 0)
    private var yaw = 0.0, pitch = 0.0
    private var keys = Set<String>()
    private var timer: Timer?
    private var lastDrag: NSPoint?
    var onExitWalk: (() -> Void)?
    /// Clic droit : le menu pour ajouter ou enlever des éléments à cet endroit.
    var onContextMenu: ((CGPoint) -> NSMenu?)?
    /// Clic simple (sans tourner la vue) : le pinceau (v1.32). Rend vrai s'il a servi.
    var onClick: ((CGPoint) -> Bool)?
    var onEscape: (() -> Bool)?
    /// Mode Éditer (v1.57) : bouton enfoncé sur un objet (rend vrai s'il est attrapé), glisser, relâcher.
    var onEditDown: ((CGPoint) -> Bool)?
    var onEditDrag: ((CGPoint, Bool) -> Void)?
    var onEditUp: (() -> Void)?
    /// Touche « r » en mode Éditer : tourner le meuble choisi.
    var onEditKey: ((String) -> Bool)?
    private var editGrab = false
    private var downAt: NSPoint?

    override func menu(for event: NSEvent) -> NSMenu? {
        onContextMenu?(convert(event.locationInWindow, from: nil)) ?? super.menu(for: event)
    }

    private var cam: SCNNode? { scene?.rootNode.childNode(withName: "camera", recursively: false) }

    func startWalk(_ plan: Plan, at drop: Pt? = nil, facing: Double? = nil) {
        self.plan = plan
        walking = true
        allowsCameraControl = false
        (pos, yaw) = Walk.start(in: plan)
        if let d = drop { pos = d; if let f = facing { yaw = f } }
        pitch = -0.05
        cam?.camera?.fieldOfView = 68
        cam?.camera?.zNear = 0.03
        place()
        window?.makeFirstResponder(self)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
    }

    /// Après une reconstruction de la scène (heure changée…), on garde sa place.
    func refreshWalk(_ plan: Plan) {
        guard walking else { return }
        self.plan = plan
        cam?.camera?.fieldOfView = 68
        cam?.camera?.zNear = 0.03
        place()
    }

    func stopWalk() {
        walking = false
        timer?.invalidate(); timer = nil
        keys = []
        allowsCameraControl = true
    }

    private func place() {
        guard let c = cam else { return }
        c.position = SCNVector3(CGFloat(pos.x / 100), CGFloat(Walk.eye / 100), CGFloat(pos.y / 100))
        c.eulerAngles = SCNVector3(CGFloat(pitch), CGFloat(yaw), 0)
    }

    private func tick() {
        guard walking, let plan = plan, !keys.isEmpty else { return }
        let fast = NSEvent.modifierFlags.contains(.shift) ? 2.0 : 1.0
        let step = 2.2 * fast            // cm par image (≈ 1,3 m/s)
        let turn = 0.035
        var f = 0.0, s = 0.0
        if keys.contains("up") || keys.contains("z") || keys.contains("w") { f += 1 }
        if keys.contains("down") || keys.contains("s") { f -= 1 }
        if keys.contains("q") || keys.contains("a") { s -= 1 }
        if keys.contains("d") { s += 1 }
        if keys.contains("left") { yaw += turn }
        if keys.contains("right") { yaw -= turn }
        let fwd = Pt(x: -sin(yaw), y: -cos(yaw)), right = Pt(x: cos(yaw), y: -sin(yaw))
        let move = fwd * (f * step) + right * (s * step)
        if move.length > 0 {
            let target = pos + move
            if Walk.canMove(in: plan, from: pos, to: target) { pos = target }
            else if Walk.canMove(in: plan, from: pos, to: pos + Pt(x: move.x, y: 0)) { pos = pos + Pt(x: move.x, y: 0) }   // glisse le long du mur
            else if Walk.canMove(in: plan, from: pos, to: pos + Pt(x: 0, y: move.y)) { pos = pos + Pt(x: 0, y: move.y) }
        }
        place()
    }

    private func key(_ e: NSEvent) -> String? {
        switch e.keyCode {
        case 126: return "up"
        case 125: return "down"
        case 123: return "left"
        case 124: return "right"
        default: return e.charactersIgnoringModifiers?.lowercased()
        }
    }

    override func keyDown(with e: NSEvent) {
        if !walking, e.keyCode == 53, onEscape?() == true { return }
        if !walking, let k = e.charactersIgnoringModifiers?.lowercased(), onEditKey?(k) == true { return }
        guard walking else { super.keyDown(with: e); return }
        if e.keyCode == 53 { onExitWalk?(); return }   // Échap
        if let k = key(e) { keys.insert(k) }
    }
    override func keyUp(with e: NSEvent) {
        guard walking else { super.keyUp(with: e); return }
        if let k = key(e) { keys.remove(k) }
    }
    override func mouseUp(with e: NSEvent) {
        if editGrab { editGrab = false; downAt = nil; onEditUp?(); return }
        super.mouseUp(with: e)
        guard let d = downAt else { return }
        downAt = nil
        let v = convert(e.locationInWindow, from: nil)
        if hypot(e.locationInWindow.x - d.x, e.locationInWindow.y - d.y) < 4 { _ = onClick?(v) }
    }
    override func mouseDown(with e: NSEvent) {
        downAt = e.locationInWindow
        if !walking, onEditDown?(convert(e.locationInWindow, from: nil)) == true { editGrab = true; window?.makeFirstResponder(self); return }
        guard walking else { super.mouseDown(with: e); return }
        window?.makeFirstResponder(self)
        lastDrag = e.locationInWindow
    }
    override func mouseDragged(with e: NSEvent) {
        if editGrab { onEditDrag?(convert(e.locationInWindow, from: nil), e.modifierFlags.contains(.option)); return }
        guard walking else { super.mouseDragged(with: e); return }
        yaw -= Double(e.deltaX) * 0.005
        pitch = min(max(pitch - Double(e.deltaY) * 0.004, -1.2), 1.2)
        place()
    }
    override func scrollWheel(with e: NSEvent) {
        guard walking, let plan = plan else { super.scrollWheel(with: e); return }
        // deux doigts : avancer / reculer, et se décaler
        let fwd = Pt(x: -sin(yaw), y: -cos(yaw)), right = Pt(x: cos(yaw), y: -sin(yaw))
        let move = fwd * Double(e.scrollingDeltaY) * (e.hasPreciseScrollingDeltas ? 0.6 : 6) + right * Double(-e.scrollingDeltaX) * (e.hasPreciseScrollingDeltas ? 0.6 : 6)
        if Walk.canMove(in: plan, from: pos, to: pos + move) { pos = pos + move; place() }
    }

    /// Test automatique : on marche longtemps en tournant ; on ne doit jamais traverser un mur ailleurs que par une porte.
    func walkSelfTest() -> Bool {
        guard walking, let plan = plan else { return false }
        let start = pos
        var ok = true
        keys = ["z"]
        for k in 0..<600 {
            if k % 150 == 0 { yaw += 1.3 }
            let before = pos
            tick()
            for w in plan.walls where Walk.segmentsCross(before, pos, w.a, w.b) {
                let t = w.project(pos).t
                if !plan.items.contains(where: { $0.kind == .door && $0.wallID == w.id && abs(t - $0.t) < $0.width / 2 }) { ok = false }
            }
        }
        keys = []
        print("SMOKE visite : de \(Int(start.x)), \(Int(start.y)) à \(Int(pos.x)), \(Int(pos.y)) · aucun mur traversé : \(ok)")
        return ok
    }
}

/// Le petit personnage qu'on attrape et qu'on lâche dans la 3D pour commencer la visite (comme Street View).
final class PersonHandle: NSView {
    var onDrop: ((NSPoint) -> Void)?   // point dans la fenêtre
    var onClick: (() -> Void)?
    private var ghost: NSImageView?
    private var dragged = false
    let image = NSImage(systemSymbolName: "figure.stand", accessibilityDescription: "Visite") ?? NSImage()

    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "Attrape le personnage et lâche-le dans la pièce pour la visiter"
        setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel("Visiter la pièce")
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 38).isActive = true
        heightAnchor.constraint(equalToConstant: 38).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override var mouseDownCanMoveWindow: Bool { false }

    override func draw(_ r: NSRect) {
        // v1.35 : bouton rond neutre comme les autres boutons de la 3D (l'orange reste pour l'électricité)
        let c = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5))
        Palette.sheet.setFill(); c.fill(); NSColor.separatorColor.setStroke(); c.lineWidth = 1; c.stroke()
        let cfg = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold).applying(.init(paletteColors: [Palette.ink]))
        let img = image.withSymbolConfiguration(cfg) ?? image
        let s = img.size
        img.draw(in: NSRect(x: bounds.midX - s.width / 2, y: bounds.midY - s.height / 2, width: s.width, height: s.height))
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDown(with e: NSEvent) { dragged = false; NSCursor.closedHand.push() }
    override func mouseDragged(with e: NSEvent) {
        guard let content = window?.contentView else { return }
        if ghost == nil {
            let g = NSImageView(image: image.withSymbolConfiguration(.init(pointSize: 34, weight: .bold).applying(.init(paletteColors: [Palette.accent]))) ?? image)
            g.frame = NSRect(x: 0, y: 0, width: 44, height: 50)
            content.addSubview(g)
            ghost = g
            dragged = true
        }
        let p = content.convert(e.locationInWindow, from: nil)
        ghost?.frame.origin = NSPoint(x: p.x - 22, y: p.y - 6)   // les pieds sous le pointeur
    }
    override func mouseUp(with e: NSEvent) {
        NSCursor.pop()
        ghost?.removeFromSuperview(); ghost = nil
        if dragged { onDrop?(e.locationInWindow) } else { onClick?() }
    }
}

/// Les commandes de la 3D, discrètes dans le coin : le personnage (visite), le soleil (heure), sortir.
final class View3DBar: NSView {
    let person = PersonHandle()
    let sunButton = NSButton()
    let brushButton = NSButton()
    let lightButton = NSButton()
    let editButton = NSButton()
    let exitButton = NSButton()
    let slider = NSSlider(value: View3D.hour, minValue: 6, maxValue: 22, target: nil, action: nil)
    let hourLabel = NSTextField(labelWithString: "")
    let hint = NSTextField(wrappingLabelWithString: "")
    private let hintBox = NSVisualEffectView()
    private let popover = NSPopover()
    private var note: String?
    private var walking = false
    private var hideWork: DispatchWorkItem?
    var onWalk: (() -> Void)?
    var onHour: ((Double) -> Void)?
    var onDrop: ((NSPoint) -> Void)?
    var onBrush: ((NSButton) -> Void)?
    var onLights: ((NSButton) -> Void)?
    var onEdit: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        func round(_ b: NSButton, _ symbol: String, _ tip: String) {
            b.bezelStyle = .circular; b.isBordered = true
            b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
            b.toolTip = tip
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 34).isActive = true
            b.heightAnchor.constraint(equalToConstant: 34).isActive = true
        }
        round(sunButton, "sun.max", "Heure du jour (lumière du soleil)")
        sunButton.target = self; sunButton.action = #selector(showSun)
        round(brushButton, "paintbrush", "Pinceau : personnaliser les couleurs (murs, sols, prises, meubles)")
        brushButton.target = self; brushButton.action = #selector(brush)
        round(lightButton, "lightbulb", "Lumières : allumer ou éteindre les lampes (ou clique sur un interrupteur dans la 3D)")
        lightButton.target = self; lightButton.action = #selector(lights)
        round(editButton, "arrow.up.and.down.and.arrow.left.and.right", "Éditer : attrape un meuble, une lampe, une prise, une porte… et déplace-le")
        editButton.setButtonType(.pushOnPushOff)
        editButton.target = self; editButton.action = #selector(edit)
        round(exitButton, "xmark", "Sortir de la visite (Échap)")
        exitButton.target = self; exitButton.action = #selector(walk)
        person.onClick = { [weak self] in self?.onWalk?() }
        person.onDrop = { [weak self] p in self?.onDrop?(p) }

        // bulle d'aide, qui disparaît toute seule
        hintBox.material = .popover; hintBox.blendingMode = .withinWindow; hintBox.state = .active
        hintBox.wantsLayer = true; hintBox.layer?.cornerRadius = 8
        hint.font = .systemFont(ofSize: 11); hint.textColor = Palette.text
        hint.preferredMaxLayoutWidth = 260
        hint.translatesAutoresizingMaskIntoConstraints = false
        hintBox.addSubview(hint)
        NSLayoutConstraint.activate([hint.topAnchor.constraint(equalTo: hintBox.topAnchor, constant: 6), hint.bottomAnchor.constraint(equalTo: hintBox.bottomAnchor, constant: -6),
                                     hint.leadingAnchor.constraint(equalTo: hintBox.leadingAnchor, constant: 9), hint.trailingAnchor.constraint(equalTo: hintBox.trailingAnchor, constant: -9)])

        let buttons = NSStackView(views: [person, editButton, sunButton, brushButton, lightButton, exitButton])
        buttons.orientation = .vertical; buttons.spacing = 8
        let row = NSStackView(views: [hintBox, buttons])
        row.orientation = .horizontal; row.alignment = .top; row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
                                     row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor)])

        // le curseur de l'heure, dans une bulle
        let vc = NSViewController()
        slider.target = self; slider.action = #selector(hourChanged); slider.isContinuous = true
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: 180).isActive = true
        hourLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        hourLabel.stringValue = View3D.hourText(View3D.hour)
        let pr = NSStackView(views: [NSImageView(image: NSImage(systemSymbolName: "sunrise", accessibilityDescription: nil) ?? NSImage()), slider,
                                     NSImageView(image: NSImage(systemSymbolName: "moon.stars", accessibilityDescription: nil) ?? NSImage()), hourLabel])
        pr.spacing = 8; pr.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        vc.view = pr
        popover.contentViewController = vc
        popover.behavior = .transient
        setWalking(false)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Un message (ex. mur commencé) qui reste affiché ; nil = l'aide normale.
    func setNote(_ text: String?) { note = text; setWalking(walking) }

    /// Remet le curseur de l'heure sur l'heure en cours (ex. 15 h en revenant en 3D).
    func syncHour() { slider.doubleValue = View3D.hour; hourLabel.stringValue = View3D.hourText(View3D.hour) }

    func setWalking(_ on: Bool) {
        walking = on
        exitButton.isHidden = !on
        person.isHidden = on
        editButton.isHidden = on
        flash(note ?? (on ? "Z Q S D ou flèches pour marcher, glisser pour regarder. Clic droit pour ajouter. Échap pour sortir."
                          : "Lâche le personnage dans la pièce pour la visiter. Clic droit pour ajouter un élément."),
              keep: note != nil)
    }

    /// Affiche l'aide quelques secondes.
    func flash(_ text: String, keep: Bool = false) {
        hint.stringValue = text
        hint.textColor = keep ? Palette.accent : Palette.text
        hintBox.isHidden = false
        hideWork?.cancel()
        guard !keep else { return }
        let w = DispatchWorkItem { [weak self] in self?.hintBox.isHidden = true }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: w)
    }

    @objc private func walk() { onWalk?() }
    @objc private func edit() { onEdit?() }
    /// Bouton Éditer allumé (bleu) ou non.
    func setEditing(_ on: Bool) {
        editButton.state = on ? .on : .off
        editButton.contentTintColor = on ? Palette.accent : nil
    }
    @objc private func brush() { onBrush?(brushButton) }
    @objc private func lights() { onLights?(lightButton) }
    @objc private func showSun() { popover.show(relativeTo: sunButton.bounds, of: sunButton, preferredEdge: .minX) }
    @objc private func hourChanged() {
        let h = (slider.doubleValue * 4).rounded() / 4
        hourLabel.stringValue = View3D.hourText(h)
        View3D.hour = h
        onHour?(h)
    }
}
