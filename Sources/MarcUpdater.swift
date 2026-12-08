// MarcUpdater — mises à jour des apps de Marc via les Releases GitHub, comparées par empreinte de commit (SHA).
import Cocoa

let updateRepo = (Bundle.main.object(forInfoDictionaryKey: "NAUpdateRepo") as? String) ?? ""
var currentVersion: String {
    (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
}
/// Empreinte du commit (SHA) à partir duquel cette copie de l'app a été construite.
let buildSHA = (Bundle.main.object(forInfoDictionaryKey: "NABuildSHA") as? String) ?? ""
func short(_ sha: String) -> String { String(sha.prefix(7)) }

/// Vrai si la version a est plus récente que b ("1.10" > "1.9").
func isNewer(_ a: String, than b: String) -> Bool {
    let pa = a.split(separator: ".").map { Int($0) ?? 0 }
    let pb = b.split(separator: ".").map { Int($0) ?? 0 }
    for i in 0..<max(pa.count, pb.count) {
        let x = i < pa.count ? pa[i] : 0
        let y = i < pb.count ? pb[i] : 0
        if x != y { return x > y }
    }
    return false
}

enum MarcUpdater {
    static let failText = "Je n'arrive pas à récupérer la version. Contactez l'administrateur."

    static func showAlert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    /// Lit une adresse de l'API GitHub et rend le JSON (ou nil).
    static func githubJSON(_ path: String, _ done: @escaping ([String: Any]?) -> Void) {
        guard let url = URL(string: "https://api.github.com/repos/\(updateRepo)/\(path)") else { done(nil); return }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: req) { data, response, _ in
            let ok = ((response as? HTTPURLResponse)?.statusCode ?? 0) == 200
            let json = ok ? data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] } : nil
            DispatchQueue.main.async { done(json) }
        }.resume()
    }

    /// 1. Lit la dernière version publiée.  2. Récupère l'empreinte (SHA) de son commit.
    /// 3. La compare à l'empreinte gravée dans cette app : si la publiée est plus récente, on propose la mise à jour.
    static func check(userInitiated: Bool) {
        guard updateRepo.contains("/") else {
            if userInitiated { showAlert("Mises à jour", failText) }
            return
        }
        githubJSON("releases/latest") { release in
            guard let release = release, let tag = release["tag_name"] as? String else {
                if userInitiated { showAlert("Mises à jour", failText) }
                return
            }
            let assets = (release["assets"] as? [[String: Any]]) ?? []
            let dmgLink = assets.first { (($0["name"] as? String) ?? "").hasSuffix(".dmg") }?["browser_download_url"] as? String
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            let notes = (release["body"] as? String) ?? ""

            githubJSON("commits/\(tag)") { commit in
                let latestSHA = (commit?["sha"] as? String) ?? ""
                let decide: (Bool) -> Void = { newer in
                    guard newer, let link = dmgLink, let dmgURL = URL(string: link) else {
                        if userInitiated {
                            let mine = buildSHA.isEmpty ? "" : " · empreinte \(short(buildSHA))"
                            showAlert("\(appName) est à jour", "Tu as la dernière version (\(currentVersion)\(mine)).")
                        }
                        return
                    }
                    offerUpdate(version: version, latestSHA: latestSHA, notes: notes, dmgURL: dmgURL)
                }
                if buildSHA.count >= 7, !latestSHA.isEmpty {
                    if latestSHA == buildSHA { decide(false); return }
                    // GitHub dit si le commit publié est « en avance » sur celui de l'app.
                    githubJSON("compare/\(buildSHA)...\(latestSHA)") { cmp in
                        if let status = cmp?["status"] as? String {
                            decide(status == "ahead" || status == "diverged")
                        } else {
                            decide(isNewer(version, than: currentVersion))
                        }
                    }
                } else {
                    // Copie construite à la main (sans empreinte) : on compare les numéros de version.
                    decide(isNewer(version, than: currentVersion))
                }
            }
        }
    }

    static func offerUpdate(version: String, latestSHA: String, notes: String, dmgURL: URL) {
        let alert = NSAlert()
        alert.messageText = "Une mise à jour de \(appName) est disponible"
        var info = "Version \(currentVersion) → \(version)"
        if !buildSHA.isEmpty && !latestSHA.isEmpty { info += "\nEmpreinte \(short(buildSHA)) → \(short(latestSHA))" }
        if !notes.isEmpty { info += "\n\n" + String(notes.prefix(600)) }
        alert.informativeText = info
        alert.addButton(withTitle: "Mettre à jour")
        alert.addButton(withTitle: "Plus tard")
        if alert.runModal() == .alertFirstButtonReturn { downloadAndInstall(dmgURL) }
    }

    /// Télécharge le .dmg, puis un petit script remplace l'app une fois qu'elle est fermée et la relance.
    static func downloadAndInstall(_ url: URL) {
        URLSession.shared.downloadTask(with: url) { tmp, _, _ in
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("MarcAppUpdate-\(UUID().uuidString)")
            let dmgPath = dir.appendingPathComponent("update.dmg")
            do {
                guard let tmp = tmp else { throw URLError(.badServerResponse) }
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                try fm.moveItem(at: tmp, to: dmgPath)
            } catch {
                DispatchQueue.main.async { showAlert("Échec de la mise à jour", "Le téléchargement a échoué. Réessaie plus tard.") }
                return
            }
            let appPath = Bundle.main.bundlePath
            let pid = ProcessInfo.processInfo.processIdentifier
            let script = """
            MNT="\(dir.path)/mnt"
            mkdir -p "$MNT"
            hdiutil attach "\(dmgPath.path)" -nobrowse -readonly -mountpoint "$MNT" >/dev/null || exit 1
            SRC="$(ls -d "$MNT"/*.app | head -1)"
            [ -d "$SRC" ] || { hdiutil detach "$MNT" -quiet; exit 1; }
            while kill -0 \(pid) 2>/dev/null; do sleep 0.3; done
            rm -rf "\(appPath)"
            ditto "$SRC" "\(appPath)"
            hdiutil detach "$MNT" -quiet || true
            xattr -dr com.apple.quarantine "\(appPath)" 2>/dev/null || true
            open "\(appPath)"
            rm -rf "\(dir.path)"
            """
            let scriptURL = dir.appendingPathComponent("install.sh")
            do { try script.write(to: scriptURL, atomically: true, encoding: .utf8) } catch { return }
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [scriptURL.path]
            do { try p.run() } catch {
                DispatchQueue.main.async { showAlert("Échec de la mise à jour", "Impossible d'installer la mise à jour.") }
                return
            }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }.resume()
    }
}
