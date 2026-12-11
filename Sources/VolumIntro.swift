// VolumIntro — l'intro de Volum jouée à l'ouverture.
// Un crayon dessine le plan d'une pièce, les cotes apparaissent, le plan bascule en 3D et devient le logo,
// puis le nom « Volum » arrive. Dure au moins `minimum` secondes, et plus si les données ne sont pas prêtes
// (appeler VolumIntro.markReady() quand tout est chargé). Un clic ou une touche la passe.
// Jouée à chaque ouverture (choix de Marc) : ce temps sert à préparer Volum en arrière-plan (v1.48).
import Cocoa

enum VolumIntro {
    /// Durée de l'animation (secondes) : l'intro ne se ferme pas avant.
    static let minimum: Double = 4.8
    /// Durée totale habituelle (animation + petite pause + fondu), pour caler ce qui suit l'intro.
    static let duration: Double = minimum + 0.9
    private(set) static var ready = false
    private static weak var current: VolumIntroView?

    @discardableResult
    static func play(in host: NSView, completion: (() -> Void)? = nil) -> NSView {
        let intro = VolumIntroView(frame: host.bounds)
        intro.onFinish = completion
        host.addSubview(intro, positioned: .above, relativeTo: nil)
        current = intro
        // une touche du clavier passe aussi l'intro
        host.window?.makeFirstResponder(intro)
        intro.start()
        return intro
    }

    /// À appeler quand les données sont chargées : l'intro se ferme dès que l'animation est finie.
    static func markReady() {
        ready = true
        current?.tryFinish()
    }
}

final class VolumIntroView: NSView {
    var onFinish: (() -> Void)?
    private var done = false
    private var timer: Timer?
    private var t0 = CACurrentMediaTime()
    private var t: Double = 0

    // Couleurs de la charte
    private let nuit = NSColor(srgbRed: 0x1C/255, green: 0x2A/255, blue: 0x48/255, alpha: 1)
    private let jaune = NSColor(srgbRed: 0xFA/255, green: 0xCC/255, blue: 0x15/255, alpha: 1)
    private func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: a).cgColor
    }

    // Géométrie (mêmes unités que l'icône 1024 × 1024)
    private let cx: CGFloat = 512, cy: CGFloat = 600, side: CGFloat = 354, wallH: CGFloat = 180
    private let viewBox = CGRect(x: 180, y: 250, width: 680, height: 640)
    private var th: CGFloat = 0, k: CGFloat = 1

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func mouseDown(with event: NSEvent) { finish() }
    override var acceptsFirstResponder: Bool { !done }
    override func keyDown(with event: NSEvent) { finish() }
    override func hitTest(_ point: NSPoint) -> NSView? { done ? nil : self }

    func start() {
        t0 = CACurrentMediaTime()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { t0 -= VolumIntro.minimum }
        let tm = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(tm, forMode: .common)
        timer = tm
    }

    private func tick() {
        t = min(CACurrentMediaTime() - t0, VolumIntro.minimum)
        needsDisplay = true
        if CACurrentMediaTime() - t0 >= VolumIntro.minimum + 0.4 { tryFinish() }
    }

    func tryFinish() {
        guard VolumIntro.ready, CACurrentMediaTime() - t0 >= VolumIntro.minimum + 0.4 else { return }
        finish()
    }

    func finish() {
        guard !done else { return }
        done = true
        timer?.invalidate(); timer = nil
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.5
            self.animator().alphaValue = 0
        }, completionHandler: {
            self.removeFromSuperview()
            self.onFinish?()
        })
    }

    // MARK: - Outils d'animation

    private func clamp(_ v: Double) -> CGFloat { CGFloat(max(0, min(1, v))) }
    private func seg(_ a: Double, _ b: Double) -> CGFloat { clamp((t - a) / (b - a)) }
    private func io(_ x: CGFloat) -> CGFloat { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    private func out(_ x: CGFloat) -> CGFloat { 1 - pow(1 - x, 3) }

    /// Point (u, v) du sol, à la hauteur h, vu du dessus (th = 0, k = 1) ou en 3D (th = 45°, k = 0,574).
    private func P(_ u: CGFloat, _ v: CGFloat, _ h: CGFloat = 0) -> CGPoint {
        let dx = (u - 0.5) * side, dy = (v - 0.5) * side
        let c = cos(th), s = sin(th)
        return CGPoint(x: cx + dx * c - dy * s, y: cy + (dx * s + dy * c) * k - h)
    }

    private func poly(_ g: CGContext, _ p: [CGPoint]) {
        g.beginPath(); g.move(to: p[0]); p.dropFirst().forEach { g.addLine(to: $0) }; g.closePath()
    }
    private func line(_ g: CGContext, _ a: CGPoint, _ b: CGPoint) {
        g.beginPath(); g.move(to: a); g.addLine(to: b); g.strokePath()
    }

    // MARK: - Dessin

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        let b = bounds

        // fond bleu nuit, plus clair au centre
        g.setFillColor(rgb(0x141D33)); g.fill(b)
        let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                            colors: [rgb(0x22325A), nuit.cgColor, rgb(0x141D33)] as CFArray, locations: [0, 0.45, 1])!
        g.drawRadialGradient(bg, startCenter: CGPoint(x: b.midX, y: b.height * 0.4), startRadius: 0,
                             endCenter: CGPoint(x: b.midX, y: b.height * 0.4), endRadius: max(b.width, b.height) * 0.65,
                             options: [.drawsAfterEndLocation])

        // mise en page : dessin en haut, nom dessous, le tout centré
        let sc = min(b.width * 0.6 / viewBox.width, b.height * 0.56 / viewBox.height)
        let artH = viewBox.height * sc
        let nameSize = max(30, min(64, viewBox.width * sc * 0.1))
        let subSize = max(11, min(14, nameSize * 0.22))
        let blockH = artH + nameSize * 1.0 + 8 + subSize * 1.4 + 20
        let top = (b.height - blockH) / 2
        let artX = (b.width - viewBox.width * sc) / 2

        let m = io(seg(2.6, 3.4))

        // quadrillage de plan
        let gridA = seg(0, 0.5) * (1 - 0.6 * m)
        if gridA > 0 {
            let step = 32 * sc
            let ox = artX - viewBox.minX * sc, oy = top - viewBox.minY * sc
            g.setStrokeColor(rgb(0x5B7BC0, 0.35 * gridA)); g.setLineWidth(1)
            var x = ox.truncatingRemainder(dividingBy: step); while x < b.width { line(g, CGPoint(x: x, y: 0), CGPoint(x: x, y: b.height)); x += step }
            var y = oy.truncatingRemainder(dividingBy: step); while y < b.height { line(g, CGPoint(x: 0, y: y), CGPoint(x: b.width, y: y)); y += step }
        }

        g.saveGState()
        g.translateBy(x: artX, y: top)
        g.scaleBy(x: sc, y: sc)
        g.translateBy(x: -viewBox.minX, y: -viewBox.minY)
        drawArt(g, m: m)
        g.restoreGState()

        // nom + sous-titre + barre de chargement
        let n = out(seg(3.95, 4.6))
        let name = NSAttributedString(string: "Volum", attributes: [
            .font: NSFont.systemFont(ofSize: nameSize, weight: .black),
            .foregroundColor: NSColor.white.withAlphaComponent(n), .kern: nameSize * 0.05])
        let ns = name.size()
        var y = top + artH - nameSize * 0.1
        name.draw(at: CGPoint(x: b.midX - ns.width / 2, y: y + (1 - n) * 14))
        y += ns.height + 2
        let sub = NSAttributedString(string: "Plans, cotes et 3D", attributes: [
            .font: NSFont.systemFont(ofSize: subSize, weight: .regular),
            .foregroundColor: NSColor(srgbRed: 0x9F/255, green: 0xB0/255, blue: 0xCC/255, alpha: out(seg(4.2, 4.8))),
            .kern: subSize * 0.04])
        let ss = sub.size()
        sub.draw(at: CGPoint(x: b.midX - ss.width / 2, y: y))
        y += ss.height + 16
        let barW = min(160, b.width * 0.3)
        g.setFillColor(rgb(0xFFFFFF, 0.12)); g.fill(CGRect(x: b.midX - barW / 2, y: y, width: barW, height: 2))
        g.setFillColor(jaune.cgColor); g.fill(CGRect(x: b.midX - barW / 2, y: y, width: barW * clamp(t / VolumIntro.minimum), height: 2))
    }

    private func drawArt(_ g: CGContext, m: CGFloat) {
        th = m * .pi / 4
        k = 1 - 0.426 * m
        let h = wallH * out(seg(3.2, 3.9))
        g.setLineJoin(.round); g.setLineCap(.round)

        // murs (derrière le sol)
        if h > 1 {
            let walls: [([CGPoint], UInt32, UInt32)] = [
                ([P(0, 0), P(0, 1), P(0, 1, h), P(0, 0, h)], 0x4A8CF5, 0x3D74E8),
                ([P(0, 0), P(1, 0), P(1, 0, h), P(0, 0, h)], 0x3A6FE0, 0x356AE6)]
            for (pts, c1, c2) in walls {
                g.saveGState(); poly(g, pts); g.clip()
                let xs = pts.map(\.x), grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(c1), rgb(c2)] as CFArray, locations: [0, 1])!
                g.drawLinearGradient(grad, start: CGPoint(x: xs.min()!, y: 0), end: CGPoint(x: xs.max()!, y: 0), options: [])
                g.restoreGState()
                g.setStrokeColor(.white); g.setLineWidth(6); poly(g, pts); g.strokePath()
            }
            let a = seg(3.6, 4.0)
            g.setFillColor(rgb(0x3F4658, a)); poly(g, [P(0, 0.55), P(0, 0.83), P(0, 0.83, h * 0.75), P(0, 0.55, h * 0.75)]); g.fillPath()
            g.setFillColor(rgb(0xC6DEFA, a * 0.95)); poly(g, [P(0.45, 0, h * 0.42), P(0.8, 0, h * 0.42), P(0.8, 0, h * 0.8), P(0.45, 0, h * 0.8)]); g.fillPath()
        }

        // sol
        g.setFillColor(rgb(0xC9DCF8, 0.12 + 0.88 * seg(2.7, 3.4)))
        poly(g, [P(0, 0), P(1, 0), P(1, 1), P(0, 1)]); g.fillPath()
        let fg = seg(1.6, 2.1) * (0.5 + 0.5 * m)
        if fg > 0 {
            g.setStrokeColor(rgb(0xE6EEFC, fg)); g.setLineWidth(2.5)
            for v in [0.25, 0.5, 0.75] as [CGFloat] { line(g, P(0, v), P(1, v)); line(g, P(v, 0), P(v, 1)) }
        }

        // lueur de la lampe
        let lo = out(seg(3.8, 4.25)), lp = P(0, 0, 35)
        if lo > 0 {
            let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [rgb(0xFFF3A0, 0.75 * lo), rgb(0xFFF3A0, 0)] as CFArray, locations: [0, 1])!
            let gc = CGPoint(x: lp.x, y: lp.y + 20)
            g.drawRadialGradient(glow, startCenter: gc, startRadius: 0, endCenter: gc, endRadius: 95, options: [])
        }

        // contour tracé au crayon
        let loop: [(CGFloat, CGFloat)] = [(0, 0), (1, 0), (1, 1), (0, 1), (0, 0)]
        let d = io(seg(0.35, 1.75)) * 4
        var tip = P(0, 0)
        g.beginPath(); g.move(to: tip)
        for i in 0..<4 where d > CGFloat(i) {
            let f = min(1, d - CGFloat(i)), a = loop[i], bb = loop[i + 1]
            tip = P(a.0 + (bb.0 - a.0) * f, a.1 + (bb.1 - a.1) * f)
            g.addLine(to: tip)
        }
        g.setStrokeColor(.white); g.setLineWidth(6); g.strokePath()

        // porte et fenêtre en plan
        let det = seg(1.55, 2) * (1 - seg(2.6, 3.1))
        if det > 0 {
            g.setStrokeColor(rgb(0xFFFFFF, det)); g.setLineWidth(3)
            let leaf = P(0.28, 0.55)
            line(g, P(0, 0.55), leaf)
            g.setLineDash(phase: 0, lengths: [6, 6])
            g.beginPath(); g.move(to: leaf)
            for i in 1...10 { let a = CGFloat(i) / 10 * .pi / 2; g.addLine(to: P(0.28 * cos(a), 0.55 + 0.28 * sin(a))) }
            g.strokePath(); g.setLineDash(phase: 0, lengths: [])
            line(g, P(0.45, -0.025), P(0.8, -0.025)); line(g, P(0.45, 0.025), P(0.8, 0.025))
        }

        // lampe
        if lo > 0 {
            g.setStrokeColor(rgb(0xFFF3A0, lo)); g.setLineWidth(5); line(g, P(0, 0, h), P(0, 0))
            let r = 20 * lo
            g.setFillColor(rgb(0xFFF08A)); g.fillEllipse(in: CGRect(x: lp.x - r, y: lp.y - r, width: 2 * r, height: 2 * r))
        }

        // cotes jaunes
        let ca = out(seg(1.8, 2.3)), cb = out(seg(1.95, 2.45))
        let ua: CGFloat = 1.17, vb: CGFloat = 1.17, len: CGFloat = 0.06
        if ca > 0 {
            let v0 = 0.5 - 0.5 * ca, v1 = 0.5 + 0.5 * ca
            drawCote(g, alpha: 1, ext: (1 - m) * 0.7,
                     main: (P(ua, v0), P(ua, v1)), ticks: [(P(ua - len, v0), P(ua + len, v0)), (P(ua - len, v1), P(ua + len, v1))],
                     exts: [(P(1.02, 0), P(ua + len, 0)), (P(1.02, 1), P(ua + len, 1))],
                     label: ca, labelAlpha: ca * (1 - m), at: P(1.32, 0.5))
        }
        if cb > 0 && m < 1 {
            let u0 = 0.5 - 0.5 * cb, u1 = 0.5 + 0.5 * cb
            drawCote(g, alpha: 1 - m, ext: (1 - m) * 0.7,
                     main: (P(u0, vb), P(u1, vb)), ticks: [(P(u0, vb - len), P(u0, vb + len)), (P(u1, vb - len), P(u1, vb + len))],
                     exts: [(P(0, 1.02), P(0, vb + len)), (P(1, 1.02), P(1, vb + len))],
                     label: cb, labelAlpha: cb * (1 - m), at: P(0.5, 1.3))
        }

        // crayon
        let pv = seg(0.25, 0.4) * (1 - seg(1.8, 2.05))
        if pv > 0 {
            g.saveGState()
            g.setAlpha(pv)
            g.translateBy(x: tip.x, y: tip.y)
            g.rotate(by: -35 * .pi / 180)
            g.setFillColor(rgb(0xF3D9A8)); poly(g, [CGPoint(x: 0, y: 0), CGPoint(x: -9, y: -26), CGPoint(x: 9, y: -26)]); g.fillPath()
            g.setFillColor(rgb(0x2B2F38)); poly(g, [CGPoint(x: 0, y: 0), CGPoint(x: -3, y: -9), CGPoint(x: 3, y: -9)]); g.fillPath()
            g.setFillColor(jaune.cgColor); g.fill(CGRect(x: -9, y: -150, width: 18, height: 124))
            g.setFillColor(rgb(0xE2B30C)); g.fill(CGRect(x: -3, y: -150, width: 6, height: 124))
            g.setFillColor(rgb(0xC7CBD3)); g.fill(CGRect(x: -9, y: -168, width: 18, height: 18))
            g.setFillColor(rgb(0xEF8AA0)); g.addPath(CGPath(roundedRect: CGRect(x: -9, y: -186, width: 18, height: 18), cornerWidth: 4, cornerHeight: 4, transform: nil)); g.fillPath()
            g.restoreGState()
        }
    }

    private func drawCote(_ g: CGContext, alpha: CGFloat, ext: CGFloat, main: (CGPoint, CGPoint),
                          ticks: [(CGPoint, CGPoint)], exts: [(CGPoint, CGPoint)],
                          label: CGFloat, labelAlpha: CGFloat, at: CGPoint) {
        if ext > 0 {
            g.setStrokeColor(jaune.withAlphaComponent(ext * alpha).cgColor); g.setLineWidth(2)
            g.setLineDash(phase: 0, lengths: [5, 6])
            exts.forEach { line(g, $0.0, $0.1) }
            g.setLineDash(phase: 0, lengths: [])
        }
        g.setStrokeColor(jaune.withAlphaComponent(alpha).cgColor); g.setLineWidth(5)
        line(g, main.0, main.1)
        ticks.forEach { line(g, $0.0, $0.1) }
        if labelAlpha > 0 {
            let txt = String(format: "%.2f m", Double(3.6 * label)).replacingOccurrences(of: ".", with: ",")
            let s = NSAttributedString(string: txt, attributes: [
                .font: NSFont.systemFont(ofSize: 28, weight: .semibold),
                .foregroundColor: jaune.withAlphaComponent(labelAlpha)])
            let sz = s.size()
            s.draw(at: CGPoint(x: at.x - sz.width / 2, y: at.y - sz.height / 2))
        }
    }
}
