// MarcIntro — l'intro « Marc APP » jouée à l'ouverture. Réutilisable dans toutes les apps de Marc :
// copier ce fichier, puis appeler  MarcIntro.play(in: window.contentView!, appName: "Nom de l'app")
import Cocoa
import QuartzCore

enum MarcIntro {
    /// Durée totale avant le fondu de sortie (secondes).
    static let duration: Double = 2.8

    @discardableResult
    static func play(in host: NSView, appName: String, completion: (() -> Void)? = nil) -> NSView {
        let intro = MarcIntroView(frame: host.bounds, appName: appName)
        intro.onFinish = completion
        host.addSubview(intro, positioned: .above, relativeTo: nil)
        intro.start()
        return intro
    }
}

final class MarcIntroView: NSView {
    var onFinish: (() -> Void)?
    private var done = false
    private let group = CALayer()
    private let title = CATextLayer()
    private let line = CAGradientLayer()
    private let shine = CAGradientLayer()
    private let subtitle = CATextLayer()
    private let accent = NSColor(calibratedRed: 0.90, green: 0.04, blue: 0.08, alpha: 1)

    init(frame: NSRect, appName: String) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        let scale = NSScreen.main?.backingScaleFactor ?? 2

        // « MARC » en gras + « APP » en fin
        let big = NSMutableAttributedString(string: "MARC", attributes: [
            .font: NSFont.systemFont(ofSize: 64, weight: .heavy),
            .foregroundColor: NSColor.white, .kern: 10])
        big.append(NSAttributedString(string: " APP", attributes: [
            .font: NSFont.systemFont(ofSize: 64, weight: .ultraLight),
            .foregroundColor: NSColor.white, .kern: 10]))
        title.string = big
        title.alignmentMode = .center
        title.contentsScale = scale
        let tw = big.size().width + 30
        title.bounds = CGRect(x: 0, y: 0, width: tw, height: 84)
        title.position = CGPoint(x: 0, y: 30)

        // reflet lumineux qui balaie le titre
        shine.colors = [NSColor.clear.cgColor, NSColor(white: 1, alpha: 0.85).cgColor, NSColor.clear.cgColor]
        shine.startPoint = CGPoint(x: 0, y: 0.5)
        shine.endPoint = CGPoint(x: 1, y: 0.5)
        shine.bounds = CGRect(x: 0, y: 0, width: 90, height: 84)
        shine.position = CGPoint(x: -tw, y: 42)
        let shineMask = CATextLayer()
        shineMask.string = big
        shineMask.alignmentMode = .center
        shineMask.contentsScale = scale
        shineMask.frame = title.bounds
        let shineHolder = CALayer()
        shineHolder.frame = title.bounds
        shineHolder.addSublayer(shine)
        shineHolder.mask = shineMask
        title.addSublayer(shineHolder)

        // trait rouge qui s'étire sous le titre
        line.colors = [accent.withAlphaComponent(0).cgColor, accent.cgColor, accent.withAlphaComponent(0).cgColor]
        line.startPoint = CGPoint(x: 0, y: 0.5)
        line.endPoint = CGPoint(x: 1, y: 0.5)
        line.bounds = CGRect(x: 0, y: 0, width: tw * 0.8, height: 2)
        line.position = CGPoint(x: 0, y: -22)

        // nom de l'app
        subtitle.string = NSAttributedString(string: appName.uppercased(), attributes: [
            .font: NSFont.systemFont(ofSize: 14, weight: .medium),
            .foregroundColor: NSColor(white: 0.75, alpha: 1), .kern: 7])
        subtitle.alignmentMode = .center
        subtitle.contentsScale = scale
        subtitle.bounds = CGRect(x: 0, y: 0, width: tw + 200, height: 22)
        subtitle.position = CGPoint(x: 0, y: -52)

        group.addSublayer(title)
        group.addSublayer(line)
        group.addSublayer(subtitle)
        layer?.addSublayer(group)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        group.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    // Un clic passe l'intro.
    override func mouseDown(with event: NSEvent) { finish() }
    override func hitTest(_ point: NSPoint) -> NSView? { done ? nil : self }

    private func anim(_ key: String, from: Any, to: Any, delay: Double, dur: Double,
                      timing: CAMediaTimingFunctionName = .easeOut) -> CABasicAnimation {
        let a = CABasicAnimation(keyPath: key)
        a.fromValue = from
        a.toValue = to
        a.beginTime = CACurrentMediaTime() + delay
        a.duration = dur
        a.fillMode = .both
        a.isRemovedOnCompletion = false
        a.timingFunction = CAMediaTimingFunction(name: timing)
        return a
    }

    func start() {
        layout()
        title.add(anim("opacity", from: 0, to: 1, delay: 0.15, dur: 0.7), forKey: "fade")
        title.add(anim("transform.scale", from: 0.86, to: 1, delay: 0.15, dur: 1.1), forKey: "zoom")
        let tw = title.bounds.width
        shine.add(anim("position.x", from: -60, to: tw + 60, delay: 0.9, dur: 0.9, timing: .easeInEaseOut), forKey: "sweep")
        line.add(anim("transform.scale.x", from: 0, to: 1, delay: 0.7, dur: 0.7), forKey: "grow")
        subtitle.add(anim("opacity", from: 0, to: 1, delay: 1.2, dur: 0.6), forKey: "fade")
        subtitle.add(anim("position.y", from: -62, to: -52, delay: 1.2, dur: 0.6), forKey: "rise")
        DispatchQueue.main.asyncAfter(deadline: .now() + MarcIntro.duration) { [weak self] in self?.finish() }
    }

    func finish() {
        guard !done else { return }
        done = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.5
            self.animator().alphaValue = 0
        }, completionHandler: {
            self.removeFromSuperview()
            self.onFinish?()
        })
    }
}
