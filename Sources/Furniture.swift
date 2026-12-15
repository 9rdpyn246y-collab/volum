// Furniture — les meubles (catalogue aux vraies dimensions), les matières et couleurs, et le calcul des pièces (surfaces).
import Cocoa

// MARK: - Meubles

/// Forme 3D utilisée pour dessiner le meuble.
enum FurnitureShape: String, Codable {
    case bed, cabinet, table, chair, sofa, rug, shower, bathtub, sink, toilet, tree, shelf, desk, armchair, fridge, nightstand, stairs, column, beam
}

struct FurnitureModel {
    let id: String
    let name: String
    let category: String
    let shape: FurnitureShape
    let width: Double   // le long de x (cm)
    let depth: Double   // le long de y (cm)
    let height: Double
    let color: String   // nom de couleur (Materials.colors)
    var family = ""     // famille dans la catégorie (v1.60) : Lits, Canapés, Froid…
}

enum Catalog {
    // catalogue:début — écrit par scripts/gen-catalog.mjs depuis web/js/catalog.js : ne pas modifier à la main.
    static let categories = ["Chambre", "Enfant", "Salon", "Salle à manger", "Bureau", "Cuisine", "Électroménager", "Salle de bain", "Buanderie", "Entrée et rangement", "Bâtiment", "Extérieur"]

    static let models: [FurnitureModel] = [
        // Chambre
        FurnitureModel(id: "lit-90", name: "Lit simple 90 × 190", category: "Chambre", shape: .bed, width: 90, depth: 190, height: 50, color: "blanc", family: "Lits"),
        FurnitureModel(id: "lit-140", name: "Lit double 140 × 190", category: "Chambre", shape: .bed, width: 140, depth: 190, height: 50, color: "blanc", family: "Lits"),
        FurnitureModel(id: "lit-160", name: "Lit 160 × 200", category: "Chambre", shape: .bed, width: 160, depth: 200, height: 50, color: "blanc", family: "Lits"),
        FurnitureModel(id: "lit-180", name: "Lit 180 × 200", category: "Chambre", shape: .bed, width: 180, depth: 200, height: 50, color: "blanc", family: "Lits"),
        FurnitureModel(id: "lit-200", name: "Lit 200 × 200", category: "Chambre", shape: .bed, width: 200, depth: 200, height: 50, color: "blanc", family: "Lits"),
        FurnitureModel(id: "lit-coffre", name: "Lit coffre 160 × 200", category: "Chambre", shape: .bed, width: 160, depth: 200, height: 60, color: "chene", family: "Lits"),
        FurnitureModel(id: "chevet", name: "Table de chevet", category: "Chambre", shape: .nightstand, width: 45, depth: 40, height: 55, color: "chene", family: "Chevets et commodes"),
        FurnitureModel(id: "chevet-etroit", name: "Chevet étroit", category: "Chambre", shape: .nightstand, width: 30, depth: 35, height: 55, color: "blanc", family: "Chevets et commodes"),
        FurnitureModel(id: "commode", name: "Commode", category: "Chambre", shape: .cabinet, width: 80, depth: 45, height: 85, color: "chene", family: "Chevets et commodes"),
        FurnitureModel(id: "commode-large", name: "Commode 6 tiroirs", category: "Chambre", shape: .cabinet, width: 140, depth: 50, height: 85, color: "blanc", family: "Chevets et commodes"),
        FurnitureModel(id: "armoire-2", name: "Armoire 2 portes", category: "Chambre", shape: .cabinet, width: 100, depth: 60, height: 200, color: "blanc", family: "Armoires et dressings"),
        FurnitureModel(id: "armoire-3", name: "Armoire 3 portes", category: "Chambre", shape: .cabinet, width: 150, depth: 60, height: 200, color: "blanc", family: "Armoires et dressings"),
        FurnitureModel(id: "armoire-4", name: "Armoire 4 portes", category: "Chambre", shape: .cabinet, width: 200, depth: 60, height: 230, color: "blanc", family: "Armoires et dressings"),
        FurnitureModel(id: "dressing", name: "Dressing ouvert", category: "Chambre", shape: .shelf, width: 200, depth: 55, height: 230, color: "chene", family: "Armoires et dressings"),
        FurnitureModel(id: "etagere", name: "Étagère", category: "Chambre", shape: .shelf, width: 80, depth: 30, height: 180, color: "chene", family: "Armoires et dressings"),
        FurnitureModel(id: "coiffeuse", name: "Coiffeuse", category: "Chambre", shape: .desk, width: 100, depth: 45, height: 75, color: "blanc", family: "Autres"),
        FurnitureModel(id: "banc-lit", name: "Banc de bout de lit", category: "Chambre", shape: .table, width: 120, depth: 40, height: 45, color: "beige", family: "Autres"),
        FurnitureModel(id: "tapis-chambre", name: "Tapis 160 × 230", category: "Chambre", shape: .rug, width: 160, depth: 230, height: 1, color: "beige", family: "Autres"),

        // Enfant
        FurnitureModel(id: "lit-bebe", name: "Lit bébé 60 × 120", category: "Enfant", shape: .bed, width: 66, depth: 126, height: 60, color: "blanc", family: "Lits"),
        FurnitureModel(id: "lit-enfant", name: "Lit enfant 90 × 190", category: "Enfant", shape: .bed, width: 90, depth: 190, height: 40, color: "blanc", family: "Lits"),
        FurnitureModel(id: "lit-evolutif", name: "Lit évolutif 70 × 140", category: "Enfant", shape: .bed, width: 76, depth: 146, height: 45, color: "chene", family: "Lits"),
        FurnitureModel(id: "table-langer", name: "Table à langer", category: "Enfant", shape: .cabinet, width: 80, depth: 55, height: 95, color: "blanc", family: "Rangements"),
        FurnitureModel(id: "coffre-jouets", name: "Coffre à jouets", category: "Enfant", shape: .cabinet, width: 80, depth: 40, height: 45, color: "bleu", family: "Rangements"),
        FurnitureModel(id: "etagere-enfant", name: "Étagère basse", category: "Enfant", shape: .shelf, width: 60, depth: 30, height: 100, color: "blanc", family: "Rangements"),
        FurnitureModel(id: "bureau-enfant", name: "Bureau enfant", category: "Enfant", shape: .desk, width: 100, depth: 55, height: 65, color: "blanc", family: "Bureau"),
        FurnitureModel(id: "chaise-enfant", name: "Chaise enfant", category: "Enfant", shape: .chair, width: 35, depth: 35, height: 60, color: "vert", family: "Bureau"),

        // Salon
        FurnitureModel(id: "canape-2", name: "Canapé 2 places", category: "Salon", shape: .sofa, width: 160, depth: 90, height: 85, color: "gris", family: "Canapés"),
        FurnitureModel(id: "canape-3", name: "Canapé 3 places", category: "Salon", shape: .sofa, width: 210, depth: 90, height: 85, color: "gris", family: "Canapés"),
        FurnitureModel(id: "canape-4", name: "Canapé 4 places", category: "Salon", shape: .sofa, width: 260, depth: 95, height: 85, color: "beige", family: "Canapés"),
        FurnitureModel(id: "canape-angle", name: "Canapé d'angle 250 × 180", category: "Salon", shape: .sofa, width: 250, depth: 180, height: 85, color: "gris", family: "Canapés"),
        FurnitureModel(id: "canape-lit", name: "Canapé convertible", category: "Salon", shape: .sofa, width: 200, depth: 95, height: 85, color: "anthracite", family: "Canapés"),
        FurnitureModel(id: "meridienne", name: "Méridienne", category: "Salon", shape: .sofa, width: 180, depth: 80, height: 80, color: "beige", family: "Canapés"),
        FurnitureModel(id: "fauteuil", name: "Fauteuil", category: "Salon", shape: .armchair, width: 80, depth: 80, height: 85, color: "bleu", family: "Fauteuils et poufs"),
        FurnitureModel(id: "fauteuil-relax", name: "Fauteuil relax", category: "Salon", shape: .armchair, width: 85, depth: 95, height: 105, color: "anthracite", family: "Fauteuils et poufs"),
        FurnitureModel(id: "pouf", name: "Pouf", category: "Salon", shape: .cabinet, width: 50, depth: 50, height: 42, color: "beige", family: "Fauteuils et poufs"),
        FurnitureModel(id: "table-basse", name: "Table basse", category: "Salon", shape: .table, width: 110, depth: 60, height: 40, color: "chene", family: "Tables"),
        FurnitureModel(id: "table-basse-carree", name: "Table basse carrée 80 × 80", category: "Salon", shape: .table, width: 80, depth: 80, height: 40, color: "noyer", family: "Tables"),
        FurnitureModel(id: "bout-canape", name: "Bout de canapé", category: "Salon", shape: .table, width: 45, depth: 45, height: 55, color: "noir", family: "Tables"),
        FurnitureModel(id: "meuble-tv", name: "Meuble TV", category: "Salon", shape: .cabinet, width: 160, depth: 40, height: 50, color: "anthracite", family: "Meubles et rangements"),
        FurnitureModel(id: "buffet-bas", name: "Buffet bas", category: "Salon", shape: .cabinet, width: 180, depth: 45, height: 80, color: "chene", family: "Meubles et rangements"),
        FurnitureModel(id: "vitrine", name: "Vitrine", category: "Salon", shape: .cabinet, width: 90, depth: 40, height: 190, color: "noyer", family: "Meubles et rangements"),
        FurnitureModel(id: "bibliotheque-murale", name: "Bibliothèque murale", category: "Salon", shape: .shelf, width: 200, depth: 35, height: 220, color: "blanc", family: "Meubles et rangements"),
        FurnitureModel(id: "tapis", name: "Tapis 200 × 140", category: "Salon", shape: .rug, width: 200, depth: 140, height: 1, color: "beige", family: "Tapis"),
        FurnitureModel(id: "tapis-grand", name: "Tapis 300 × 200", category: "Salon", shape: .rug, width: 300, depth: 200, height: 1, color: "gris", family: "Tapis"),

        // Salle à manger
        FurnitureModel(id: "table-4", name: "Table 4 personnes 120 × 80", category: "Salle à manger", shape: .table, width: 120, depth: 80, height: 75, color: "chene", family: "Tables"),
        FurnitureModel(id: "table-6", name: "Table 6 personnes 180 × 90", category: "Salle à manger", shape: .table, width: 180, depth: 90, height: 75, color: "chene", family: "Tables"),
        FurnitureModel(id: "table-8", name: "Table 8 personnes 240 × 100", category: "Salle à manger", shape: .table, width: 240, depth: 100, height: 75, color: "noyer", family: "Tables"),
        FurnitureModel(id: "table-carree", name: "Table carrée 90 × 90", category: "Salle à manger", shape: .table, width: 90, depth: 90, height: 75, color: "blanc", family: "Tables"),
        FurnitureModel(id: "table-haute", name: "Table haute 140 × 60", category: "Salle à manger", shape: .table, width: 140, depth: 60, height: 105, color: "anthracite", family: "Tables"),
        FurnitureModel(id: "chaise-salle", name: "Chaise de salle à manger", category: "Salle à manger", shape: .chair, width: 45, depth: 52, height: 90, color: "chene", family: "Chaises et bancs"),
        FurnitureModel(id: "tabouret-bar", name: "Tabouret de bar", category: "Salle à manger", shape: .chair, width: 40, depth: 40, height: 75, color: "noir", family: "Chaises et bancs"),
        FurnitureModel(id: "banc", name: "Banc 160", category: "Salle à manger", shape: .table, width: 160, depth: 35, height: 45, color: "chene", family: "Chaises et bancs"),
        FurnitureModel(id: "buffet", name: "Buffet 4 portes", category: "Salle à manger", shape: .cabinet, width: 200, depth: 45, height: 85, color: "blanc", family: "Rangements"),
        FurnitureModel(id: "vaisselier", name: "Vaisselier", category: "Salle à manger", shape: .cabinet, width: 120, depth: 45, height: 200, color: "chene", family: "Rangements"),

        // Bureau
        FurnitureModel(id: "bureau-120", name: "Bureau 120 × 60", category: "Bureau", shape: .desk, width: 120, depth: 60, height: 75, color: "chene", family: "Bureaux"),
        FurnitureModel(id: "bureau-140", name: "Bureau 140 × 70", category: "Bureau", shape: .desk, width: 140, depth: 70, height: 75, color: "blanc", family: "Bureaux"),
        FurnitureModel(id: "bureau-angle", name: "Bureau d'angle 160 × 120", category: "Bureau", shape: .desk, width: 160, depth: 120, height: 75, color: "blanc", family: "Bureaux"),
        FurnitureModel(id: "bureau-debout", name: "Bureau assis-debout 160 × 80", category: "Bureau", shape: .desk, width: 160, depth: 80, height: 75, color: "anthracite", family: "Bureaux"),
        FurnitureModel(id: "secretaire", name: "Secrétaire", category: "Bureau", shape: .cabinet, width: 90, depth: 45, height: 120, color: "noyer", family: "Bureaux"),
        FurnitureModel(id: "chaise", name: "Chaise", category: "Bureau", shape: .chair, width: 45, depth: 50, height: 90, color: "anthracite", family: "Sièges"),
        FurnitureModel(id: "chaise-bureau", name: "Chaise de bureau", category: "Bureau", shape: .armchair, width: 60, depth: 60, height: 110, color: "anthracite", family: "Sièges"),
        FurnitureModel(id: "fauteuil-direction", name: "Fauteuil de direction", category: "Bureau", shape: .armchair, width: 70, depth: 70, height: 120, color: "noir", family: "Sièges"),
        FurnitureModel(id: "bibliotheque", name: "Bibliothèque", category: "Bureau", shape: .shelf, width: 100, depth: 35, height: 200, color: "blanc", family: "Rangements"),
        FurnitureModel(id: "caisson", name: "Caisson 3 tiroirs", category: "Bureau", shape: .cabinet, width: 42, depth: 55, height: 60, color: "blanc", family: "Rangements"),
        FurnitureModel(id: "armoire-bureau", name: "Armoire de bureau", category: "Bureau", shape: .cabinet, width: 120, depth: 45, height: 200, color: "gris", family: "Rangements"),

        // Cuisine
        FurnitureModel(id: "plan-travail", name: "Meuble bas + plan de travail", category: "Cuisine", shape: .cabinet, width: 120, depth: 60, height: 90, color: "blanc", family: "Meubles bas"),
        FurnitureModel(id: "meuble-bas-60", name: "Meuble bas 60", category: "Cuisine", shape: .cabinet, width: 60, depth: 60, height: 90, color: "blanc", family: "Meubles bas"),
        FurnitureModel(id: "meuble-evier", name: "Meuble évier 120", category: "Cuisine", shape: .sink, width: 120, depth: 60, height: 90, color: "blanc", family: "Meubles bas"),
        FurnitureModel(id: "ilot", name: "Îlot central", category: "Cuisine", shape: .cabinet, width: 180, depth: 90, height: 90, color: "blanc", family: "Îlots"),
        FurnitureModel(id: "ilot-repas", name: "Îlot repas 220 × 100", category: "Cuisine", shape: .cabinet, width: 220, depth: 100, height: 90, color: "chene", family: "Îlots"),
        FurnitureModel(id: "colonne-four", name: "Colonne four", category: "Cuisine", shape: .cabinet, width: 60, depth: 60, height: 215, color: "blanc", family: "Colonnes"),
        FurnitureModel(id: "colonne-frigo", name: "Colonne frigo encastré", category: "Cuisine", shape: .cabinet, width: 60, depth: 60, height: 215, color: "blanc", family: "Colonnes"),
        FurnitureModel(id: "colonne-rangement", name: "Colonne de rangement", category: "Cuisine", shape: .cabinet, width: 60, depth: 60, height: 215, color: "gris", family: "Colonnes"),
        FurnitureModel(id: "table-160", name: "Table 160 × 90", category: "Cuisine", shape: .table, width: 160, depth: 90, height: 75, color: "chene", family: "Tables"),
        FurnitureModel(id: "table-bistrot", name: "Table bistrot 70 × 70", category: "Cuisine", shape: .table, width: 70, depth: 70, height: 75, color: "noir", family: "Tables"),

        // Électroménager
        FurnitureModel(id: "frigo", name: "Réfrigérateur", category: "Électroménager", shape: .fridge, width: 60, depth: 65, height: 180, color: "blanc", family: "Froid"),
        FurnitureModel(id: "frigo-us", name: "Réfrigérateur américain", category: "Électroménager", shape: .fridge, width: 90, depth: 70, height: 180, color: "gris", family: "Froid"),
        FurnitureModel(id: "frigo-top", name: "Réfrigérateur table top", category: "Électroménager", shape: .fridge, width: 55, depth: 58, height: 85, color: "blanc", family: "Froid"),
        FurnitureModel(id: "congelateur", name: "Congélateur armoire", category: "Électroménager", shape: .fridge, width: 60, depth: 65, height: 185, color: "blanc", family: "Froid"),
        FurnitureModel(id: "cave-vin", name: "Cave à vin", category: "Électroménager", shape: .fridge, width: 60, depth: 60, height: 140, color: "noir", family: "Froid"),
        FurnitureModel(id: "cuisiniere", name: "Cuisinière 60", category: "Électroménager", shape: .cabinet, width: 60, depth: 60, height: 85, color: "blanc", family: "Cuisson"),
        FurnitureModel(id: "piano-cuisson", name: "Piano de cuisson 90", category: "Électroménager", shape: .cabinet, width: 90, depth: 60, height: 90, color: "anthracite", family: "Cuisson"),
        FurnitureModel(id: "lave-vaisselle", name: "Lave-vaisselle 60", category: "Électroménager", shape: .cabinet, width: 60, depth: 60, height: 85, color: "blanc", family: "Lavage"),
        FurnitureModel(id: "lave-vaisselle-45", name: "Lave-vaisselle 45", category: "Électroménager", shape: .cabinet, width: 45, depth: 60, height: 85, color: "blanc", family: "Lavage"),

        // Salle de bain
        FurnitureModel(id: "douche", name: "Douche 90 × 90", category: "Salle de bain", shape: .shower, width: 90, depth: 90, height: 200, color: "blanc", family: "Douches"),
        FurnitureModel(id: "douche-80", name: "Douche 80 × 80", category: "Salle de bain", shape: .shower, width: 80, depth: 80, height: 200, color: "blanc", family: "Douches"),
        FurnitureModel(id: "douche-rect", name: "Douche 120 × 80", category: "Salle de bain", shape: .shower, width: 120, depth: 80, height: 200, color: "blanc", family: "Douches"),
        FurnitureModel(id: "douche-italienne", name: "Douche à l'italienne 140 × 90", category: "Salle de bain", shape: .shower, width: 140, depth: 90, height: 200, color: "blanc", family: "Douches"),
        FurnitureModel(id: "baignoire", name: "Baignoire", category: "Salle de bain", shape: .bathtub, width: 170, depth: 75, height: 55, color: "blanc", family: "Baignoires"),
        FurnitureModel(id: "baignoire-180", name: "Baignoire 180 × 80", category: "Salle de bain", shape: .bathtub, width: 180, depth: 80, height: 55, color: "blanc", family: "Baignoires"),
        FurnitureModel(id: "baignoire-ilot", name: "Baignoire îlot", category: "Salle de bain", shape: .bathtub, width: 170, depth: 80, height: 60, color: "blanc", family: "Baignoires"),
        FurnitureModel(id: "lavabo", name: "Meuble lavabo", category: "Salle de bain", shape: .sink, width: 60, depth: 45, height: 85, color: "blanc", family: "Lavabos"),
        FurnitureModel(id: "vasque-80", name: "Meuble vasque 80", category: "Salle de bain", shape: .sink, width: 80, depth: 46, height: 85, color: "blanc", family: "Lavabos"),
        FurnitureModel(id: "double-vasque", name: "Meuble double vasque", category: "Salle de bain", shape: .sink, width: 120, depth: 50, height: 85, color: "chene", family: "Lavabos"),
        FurnitureModel(id: "lave-mains", name: "Lave-mains", category: "Salle de bain", shape: .sink, width: 40, depth: 25, height: 85, color: "blanc", family: "Lavabos"),
        FurnitureModel(id: "wc", name: "WC", category: "Salle de bain", shape: .toilet, width: 38, depth: 65, height: 80, color: "blanc", family: "WC"),
        FurnitureModel(id: "wc-suspendu", name: "WC suspendu", category: "Salle de bain", shape: .toilet, width: 36, depth: 54, height: 40, color: "blanc", family: "WC"),
        FurnitureModel(id: "bidet", name: "Bidet", category: "Salle de bain", shape: .toilet, width: 36, depth: 56, height: 40, color: "blanc", family: "WC"),
        FurnitureModel(id: "colonne-sdb", name: "Colonne de salle de bain", category: "Salle de bain", shape: .cabinet, width: 35, depth: 30, height: 170, color: "blanc", family: "Rangements"),

        // Buanderie
        FurnitureModel(id: "lave-linge", name: "Lave-linge", category: "Buanderie", shape: .cabinet, width: 60, depth: 60, height: 85, color: "blanc", family: "Linge"),
        FurnitureModel(id: "seche-linge", name: "Sèche-linge", category: "Buanderie", shape: .cabinet, width: 60, depth: 60, height: 85, color: "blanc", family: "Linge"),
        FurnitureModel(id: "colonne-lavage", name: "Lave-linge + sèche-linge en colonne", category: "Buanderie", shape: .cabinet, width: 60, depth: 60, height: 170, color: "blanc", family: "Linge"),
        FurnitureModel(id: "bac-laver", name: "Bac à laver", category: "Buanderie", shape: .sink, width: 60, depth: 50, height: 85, color: "blanc", family: "Linge"),
        FurnitureModel(id: "meuble-buanderie", name: "Meuble de buanderie", category: "Buanderie", shape: .cabinet, width: 120, depth: 60, height: 90, color: "gris", family: "Rangements"),
        FurnitureModel(id: "etagere-buanderie", name: "Étagère métal", category: "Buanderie", shape: .shelf, width: 90, depth: 40, height: 180, color: "anthracite", family: "Rangements"),
        FurnitureModel(id: "chauffe-eau", name: "Chauffe-eau 200 L", category: "Buanderie", shape: .column, width: 60, depth: 60, height: 150, color: "blanc", family: "Technique"),
        FurnitureModel(id: "chaudiere", name: "Chaudière au sol", category: "Buanderie", shape: .cabinet, width: 60, depth: 60, height: 90, color: "blanc", family: "Technique"),

        // Entrée et rangement
        FurnitureModel(id: "meuble-chaussures", name: "Meuble à chaussures", category: "Entrée et rangement", shape: .cabinet, width: 80, depth: 30, height: 100, color: "blanc", family: "Entrée"),
        FurnitureModel(id: "banc-entree", name: "Banc d'entrée", category: "Entrée et rangement", shape: .table, width: 100, depth: 35, height: 45, color: "chene", family: "Entrée"),
        FurnitureModel(id: "console", name: "Console", category: "Entrée et rangement", shape: .table, width: 100, depth: 35, height: 80, color: "noyer", family: "Entrée"),
        FurnitureModel(id: "porte-manteau", name: "Porte-manteau", category: "Entrée et rangement", shape: .column, width: 40, depth: 40, height: 180, color: "noir", family: "Entrée"),
        FurnitureModel(id: "placard", name: "Placard 2 portes coulissantes", category: "Entrée et rangement", shape: .cabinet, width: 160, depth: 62, height: 250, color: "blanc", family: "Placards"),
        FurnitureModel(id: "placard-3", name: "Placard 3 portes coulissantes", category: "Entrée et rangement", shape: .cabinet, width: 240, depth: 62, height: 250, color: "blanc", family: "Placards"),

        // Bâtiment
        FurnitureModel(id: "escalier-droit", name: "Escalier droit", category: "Bâtiment", shape: .stairs, width: 90, depth: 360, height: 270, color: "chene", family: "Escaliers"),
        FurnitureModel(id: "escalier-large", name: "Escalier large", category: "Bâtiment", shape: .stairs, width: 120, depth: 380, height: 270, color: "blanc", family: "Escaliers"),
        FurnitureModel(id: "escalier-beton", name: "Escalier béton (sous-sol)", category: "Bâtiment", shape: .stairs, width: 90, depth: 360, height: 250, color: "gris", family: "Escaliers"),
        FurnitureModel(id: "poteau-beton", name: "Poteau béton 20 × 20", category: "Bâtiment", shape: .column, width: 20, depth: 20, height: 250, color: "gris", family: "Poteaux"),
        FurnitureModel(id: "poteau-bois", name: "Poteau bois 15 × 15", category: "Bâtiment", shape: .column, width: 15, depth: 15, height: 250, color: "chene", family: "Poteaux"),
        FurnitureModel(id: "poteau-acier", name: "Poteau acier HEA 160", category: "Bâtiment", shape: .column, width: 16, depth: 15, height: 250, color: "anthracite", family: "Poteaux"),
        FurnitureModel(id: "poutre-beton", name: "Poutre béton 20 × 30", category: "Bâtiment", shape: .beam, width: 400, depth: 20, height: 30, color: "gris", family: "Poutres"),
        FurnitureModel(id: "poutre-bois", name: "Poutre bois 12 × 22", category: "Bâtiment", shape: .beam, width: 400, depth: 12, height: 22, color: "chene", family: "Poutres"),
        FurnitureModel(id: "ipn", name: "Poutre acier IPN 200", category: "Bâtiment", shape: .beam, width: 400, depth: 9, height: 20, color: "anthracite", family: "Poutres"),
        FurnitureModel(id: "cheminee", name: "Cheminée", category: "Bâtiment", shape: .cabinet, width: 120, depth: 50, height: 110, color: "gris", family: "Chauffage"),
        FurnitureModel(id: "poele", name: "Poêle à bois", category: "Bâtiment", shape: .cabinet, width: 50, depth: 50, height: 100, color: "noir", family: "Chauffage"),

        // Extérieur
        FurnitureModel(id: "arbre", name: "Arbre", category: "Extérieur", shape: .tree, width: 300, depth: 300, height: 450, color: "vert", family: "Végétation"),
        FurnitureModel(id: "arbre-fruitier", name: "Arbre fruitier", category: "Extérieur", shape: .tree, width: 250, depth: 250, height: 350, color: "vert", family: "Végétation"),
        FurnitureModel(id: "arbuste", name: "Arbuste", category: "Extérieur", shape: .tree, width: 120, depth: 120, height: 150, color: "vert", family: "Végétation"),
        FurnitureModel(id: "table-jardin", name: "Table de jardin", category: "Extérieur", shape: .table, width: 180, depth: 90, height: 75, color: "anthracite", family: "Mobilier de jardin"),
        FurnitureModel(id: "chaise-jardin", name: "Chaise de jardin", category: "Extérieur", shape: .chair, width: 50, depth: 55, height: 85, color: "anthracite", family: "Mobilier de jardin"),
        FurnitureModel(id: "canape-jardin", name: "Canapé de jardin", category: "Extérieur", shape: .sofa, width: 180, depth: 80, height: 75, color: "anthracite", family: "Mobilier de jardin"),
        FurnitureModel(id: "transat", name: "Transat", category: "Extérieur", shape: .bed, width: 65, depth: 190, height: 35, color: "beige", family: "Mobilier de jardin"),
        FurnitureModel(id: "barbecue", name: "Barbecue", category: "Extérieur", shape: .cabinet, width: 120, depth: 55, height: 100, color: "noir", family: "Aménagements"),
        FurnitureModel(id: "spa", name: "Spa 200 × 200", category: "Extérieur", shape: .bathtub, width: 200, depth: 200, height: 90, color: "blanc", family: "Aménagements"),
    ]
    // catalogue:fin

    /// Titre grisé de famille dans un menu de meubles (v1.60) ; rend la famille, à passer à l'appel suivant.
    static func familyHeader(_ m: FurnitureModel, after last: String?, in menu: NSMenu) -> String? {
        guard !m.family.isEmpty, m.family != last else { return last }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let head = NSMenuItem(title: m.family, action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        return m.family
    }
    static func model(_ id: String) -> FurnitureModel? { models.first { $0.id == id } ?? Library.model(id) }
    /// Les autres modèles de la même catégorie (v1.59) : pour changer de type de meuble sans le reposer.
    static func variants(_ id: String) -> [FurnitureModel] {
        guard let m = model(id) else { return [] }
        return models.filter { $0.category == m.category }
    }
    /// Change le modèle d'un meuble posé : nom, forme et tailles du nouveau ; la couleur suit si c'était celle du modèle d'avant.
    static func setModel(_ f: inout Furniture, _ id: String) {
        guard let m = model(id) else { return }
        if model(f.model).map({ f.color == $0.color }) ?? true { f.color = m.color }
        f.model = m.id; f.name = m.name; f.shape = m.shape; f.width = m.width; f.depth = m.depth; f.height = m.height
    }
}

struct Furniture: Codable, Equatable {
    var id = UUID()
    var model: String
    var name: String
    var shape: FurnitureShape
    /// Centre du meuble sur le plan (cm).
    var pos: Pt
    /// Rotation en degrés (sens des aiguilles d'une montre sur le plan).
    var rotation: Double = 0
    var width: Double
    var depth: Double
    var height: Double
    var color: String
    /// Hauteur du bas (cm, v1.23) : nil = posé au sol (une poutre se met alors sous le plafond).
    var elevation: Double?

    init(from m: FurnitureModel, at p: Pt) {
        model = m.id; name = m.name; shape = m.shape; pos = p
        width = m.width; depth = m.depth; height = m.height; color = m.color
    }

    private var axes: (Pt, Pt) {
        let r = rotation * .pi / 180
        return (Pt(x: cos(r), y: sin(r)), Pt(x: -sin(r), y: cos(r)))
    }
    /// Point du plan à partir de coordonnées locales (x le long de la largeur, y le long de la profondeur, centrées).
    func world(_ lx: Double, _ ly: Double) -> Pt {
        let (u, v) = axes
        return pos + u * lx + v * ly
    }
    var corners: [Pt] {
        [world(-width / 2, -depth / 2), world(width / 2, -depth / 2), world(width / 2, depth / 2), world(-width / 2, depth / 2)]
    }
    func contains(_ p: Pt) -> Bool {
        let (u, v) = axes
        let d = p - pos
        return abs(d.x * u.x + d.y * u.y) <= width / 2 && abs(d.x * v.x + d.y * v.y) <= depth / 2
    }
}

// MARK: - Matières et couleurs

struct NamedColor { let id: String; let name: String; let color: NSColor }
struct FloorMaterial { let id: String; let name: String; let base: NSColor; let pattern: Pattern
    /// Largeur réelle couverte par la texture (cm) : 100 pour les sols dessinés, la taille de la photo sinon.
    var tile: Double = 100
    enum Pattern { case planks, tiles, plain, grass, carpet, photo }
}

enum Materials {
    private static func c(_ hex: UInt32) -> NSColor {
        NSColor(calibratedRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: 1)
    }

    static let walls: [NamedColor] = [
        NamedColor(id: "blanc", name: "Blanc", color: c(0xEDEBE3)),
        NamedColor(id: "blanc-casse", name: "Blanc cassé", color: c(0xE8E0D0)),
        NamedColor(id: "gris-clair", name: "Gris clair", color: c(0xC9CACC)),
        NamedColor(id: "beige", name: "Beige", color: c(0xD8C7A8)),
        NamedColor(id: "bleu-nuit", name: "Bleu nuit", color: c(0x2E3F5C)),
        NamedColor(id: "bleu-ciel", name: "Bleu ciel", color: c(0xA9C6E0)),
        NamedColor(id: "vert-sauge", name: "Vert sauge", color: c(0xA3B49A)),
        NamedColor(id: "terracotta", name: "Terracotta", color: c(0xC0714F)),
        NamedColor(id: "anthracite", name: "Anthracite", color: c(0x3A3D42)),
    ]

    /// Couleurs des meubles.
    static let colors: [NamedColor] = [
        NamedColor(id: "blanc", name: "Blanc", color: c(0xF1F0EC)),
        NamedColor(id: "chene", name: "Chêne", color: c(0xB88B5E)),
        NamedColor(id: "noyer", name: "Noyer", color: c(0x6B4A33)),
        NamedColor(id: "gris", name: "Gris", color: c(0x8E9196)),
        NamedColor(id: "anthracite", name: "Anthracite", color: c(0x3A3D42)),
        NamedColor(id: "beige", name: "Beige", color: c(0xD8C7A8)),
        NamedColor(id: "bleu", name: "Bleu", color: c(0x3F6FB5)),
        NamedColor(id: "vert", name: "Vert", color: c(0x4F7A45)),
        NamedColor(id: "rouge", name: "Rouge", color: c(0xB5413A)),
        NamedColor(id: "noir", name: "Noir", color: c(0x1E1F22)),
    ]

    static let floors: [FloorMaterial] = [
        FloorMaterial(id: "parquet-clair", name: "Parquet clair", base: c(0xC79F72), pattern: .planks),
        FloorMaterial(id: "parquet-fonce", name: "Parquet foncé", base: c(0x7A5236), pattern: .planks),
        FloorMaterial(id: "carrelage-blanc", name: "Carrelage blanc", base: c(0xE6E4DF), pattern: .tiles),
        FloorMaterial(id: "carrelage-gris", name: "Carrelage gris", base: c(0x8F9196), pattern: .tiles),
        FloorMaterial(id: "beton", name: "Béton ciré", base: c(0xA4A39F), pattern: .plain),
        FloorMaterial(id: "moquette", name: "Moquette beige", base: c(0xCDBB9C), pattern: .carpet),
        FloorMaterial(id: "terrasse", name: "Terrasse bois", base: c(0x9A7350), pattern: .planks),
        FloorMaterial(id: "pelouse", name: "Pelouse", base: c(0x5C8C4D), pattern: .grass),
    ]

    static func wall(_ id: String?) -> NamedColor {
        if let id = id, let c = hex(id) { return NamedColor(id: id, name: "Couleur réelle", color: c) }
        if let t = photo(id) { return NamedColor(id: "photo:" + t.id, name: t.name, color: hex(t.hex) ?? walls[0].color) }
        return walls.first { $0.id == id } ?? walls[0]
    }
    /// « #RRGGBB » → couleur (couleurs réelles relevées sur les photos, objets perso).
    static func hex(_ s: String) -> NSColor? {
        guard s.hasPrefix("#"), s.count == 7, let v = UInt32(s.dropFirst(), radix: 16) else { return nil }
        return c(v)
    }
    static func color(_ id: String) -> NamedColor {
        if let c = hex(id) { return NamedColor(id: id, name: "Couleur réelle", color: c) }
        return colors.first { $0.id == id } ?? colors[0]
    }
    /// Sol : « parquet-clair » ou, avec sa vraie couleur, « parquet-clair#9A7450 ».
    static func floor(_ id: String) -> FloorMaterial {
        if let t = photo(id) { return FloorMaterial(id: "photo:" + t.id, name: t.name, base: hex(t.hex) ?? floors[0].base, pattern: .photo, tile: t.size) }
        let parts = id.split(separator: "#", maxSplits: 1).map(String.init)
        let base = floors.first { $0.id == parts.first } ?? floors[0]
        if parts.count == 2, let c = hex("#" + parts[1]) { return FloorMaterial(id: id, name: base.name + " (couleur réelle)", base: c, pattern: base.pattern) }
        return base
    }

    private static var textureCache: [String: NSImage] = [:]

    // MARK: matières depuis une photo (v1.28)

    /// D'où viennent les matières photo (le projet ouvert ; changé pour les tests).
    static var photoSource: () -> [PhotoTexture] = { Editor.shared.project.textures ?? [] }
    static var photos: [PhotoTexture] { photoSource().filter { !$0.data.isEmpty } }
    static func photo(_ id: String?) -> PhotoTexture? {
        guard let id = id, id.hasPrefix("photo:") else { return nil }
        let key = String(id.dropFirst(6))
        return photos.first { $0.id == key }
    }
    private static var photoCache: [String: (Int, NSImage)] = [:]
    /// L'image d'une matière photo (« photo:<id> »).
    static func photoImage(_ id: String) -> NSImage? {
        guard let t = photo(id) else { return nil }
        if let c = photoCache[t.id], c.0 == t.data.count { return c.1 }
        let b64 = t.data.components(separatedBy: ",").last ?? ""
        guard let d = Data(base64Encoded: b64), let img = NSImage(data: d) else { return nil }
        photoCache[t.id] = (t.data.count, img)
        return img
    }
    /// Carré pris au centre de l'image, 512 px, en JPEG (data URL) ; et sa couleur moyenne « #RRGGBB ».
    static func makePhotoTexture(_ image: NSImage, name: String, size: Double) -> PhotoTexture? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = min(cg.width, cg.height), out = min(512, side)
        guard side > 0, let crop = cg.cropping(to: CGRect(x: (cg.width - side) / 2, y: (cg.height - side) / 2, width: side, height: side)),
              let ctx = CGContext(data: nil, width: out, height: out, bitsPerComponent: 8, bytesPerRow: out * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: out, height: out))
        guard let small = ctx.makeImage() else { return nil }
        // couleur moyenne
        var r = 0, g = 0, b = 0, n = 0
        if let px = ctx.data?.assumingMemoryBound(to: UInt8.self) {
            var k = 0
            while k < out * out * 4 { r += Int(px[k]); g += Int(px[k + 1]); b += Int(px[k + 2]); n += 1; k += 4 * 16 }
        }
        n = max(n, 1)
        let hexs = String(format: "#%02X%02X%02X", r / n, g / n, b / n)
        let rep = NSBitmapImageRep(cgImage: small)
        guard let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else { return nil }
        return PhotoTexture(name: name, size: max(size, 5), hex: hexs, data: "data:image/jpeg;base64," + jpg.base64EncodedString())
    }

    /// Image qui se répète, représentant 1 m × 1 m de sol.
    static func texture(for f: FloorMaterial) -> NSImage {
        if f.pattern == .photo, let img = photoImage(f.id) { return img }
        if let t = textureCache[f.id] { return t }
        let size = 256
        let img = NSImage(size: NSSize(width: size, height: size))
        img.lockFocus()
        f.base.setFill()
        NSRect(x: 0, y: 0, width: size, height: size).fill()
        var rng = SystemRandomNumberGenerator()
        func shade(_ k: CGFloat) -> NSColor { f.base.blended(withFraction: abs(k), of: k > 0 ? .white : .black) ?? f.base }
        switch f.pattern {
        case .planks:
            let plank = size / 8   // lames de 12,5 cm
            for row in 0..<8 {
                var x = row % 2 == 0 ? 0 : -size / 3
                while x < size {
                    let len = size / 2 + Int.random(in: 0...(size / 3), using: &rng)
                    shade(CGFloat.random(in: -0.12...0.10, using: &rng)).setFill()
                    let r = NSRect(x: x, y: row * plank, width: len, height: plank)
                    r.fill()
                    NSColor(white: 0, alpha: 0.25).setStroke()
                    let p = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5)); p.lineWidth = 1; p.stroke()
                    x += len
                }
            }
        case .tiles:
            NSColor(white: 0.35, alpha: 0.5).setStroke()
            let tile = CGFloat(size) / 3   // carreaux de 33 cm
            for k in 0...3 {
                let p = NSBezierPath(); p.lineWidth = 2
                p.move(to: NSPoint(x: CGFloat(k) * tile, y: 0)); p.line(to: NSPoint(x: CGFloat(k) * tile, y: CGFloat(size)))
                p.move(to: NSPoint(x: 0, y: CGFloat(k) * tile)); p.line(to: NSPoint(x: CGFloat(size), y: CGFloat(k) * tile))
                p.stroke()
            }
        case .grass, .carpet, .plain, .photo:
            let n = f.pattern == .plain ? 300 : 3000
            for _ in 0..<n {
                shade(CGFloat.random(in: -0.15...0.12, using: &rng)).setFill()
                let s = CGFloat(f.pattern == .grass ? 3 : 2)
                NSRect(x: CGFloat.random(in: 0...CGFloat(size), using: &rng), y: CGFloat.random(in: 0...CGFloat(size), using: &rng), width: s, height: s).fill()
            }
        }
        img.unlockFocus()
        textureCache[f.id] = img
        return img
    }
}

// MARK: - Pièces : les zones fermées par les murs, avec surface et périmètre

struct Room {
    /// Contour sur l'axe des murs.
    var axis: [Pt]
    /// Contour intérieur (au nu des murs).
    var inner: [Pt]
    var area: Double       // m², intérieur
    var perimeter: Double  // m, intérieur
    var wallArea: Double   // m² de murs à peindre (portes et fenêtres déduites)
    var center: Pt
    /// Hauteur du mur le plus bas de la pièce (cm) : sert à la surface habitable / Carrez.
    var minHeight: Double = 250
}

enum Rooms {
    static func polygonArea(_ p: [Pt]) -> Double {
        var a = 0.0
        for i in p.indices { let j = (i + 1) % p.count; a += p[i].x * p[j].y - p[j].x * p[i].y }
        return a / 2
    }

    static func centroid(_ p: [Pt]) -> Pt {
        let a = polygonArea(p)
        guard abs(a) > 1e-6 else { return p.reduce(Pt(x: 0, y: 0), +) * (1 / Double(max(p.count, 1))) }
        var cx = 0.0, cy = 0.0
        for i in p.indices {
            let j = (i + 1) % p.count
            let f = p[i].x * p[j].y - p[j].x * p[i].y
            cx += (p[i].x + p[j].x) * f; cy += (p[i].y + p[j].y) * f
        }
        return Pt(x: cx / (6 * a), y: cy / (6 * a))
    }

    /// Trouve les pièces fermées : chaque face du graphe des murs (en tournant toujours au plus serré).
    static func find(in plan: Plan) -> [Room] {
        // sommets fusionnés
        var verts: [Pt] = []
        func vid(_ p: Pt) -> Int {
            if let i = verts.firstIndex(where: { $0.dist(p) < 1 }) { return i }
            verts.append(p); return verts.count - 1
        }
        var edges: [(Int, Int, Wall)] = []
        for w in plan.walls where w.length > 1 {
            let a = vid(w.a), b = vid(w.b)
            if a != b { edges.append((a, b, w)) }
        }
        guard edges.count >= 3 else { return [] }
        // demi-arêtes
        struct HE { let from: Int; let to: Int; let wall: Wall }
        var hes: [HE] = []
        for (a, b, w) in edges { hes.append(HE(from: a, to: b, wall: w)); hes.append(HE(from: b, to: a, wall: w)) }
        var out: [Int: [Int]] = [:]
        for (i, h) in hes.enumerated() { out[h.from, default: []].append(i) }
        func angle(_ h: HE) -> Double { let d = verts[h.to] - verts[h.from]; return atan2(d.y, d.x) }

        var used = Set<Int>()
        var rooms: [Room] = []
        for start in hes.indices where !used.contains(start) {
            var cycle: [Int] = []
            var cur = start
            var guardCount = 0
            while !used.contains(cur) && guardCount < hes.count + 2 {
                used.insert(cur); cycle.append(cur); guardCount += 1
                let h = hes[cur]
                let back = atan2(verts[h.from].y - verts[h.to].y, verts[h.from].x - verts[h.to].x)
                // à l'arrivée, on prend la sortie qui tourne le plus à droite (repère y vers le bas)
                var best: (Int, Double)?
                for o in out[h.to] ?? [] {
                    let oh = hes[o]
                    if oh.to == h.from && (out[h.to]?.count ?? 0) > 1 && oh.wall.id == h.wall.id { continue }
                    var turn = angle(oh) - back
                    while turn <= 0 { turn += 2 * .pi }
                    while turn > 2 * .pi { turn -= 2 * .pi }
                    if best == nil || turn > best!.1 { best = (o, turn) }
                }
                guard let next = best?.0 else { break }
                cur = next
            }
            guard cur == start, cycle.count >= 3 else { continue }
            let poly = cycle.map { verts[hes[$0].from] }
            let a = polygonArea(poly)
            // en tournant ainsi, les pièces ont une aire positive ; le contour extérieur, négative
            guard a > 100 else { continue }
            let walls = cycle.map { hes[$0].wall }
            let inner = inset(poly, by: walls.map { $0.thickness / 2 })
            let ia = abs(polygonArea(inner)) / 10000
            var per = 0.0
            for i in inner.indices { per += inner[i].dist(inner[(i + 1) % inner.count]) }
            var wallArea = 0.0
            for (k, w) in walls.enumerated() {
                let len = inner[k].dist(inner[(k + 1) % inner.count])
                wallArea += len * w.height
                for it in plan.items where it.wallID == w.id && it.kind.isOpening { wallArea -= it.width * it.height }
            }
            rooms.append(Room(axis: poly, inner: inner, area: ia, perimeter: per / 100,
                              wallArea: max(wallArea, 0) / 10000, center: centroid(inner), minHeight: walls.map(\.height).min() ?? 250))
        }
        return rooms
    }

    /// Décale chaque côté du polygone vers l'intérieur (de la demi-épaisseur de son mur).
    static func inset(_ p: [Pt], by d: [Double]) -> [Pt] {
        let n = p.count
        let sign: Double = polygonArea(p) < 0 ? -1 : 1
        var lines: [(Pt, Pt)] = []
        for i in 0..<n {
            let a = p[i], b = p[(i + 1) % n]
            let len = max(a.dist(b), 0.0001)
            let dir = (b - a) * (1 / len)
            // normale intérieure
            let nrm = Pt(x: -dir.y, y: dir.x) * sign
            lines.append((a + nrm * d[i], dir))
        }
        var res: [Pt] = []
        for i in 0..<n {
            let (p1, d1) = lines[(i + n - 1) % n], (p2, d2) = lines[i]
            let den = d1.x * d2.y - d1.y * d2.x
            if abs(den) < 1e-9 { res.append(p2); continue }
            let t = ((p2.x - p1.x) * d2.y - (p2.y - p1.y) * d2.x) / den
            res.append(p1 + d1 * t)
        }
        return res
    }
}
