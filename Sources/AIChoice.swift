// AIChoice — l'IA choisie pour « Demander à l'IA » (premier lancement ou réglage) : Claude, ChatGPT ou Gemini.
// Sans clé API : Volum ouvre le site de l'IA avec la question et tout le plan ; la réponse se recolle dans Volum.
import Cocoa

enum AIChoice: String, CaseIterable {
    case claude, chatgpt, gemini

    static var current: AIChoice {
        get { AIChoice(rawValue: UserDefaults.standard.string(forKey: "VolumIA") ?? "") ?? .claude }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "VolumIA") }
    }

    var name: String { ["claude": "Claude", "chatgpt": "ChatGPT", "gemini": "Gemini"][rawValue] ?? "Claude" }
    var site: String { ["claude": "claude.ai", "chatgpt": "chatgpt.com", "gemini": "gemini.google.com"][rawValue] ?? "claude.ai" }
    var home: URL { URL(string: ["claude": "https://claude.ai/new", "chatgpt": "https://chatgpt.com/", "gemini": "https://gemini.google.com/app"][rawValue]!)! }
    var company: String { ["claude": "Anthropic", "chatgpt": "OpenAI", "gemini": "Google"][rawValue] ?? "" }

    /// Le lien qui ouvre une nouvelle conversation avec la question déjà écrite quand le site le permet.
    /// Gemini ne sait pas recevoir de question par lien : elle est copiée, il suffit de la coller.
    func link(for text: String, maxURL: Int = 14000) -> (url: URL, prefilled: Bool) {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let q = text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        switch self {
        case .claude:
            let desktop = URL(string: "claude://claude.ai/new").flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) } != nil
            let base = desktop ? "claude://claude.ai/new" : "https://claude.ai/new"
            if q.count + base.count + 3 <= maxURL, let u = URL(string: base + "?q=" + q) { return (u, true) }
            return (URL(string: base)!, false)
        case .chatgpt:
            let base = "https://chatgpt.com/"
            if q.count + base.count + 3 <= maxURL, let u = URL(string: base + "?q=" + q) { return (u, true) }
            return (home, false)
        case .gemini:
            return (home, false)
        }
    }
}
