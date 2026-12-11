// ScanGuide — le guide « faire un plan avec un iPhone : scan LiDAR, vidéo ou photos » donné à Claude (v1.39).
// Même texte que SCAN_GUIDE dans web/js/claude.js : le modifier des deux côtés.
// Il part avec « Demander à Claude » quand la question parle de scan / vidéo / iPhone (ou quand le plan est vide),
// dans les consignes de la clé API, et dans le connecteur de l'app Claude (outil guide_scan et invite plan_depuis_scan).
import Foundation

enum ScanGuide {
    static let appName = "3d Scanner App"
    static let appStore = "https://apps.apple.com/fr/app/3d-scanner-app/id1419913995"

    static let text = """
    Guide « faire un plan avec un iPhone : scan LiDAR, vidéo ou photos ». Si la personne demande comment faire un plan à partir d'un scan, d'une vidéo, de photos ou du LiDAR, guide-la pas à pas (une ou deux étapes à la fois si elle débute) et donne-lui le nom et le lien de l'appli :
    1. L'appli à installer : « 3d Scanner App » (gratuite, avec options payantes), sur l'App Store : https://apps.apple.com/fr/app/3d-scanner-app/id1419913995
       Il faut un iPhone ou un iPad avec LiDAR : iPhone Pro ou Pro Max depuis l'iPhone 12 Pro, iPad Pro depuis 2020 (le petit rond noir à côté des objectifs photo).
    2. Scanner : dans l'appli, choisir le mode « RoomPlan » (scan de pièce). Allumer la lumière, ouvrir les portes, puis faire le tour de la pièce lentement, l'iPhone à hauteur de poitrine, en visant chaque mur, chaque coin, les portes, les fenêtres et les meubles. On peut enchaîner plusieurs pièces dans le même scan.
    3. Exporter : bouton Partager du scan → « All Data ». C'est un fichier zip, le format le plus complet pour Volum : toutes les pièces, portes, fenêtres et meubles avec leurs vraies dimensions, plus les photos du scan pour les vraies couleurs. L'envoyer sur le Mac (AirDrop, iCloud Drive ou mail). L'export USDZ marche aussi, mais il ne donne qu'une pièce.
    4. Importer dans l'app Volum sur Mac : menu Plan → « Nouveau plan depuis un scan iPhone (zip All Data ou USDZ)… », puis choisir le zip. Murs, portes, fenêtres, meubles et couleurs arrivent tout seuls. Ensuite : vérifier 2 ou 3 cotes au mètre, et ajouter les prises et interrupteurs (le scan ne les voit pas).
       Sur le site Volum, l'import du scan n'existe pas encore : importer sur l'app Mac, enregistrer le projet (.volum), puis l'ouvrir sur le site.
    5. Sans LiDAR (iPhone non Pro, Android) ou avec une vidéo : filmer lentement le tour de la pièce, ou prendre 6 à 10 photos. Les IA ne lisent pas les vidéos : Volum en tire 8 images (sur le site : « Images d'une vidéo… » dans « Demander à Claude » ; sur Mac : choisir la vidéo dans « Nouveau plan depuis des photos ou une vidéo… » ou dans les photos du panneau Claude). Il faut y voir chaque mur, chaque coin, les portes et les fenêtres. Mesurer aussi au mètre au moins le plus grand mur et la hauteur sous plafond. Les longueurs que Claude estime sont marquées « à vérifier » (en ambre) sur le plan : on les confirme ou on tape la vraie mesure, une par une. Puis :
       - sur l'app Mac : menu Plan → « Nouveau plan depuis des photos ou une vidéo… » : Claude dessine un plan de départ, à ajuster ;
       - sinon, ici : envoyer les photos et les mesures à Claude, qui dessine les murs, portes et fenêtres (actions ajouter_mur et ajouter_element).
       Une photo d'un plan papier ou d'un croquis avec les cotes marche aussi.
    """

    /// Une ligne pour les consignes courtes (connecteur, claude.ai).
    static let hint = "Si on te demande comment faire un plan à partir d'un scan iPhone (LiDAR), d'une vidéo ou de photos, donne le guide pas à pas avec le nom et le lien de l'appli (3d Scanner App, export « All Data », menu Plan → « Nouveau plan depuis un scan iPhone… »)."

    /// La question parle-t-elle de scanner, de vidéo, d'iPhone… ?
    static func asked(_ question: String) -> Bool {
        let q = question.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr"))
        return ["scan", "lidar", "video", "roomplan", "iphone", "ipad", "telephone", "smartphone", "portable", "appli", "camera", "filmer"].contains { q.contains($0) }
    }
}
