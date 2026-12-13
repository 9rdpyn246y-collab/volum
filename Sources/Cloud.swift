// Cloud — comptes Volum et projets en ligne (v1.53). Même logique que web/js/cloud.js sur le site.
//
// L'app parle au « gardien » (cloud/worker.js, sur Cloudflare) ; lui range les projets dans le dépôt GitHub privé
// volum-projets : projets/<identifiant>/<Nom du projet>.volum. Les projets restent dans le dossier de l'ordi
// (Volum → Dossier de mes projets) : le cloud est une copie de plus, envoyée quelques secondes après chaque enregistrement.
// v1.55 : les comptes sont créés par l'administrateur (Marc) ou le gérant d'une entreprise, avec un mot de passe
// provisoire ; on se connecte avec son e-mail. Les pages du compte (profil, Mon entreprise, Administration, fiche du
// projet et partage) sont celles du site : web/js/admin.js, dans un WKWebView (AdminWindow).
import Cocoa
import CryptoKit
import WebKit
import UniformTypeIdentifiers

struct CloudAccount: Codable {
    var identifiant: String
    var nom: String
    var email: String?
    var statut: String
    var admin: Bool
    var cree: String?
    var valide: String?
    var role: String?
    var entreprise: String?
    var doitChanger: Bool?
}

struct CloudCompany: Codable {
    var id: String
    var nom: String
    var logo: String?
}

/// Un projet qu'un collègue partage avec moi (v1.55).
struct CloudShared: Codable {
    var proprio: String
    var nomProprio: String?
    var nom: String
    var droit: String
    var taille: Int?
    var sha: String?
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

    struct Session: Codable { var jeton: String; var compte: CloudAccount; var entreprise: CloudCompany? }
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
    /// Connecté avec un mot de passe provisoire : il faut d'abord choisir le sien.
    static var mustChange: Bool { connected && account?.doitChanger == true }

    private(set) static var status: Status = .off
    private(set) static var lastError = ""
    private(set) static var lastDate: Date?
    private(set) static var cloudList: [CloudProject]?
    private(set) static var sharedList: [CloudShared] = []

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
                                response: ((HTTPURLResponse) -> Void)? = nil,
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
                if (200..<300).contains(http.statusCode) { response?(http); done(.success(data)); return }
                let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                if http.statusCode == 401 && path != "/connexion" { session = nil }
                done(.failure(CloudError(code: o?["erreur"] as? String ?? "http",
                                         message: o?["message"] as? String ?? "Erreur du cloud (\(http.statusCode)).")))
            }
        }.resume()
    }
    static func decode<T: Decodable>(_ t: T.Type, _ r: Result<Data, CloudError>, key: String) -> Result<T, CloudError> {
        switch r {
        case .failure(let e): return .failure(e)
        case .success(let d):
            // v1.56 : une valeur null (ex. « entreprise » pas encore créée) faisait planter JSONSerialization (exception Objective-C)
            guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let v = o[key],
                  JSONSerialization.isValidJSONObject(v),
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
                    session = Session(jeton: t, compte: c, entreprise: nil); syncAll()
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
                let ent = try? decode(CloudCompany.self, r, key: "entreprise").get()
                session = Session(jeton: t, compte: acc, entreprise: ent)
                if acc.doitChanger != true { syncAll() }
                done(nil)
            case (.failure(let e), _), (_, .failure(let e)): done(e)
            }
        }
    }
    static func logOut() { session = nil; cloudList = nil; sharedList = []; setStatus(.off) }
    static func refreshAccount() {
        request("GET", "/compte") { r in
            if case .success(let c) = decode(CloudAccount.self, r, key: "compte"), var s = session {
                s.compte = c; s.entreprise = try? decode(CloudCompany.self, r, key: "entreprise").get(); session = s
            }
        }
    }
    /// Le compte et l'entreprise à jour, envoyés par les pages du compte (admin.js) après un changement.
    static func storeAccount(_ compte: Data?, _ entreprise: Data?) {
        guard var s = session else { return }
        if let d = compte, let c = try? JSONDecoder().decode(CloudAccount.self, from: d) { s.compte = c }
        if let d = entreprise { s.entreprise = try? JSONDecoder().decode(CloudCompany.self, from: d) }
        session = s
    }
    static func changePassword(_ old: String, _ new: String, done: @escaping (CloudError?) -> Void) {
        request("POST", "/motdepasse", json: ["ancien": old, "nouveau": new]) { r in
            if case .failure(let e) = r { done(e); return }
            let was = account?.doitChanger == true
            if case .success(let c) = decode(CloudAccount.self, r, key: "compte"), var s = session { s.compte = c; session = s }
            if was { syncAll() }
            done(nil)
        }
    }
    static func adminAccounts(_ done: @escaping (Result<[CloudAccount], CloudError>) -> Void) {
        request("GET", "/admin/comptes") { done(decode([CloudAccount].self, $0, key: "comptes")) }
    }
    static func adminSet(_ id: String, _ statut: String, done: @escaping (CloudError?) -> Void) {
        let p = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        request("POST", "/admin/comptes/" + p, json: ["statut": statut]) { r in if case .failure(let e) = r { done(e) } else { done(nil) } }
    }

    // MARK: - Projets

    private static func path(_ name: String, owner: String? = nil) -> String {
        let enc: (String) -> String = { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? $0 }
        let o = (owner != nil && owner != account?.identifiant) ? "?proprio=" + enc(owner!) : ""
        return "/projets/" + enc(name) + o
    }
    static func listProjects(_ done: @escaping (Result<[CloudProject], CloudError>) -> Void) {
        guard !mustChange else { done(.failure(CloudError(code: "changer", message: "Choisis d'abord ton mot de passe."))); return }
        request("GET", "/projets") { r in
            let l = decode([CloudProject].self, r, key: "projets")
            if case .success(let list) = l {
                cloudList = list
                sharedList = (try? decode([CloudShared].self, r, key: "partages").get()) ?? []
                notify()
            }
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
    /// v1.55 : `owner` = la personne à qui est le projet (projet partagé, ou projet de l'équipe pour le gérant).
    static func openFromCloud(_ name: String, owner: String? = nil) {
        let o = (owner != nil && owner != account?.identifiant) ? owner : nil
        // déjà sur ce Mac (un de mes projets) : on ouvre le dossier tel quel
        if o == nil, let folder = names.first(where: { $0.value == name && owners[$0.key] == nil })?.key,
           let dir = Store.listProjects().first(where: { $0.lastPathComponent == folder }) {
            Editor.shared.openProject(dir); (NSApp.delegate as? AppDelegate)?.main?.showOpenedProject(); return
        }
        var droit = "modifier"
        request("GET", path(name, owner: o), response: { droit = $0.value(forHTTPHeaderField: "X-Volum-Droit") ?? "modifier" }) { r in
            switch r {
            case .failure(let e): MarcUpdater.showAlert("Ouverture impossible", e.message)
            case .success(let d):
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".volum")
                do { try d.write(to: url) } catch { MarcUpdater.showAlert("Ouverture impossible", error.localizedDescription); return }
                // un projet partagé déjà ouvert sur ce Mac : sa copie est remplacée par celle du cloud
                if let o = o, let old = owners.first(where: { $0.value == o && names[$0.key] == name })?.key,
                   let dir = Store.listProjects().first(where: { $0.lastPathComponent == old }),
                   Store.currentDir.standardizedFileURL != dir.standardizedFileURL {
                    try? FileManager.default.trashItem(at: dir, resultingItemURL: nil)
                    forget(old)
                }
                if let dir = VolumFormat.open(url, as: name) {
                    let f = dir.lastPathComponent
                    names[f] = name
                    if let o = o { owners[f] = o; rights[f] = droit }
                    if o != nil && droit != "modifier" {
                        MarcUpdater.showAlert("Projet en lecture seule", "Ce projet est partagé avec toi pour le voir. Tes changements restent sur ce Mac et ne partent pas dans le cloud.")
                    }
                }
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
    private static func forget(_ folder: String) {
        var n = names; n[folder] = nil; names = n
        var o = owners; o[folder] = nil; owners = o
        var r = rights; r[folder] = nil; rights = r
    }
    /// Le chef de projet a renommé un projet du cloud (dans la fiche) : la copie de ce Mac suit.
    static func renamedInCloud(owner: String?, from old: String, to new: String) {
        let o = (owner != nil && owner != account?.identifiant) ? owner : nil
        for (folder, n) in names where n == old && owners[folder] == o {
            var m = names; m[folder] = new; names = m
        }
        if let i = cloudList?.firstIndex(where: { $0.nom == old }), o == nil { cloudList?[i].nom = new }
        notify()
    }
    /// Le projet ouvert dans le cloud : (propriétaire, nom), pour sa fiche.
    static var currentCloudRef: (owner: String, name: String)? {
        let f = Store.currentDir.lastPathComponent
        guard let n = names[f], let me = account?.identifiant else { return nil }
        return (owners[f] ?? me, n)
    }

    // MARK: - Dossier de l'ordi ↔ nom dans le cloud

    /// Nom de dossier du projet → nom du fichier dans le cloud (souvent le même ; « Nom 2 » si le cloud avait déjà ce nom).
    static var names: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "VolumCloudNoms") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "VolumCloudNoms") }
    }
    /// v1.55 : dossier → propriétaire (projet partagé par un collègue) et dossier → droit (voir | modifier).
    static var owners: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "VolumCloudProprios") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "VolumCloudProprios") }
    }
    static var rights: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "VolumCloudDroits") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "VolumCloudDroits") }
    }
    private static func isShared(_ folder: String) -> Bool { owners[folder] != nil && owners[folder] != account?.identifiant }
    private static var toDelete = Set<String>()

    static func cloudName(forFolder folder: String) -> String {
        if let n = names[folder] { return n }
        let base = cleanName(folder)
        let local = Set(Store.listProjects().map(\.lastPathComponent))
        var taken = Set(names.filter { $0.key != folder && local.contains($0.key) && !isShared($0.key) }.values)
        // un projet d'un autre appareil qui porte déjà ce nom : on ne l'écrase pas
        for c in cloudList ?? [] where !toDelete.contains(c.nom) { taken.insert(c.nom) }
        var n = base, k = 2
        while taken.contains(n) { n = cleanName("\(base) \(k)"); k += 1 }
        return n
    }

    /// Les projets du cloud qui ne sont pas dans le dossier de cet ordi.
    static var cloudOnly: [CloudProject] {
        let local = Set(Store.listProjects().map(\.lastPathComponent))
        let here = Set(names.filter { local.contains($0.key) && !isShared($0.key) }.values)
        return (cloudList ?? []).filter { !here.contains($0.nom) }
    }

    // MARK: - Envoi automatique après chaque enregistrement

    private static var pending: [URL: Int] = [:]   // dossier → nombre de changements
    private static var timer: Timer?
    private static var busy = false

    /// Appelé par Store.save : le projet ouvert partira dans le cloud dans quelques secondes.
    static func projectSaved() {
        guard connected, !mustChange else { return }
        let f = Store.currentDir.lastPathComponent
        if isShared(f) && rights[f] != "modifier" { return }   // lecture seule : reste sur ce Mac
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
        guard connected, !mustChange, !busy else { done?(); return }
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
        if isShared(folder) {   // projet d'un collègue : renvoyé chez lui, seulement si on peut le modifier
            guard rights[folder] == "modifier", let name = names[folder], let owner = owners[folder],
                  let data = try? VolumFormat.data(project, name: folder, photosDir: dir.appendingPathComponent("Photos"), embedObjects: true) else {
                pending[dir] = nil; sendNext(done); return
            }
            request("PUT", path(name, owner: owner), raw: Data(data.base64EncodedString().utf8)) { r in
                if case .failure(let e) = r {
                    if e.code == "voir" || e.code == "absent" { var rr = rights; rr[folder] = "voir"; rights = rr }   // partage retiré
                    else { done(e); return }
                }
                if pending[dir] == gen { pending[dir] = nil }
                sendNext(done)
            }
            return
        }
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
        guard connected, !mustChange else { done?(); return }
        listProjects { r in
            guard case .success = r else { done?(); return }
            for dir in Store.listProjects() {
                let folder = dir.lastPathComponent
                if isShared(folder) { continue }   // les projets partagés ne repartent que quand on les modifie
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

// MARK: - Fenêtre « Mon compte Volum » : connexion

/// Se connecter avec son e-mail, puis (mot de passe provisoire) choisir le sien. Une fois connecté, les pages du compte
/// s'ouvrent dans AdminWindow (le même code que le site : web/js/admin.js).
final class AccountWindow: NSObject, NSWindowDelegate {
    static var shared: AccountWindow?
    static func show(page: String = "profil", fiche: (owner: String, name: String)? = nil) {
        if Cloud.connected && !Cloud.mustChange { shared?.window.orderOut(nil); AdminWindow.show(page: page, fiche: fiche); return }
        if shared == nil { shared = AccountWindow() }
        shared?.render()
        shared?.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    let window: NSWindow
    private let message = NSTextField(wrappingLabelWithString: "")
    private var tempPassword = ""   // le mot de passe provisoire tapé à la connexion, pour ne pas le redemander

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = "Mon compte Volum"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
    }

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
    private var oldField = NSSecureTextField()
    private var newField = NSSecureTextField()
    private var new2Field = NSSecureTextField()

    func render() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        message.stringValue = ""
        message.font = .systemFont(ofSize: 12)
        message.preferredMaxLayoutWidth = 432
        let wide: (NSTextField) -> Void = { f in f.translatesAutoresizingMaskIntoConstraints = false; f.widthAnchor.constraint(equalToConstant: 432).isActive = true; stack.addArrangedSubview(f) }

        if !Cloud.available {
            stack.addArrangedSubview(label("Comptes Volum", size: 17, weight: .bold))
            stack.addArrangedSubview(label("Les comptes et le cloud arrivent bientôt. En attendant, tes projets restent dans le dossier de tes projets (Volum → Dossier de mes projets).", color: Palette.dim))
            stack.addArrangedSubview(button("OK", primary: true, #selector(closeWindow)))
        } else if Cloud.mustChange, let c = Cloud.account {
            stack.addArrangedSubview(label("Bienvenue, " + (c.nom.components(separatedBy: " ").first ?? c.nom), size: 17, weight: .bold))
            stack.addArrangedSubview(label("Choisis ton mot de passe : il remplace le mot de passe provisoire donné par ton gérant.", color: Palette.dim))
            oldField = NSSecureTextField(); oldField.placeholderString = "Mot de passe provisoire"; oldField.stringValue = tempPassword
            newField = NSSecureTextField(); newField.placeholderString = "Ton mot de passe (8 caractères ou plus)"
            new2Field = NSSecureTextField(); new2Field.placeholderString = "Encore une fois"
            if tempPassword.isEmpty { wide(oldField) }
            wide(newField); wide(new2Field)
            stack.addArrangedSubview(message)
            stack.addArrangedSubview(NSStackView(views: [button("Annuler", #selector(cancelChange)), button("Continuer", primary: true, #selector(submitChange))]))
            DispatchQueue.main.async { self.window.makeFirstResponder(self.tempPassword.isEmpty ? self.oldField : self.newField) }
        } else {
            stack.addArrangedSubview(label("Mon compte Volum", size: 17, weight: .bold))
            stack.addArrangedSubview(label("Avec un compte, chaque projet est gardé dans le dossier de tes projets et dans ton cloud Volum : tu le retrouves sur le site, sur un autre Mac, et tu peux le partager avec ton équipe.", color: Palette.dim))
            idField = NSTextField(); idField.placeholderString = "E-mail"; idField.contentType = .username
            pwField = NSSecureTextField(); pwField.placeholderString = "Mot de passe"; pwField.contentType = .password
            wide(idField); wide(pwField)
            stack.addArrangedSubview(label("Pas encore de compte ? C'est ton gérant qui le crée : il te donne un mot de passe provisoire.", size: 12, color: Palette.dim))
            stack.addArrangedSubview(message)
            stack.addArrangedSubview(NSStackView(views: [button("Fermer", #selector(closeWindow)), button("Se connecter", primary: true, #selector(submit))]))
            DispatchQueue.main.async { self.window.makeFirstResponder(self.idField) }
        }
        window.contentView = stack
        window.setContentSize(stack.fittingSize)
    }

    @objc private func closeWindow() { window.orderOut(nil) }
    @objc private func submit() {
        let id = idField.stringValue.trimmingCharacters(in: .whitespaces).lowercased()
        let pw = pwField.stringValue
        say("Connexion…", ok: true)
        Cloud.logIn(id, pw) { [weak self] e in
            guard let self = self else { return }
            if let e = e { self.say(e.message); return }
            if Cloud.mustChange { self.tempPassword = pw; self.render(); return }
            self.window.orderOut(nil)
            AdminWindow.show()
        }
    }
    @objc private func cancelChange() { Cloud.logOut(); tempPassword = ""; render() }
    @objc private func submitChange() {
        guard newField.stringValue == new2Field.stringValue else { say("Les deux mots de passe ne sont pas pareils."); return }
        say("Enregistrement…", ok: true)
        Cloud.changePassword(oldField.stringValue, newField.stringValue) { [weak self] e in
            guard let self = self else { return }
            if let e = e { self.say(e.message); return }
            self.tempPassword = ""
            self.window.orderOut(nil)
            AdminWindow.show()
        }
    }
}

// MARK: - Pages du compte (profil, Mon entreprise, Administration, fiche du projet)

/// Le même code que le site (web/js/admin.js, copié dans l'app par build-app.sh), dans un WKWebView.
/// La page parle directement au gardien avec le jeton ; elle envoie ici : ouvrir un projet, se déconnecter, tout envoyer…
final class AdminWindow: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    static var shared: AdminWindow?
    static func show(page: String = "profil", fiche: (owner: String, name: String)? = nil) {
        if shared == nil { shared = AdminWindow() }
        shared?.load(page: page, fiche: fiche)
        shared?.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    let window: NSWindow
    private var web: WKWebView!
    private var observer: NSObjectProtocol?

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 740), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = "Mon compte Volum"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 720, height: 480)
        window.delegate = self
        let conf = WKWebViewConfiguration()
        conf.userContentController.add(self, name: "volum")
        web = WKWebView(frame: .zero, configuration: conf)
        web.navigationDelegate = self
        web.uiDelegate = self
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("VolumCompte")
        observer = NotificationCenter.default.addObserver(forName: Cloud.changed, object: nil, queue: .main) { [weak self] _ in
            guard let self = self, self.window.isVisible else { return }
            if !Cloud.connected { self.window.orderOut(nil); return }
            self.web.evaluateJavaScript("window.__cloudText = \(AdminWindow.lit(Cloud.statusText))", completionHandler: nil)
        }
    }

    /// Une chaîne Swift → littéral JavaScript sûr.
    static func lit(_ s: String) -> String {
        (try? JSONSerialization.data(withJSONObject: [s])).flatMap { String(data: $0, encoding: .utf8) }.map { String($0.dropFirst().dropLast()) } ?? "\"\""
    }
    private static func json<T: Encodable>(_ v: T?) -> String {
        guard let v = v, let d = try? JSONEncoder().encode(v), let s = String(data: d, encoding: .utf8) else { return "null" }
        return s
    }

    func load(page: String, fiche: (owner: String, name: String)?) {
        guard let s = Cloud.session, let admin = SchemaWindow.script("admin") else {
            web.loadHTMLString("<p style='font:14px -apple-system;padding:20px'>Les pages du compte manquent dans l'app. Réinstalle Volum.</p>", baseURL: nil)
            return
        }
        let ficheJS = fiche.map { "{ proprio: \(AdminWindow.lit($0.owner)), nom: \(AdminWindow.lit($0.name)) }" } ?? "null"
        let boot = """
        const post = (m) => window.webkit.messageHandlers.volum.postMessage(m);
        let syncDone = null;
        window.__cloudText = \(AdminWindow.lit(Cloud.statusText));
        window.volumSyncDone = (t) => { if (syncDone) syncDone(t); syncDone = null; };
        const api = makeApi(\(AdminWindow.lit(Cloud.baseURL)), () => \(AdminWindow.lit(s.jeton)), () => post({ logout: true }));
        const page = mountAccountPage(document.getElementById('root'), {
          api, me: \(AdminWindow.json(s.compte)), entreprise: \(AdminWindow.json(s.entreprise)),
          page: \(AdminWindow.lit(page)), fiche: \(ficheJS), closeLabel: 'OK',
          onClose: () => post({ close: true }),
          onLogout: () => post({ logout: true }),
          onAccount: (compte, entreprise) => post({ compte: JSON.stringify(compte), entreprise: entreprise ? JSON.stringify(entreprise) : '' }),
          cloudText: () => window.__cloudText,
          onSync: () => new Promise((ok) => { syncDone = ok; post({ sync: true }); }),
          onOpenProject: (proprio, nom) => post({ open: nom, proprio }),
          onRenamed: (proprio, ancien, nouveau) => post({ renamed: nouveau, ancien, proprio }),
        });
        """
        let html = """
        <!doctype html><html lang="fr"><head><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <style>html,body{margin:0;height:100%;overflow:hidden}#root{height:100vh}</style></head>
        <body><div id="root"></div><script>
        \(admin)
        \(boot)
        </script></body></html>
        """
        web.loadHTMLString(html, baseURL: URL(string: "https://volum.app/"))
    }

    func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let m = message.body as? [String: Any] else { return }
        if m["close"] != nil { window.orderOut(nil) }
        if m["logout"] != nil { window.orderOut(nil); Cloud.logOut(); AccountWindow.show() }
        if let c = m["compte"] as? String {
            let e = m["entreprise"] as? String ?? ""
            Cloud.storeAccount(Data(c.utf8), e.isEmpty ? nil : Data(e.utf8))
        }
        if m["sync"] != nil {
            Cloud.syncAll { [weak self] in
                let t = Cloud.status == .error ? Cloud.lastError : "Tout est dans le cloud"
                self?.web.evaluateJavaScript("volumSyncDone(\(AdminWindow.lit(t)))", completionHandler: nil)
            }
        }
        if let nom = m["open"] as? String {
            window.orderOut(nil)
            Cloud.openFromCloud(nom, owner: m["proprio"] as? String)
        }
        if let nouveau = m["renamed"] as? String, let ancien = m["ancien"] as? String {
            Cloud.renamedInCloud(owner: m["proprio"] as? String, from: ancien, to: nouveau)
        }
    }

    /// Le bouton du logo (<input type=file>) : la fenêtre « Ouvrir » du Mac.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = false
        p.canChooseDirectories = false
        p.allowedContentTypes = [.image]
        p.message = "Choisis le logo de l'entreprise (PNG, JPEG, SVG…)"
        p.beginSheetModal(for: window) { r in completionHandler(r == .OK ? p.urls : nil) }
    }
    /// Les liens éventuels s'ouvrent dans le navigateur.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if action.navigationType == .linkActivated, let u = action.request.url { NSWorkspace.shared.open(u); decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
}
