// Cloud — comptes Volum et projets en ligne (v1.53). Même logique que web/js/cloud.js sur le site.
//
// L'app parle au « gardien » (cloud/worker.js, sur Cloudflare) ; lui range les projets dans le dépôt GitHub privé
// volum-projets : projets/<identifiant>/<Nom du projet>.volum. Les projets restent dans le dossier de l'ordi
// (Volum → Dossier de mes projets) : le cloud est une copie de plus, envoyée quelques secondes après chaque enregistrement.
// Un compte créé attend que l'administrateur (Marc) le valide.
import Cocoa
import CryptoKit

struct CloudAccount: Codable {
    var identifiant: String
    var nom: String
    var email: String?
    var statut: String
    var admin: Bool
    var cree: String?
    var valide: String?
}

struct CloudProject: Codable {
    var nom: String
    var taille: Int?
    var sha: String?
}

struct CloudError: Error {
    var code: String
    var message: String
}

enum Cloud {
    enum Status { case off, ok, sending, waiting, error }

    static let changed = Notification.Name("VolumCloudChanged")
    static let delay: TimeInterval = 8   // on attend un peu après une modification, pour ne pas envoyer à chaque trait

    // MARK: - Adresse et session

    /// Adresse du gardien : clé VolumCloudURL d'Info.plist (la même que le site), ou réglage « VolumCloudURL » pour tester.
    static var baseURL: String {
        let o = UserDefaults.standard.string(forKey: "VolumCloudURL") ?? ""
        let s = o.isEmpty ? (Bundle.main.infoDictionary?["VolumCloudURL"] as? String ?? "") : o
        return s.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }
    static var available: Bool { !baseURL.isEmpty && ProcessInfo.processInfo.environment["VOLUM_SMOKE"] == nil }

    struct Session: Codable { var jeton: String; var compte: CloudAccount }
    /// Gardée dans ~/Library/Application Support/Volum, lisible seulement par toi (comme les clés API).
    private static var sessionURL: URL { Store.supportDir.appendingPathComponent(".compte-volum") }
    private static var _session: Session??
    static var session: Session? {
        get {
            if let s = _session { return s }
            let s = (try? Data(contentsOf: sessionURL)).flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
            _session = .some(s)
            return s
        }
        set {
            _session = .some(newValue)
            if let v = newValue, let d = try? JSONEncoder().encode(v) {
                try? d.write(to: sessionURL, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: sessionURL.path)
            } else {
                try? FileManager.default.removeItem(at: sessionURL)
            }
            notify()
        }
    }
    static var connected: Bool { available && session != nil }
    static var account: CloudAccount? { session?.compte }

    private(set) static var status: Status = .off
    private(set) static var lastError = ""
    private(set) static var lastDate: Date?
    private(set) static var cloudList: [CloudProject]?

    private static func setStatus(_ s: Status, _ err: String = "") {
        status = s; lastError = err
        if s == .ok { lastDate = Date() }
        notify()
    }
    private static func notify() { NotificationCenter.default.post(name: changed, object: nil) }

    // MARK: - Petits outils

    /// Même règle que le gardien : pas de / ni de caractères cachés, 80 caractères au plus.
    static func cleanName(_ s: String) -> String {
        var n = s.precomposedStringWithCanonicalMapping
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        n = String(n.unicodeScalars.map { bad.contains($0) ? "-" : Character($0) })
        n = n.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        while n.hasPrefix(".") { n.removeFirst() }
        n = String(n.prefix(80)).trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "Projet" : n
    }

    /// Empreinte git d'un fichier (la même que celle que donne le dépôt) : rien n'est renvoyé si le cloud a déjà ce contenu.
    static func gitSha(_ d: Data) -> String {
        var all = Data("blob \(d.count)\0".utf8); all.append(d)
        return Insecure.SHA1.hash(data: all).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Appels au gardien

    private static func request(_ method: String, _ path: String, json: Any? = nil, raw: Data? = nil,
                                done: @escaping (Result<Data, CloudError>) -> Void) {
        guard available, let url = URL(string: baseURL + path) else {
            done(.failure(CloudError(code: "config", message: "Les comptes Volum ne sont pas encore ouverts."))); return
        }
        var r = URLRequest(url: url, timeoutInterval: 120)
        r.httpMethod = method
        if let t = session?.jeton { r.setValue("Bearer " + t, forHTTPHeaderField: "Authorization") }
        if let j = json { r.httpBody = try? JSONSerialization.data(withJSONObject: j); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let d = raw { r.httpBody = d; r.setValue("text/plain", forHTTPHeaderField: "Content-Type") }
        URLSession.shared.dataTask(with: r) { data, resp, err in
            DispatchQueue.main.async {
                guard let http = resp as? HTTPURLResponse, let data = data, err == nil else {
                    done(.failure(CloudError(code: "reseau", message: "Pas de connexion à internet (ou le cloud ne répond pas)."))); return
                }
                if (200..<300).contains(http.statusCode) { done(.success(data)); return }
                let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                if http.statusCode == 401 && path != "/connexion" { session = nil }
                done(.failure(CloudError(code: o?["erreur"] as? String ?? "http",
                                         message: o?["message"] as? String ?? "Erreur du cloud (\(http.statusCode)).")))
            }
        }.resume()
    }
    private static func decode<T: Decodable>(_ t: T.Type, _ r: Result<Data, CloudError>, key: String) -> Result<T, CloudError> {
        switch r {
        case .failure(let e): return .failure(e)
        case .success(let d):
            guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let v = o[key],
                  let vd = try? JSONSerialization.data(withJSONObject: v), let out = try? JSONDecoder().decode(T.self, from: vd) else {
                return .failure(CloudError(code: "format", message: "Réponse du cloud illisible."))
            }
            return .success(out)
        }
    }

    // MARK: - Compte

    /// Rend le statut du compte créé : « attente » (à valider par l'admin) ou « valide » (le tout premier compte = l'admin).
    static func signUp(identifiant: String, nom: String, email: String, motDePasse: String, done: @escaping (Result<String, CloudError>) -> Void) {
        request("POST", "/inscription", json: ["identifiant": identifiant, "nom": nom, "email": email, "motDePasse": motDePasse]) { r in
            switch r {
            case .failure(let e): done(.failure(e))
            case .success(let d):
                let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
                if let t = o?["jeton"] as? String, case .success(let c) = decode(CloudAccount.self, r, key: "compte") {
                    session = Session(jeton: t, compte: c); syncAll()
                }
                done(.success(o?["statut"] as? String ?? "attente"))
            }
        }
    }
    static func logIn(_ id: String, _ pw: String, done: @escaping (CloudError?) -> Void) {
        request("POST", "/connexion", json: ["identifiant": id, "motDePasse": pw]) { r in
            let c = decode(CloudAccount.self, r, key: "compte")
            switch (r, c) {
            case (.success(let d), .success(let acc)):
                let t = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["jeton"] as? String ?? ""
                session = Session(jeton: t, compte: acc)
                syncAll()
                done(nil)
            case (.failure(let e), _), (_, .failure(let e)): done(e)
            }
        }
    }
    static func logOut() { session = nil; cloudList = nil; setStatus(.off) }
    static func refreshAccount() {
        request("GET", "/compte") { r in
            if case .success(let c) = decode(CloudAccount.self, r, key: "compte"), var s = session { s.compte = c; session = s }
        }
    }
    static func changePassword(_ old: String, _ new: String, done: @escaping (CloudError?) -> Void) {
        request("POST", "/motdepasse", json: ["ancien": old, "nouveau": new]) { r in if case .failure(let e) = r { done(e) } else { done(nil) } }
    }
    static func adminAccounts(_ done: @escaping (Result<[CloudAccount], CloudError>) -> Void) {
        request("GET", "/admin/comptes") { done(decode([CloudAccount].self, $0, key: "comptes")) }
    }
    static func adminSet(_ id: String, _ statut: String, done: @escaping (CloudError?) -> Void) {
        let p = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        request("POST", "/admin/comptes/" + p, json: ["statut": statut]) { r in if case .failure(let e) = r { done(e) } else { done(nil) } }
    }

    // MARK: - Projets

    private static func path(_ name: String) -> String {
        "/projets/" + (name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name)
    }
    static func listProjects(_ done: @escaping (Result<[CloudProject], CloudError>) -> Void) {
        request("GET", "/projets") { r in
            let l = decode([CloudProject].self, r, key: "projets")
            if case .success(let list) = l { cloudList = list; notify() }
            done(l)
        }
    }
    static func deleteProject(_ name: String, done: @escaping (CloudError?) -> Void) {
        request("DELETE", path(name)) { r in
            if case .failure(let e) = r { done(e); return }
            cloudList?.removeAll { $0.nom == name }
            notify(); done(nil)
        }
    }
    /// Télécharge un projet du cloud et l'ouvre (il est rangé dans le dossier de tes projets, comme les autres).
    static func openFromCloud(_ name: String) {
        request("GET", path(name)) { r in
            switch r {
            case .failure(let e): MarcUpdater.showAlert("Ouverture impossible", e.message)
            case .success(let d):
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".volum")
                do { try d.write(to: url) } catch { MarcUpdater.showAlert("Ouverture impossible", error.localizedDescription); return }
                if let dir = VolumFormat.open(url, as: name) { names[dir.lastPathComponent] = name }
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    // MARK: - Dossier de l'ordi ↔ nom dans le cloud

    /// Nom de dossier du projet → nom du fichier dans le cloud (souvent le même ; « Nom 2 » si le cloud avait déjà ce nom).
    static var names: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "VolumCloudNoms") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "VolumCloudNoms") }
    }
    private static var toDelete = Set<String>()

    static func cloudName(forFolder folder: String) -> String {
        if let n = names[folder] { return n }
        let base = cleanName(folder)
        let local = Set(Store.listProjects().map(\.lastPathComponent))
        var taken = Set(names.filter { $0.key != folder && local.contains($0.key) }.values)
        // un projet d'un autre appareil qui porte déjà ce nom : on ne l'écrase pas
        for c in cloudList ?? [] where !toDelete.contains(c.nom) { taken.insert(c.nom) }
        var n = base, k = 2
        while taken.contains(n) { n = cleanName("\(base) \(k)"); k += 1 }
        return n
    }

    /// Les projets du cloud qui ne sont pas dans le dossier de cet ordi.
    static var cloudOnly: [CloudProject] {
        let local = Set(Store.listProjects().map(\.lastPathComponent))
        let here = Set(names.filter { local.contains($0.key) }.values)
        return (cloudList ?? []).filter { !here.contains($0.nom) }
    }

    // MARK: - Envoi automatique après chaque enregistrement

    private static var pending: [URL: Int] = [:]   // dossier → nombre de changements
    private static var timer: Timer?
    private static var busy = false

    /// Appelé par Store.save : le projet ouvert partira dans le cloud dans quelques secondes.
    static func projectSaved() {
        guard connected else { return }
        let run = {
            pending[Store.currentDir.standardizedFileURL, default: 0] += 1
            if status != .sending { setStatus(.waiting) }
            schedule(delay)
        }
        if Thread.isMainThread { run() } else { DispatchQueue.main.async(execute: run) }
    }
    /// Appelé par Store.rename : le fichier du cloud suit le nouveau nom.
    static func renamed(from old: String, to new: String) {
        var n = names
        if let c = n.removeValue(forKey: old) { toDelete.insert(c); names = n }
        projectSaved()
    }
    private static func schedule(_ s: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { _ in flush() }
    }

    /// Envoie maintenant ce qui attend.
    static func flush(_ done: (() -> Void)? = nil) {
        timer?.invalidate()
        guard connected, !busy else { done?(); return }
        guard !pending.isEmpty || !toDelete.isEmpty else { done?(); return }
        busy = true
        setStatus(.sending)
        let go = {
            sendNext { err in
                busy = false
                if let e = err {
                    if e.code == "session" { setStatus(.off, e.message) } else { setStatus(.error, e.message); schedule(60) }   // nouvel essai dans une minute
                } else {
                    setStatus(.ok)
                    if !pending.isEmpty { schedule(delay) }
                }
                done?()
            }
        }
        if cloudList == nil { listProjects { _ in go() } } else { go() }
    }

    private static func sendNext(_ done: @escaping (CloudError?) -> Void) {
        guard let first = pending.first else {
            // projets renommés : on retire l'ancien fichier du cloud (il reste dans l'historique)
            let keep = Set(names.values)
            guard let old = toDelete.first(where: { !keep.contains($0) }) else { toDelete.removeAll(); done(nil); return }
            deleteProject(old) { _ in toDelete.remove(old); sendNext(done) }
            return
        }
        let dir = first.key
        guard FileManager.default.fileExists(atPath: dir.appendingPathComponent("projet.json").path),
              let d = try? Data(contentsOf: dir.appendingPathComponent("projet.json")),
              let project = try? JSONDecoder().decode(Project.self, from: d) else {
            pending[dir] = nil; sendNext(done); return
        }
        let gen = first.value
        let folder = dir.lastPathComponent
        let name = cloudName(forFolder: folder)
        guard let data = try? VolumFormat.data(project, name: folder, photosDir: dir.appendingPathComponent("Photos"), embedObjects: true) else {
            pending[dir] = nil; sendNext(done); return
        }
        let sha = gitSha(data)
        let finish = {
            if pending[dir] == gen { pending[dir] = nil }   // (s'il a encore changé pendant l'envoi, il repartira)
            var n = names; n[folder] = name; names = n
            sendNext(done)
        }
        if cloudList?.first(where: { $0.nom == name })?.sha == sha && names[folder] == name { finish(); return }
        request("PUT", path(name), raw: Data(data.base64EncodedString().utf8)) { r in
            switch r {
            case .failure(let e): done(e)
            case .success(let d):
                let newSha = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["sha"] as? String ?? sha
                if let i = cloudList?.firstIndex(where: { $0.nom == name }) { cloudList?[i].sha = newSha }
                else { cloudList = (cloudList ?? []) + [CloudProject(nom: name, taille: data.count, sha: newSha)] }
                finish()
            }
        }
    }

    /// À la connexion : envoie tous les projets de l'ordi qui ne sont pas encore (ou plus) à jour dans le cloud.
    static func syncAll(_ done: (() -> Void)? = nil) {
        guard connected else { done?(); return }
        listProjects { r in
            guard case .success = r else { done?(); return }
            for dir in Store.listProjects() {
                let folder = dir.lastPathComponent
                if let n = names[folder], let c = cloudList?.first(where: { $0.nom == n }), let sha = c.sha,
                   let d = try? Data(contentsOf: dir.appendingPathComponent("projet.json")),
                   let p = try? JSONDecoder().decode(Project.self, from: d),
                   let data = try? VolumFormat.data(p, name: folder, photosDir: dir.appendingPathComponent("Photos"), embedObjects: true),
                   gitSha(data) == sha { continue }
                pending[dir.standardizedFileURL, default: 0] += 1
            }
            flush(done)
        }
    }

    /// Petit texte d'état (fenêtre « Mon compte »).
    static var statusText: String {
        if !available { return "Les comptes Volum arrivent bientôt." }
        if !connected { return "Connecte-toi pour garder tes projets dans le cloud." }
        switch status {
        case .ok:
            let f = DateFormatter(); f.locale = Locale(identifier: "fr_FR"); f.timeStyle = .short
            return "Enregistré dans le cloud" + (lastDate.map { " à " + f.string(from: $0) } ?? "") + "."
        case .sending: return "Envoi vers le cloud…"
        case .waiting: return "Sera envoyé dans le cloud dans quelques secondes."
        case .error: return "Pas envoyé dans le cloud : \(lastError) Nouvel essai dans une minute."
        case .off: return "Connecté au cloud."
        }
    }
}

// MARK: - Fenêtre « Mon compte Volum »

/// Se connecter, créer un compte ; et pour l'administrateur, valider les comptes en attente.
final class AccountWindow: NSObject, NSWindowDelegate {
    static var shared: AccountWindow?
    static func show() {
        if shared == nil { shared = AccountWindow() }
        shared?.render()
        shared?.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    let window: NSWindow
    private var tab = 0          // 0 = se connecter, 1 = créer un compte
    private let message = NSTextField(wrappingLabelWithString: "")
    private var observer: NSObjectProtocol?

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 400), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Mon compte Volum"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        observer = NotificationCenter.default.addObserver(forName: Cloud.changed, object: nil, queue: .main) { [weak self] _ in
            guard let self = self, self.window.isVisible, self.statusLabel != nil else { return }
            self.statusLabel?.stringValue = Cloud.statusText
        }
    }
    private weak var statusLabel: NSTextField?

    private func label(_ s: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = Palette.ink) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = .systemFont(ofSize: size, weight: weight); l.textColor = color
        l.preferredMaxLayoutWidth = 432
        return l
    }
    private func button(_ title: String, primary: Bool = false, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .rounded
        if primary { b.keyEquivalent = "\r" }
        return b
    }
    private func say(_ s: String, ok: Bool = false) {
        message.stringValue = s
        message.textColor = ok ? Palette.dim : .systemRed
    }

    private var idField = NSTextField()
    private var pwField = NSSecureTextField()
    private var nameField = NSTextField()
    private var mailField = NSTextField()

    func render() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        message.stringValue = ""
        message.font = .systemFont(ofSize: 12)
        message.preferredMaxLayoutWidth = 432
        statusLabel = nil

        if !Cloud.available {
            stack.addArrangedSubview(label("Comptes Volum", size: 17, weight: .bold))
            stack.addArrangedSubview(label("Les comptes et le cloud arrivent bientôt. En attendant, tes projets restent dans le dossier de tes projets (Volum → Dossier de mes projets).", color: Palette.dim))
            stack.addArrangedSubview(button("OK", primary: true, #selector(closeWindow)))
        } else if !Cloud.connected {
            stack.addArrangedSubview(label("Mon compte Volum", size: 17, weight: .bold))
            stack.addArrangedSubview(label("Avec un compte, chaque projet est gardé dans le dossier de tes projets et dans ton cloud Volum : tu le retrouves sur le site, sur un autre Mac, et tu ne le perds plus.", color: Palette.dim))
            let seg = NSSegmentedControl(labels: ["Se connecter", "Créer un compte"], trackingMode: .selectOne, target: self, action: #selector(switchTab(_:)))
            seg.selectedSegment = tab
            stack.addArrangedSubview(seg)
            idField = NSTextField(); idField.placeholderString = "Identifiant (ex. lea.martin)"; idField.contentType = .username
            pwField = NSSecureTextField(); pwField.placeholderString = tab == 0 ? "Mot de passe" : "Mot de passe (8 caractères ou plus)"
            if tab == 0 { pwField.contentType = .password }
            nameField = NSTextField(); nameField.placeholderString = "Ton nom (Prénom Nom)"
            mailField = NSTextField(); mailField.placeholderString = "E-mail (facultatif)"
            let fields: [NSTextField] = tab == 0 ? [idField, pwField] : [nameField, idField, mailField, pwField]
            for f in fields { f.translatesAutoresizingMaskIntoConstraints = false; f.widthAnchor.constraint(equalToConstant: 432).isActive = true; stack.addArrangedSubview(f) }
            if tab == 1 { stack.addArrangedSubview(label("Ton compte sera actif quand l'administrateur l'aura validé.", size: 12, color: Palette.dim)) }
            stack.addArrangedSubview(message)
            let row = NSStackView(views: [button("Fermer", #selector(closeWindow)), button(tab == 0 ? "Se connecter" : "Créer mon compte", primary: true, #selector(submit))])
            stack.addArrangedSubview(row)
            DispatchQueue.main.async { self.window.makeFirstResponder(fields.first) }
        } else if let c = Cloud.account {
            let head = NSStackView(views: [label(c.nom, size: 17, weight: .bold), label(c.identifiant + (c.admin ? " · administrateur" : ""), size: 12, color: Palette.dim)])
            head.orientation = .vertical; head.alignment = .leading; head.spacing = 2
            stack.addArrangedSubview(head)
            let st = label(Cloud.statusText, color: Palette.dim); statusLabel = st
            stack.addArrangedSubview(st)
            stack.addArrangedSubview(label("Tes projets sont gardés dans le dossier de tes projets sur ce Mac et dans ton cloud Volum.", size: 12, color: Palette.dim))
            let row = NSStackView(views: [button("Tout envoyer maintenant", #selector(sendAll)), button("Changer le mot de passe", #selector(changePassword)), button("Se déconnecter", #selector(logOut))])
            stack.addArrangedSubview(row)
            stack.addArrangedSubview(message)
            if c.admin {
                stack.addArrangedSubview(label("Comptes à valider", size: 13, weight: .semibold))
                let list = NSStackView(); list.orientation = .vertical; list.alignment = .leading; list.spacing = 8
                list.addArrangedSubview(label("Chargement des comptes…", size: 12, color: Palette.dim))
                stack.addArrangedSubview(list)
                loadAccounts(into: list, me: c.identifiant)
            }
            stack.addArrangedSubview(button("OK", primary: true, #selector(closeWindow)))
            Cloud.refreshAccount()
        }
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
    }

    private var adminRows: [String: CloudAccount] = [:]
    private func loadAccounts(into list: NSStackView, me: String) {
        Cloud.adminAccounts { [weak self] r in
            guard let self = self else { return }
            list.arrangedSubviews.forEach { $0.removeFromSuperview() }
            switch r {
            case .failure(let e): list.addArrangedSubview(self.label(e.message, size: 12, color: Palette.dim))
            case .success(let all):
                let others = all.filter { $0.identifiant != me }
                if others.isEmpty { list.addArrangedSubview(self.label("Personne d'autre n'a encore de compte.", size: 12, color: Palette.dim)) }
                let words = ["attente": "en attente", "valide": "validé", "refuse": "refusé"]
                for a in others {
                    self.adminRows[a.identifiant] = a
                    let mail = (a.email ?? "").isEmpty ? "" : " · " + (a.email ?? "")
                    let detail = a.identifiant + mail + " · " + (words[a.statut] ?? a.statut)
                    let info = NSStackView(views: [self.label(a.nom, weight: .semibold), self.label(detail, size: 12, color: Palette.dim)])
                    info.orientation = .vertical; info.alignment = .leading; info.spacing = 1
                    info.setContentHuggingPriority(.defaultLow, for: .horizontal)
                    var views: [NSView] = [info]
                    if a.statut != "valide" {
                        let b = NSButton(title: "Valider", target: self, action: #selector(self.validate(_:))); b.identifier = NSUserInterfaceItemIdentifier(a.identifiant); b.bezelColor = Palette.accent
                        views.append(b)
                    }
                    if a.statut != "refuse" {
                        let b = NSButton(title: a.statut == "valide" ? "Retirer l'accès" : "Refuser", target: self, action: #selector(self.refuse(_:))); b.identifier = NSUserInterfaceItemIdentifier(a.identifiant)
                        views.append(b)
                    }
                    let row = NSStackView(views: views)
                    row.translatesAutoresizingMaskIntoConstraints = false
                    row.widthAnchor.constraint(equalToConstant: 432).isActive = true
                    list.addArrangedSubview(row)
                }
            }
            if let v = self.window.contentView { self.window.setContentSize(v.fittingSize) }
        }
    }
    private func setStatus(_ sender: NSButton, _ statut: String) {
        guard let id = sender.identifier?.rawValue, let a = adminRows[id] else { return }
        sender.isEnabled = false
        Cloud.adminSet(id, statut) { [weak self] e in
            guard let self = self else { return }
            self.render()
            if let e = e { self.say(e.message) } else { self.say("\(a.nom) : \(statut == "valide" ? "compte validé" : "accès retiré").", ok: true) }
        }
    }
    @objc private func validate(_ sender: NSButton) { setStatus(sender, "valide") }
    @objc private func refuse(_ sender: NSButton) { setStatus(sender, "refuse") }

    @objc private func switchTab(_ sender: NSSegmentedControl) { tab = sender.selectedSegment; render() }
    @objc private func closeWindow() { window.orderOut(nil) }
    @objc private func submit() {
        let id = idField.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        let pw = pwField.stringValue
        if tab == 0 {
            say("Connexion…", ok: true)
            Cloud.logIn(id, pw) { [weak self] e in
                if let e = e { self?.say(e.message) } else { self?.render() }
            }
        } else {
            say("Création du compte…", ok: true)
            Cloud.signUp(identifiant: id, nom: nameField.stringValue.trimmingCharacters(in: .whitespaces), email: mailField.stringValue.trimmingCharacters(in: .whitespaces), motDePasse: pw) { [weak self] r in
                guard let self = self else { return }
                switch r {
                case .failure(let e): self.say(e.message)
                case .success(let st):
                    if st == "valide" { self.render(); return }
                    self.tab = 0; self.render()
                    self.say("Compte créé. Il attend maintenant la validation de l'administrateur : tu pourras te connecter dès qu'il sera validé.", ok: true)
                    self.window.setContentSize(self.window.contentView?.fittingSize ?? self.window.frame.size)
                }
            }
        }
    }
    @objc private func sendAll() {
        say("Envoi de tous tes projets…", ok: true)
        Cloud.syncAll { [weak self] in
            if Cloud.status == .error { self?.say(Cloud.lastError) } else { self?.say("Tout est dans le cloud.", ok: true) }
        }
    }
    @objc private func logOut() { Cloud.logOut(); tab = 0; render() }
    @objc private func changePassword() {
        let a = NSAlert()
        a.messageText = "Changer le mot de passe"
        let old = NSSecureTextField(frame: NSRect(x: 0, y: 30, width: 260, height: 24)); old.placeholderString = "Mot de passe actuel"
        let new = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24)); new.placeholderString = "Nouveau (8 caractères ou plus)"
        let v = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 54)); v.addSubview(old); v.addSubview(new)
        a.accessoryView = v
        a.addButton(withTitle: "Changer"); a.addButton(withTitle: "Annuler")
        a.window.initialFirstResponder = old
        guard a.runModal() == .alertFirstButtonReturn else { return }
        Cloud.changePassword(old.stringValue, new.stringValue) { [weak self] e in
            if let e = e { self?.say(e.message) } else { self?.say("Mot de passe changé.", ok: true) }
        }
    }
}
