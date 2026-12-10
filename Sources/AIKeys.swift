// AIKeys — clés API ChatGPT (OpenAI) et Gemini (Google) : l'IA choisie répond et modifie le plan directement dans Volum,
// avec les mêmes outils que Claude (ClaudeSession.tools / run). Même logique que web/js/aikeys.js.
import Cocoa

/// Clés API par IA, chacune dans un fichier de ~/Library/Application Support/Volum lisible seulement par toi.
enum AIKeys {
    private static func url(_ ai: AIChoice) -> URL {
        Store.supportDir.appendingPathComponent(ai == .claude ? ".cle-api" : ".cle-api-" + ai.rawValue)
    }
    static func key(_ ai: AIChoice) -> String? {
        if ai == .claude { return APIKeyStore.key }
        guard let s = try? String(contentsOf: url(ai), encoding: .utf8) else { return nil }
        let k = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return k.isEmpty ? nil : k
    }
    static func setKey(_ ai: AIChoice, _ v: String?) {
        if ai == .claude { APIKeyStore.key = v; return }
        if let v = v, !v.isEmpty {
            try? v.write(to: url(ai), atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url(ai).path)
        } else {
            try? FileManager.default.removeItem(at: url(ai))
        }
    }

    /// Modèle utilisé (réglable dans la fenêtre de la clé, si le nom change chez OpenAI ou Google).
    static func defaultModel(_ ai: AIChoice) -> String {
        switch ai {
        case .claude: return ClaudeSession.model
        case .chatgpt: return "gpt-6.2-astra"
        case .gemini: return "gemini-3.8-flash"
        }
    }
    static func model(_ ai: AIChoice) -> String {
        let s = UserDefaults.standard.string(forKey: "VolumModele." + ai.rawValue)?.trimmingCharacters(in: .whitespaces) ?? ""
        return s.isEmpty ? defaultModel(ai) : s
    }
    static func setModel(_ ai: AIChoice, _ m: String) {
        let s = m.trimmingCharacters(in: .whitespaces)
        UserDefaults.standard.set(s == defaultModel(ai) ? nil : (s.isEmpty ? nil : s), forKey: "VolumModele." + ai.rawValue)
    }
    static func consoleHint(_ ai: AIChoice) -> String {
        switch ai {
        case .claude: return "console.anthropic.com → API Keys"
        case .chatgpt: return "platform.openai.com → API keys"
        case .gemini: return "aistudio.google.com → Get API key"
        }
    }
    static func placeholder(_ ai: AIChoice) -> String { ["claude": "sk-ant-…", "chatgpt": "sk-…", "gemini": "AIza…"][ai.rawValue] ?? "" }

    /// Outils au format OpenAI (Responses) et Gemini, à partir des outils de Claude.
    static var openAITools: [[String: Any]] {
        ClaudeSession.tools.map { ["type": "function", "name": $0["name"] ?? "", "description": $0["description"] ?? "", "parameters": $0["input_schema"] ?? [:]] }
    }
    static var geminiTools: [[String: Any]] {
        let decl = ClaudeSession.tools.map { t -> [String: Any] in
            var p = (t["input_schema"] as? [String: Any]) ?? [:]
            if (p["required"] as? [String])?.isEmpty == true { p["required"] = nil }
            return ["name": t["name"] ?? "", "description": t["description"] ?? "", "parameters": p]
        }
        return [["functionDeclarations": decl]]
    }

    /// Message d'erreur en français selon le code HTTP.
    static func failure(_ ai: AIChoice, _ code: Int, _ json: [String: Any]?, _ error: Error?) -> String {
        if let e = error { return "Pas de connexion à \(ai.name) : \(e.localizedDescription)" }
        let apiMsg = ((json?["error"] as? [String: Any])?["message"] as? String) ?? ""
        switch code {
        case 400 where apiMsg.lowercased().contains("api key"): return "Ta clé API \(ai.name) est refusée. Vérifie-la (bouton clé)."
        case 401, 403: return "Ta clé API \(ai.name) est refusée ou n'a pas accès. Vérifie-la (bouton clé). \(apiMsg)"
        case 402: return "Le compte de ta clé API \(ai.name) n'a plus de crédit. \(apiMsg)"
        case 404: return "Le modèle « \(model(ai)) » n'existe pas chez \(ai.company). Change-le dans la fenêtre de la clé. \(apiMsg)"
        case 429: return "Trop de demandes d'un coup, ou plus de crédit chez \(ai.company). Réessaie dans un instant. \(apiMsg)"
        case 500...599: return "\(ai.name) est surchargé. Réessaie dans un instant."
        default: return "Erreur \(code). \(apiMsg)"
        }
    }

    static func post(_ ai: AIChoice, url: String, headers: [String: String], body: [String: Any], done: @escaping (Result<[String: Any], AIError>) -> Void) {
        guard let u = URL(string: url) else { done(.failure(AIError("Adresse invalide."))); return }
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.timeoutInterval = 600
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: req) { data, response, error in
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let r: Result<[String: Any], AIError> = (error == nil && code == 200 && json != nil) ? .success(json!) : .failure(AIError(failure(ai, code, json, error)))
            DispatchQueue.main.async { done(r) }
        }.resume()
    }
}

struct AIError: Error { let text: String; init(_ t: String) { text = t } }

/// Une conversation avec ChatGPT ou Gemini par clé API, qui modifie le plan avec les outils de Volum.
final class AIKeyChat {
    let ai: AIChoice
    private unowned let session: ClaudeSession
    /// OpenAI : la réponse précédente (le serveur garde la conversation). Gemini : tout l'historique.
    private var previousID: String?
    private var contents: [[String: Any]] = []
    private var sentPhotos = Set<String>()

    init(_ ai: AIChoice, session: ClaudeSession) { self.ai = ai; self.session = session }
    func reset() { previousID = nil; contents = []; sentPhotos = [] }

    private func newPhotos() -> [String] {
        guard let plan = Editor.shared.plan else { return [] }
        var out: [String] = []
        for name in plan.photos where !sentPhotos.contains(name) {
            if let b64 = ClaudeSession.jpegBase64(Store.photosDir.appendingPathComponent(name)) { out.append(b64); sentPhotos.insert(name) }
        }
        return out
    }

    func send(_ text: String, key: String, onText: @escaping (String) -> Void, onChanges: @escaping (Int) -> Void, onDone: @escaping (String?) -> Void) {
        let ctx = "Plan actuel (JSON) :\n" + session.planContext()
        let photos = newPhotos()
        if ai == .gemini {
            var parts: [[String: Any]] = photos.map { ["inlineData": ["mimeType": "image/jpeg", "data": $0]] }
            parts += [["text": ctx], ["text": text]]
            contents.append(["role": "user", "parts": parts])
            gemini(key: key, turns: 0, changes: 0, onText: onText, onChanges: onChanges, onDone: onDone)
        } else {
            var content: [[String: Any]] = photos.map { ["type": "input_image", "image_url": "data:image/jpeg;base64," + $0] }
            content += [["type": "input_text", "text": ctx], ["type": "input_text", "text": text]]
            openAI(key: key, input: [["role": "user", "content": content]], turns: 0, changes: 0, onText: onText, onChanges: onChanges, onDone: onDone)
        }
    }

    // MARK: OpenAI (API Responses)

    private func openAI(key: String, input: [[String: Any]], turns: Int, changes: Int, onText: @escaping (String) -> Void,
                        onChanges: @escaping (Int) -> Void, onDone: @escaping (String?) -> Void) {
        var body: [String: Any] = ["model": AIKeys.model(.chatgpt), "instructions": ClaudeSession.system, "tools": AIKeys.openAITools, "input": input]
        if let p = previousID { body["previous_response_id"] = p }
        AIKeys.post(.chatgpt, url: "https://api.openai.com/v1/responses", headers: ["Authorization": "Bearer " + key], body: body) { [weak self] r in
            guard let self = self else { return }
            switch r {
            case .failure(let e): onDone(e.text)
            case .success(let resp):
                self.previousID = resp["id"] as? String
                let output = (resp["output"] as? [[String: Any]]) ?? []
                var results: [[String: Any]] = []
                var total = changes
                for o in output {
                    let type = o["type"] as? String ?? ""
                    if type == "message" {
                        for c in (o["content"] as? [[String: Any]]) ?? [] {
                            if let t = c["text"] as? String, !t.isEmpty { onText(t) }
                            if (c["type"] as? String) == "refusal", let t = c["refusal"] as? String { onText(t) }
                        }
                    } else if type == "function_call" {
                        let args = (o["arguments"] as? String).flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
                        let (ok, msg) = self.session.run(o["name"] as? String ?? "", args)
                        if ok { total += 1 }
                        results.append(["type": "function_call_output", "call_id": o["call_id"] as? String ?? "", "output": ok ? msg : "Erreur : " + msg])
                    }
                }
                if !results.isEmpty && turns < 10 {
                    onChanges(total)
                    self.openAI(key: key, input: results, turns: turns + 1, changes: total, onText: onText, onChanges: onChanges, onDone: onDone)
                } else {
                    let incomplete = (resp["status"] as? String) == "incomplete"
                    onDone(incomplete ? "La réponse a été coupée (trop longue)." : nil)
                }
            }
        }
    }

    // MARK: Gemini (generateContent)

    private func gemini(key: String, turns: Int, changes: Int, onText: @escaping (String) -> Void,
                        onChanges: @escaping (Int) -> Void, onDone: @escaping (String?) -> Void) {
        let body: [String: Any] = ["systemInstruction": ["parts": [["text": ClaudeSession.system]]], "tools": AIKeys.geminiTools, "contents": contents]
        let model = AIKeys.model(.gemini).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        AIKeys.post(.gemini, url: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent", headers: ["x-goog-api-key": key], body: body) { [weak self] r in
            guard let self = self else { return }
            switch r {
            case .failure(let e):
                if turns == 0, (self.contents.last?["role"] as? String) == "user" { self.contents.removeLast() }
                onDone(e.text)
            case .success(let resp):
                let cand = ((resp["candidates"] as? [[String: Any]]) ?? []).first
                guard let content = cand?["content"] as? [String: Any] else {
                    if turns == 0, (self.contents.last?["role"] as? String) == "user" { self.contents.removeLast() }
                    onDone("Gemini n'a pas pu répondre à cette demande.")
                    return
                }
                // on renvoie la réponse telle quelle (signatures de réflexion comprises)
                self.contents.append(content)
                var results: [[String: Any]] = []
                var total = changes
                for p in (content["parts"] as? [[String: Any]]) ?? [] {
                    if let t = p["text"] as? String, !t.isEmpty, p["thought"] as? Bool != true { onText(t) }
                    if let fc = p["functionCall"] as? [String: Any] {
                        let name = fc["name"] as? String ?? ""
                        let (ok, msg) = self.session.run(name, (fc["args"] as? [String: Any]) ?? [:])
                        if ok { total += 1 }
                        var fr: [String: Any] = ["name": name, "response": ok ? ["result": msg] : ["error": msg]]
                        if let id = fc["id"] { fr["id"] = id }
                        results.append(["functionResponse": fr])
                    }
                }
                if !results.isEmpty && turns < 10 {
                    onChanges(total)
                    self.contents.append(["role": "user", "parts": results])
                    self.gemini(key: key, turns: turns + 1, changes: total, onText: onText, onChanges: onChanges, onDone: onDone)
                } else {
                    onDone((cand?["finishReason"] as? String) == "MAX_TOKENS" ? "La réponse a été coupée (trop longue)." : nil)
                }
            }
        }
    }

    /// Test anti-plantage : outils convertis, réponses simulées des deux API appliquées au plan.
    static func selfTest(_ session: ClaudeSession) -> String? {
        let oa = AIKeys.openAITools, ge = AIKeys.geminiTools
        guard oa.count == ClaudeSession.tools.count, oa.allSatisfy({ $0["parameters"] is [String: Any] }),
              ((ge.first?["functionDeclarations"] as? [[String: Any]])?.count ?? 0) == ClaudeSession.tools.count else { return "outils" }
        guard JSONSerialization.isValidJSONObject(["tools": oa]), JSONSerialization.isValidJSONObject(["tools": ge]) else { return "JSON des outils" }
        for ai in [AIChoice.chatgpt, .gemini] { if AIKeys.model(ai).isEmpty { return "modèle " + ai.name } }
        return nil
    }
}
