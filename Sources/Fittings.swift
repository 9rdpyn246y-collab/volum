import Foundation

/// Prises et interrupteurs en 3D selon leur type (v1.59) : même code que web/js/fittings.js sur le site.
/// Le type est le symbole électrique choisi (`symbol`, voir ElecSymbols) : prise double, USB, étanche, variateur, va-et-vient…
/// Chaque morceau : u le long du mur (cm, depuis le centre), v en hauteur (cm, depuis le centre), out = distance du milieu du morceau
/// à la face du mur (cm) ; w, h, d = largeur, hauteur, épaisseur (cm). cyl = cylindre tourné vers la pièce (w = diamètre).
/// mat : plate (finition), key (touche), insert (gris clair), dark, grey, metal, led.
enum Fittings {
    struct Part { let cyl: Bool; let u, v, w, h, d, out: Double; let mat: String }

    /// Nom du type pour le titre du panneau : « Prise double 2P+T », « Variateur »…
    static func name(_ i: Item) -> String { ElecSymbols.of(i)?.name ?? (i.kind == .outlet ? "Prise" : "Interrupteur") }

    static func parts(_ i: Item) -> [Part] {
        let id = ElecSymbols.of(i)?.id ?? (i.kind == .outlet ? "prise" : "interrupteur")
        var out: [Part] = []
        func P(_ cyl: Bool, _ u: Double, _ v: Double, _ w: Double, _ h: Double, _ d: Double, _ mat: String, _ o: Double? = nil) {
            out.append(Part(cyl: cyl, u: u, v: v, w: w, h: h, d: d, out: o ?? d / 2, mat: mat))
        }
        func plate(_ w: Double = 8, _ h: Double = 8) { P(false, 0, 0, w, h, 1.2, "plate") }
        func socket(_ u: Double = 0) { P(true, u, 0, 4.6, 4.6, 0.5, "insert", 1.35); for dx in [-1.0, 1.0] { P(true, u + dx * 0.95, 0, 0.55, 0.55, 0.3, "dark", 1.55) } }
        func rocker(_ u: Double = 0, _ w: Double = 4.8) { P(false, u, 0, w, 4.8, 0.7, "key", 1.55) }
        switch id {
        case "prise-double": plate(15, 8); socket(-3.6); socket(3.6)
        case "prise-commandee": plate(); socket(); P(true, 0, 3, 0.6, 0.6, 0.3, "led", 1.4)
        case "prise-etanche": P(false, 0, 0, 9, 9.5, 2.6, "grey"); P(false, 0, 0.3, 7.4, 7.6, 1, "grey", 3.1); P(false, 0, 4.2, 4, 0.8, 0.6, "dark", 3)
        case "usb": plate(); for dx in [-1.4, 1.4] { P(false, dx, 0, 0.8, 1.4, 0.3, "dark", 1.35) }; P(false, 0, 0, 5, 3.4, 0.4, "key", 1.3)
        case "rj45": plate(); P(false, 0, 0, 1.7, 1.5, 0.4, "dark", 1.4)
        case "tv": plate(); P(true, 0, 0, 1.6, 1.6, 0.8, "metal", 1.6); P(true, 0, 0, 0.4, 0.4, 0.3, "dark", 2.05)
        case "plaque", "chauffe-eau", "radiateur", "volet", "vmc":
            plate(); P(true, 0, -1.5, 1.8, 1.8, 0.8, "dark", 1.6)   // sortie de câble + presse-étoupe
        // v1.60
        case "prise-triple": plate(22, 8); socket(-7); socket(0); socket(7)
        case "prise-usbc": plate(); socket(); P(false, 0, -3.1, 1.2, 0.5, 0.3, "dark", 1.35)
        case "prise-sol": P(false, 0, 0, 12, 12, 1, "metal"); P(false, 0, 0, 9, 9, 0.4, "grey", 1.2); socket()
        case "prise-rasoir": plate(8, 11); P(false, 0, 1, 3.4, 1.4, 0.5, "dark", 1.45); P(false, 0, -3, 4, 1, 0.3, "key", 1.35)
        case "prise-exterieure": P(false, 0, 0, 9, 9.5, 3, "grey"); P(false, 0, 0.3, 7.4, 7.6, 1, "dark", 3.5); P(false, 0, 4.2, 4, 0.8, 0.6, "grey", 3.3)
        case "hdmi", "fibre": plate(); P(false, 0, 0, 2.2, 1, 0.4, "dark", 1.4)
        case "seche-serviettes", "climatisation", "hotte", "pompe-chaleur": plate(); P(true, 0, -1.5, 1.8, 1.8, 0.8, "dark", 1.6)
        case "interphone": P(false, 0, 0, 10, 18, 2.4, "plate"); P(false, 0, 3, 7, 5, 0.3, "dark", 2.5); P(true, 0, -4, 2.4, 2.4, 0.6, "key", 2.7)
        case "commande-volet": plate(); P(false, 0, 1.3, 4.8, 2.3, 0.7, "key", 1.55); P(false, 0, -1.3, 4.8, 2.3, 0.7, "key", 1.55)
        case "thermostat": P(false, 0, 0, 8.5, 8.5, 2, "plate"); P(false, 0, 0.8, 5.5, 3, 0.3, "dark", 2.15); P(false, 0, -2.6, 2, 0.8, 0.3, "key", 2.15)
        case "interrupteur-carte": plate(); rocker(); P(true, 0, -1.6, 0.6, 0.6, 0.3, "led", 2)
        case "borne-ve": P(false, 0, 0, 22, 32, 12, "grey"); P(false, 0, 6, 14, 8, 0.4, "dark", 12.2); P(true, 0, -7, 6, 6, 2, "dark", 13); P(false, 0, 12, 6, 0.8, 0.3, "led", 12.1)
        case "alarme":
            P(false, 0, 0, 10, 13, 2.2, "plate"); P(false, 0, 2.5, 7, 3.5, 0.3, "dark", 2.3)
            for r in 0..<3 { for c in -1...1 { P(false, Double(c) * 2.2, -1.5 - Double(r) * 1.9, 1.5, 1.2, 0.4, "key", 2.4) } }
        case "sonnette", "poussoir", "telerupteur": plate(); P(true, 0, 0, 3.4, 3.4, 0.8, "key", 1.6)
        case "double": plate(); rocker(-1.3, 2.4); rocker(1.3, 2.4)
        case "va-et-vient": plate(); rocker(); P(false, 0, 1.6, 1.4, 0.25, 0.2, "dark", 1.95); P(false, 0, -1.6, 1.4, 0.25, 0.2, "dark", 1.95)
        case "variateur": plate(); P(true, 0, 0, 3.6, 3.6, 1.6, "key", 2); P(false, 0, 1.2, 0.3, 1, 0.2, "dark", 2.85)
        case "detecteur": plate(); P(true, 0, 0.8, 5, 5, 1.4, "key", 1.8); P(true, 0, 0.8, 3.2, 3.2, 0.6, "dark", 2.7)
        default:
            plate()
            if i.kind == .outlet { socket() } else { rocker() }
        }
        return out
    }
}
