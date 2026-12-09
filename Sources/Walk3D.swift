// Walk3D — la visite 3D à la première personne (on marche dans la pièce à hauteur d'yeux) et la lumière selon l'heure.
import Cocoa
import SceneKit

enum View3D {
    /// Heure du jour choisie pour la 3D (6 h à 22 h), gardée d'une ouverture à l'autre.
    static var hour: Double {
        get { let h = UserDefaults.standard.double(forKey: "VolumHeure"); return h == 0 ? 15 : min(max(h, 6), 22) }
        set { UserDefaults.standard.set(newValue, forKey: "VolumHeure") }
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

    override func menu(for event: NSEvent) -> NSMenu? {
        onContextMenu?(convert(event.locationInWindow, from: nil)) ?? super.menu(for: event)
    }

    private var cam: SCNNode? { scene?.rootNode.childNode(withName: "camera", recursively: false) }

    func startWalk(_ plan: Plan) {
        self.plan = plan
        walking = true
        allowsCameraControl = false
        (pos, yaw) = Walk.start(in: plan)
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
        guard walking else { super.keyDown(with: e); return }
        if e.keyCode == 53 { onExitWalk?(); return }   // Échap
        if let k = key(e) { keys.insert(k) }
    }
    override func keyUp(with e: NSEvent) {
        guard walking else { super.keyUp(with: e); return }
        if let k = key(e) { keys.remove(k) }
    }
    override func mouseDown(with e: NSEvent) {
        guard walking else { super.mouseDown(with: e); return }
        window?.makeFirstResponder(self)
        lastDrag = e.locationInWindow
    }
    override func mouseDragged(with e: NSEvent) {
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

    /// Test automatique : on avance tout droit longtemps, on ne doit jamais sortir de la pièce.
    func walkSelfTest() -> Bool {
        guard walking, let plan = plan else { return false }
        let rooms = Rooms.find(in: plan)
        keys = ["z"]
        for k in 0..<600 { if k % 150 == 0 { yaw += 1.3 }; tick() }
        keys = []
        let inside = rooms.isEmpty || rooms.contains { Norms.pointIn(pos, $0.axis) }
        print("SMOKE visite : position \(Int(pos.x)), \(Int(pos.y)) · dans une pièce : \(inside)")
        return inside
    }
}

/// La petite barre posée sur la vue 3D : visite, heure du jour.
final class View3DBar: NSVisualEffectView {
    let walkButton = NSButton()
    let slider = NSSlider(value: View3D.hour, minValue: 6, maxValue: 22, target: nil, action: nil)
    let hourLabel = NSTextField(labelWithString: "")
    let hint = NSTextField(labelWithString: "")
    private var note: String?
    var onWalk: (() -> Void)?
    var onHour: ((Double) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .popover; blendingMode = .withinWindow; state = .active
        wantsLayer = true; layer?.cornerRadius = 12
        walkButton.bezelStyle = .rounded
        walkButton.image = NSImage(systemSymbolName: "figure.walk", accessibilityDescription: "Visite")
        walkButton.imagePosition = .imageLeading
        walkButton.title = "Visiter"
        walkButton.target = self; walkButton.action = #selector(walk)
        let sunIcon = NSImageView(image: NSImage(systemSymbolName: "sun.max", accessibilityDescription: "Heure") ?? NSImage())
        sunIcon.contentTintColor = Palette.electric
        slider.target = self; slider.action = #selector(hourChanged)
        slider.isContinuous = true
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: 160).isActive = true
        slider.toolTip = "Heure du jour : la lumière du soleil entre par les fenêtres"
        hourLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        hourLabel.translatesAutoresizingMaskIntoConstraints = false
        hourLabel.widthAnchor.constraint(equalToConstant: 48).isActive = true
        hint.font = .systemFont(ofSize: 11); hint.textColor = Palette.dim
        let row = NSStackView(views: [walkButton, sunIcon, slider, hourLabel, hint])
        row.spacing = 10; row.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 12)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
                                     row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor)])
        setWalking(false)
        hourLabel.stringValue = View3D.hourText(View3D.hour)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Un message temporaire (ex. mur commencé) à la place de l'aide.
    func setNote(_ text: String?) { note = text; setWalking(walkButton.title != "Visiter") }

    func setWalking(_ on: Bool) {
        walkButton.title = on ? "Sortir de la visite" : "Visiter"
        walkButton.image = NSImage(systemSymbolName: on ? "xmark.circle" : "figure.walk", accessibilityDescription: nil)
        hint.stringValue = note ?? (on ? "Z Q S D ou flèches pour marcher · glisser pour regarder · clic droit = ajouter · Échap = sortir"
                                       : "Clic droit sur un mur ou le sol pour ajouter (prise, porte, lampe, meuble, mur…).")
        hint.textColor = note == nil ? Palette.dim : Palette.accent
    }
    @objc private func walk() { onWalk?() }
    @objc private func hourChanged() {
        let h = (slider.doubleValue * 4).rounded() / 4
        hourLabel.stringValue = View3D.hourText(h)
        View3D.hour = h
        onHour?(h)
    }
}
