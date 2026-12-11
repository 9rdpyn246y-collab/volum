// ClaudeWeb — parler à Claude sans clé API : Volum prépare la question avec tout le plan,
// la copie et ouvre claude.ai (abonnement Claude, sans frais en plus). Claude répond avec un bloc ```volum
// (liste d'actions JSON) ; « Appliquer la réponse » relit ce bloc et modifie le plan.
import Cocoa

enum ClaudeWeb {
    /// Au-delà, le lien ne pré-remplit plus la question : il faut la coller (⌘V).
    static let maxURL = 14000

    /// Les actions possibles, décrites à partir des outils de l'API (mêmes noms, mêmes paramètres).
    static var actionsHelp: String {
        var lines: [String] = []
        for tool in ClaudeSession.tools {
            guard let name = tool["name"] as? String, let schema = tool["input_schema"] as? [String: Any],
                  let props = schema["properties"] as? [String: Any] else { continue }
            let required = Set((schema["required"] as? [String]) ?? [])
            let params = props.keys.sorted { (required.contains($0) ? 0 : 1, $0) < (required.contains($1) ? 0 : 1, $1) }.map { k -> String in
                var p = required.contains(k) ? k : k + "?"
                if k != "modele", let e = (props[k] as? [String: Any])?["enum"] as? [String] { p += " (" + e.joined(separator: "|") + ")" }
                if k == "modele" { p += " (id du catalogue)" }
                return p
            }
            lines.append("- \(name) : \((tool["description"] as? String) ?? "") Paramètres : \(params.joined(separator: ", ")).")
        }
        return lines.joined(separator: "\n")
    }

    /// Le texte à coller dans claude.ai : consignes, actions possibles, plan en JSON, question.
    static func prompt(_ session: ClaudeSession, question: String, photos: Int) -> String {
        var s = """
        Je dessine un plan dans Volum, une app de plans et de 3D (Mac). Réponds en français, simplement, et tutoie-moi.
        Aide-moi à aménager : conseils, dimensions, circulation.

        \(ClaudeSession.rules)

        Si tu proposes de modifier le plan, termine ta réponse par UN bloc de code ```volum qui contient une liste JSON d'actions. Je le colle dans Volum (bouton « Appliquer la réponse ») et le plan se met à jour. Exemple :
        ```volum
        [{"action": "ajouter_meuble", "modele": "bureau", "x": 120, "y": 40, "rotation": 0},
         {"action": "ajouter_element", "type": "prise", "wall_id": "1a2b3c4d", "t": 80}]
        ```
        Actions possibles (le « ? » veut dire facultatif) :
        \(actionsHelp)
        """
        if photos > 0 {
            s += "\n\nJe joins \(photos == 1 ? "une photo" : "\(photos) photos") de la pièce : sers-t'en pour repérer les meubles, les fenêtres, les prises et les dimensions probables."
        }
        if ScanGuide.asked(question) || (Editor.shared.plan?.walls.isEmpty ?? true) { s += "\n\n" + ScanGuide.text }
        else { s += "\n" + ScanGuide.hint }
        s += "\n\nPlan actuel (JSON) :\n" + session.planContext()
        s += "\n\nMa question : " + question
        return s
    }

    /// Le texte pour relever les vraies couleurs sur les photos (à glisser dans claude.ai).
    static func colorsPrompt(photos: Int) -> String {
        let plan = Editor.shared.plan
        let list = (plan?.furniture ?? []).map { "\(String($0.id.uuidString.prefix(8)).lowercased()) : \($0.name), \(safeInt($0.width)) × \(safeInt($0.depth)) × \(safeInt($0.height)) cm" }
        return """
        Je fais le plan de ma pièce dans Volum (app de plans et de 3D). Je t'envoie \(photos > 0 ? "\(photos) photos" : "des photos") de la pièce.
        Relève les vraies couleurs : la couleur des murs, le revêtement et la couleur du sol, et la couleur de chaque meuble ci-dessous que tu reconnais.
        Corrige la lumière et les ombres : donne la teinte réelle de la matière, comme sur un nuancier. Réponds en français, simplement, et tutoie-moi.

        Meubles du plan (id = 8 premiers caractères) :
        \(list.isEmpty ? "(aucun)" : list.joined(separator: "\n"))

        Termine ta réponse par UN bloc de code ```volum que je recolle dans Volum, exactement de cette forme :
        ```volum
        [{"action": "couleurs_reelles", "murs": "#RRGGBB", "sol_type": "\(Materials.floors.first?.id ?? "parquet-clair")", "sol_couleur": "#RRGGBB",
          "meubles": [{"id": "1a2b3c4d", "couleur": "#RRGGBB"}], "remarques": "…"}]
        ```
        sol_type au choix : \(Materials.floors.map(\.id).joined(separator: ", ")).
        """
    }

    /// Couleurs via claude.ai : copie la demande, ouvre claude.ai et montre les photos à y glisser.
    @discardableResult
    static func askColors() -> Bool {
        let photos = Editor.shared.plan?.photos ?? []
        let text = colorsPrompt(photos: photos.count)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        let l = link(for: text)
        if ProcessInfo.processInfo.environment["VOLUM_SMOKE"] == nil {
            open(l.url)
            if !photos.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(photos.map { Store.photosDir.appendingPathComponent($0) }) }
        }
        return l.prefilled
    }

    /// L'app Claude si elle est installée (lien claude://), sinon claude.ai dans la fenêtre Claude de Volum.
    static func open(_ url: URL) {
        if url.scheme == "https" { ClaudeWindow.shared.load(url) } else { NSWorkspace.shared.open(url) }
    }

    /// Le lien qui ouvre une nouvelle conversation, la question déjà écrite si elle n'est pas trop longue.
    /// L'app Claude (si elle est installée) est préférée au navigateur.
    static func link(for text: String) -> (url: URL, prefilled: Bool) { AIChoice.current.link(for: text, maxURL: maxURL) }

    /// Les étapes à lire avant d'ouvrir l'IA (v1.42) : rien ne s'ouvre avant « J'ai compris ».
    /// Rend faux si on revient en arrière. « Ne plus afficher ces étapes » est gardé (UserDefaults VolumEtapesIAMasquees).
    static func confirmSteps(_ steps: [String]) -> Bool {
        let key = "VolumEtapesIAMasquees"
        if UserDefaults.standard.bool(forKey: key) || ProcessInfo.processInfo.environment["VOLUM_SMOKE"] != nil { return true }
        let ai = AIChoice.current
        let a = NSAlert()
        a.messageText = "Avant d'ouvrir \(ai.name)"
        a.informativeText = "Prends le temps de lire : voilà ce qui va se passer.\n\n"
            + steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n\n")
        a.addButton(withTitle: "J'ai compris, ouvrir \(ai.name)")
        a.addButton(withTitle: "Retour")
        a.showsSuppressionButton = true
        a.suppressionButton?.title = "Ne plus afficher ces étapes"
        guard a.runModal() == .alertFirstButtonReturn else { return false }
        if a.suppressionButton?.state == .on { UserDefaults.standard.set(true, forKey: key) }
        return true
    }

    /// Les étapes de « Demander à … » sans clé API.
    static func askSteps(_ session: ClaudeSession, question: String, photos: Int, colors: Bool = false) -> [String] {
        let ai = AIChoice.current
        let filled = link(for: colors ? colorsPrompt(photos: photos) : prompt(session, question: question, photos: photos)).prefilled
        var s = [filled ? "\(ai.name) s'ouvre dans une fenêtre à côté, avec \(colors ? "la demande des couleurs" : "ta question et tout ton plan") déjà écrits."
                        : "\(ai.name) s'ouvre dans une fenêtre à côté. \(colors ? "La demande est copiée" : "Ta question et ton plan sont copiés") : clique dans la case de message et colle (⌘V).",
                 "Connecte-toi à \(ai.name) la première fois, puis envoie."]
        if photos > 0 { s.append("Glisse les photos de la pièce dans la conversation : j'ouvre leur dossier dans le Finder.") }
        else if colors { s.append("Glisse quelques photos de ta pièce dans la conversation.") }
        s.append("Quand \(ai.name) a répondu, clique « Appliquer au plan » en haut de sa fenêtre (ou copie sa réponse et clique « Appliquer la réponse de \(ai.name) » dans le panneau).")
        s.append("Tout s'annule en un clic : « Annuler les changements » ou ⌘Z.")
        return s
    }

    /// Copie la question complète et ouvre claude.ai. Rend vrai si la question est déjà écrite dans claude.ai.
    @discardableResult
    static func ask(_ session: ClaudeSession, question: String, photos: Int) -> Bool {
        let text = prompt(session, question: question, photos: photos)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        let l = link(for: text)
        if ProcessInfo.processInfo.environment["VOLUM_SMOKE"] == nil { open(l.url) }
        return l.prefilled
    }

    /// Les actions trouvées dans la réponse de Claude : bloc ```volum (ou ```json), ou liste JSON collée seule.
    static func actions(in text: String) -> [[String: Any]]? {
        var candidates: [String] = []
        for fence in ["```volum", "```json", "```"] {
            var rest = Substring(text)
            while let start = rest.range(of: fence) {
                let after = rest[start.upperBound...]
                guard let end = after.range(of: "```") else { break }
                candidates.append(String(after[..<end.lowerBound]))
                rest = after[end.upperBound...]
            }
        }
        candidates.append(text)
        for c in candidates {
            var body = c.trimmingCharacters(in: .whitespacesAndNewlines)
            if let nl = body.firstIndex(of: "\n"), !body.hasPrefix("["), !body.hasPrefix("{") { body = String(body[body.index(after: nl)...]) }
            // guillemets typographiques éventuels (copie depuis une page)
            body = body.replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"")
            guard let data = body.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) else { continue }
            var list: [[String: Any]] = []
            if let a = json as? [[String: Any]] { list = a }
            else if let d = json as? [String: Any] { list = (d["actions"] as? [[String: Any]]) ?? (d["action"] != nil ? [d] : []) }
            list = list.filter { $0["action"] is String }
            if !list.isEmpty { return list }
        }
        return nil
    }

    /// Applique les actions en une seule étape annulable. Rend le nombre d'actions réussies et les erreurs.
    static func apply(_ list: [[String: Any]], with session: ClaudeSession) -> (done: Int, errors: [String]) {
        Editor.shared.snapshot()
        session.author = Editor.aiAuthor()
        defer { session.author = Editor.aiAuthor("Claude") }
        var done = 0
        var errors: [String] = []
        for var a in list {
            guard let name = a.removeValue(forKey: "action") as? String else { continue }
            if name == "couleurs_reelles" {
                var msg = ""
                Editor.shared.acting(as: session.author) { msg = RealColors.apply(a, undoable: false) }
                if msg.hasPrefix("Couleurs reprises") { done += 1 } else { errors.append(msg) }
                continue
            }
            let (ok, msg) = session.run(name, a)
            if ok { done += 1 } else { errors.append("\(name) : \(msg)") }
        }
        return (done, errors)
    }

    /// Test anti-plantage : la question est bien construite et une réponse type est appliquée puis annulée.
    static func selfTest(_ session: ClaudeSession) -> Bool {
        guard let plan = Editor.shared.plan, let wall = plan.walls.first, let model = Catalog.models.first else { return false }
        let p = prompt(session, question: "Où mettre le bureau ?", photos: 0)
        guard p.contains("```volum"), p.contains("Où mettre le bureau ?"), p.contains("ajouter_element") else { return false }
        _ = link(for: p)
        let wid = String(wall.id.uuidString.prefix(8)).lowercased()
        let reply = """
        Je te propose de mettre le bureau sous la fenêtre.
        ```volum
        [{"action": "ajouter_meuble", "modele": "\(model.id)", "x": \(wall.a.x + 50), "y": \(wall.a.y + 50)},
         {"action": "ajouter_element", "type": "prise", "wall_id": "\(wid)", "t": 30},
         {"action": "inconnue"}]
        ```
        """
        guard let list = actions(in: reply), list.count == 3 else { return false }
        let n0 = plan.furniture.count, i0 = plan.items.count
        let r = apply(list, with: session)
        let after = Editor.shared.plan
        print("SMOKE claude.ai : \(p.count) caractères, \(r.done) actions, \(r.errors.count) erreur(s)")
        guard r.done == 2, r.errors.count == 1, after?.furniture.count == n0 + 1, after?.items.count == i0 + 1 else { return false }
        Editor.shared.undo()
        guard Editor.shared.plan?.furniture.count == n0, Editor.shared.plan?.items.count == i0 else { return false }
        // couleurs
        guard colorsPrompt(photos: 2).contains("couleurs_reelles"),
              let cl = actions(in: "Voilà :\n```volum\n[{\"action\": \"couleurs_reelles\", \"murs\": \"#e8e2d6\", \"sol_couleur\": \"#8a5a3c\", \"remarques\": \"ok\"}]\n```") else { return false }
        let rc = apply(cl, with: session)
        let wc = Editor.shared.plan?.wallColor
        Editor.shared.undo()
        return rc.done == 1 && wc == "#E8E2D6"
    }
}
