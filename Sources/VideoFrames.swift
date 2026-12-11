// VideoFrames — les IA ne lisent pas les vidéos : Volum tire 8 images réparties sur toute la vidéo de la pièce (v1.40).
// Sert à « Nouveau plan depuis des photos ou une vidéo… » et aux photos du panneau Claude. Même idée sur le site : web/js/video.js.
import AVFoundation
import Cocoa
import UniformTypeIdentifiers

enum VideoFrames {
    static func isVideo(_ u: URL) -> Bool { UTType(filenameExtension: u.pathExtension.lowercased())?.conforms(to: .movie) ?? false }

    /// Images JPEG (dans un dossier temporaire) prises à intervalles réguliers, sans le tout début ni la toute fin.
    static func extract(_ url: URL, count: Int = 8) -> [URL] {
        let asset = AVURLAsset(url: url)
        let secs = CMTimeGetSeconds(asset.duration)
        guard secs.isFinite, secs > 0 else { return [] }
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true          // vidéo filmée en portrait : image remise droite
        gen.maximumSize = CGSize(width: 1600, height: 1600)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("volum-video-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var out: [URL] = []
        for i in 0..<count {
            let t = CMTime(seconds: secs * (Double(i) + 0.5) / Double(count), preferredTimescale: 600)
            guard let cg = try? gen.copyCGImage(at: t, actualTime: nil) else { continue }
            let rep = NSBitmapImageRep(cgImage: cg)
            guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { continue }
            let f = dir.appendingPathComponent(String(format: "image-%02d.jpg", i + 1))
            if (try? data.write(to: f)) != nil { out.append(f) }
        }
        return out
    }

    /// Remplace chaque vidéo de la liste par ses images.
    static func expand(_ urls: [URL]) -> [URL] { urls.flatMap { isVideo($0) ? extract($0) : [$0] } }
}
