// JournalWindow — le journal des modifications du projet : qui a changé quoi, et quand (Utilisateur / Volum / Assistant IA).
import Cocoa

final class JournalWindow: NSWindowController {
    static let shared = JournalWindow()
    private let text = NSTextView()
    private let filter = NSSegmentedControl(labels: ["Tout", "Utilisateur", "Volum", "Assistant IA"], trackingMode: .selectOne, target: nil, action: nil)

    init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 520), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = "Journal des modifications"
        w.isReleasedWhenClosed = false
        super.init(window: w)
        filter.selectedSegment = 0
        filter.target = self; filter.action = #selector(reload)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.documentView = text
        text.isEditable = false
        text.textContainerInset = NSSize(width: 12, height: 12)
        text.autoresizingMask = [.width]
        text.minSize = NSSize(width: 0, height: 0)
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.isVerticallyResizable = true
        text.textContainer?.widthTracksTextView = true
        let stack = NSStackView(views: [filter, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.addConstraint(scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24))
        w.contentView = stack
    }
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        reload()
        window?.center()
        if ProcessInfo.processInfo.environment["VOLUM_SMOKE"] == nil { window?.makeKeyAndOrderFront(nil) }
    }

    static func dateText(_ iso: String) -> String {
        guard let d = ISO8601DateFormatter().date(from: iso) else { return iso }
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "d MMM yyyy, HH:mm"
        return f.string(from: d)
    }

    @objc func reload() {
        let all = (Editor.shared.project.journal ?? []).reversed()
        let pick = filter.selectedSegment
        let list = all.filter { e in
            switch pick {
            case 1: return e.author == Editor.userAuthor
            case 2: return e.author == Editor.volumAuthor
            case 3: return e.author.hasPrefix("Assistant IA")
            default: return true
            }
        }
        let out = NSMutableAttributedString()
        if list.isEmpty {
            out.append(NSAttributedString(string: "Rien pour l'instant. Chaque changement du plan sera noté ici, avec qui l'a fait : toi (Utilisateur), Volum (norme, redresser, couleurs du scan…) ou l'assistant IA.",
                                          attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.secondaryLabelColor]))
        }
        for e in list {
            let color: NSColor = e.author == Editor.userAuthor ? .labelColor : e.author == Editor.volumAuthor ? .systemGreen : Palette.accent
            if out.length > 0 { out.append(NSAttributedString(string: "\n\n")) }
            out.append(NSAttributedString(string: e.author, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: color]))
            out.append(NSAttributedString(string: "  ·  \(JournalWindow.dateText(e.date))  ·  \(e.plan)\n",
                                          attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]))
            out.append(NSAttributedString(string: e.changes.map { "• " + $0 }.joined(separator: "\n"),
                                          attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]))
        }
        text.textStorage?.setAttributedString(out)
    }
}
