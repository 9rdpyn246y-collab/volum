// Catalogue des meubles (vraies dimensions) et matières — mêmes valeurs que l'app Mac.

export const CATEGORIES = ['Chambre', 'Enfant', 'Salon', 'Salle à manger', 'Bureau', 'Cuisine', 'Électroménager', 'Salle de bain', 'Buanderie', 'Entrée et rangement', 'Bâtiment', 'Extérieur'];

// family (v1.60) : la famille dans la catégorie (Lits, Canapés…), pour ranger les menus et le choix du « Type ».
const M = (id, name, category, shape, width, depth, height, color, family) => ({ id, name, category, shape, width, depth, height, color, family });

export const MODELS = [
  // Chambre
  M('lit-90', 'Lit simple 90 × 190', 'Chambre', 'bed', 90, 190, 50, 'blanc', 'Lits'),
  M('lit-140', 'Lit double 140 × 190', 'Chambre', 'bed', 140, 190, 50, 'blanc', 'Lits'),
  M('lit-160', 'Lit 160 × 200', 'Chambre', 'bed', 160, 200, 50, 'blanc', 'Lits'),
  M('lit-180', 'Lit 180 × 200', 'Chambre', 'bed', 180, 200, 50, 'blanc', 'Lits'),
  M('lit-200', 'Lit 200 × 200', 'Chambre', 'bed', 200, 200, 50, 'blanc', 'Lits'),
  M('lit-coffre', 'Lit coffre 160 × 200', 'Chambre', 'bed', 160, 200, 60, 'chene', 'Lits'),
  M('chevet', 'Table de chevet', 'Chambre', 'nightstand', 45, 40, 55, 'chene', 'Chevets et commodes'),
  M('chevet-etroit', 'Chevet étroit', 'Chambre', 'nightstand', 30, 35, 55, 'blanc', 'Chevets et commodes'),
  M('commode', 'Commode', 'Chambre', 'cabinet', 80, 45, 85, 'chene', 'Chevets et commodes'),
  M('commode-large', 'Commode 6 tiroirs', 'Chambre', 'cabinet', 140, 50, 85, 'blanc', 'Chevets et commodes'),
  M('armoire-2', 'Armoire 2 portes', 'Chambre', 'cabinet', 100, 60, 200, 'blanc', 'Armoires et dressings'),
  M('armoire-3', 'Armoire 3 portes', 'Chambre', 'cabinet', 150, 60, 200, 'blanc', 'Armoires et dressings'),
  M('armoire-4', 'Armoire 4 portes', 'Chambre', 'cabinet', 200, 60, 230, 'blanc', 'Armoires et dressings'),
  M('dressing', 'Dressing ouvert', 'Chambre', 'shelf', 200, 55, 230, 'chene', 'Armoires et dressings'),
  M('etagere', 'Étagère', 'Chambre', 'shelf', 80, 30, 180, 'chene', 'Armoires et dressings'),
  M('coiffeuse', 'Coiffeuse', 'Chambre', 'desk', 100, 45, 75, 'blanc', 'Autres'),
  M('banc-lit', 'Banc de bout de lit', 'Chambre', 'table', 120, 40, 45, 'beige', 'Autres'),
  M('tapis-chambre', 'Tapis 160 × 230', 'Chambre', 'rug', 160, 230, 1, 'beige', 'Autres'),

  // Enfant
  M('lit-bebe', 'Lit bébé 60 × 120', 'Enfant', 'bed', 66, 126, 60, 'blanc', 'Lits'),
  M('lit-enfant', 'Lit enfant 90 × 190', 'Enfant', 'bed', 90, 190, 40, 'blanc', 'Lits'),
  M('lit-evolutif', 'Lit évolutif 70 × 140', 'Enfant', 'bed', 76, 146, 45, 'chene', 'Lits'),
  M('table-langer', 'Table à langer', 'Enfant', 'cabinet', 80, 55, 95, 'blanc', 'Rangements'),
  M('coffre-jouets', 'Coffre à jouets', 'Enfant', 'cabinet', 80, 40, 45, 'bleu', 'Rangements'),
  M('etagere-enfant', 'Étagère basse', 'Enfant', 'shelf', 60, 30, 100, 'blanc', 'Rangements'),
  M('bureau-enfant', 'Bureau enfant', 'Enfant', 'desk', 100, 55, 65, 'blanc', 'Bureau'),
  M('chaise-enfant', 'Chaise enfant', 'Enfant', 'chair', 35, 35, 60, 'vert', 'Bureau'),

  // Salon
  M('canape-2', 'Canapé 2 places', 'Salon', 'sofa', 160, 90, 85, 'gris', 'Canapés'),
  M('canape-3', 'Canapé 3 places', 'Salon', 'sofa', 210, 90, 85, 'gris', 'Canapés'),
  M('canape-4', 'Canapé 4 places', 'Salon', 'sofa', 260, 95, 85, 'beige', 'Canapés'),   // v1.59
  M('canape-angle', 'Canapé d\'angle 250 × 180', 'Salon', 'sofa', 250, 180, 85, 'gris', 'Canapés'),
  M('canape-lit', 'Canapé convertible', 'Salon', 'sofa', 200, 95, 85, 'anthracite', 'Canapés'),
  M('meridienne', 'Méridienne', 'Salon', 'sofa', 180, 80, 80, 'beige', 'Canapés'),
  M('fauteuil', 'Fauteuil', 'Salon', 'armchair', 80, 80, 85, 'bleu', 'Fauteuils et poufs'),
  M('fauteuil-relax', 'Fauteuil relax', 'Salon', 'armchair', 85, 95, 105, 'anthracite', 'Fauteuils et poufs'),
  M('pouf', 'Pouf', 'Salon', 'cabinet', 50, 50, 42, 'beige', 'Fauteuils et poufs'),
  M('table-basse', 'Table basse', 'Salon', 'table', 110, 60, 40, 'chene', 'Tables'),
  M('table-basse-carree', 'Table basse carrée 80 × 80', 'Salon', 'table', 80, 80, 40, 'noyer', 'Tables'),
  M('bout-canape', 'Bout de canapé', 'Salon', 'table', 45, 45, 55, 'noir', 'Tables'),
  M('meuble-tv', 'Meuble TV', 'Salon', 'cabinet', 160, 40, 50, 'anthracite', 'Meubles et rangements'),
  M('buffet-bas', 'Buffet bas', 'Salon', 'cabinet', 180, 45, 80, 'chene', 'Meubles et rangements'),
  M('vitrine', 'Vitrine', 'Salon', 'cabinet', 90, 40, 190, 'noyer', 'Meubles et rangements'),
  M('bibliotheque-murale', 'Bibliothèque murale', 'Salon', 'shelf', 200, 35, 220, 'blanc', 'Meubles et rangements'),
  M('tapis', 'Tapis 200 × 140', 'Salon', 'rug', 200, 140, 1, 'beige', 'Tapis'),
  M('tapis-grand', 'Tapis 300 × 200', 'Salon', 'rug', 300, 200, 1, 'gris', 'Tapis'),

  // Salle à manger
  M('table-4', 'Table 4 personnes 120 × 80', 'Salle à manger', 'table', 120, 80, 75, 'chene', 'Tables'),
  M('table-6', 'Table 6 personnes 180 × 90', 'Salle à manger', 'table', 180, 90, 75, 'chene', 'Tables'),
  M('table-8', 'Table 8 personnes 240 × 100', 'Salle à manger', 'table', 240, 100, 75, 'noyer', 'Tables'),
  M('table-carree', 'Table carrée 90 × 90', 'Salle à manger', 'table', 90, 90, 75, 'blanc', 'Tables'),
  M('table-haute', 'Table haute 140 × 60', 'Salle à manger', 'table', 140, 60, 105, 'anthracite', 'Tables'),
  M('chaise-salle', 'Chaise de salle à manger', 'Salle à manger', 'chair', 45, 52, 90, 'chene', 'Chaises et bancs'),
  M('tabouret-bar', 'Tabouret de bar', 'Salle à manger', 'chair', 40, 40, 75, 'noir', 'Chaises et bancs'),
  M('banc', 'Banc 160', 'Salle à manger', 'table', 160, 35, 45, 'chene', 'Chaises et bancs'),
  M('buffet', 'Buffet 4 portes', 'Salle à manger', 'cabinet', 200, 45, 85, 'blanc', 'Rangements'),
  M('vaisselier', 'Vaisselier', 'Salle à manger', 'cabinet', 120, 45, 200, 'chene', 'Rangements'),

  // Bureau
  M('bureau-120', 'Bureau 120 × 60', 'Bureau', 'desk', 120, 60, 75, 'chene', 'Bureaux'),
  M('bureau-140', 'Bureau 140 × 70', 'Bureau', 'desk', 140, 70, 75, 'blanc', 'Bureaux'),
  M('bureau-angle', 'Bureau d\'angle 160 × 120', 'Bureau', 'desk', 160, 120, 75, 'blanc', 'Bureaux'),
  M('bureau-debout', 'Bureau assis-debout 160 × 80', 'Bureau', 'desk', 160, 80, 75, 'anthracite', 'Bureaux'),
  M('secretaire', 'Secrétaire', 'Bureau', 'cabinet', 90, 45, 120, 'noyer', 'Bureaux'),
  M('chaise', 'Chaise', 'Bureau', 'chair', 45, 50, 90, 'anthracite', 'Sièges'),
  M('chaise-bureau', 'Chaise de bureau', 'Bureau', 'armchair', 60, 60, 110, 'anthracite', 'Sièges'),
  M('fauteuil-direction', 'Fauteuil de direction', 'Bureau', 'armchair', 70, 70, 120, 'noir', 'Sièges'),
  M('bibliotheque', 'Bibliothèque', 'Bureau', 'shelf', 100, 35, 200, 'blanc', 'Rangements'),
  M('caisson', 'Caisson 3 tiroirs', 'Bureau', 'cabinet', 42, 55, 60, 'blanc', 'Rangements'),
  M('armoire-bureau', 'Armoire de bureau', 'Bureau', 'cabinet', 120, 45, 200, 'gris', 'Rangements'),

  // Cuisine
  M('plan-travail', 'Meuble bas + plan de travail', 'Cuisine', 'cabinet', 120, 60, 90, 'blanc', 'Meubles bas'),
  M('meuble-bas-60', 'Meuble bas 60', 'Cuisine', 'cabinet', 60, 60, 90, 'blanc', 'Meubles bas'),
  M('meuble-evier', 'Meuble évier 120', 'Cuisine', 'sink', 120, 60, 90, 'blanc', 'Meubles bas'),
  M('ilot', 'Îlot central', 'Cuisine', 'cabinet', 180, 90, 90, 'blanc', 'Îlots'),   // v1.59
  M('ilot-repas', 'Îlot repas 220 × 100', 'Cuisine', 'cabinet', 220, 100, 90, 'chene', 'Îlots'),
  M('colonne-four', 'Colonne four', 'Cuisine', 'cabinet', 60, 60, 215, 'blanc', 'Colonnes'),
  M('colonne-frigo', 'Colonne frigo encastré', 'Cuisine', 'cabinet', 60, 60, 215, 'blanc', 'Colonnes'),
  M('colonne-rangement', 'Colonne de rangement', 'Cuisine', 'cabinet', 60, 60, 215, 'gris', 'Colonnes'),
  M('table-160', 'Table 160 × 90', 'Cuisine', 'table', 160, 90, 75, 'chene', 'Tables'),
  M('table-bistrot', 'Table bistrot 70 × 70', 'Cuisine', 'table', 70, 70, 75, 'noir', 'Tables'),

  // Électroménager
  M('frigo', 'Réfrigérateur', 'Électroménager', 'fridge', 60, 65, 180, 'blanc', 'Froid'),
  M('frigo-us', 'Réfrigérateur américain', 'Électroménager', 'fridge', 90, 70, 180, 'gris', 'Froid'),
  M('frigo-top', 'Réfrigérateur table top', 'Électroménager', 'fridge', 55, 58, 85, 'blanc', 'Froid'),
  M('congelateur', 'Congélateur armoire', 'Électroménager', 'fridge', 60, 65, 185, 'blanc', 'Froid'),
  M('cave-vin', 'Cave à vin', 'Électroménager', 'fridge', 60, 60, 140, 'noir', 'Froid'),
  M('cuisiniere', 'Cuisinière 60', 'Électroménager', 'cabinet', 60, 60, 85, 'blanc', 'Cuisson'),
  M('piano-cuisson', 'Piano de cuisson 90', 'Électroménager', 'cabinet', 90, 60, 90, 'anthracite', 'Cuisson'),
  M('lave-vaisselle', 'Lave-vaisselle 60', 'Électroménager', 'cabinet', 60, 60, 85, 'blanc', 'Lavage'),
  M('lave-vaisselle-45', 'Lave-vaisselle 45', 'Électroménager', 'cabinet', 45, 60, 85, 'blanc', 'Lavage'),

  // Salle de bain
  M('douche', 'Douche 90 × 90', 'Salle de bain', 'shower', 90, 90, 200, 'blanc', 'Douches'),
  M('douche-80', 'Douche 80 × 80', 'Salle de bain', 'shower', 80, 80, 200, 'blanc', 'Douches'),
  M('douche-rect', 'Douche 120 × 80', 'Salle de bain', 'shower', 120, 80, 200, 'blanc', 'Douches'),
  M('douche-italienne', 'Douche à l\'italienne 140 × 90', 'Salle de bain', 'shower', 140, 90, 200, 'blanc', 'Douches'),   // v1.59
  M('baignoire', 'Baignoire', 'Salle de bain', 'bathtub', 170, 75, 55, 'blanc', 'Baignoires'),
  M('baignoire-180', 'Baignoire 180 × 80', 'Salle de bain', 'bathtub', 180, 80, 55, 'blanc', 'Baignoires'),
  M('baignoire-ilot', 'Baignoire îlot', 'Salle de bain', 'bathtub', 170, 80, 60, 'blanc', 'Baignoires'),
  M('lavabo', 'Meuble lavabo', 'Salle de bain', 'sink', 60, 45, 85, 'blanc', 'Lavabos'),
  M('vasque-80', 'Meuble vasque 80', 'Salle de bain', 'sink', 80, 46, 85, 'blanc', 'Lavabos'),
  M('double-vasque', 'Meuble double vasque', 'Salle de bain', 'sink', 120, 50, 85, 'chene', 'Lavabos'),   // v1.59
  M('lave-mains', 'Lave-mains', 'Salle de bain', 'sink', 40, 25, 85, 'blanc', 'Lavabos'),
  M('wc', 'WC', 'Salle de bain', 'toilet', 38, 65, 80, 'blanc', 'WC'),
  M('wc-suspendu', 'WC suspendu', 'Salle de bain', 'toilet', 36, 54, 40, 'blanc', 'WC'),
  M('bidet', 'Bidet', 'Salle de bain', 'toilet', 36, 56, 40, 'blanc', 'WC'),
  M('colonne-sdb', 'Colonne de salle de bain', 'Salle de bain', 'cabinet', 35, 30, 170, 'blanc', 'Rangements'),

  // Buanderie
  M('lave-linge', 'Lave-linge', 'Buanderie', 'cabinet', 60, 60, 85, 'blanc', 'Linge'),
  M('seche-linge', 'Sèche-linge', 'Buanderie', 'cabinet', 60, 60, 85, 'blanc', 'Linge'),
  M('colonne-lavage', 'Lave-linge + sèche-linge en colonne', 'Buanderie', 'cabinet', 60, 60, 170, 'blanc', 'Linge'),
  M('bac-laver', 'Bac à laver', 'Buanderie', 'sink', 60, 50, 85, 'blanc', 'Linge'),
  M('meuble-buanderie', 'Meuble de buanderie', 'Buanderie', 'cabinet', 120, 60, 90, 'gris', 'Rangements'),
  M('etagere-buanderie', 'Étagère métal', 'Buanderie', 'shelf', 90, 40, 180, 'anthracite', 'Rangements'),
  M('chauffe-eau', 'Chauffe-eau 200 L', 'Buanderie', 'column', 60, 60, 150, 'blanc', 'Technique'),
  M('chaudiere', 'Chaudière au sol', 'Buanderie', 'cabinet', 60, 60, 90, 'blanc', 'Technique'),

  // Entrée et rangement
  M('meuble-chaussures', 'Meuble à chaussures', 'Entrée et rangement', 'cabinet', 80, 30, 100, 'blanc', 'Entrée'),
  M('banc-entree', 'Banc d\'entrée', 'Entrée et rangement', 'table', 100, 35, 45, 'chene', 'Entrée'),
  M('console', 'Console', 'Entrée et rangement', 'table', 100, 35, 80, 'noyer', 'Entrée'),
  M('porte-manteau', 'Porte-manteau', 'Entrée et rangement', 'column', 40, 40, 180, 'noir', 'Entrée'),
  M('placard', 'Placard 2 portes coulissantes', 'Entrée et rangement', 'cabinet', 160, 62, 250, 'blanc', 'Placards'),
  M('placard-3', 'Placard 3 portes coulissantes', 'Entrée et rangement', 'cabinet', 240, 62, 250, 'blanc', 'Placards'),

  // Bâtiment
  M('escalier-droit', 'Escalier droit', 'Bâtiment', 'stairs', 90, 360, 270, 'chene', 'Escaliers'),
  M('escalier-large', 'Escalier large', 'Bâtiment', 'stairs', 120, 380, 270, 'blanc', 'Escaliers'),
  M('escalier-beton', 'Escalier béton (sous-sol)', 'Bâtiment', 'stairs', 90, 360, 250, 'gris', 'Escaliers'),
  M('poteau-beton', 'Poteau béton 20 × 20', 'Bâtiment', 'column', 20, 20, 250, 'gris', 'Poteaux'),
  M('poteau-bois', 'Poteau bois 15 × 15', 'Bâtiment', 'column', 15, 15, 250, 'chene', 'Poteaux'),
  M('poteau-acier', 'Poteau acier HEA 160', 'Bâtiment', 'column', 16, 15, 250, 'anthracite', 'Poteaux'),
  M('poutre-beton', 'Poutre béton 20 × 30', 'Bâtiment', 'beam', 400, 20, 30, 'gris', 'Poutres'),
  M('poutre-bois', 'Poutre bois 12 × 22', 'Bâtiment', 'beam', 400, 12, 22, 'chene', 'Poutres'),
  M('ipn', 'Poutre acier IPN 200', 'Bâtiment', 'beam', 400, 9, 20, 'anthracite', 'Poutres'),
  M('cheminee', 'Cheminée', 'Bâtiment', 'cabinet', 120, 50, 110, 'gris', 'Chauffage'),
  M('poele', 'Poêle à bois', 'Bâtiment', 'cabinet', 50, 50, 100, 'noir', 'Chauffage'),

  // Extérieur
  M('arbre', 'Arbre', 'Extérieur', 'tree', 300, 300, 450, 'vert', 'Végétation'),
  M('arbre-fruitier', 'Arbre fruitier', 'Extérieur', 'tree', 250, 250, 350, 'vert', 'Végétation'),
  M('arbuste', 'Arbuste', 'Extérieur', 'tree', 120, 120, 150, 'vert', 'Végétation'),
  M('table-jardin', 'Table de jardin', 'Extérieur', 'table', 180, 90, 75, 'anthracite', 'Mobilier de jardin'),
  M('chaise-jardin', 'Chaise de jardin', 'Extérieur', 'chair', 50, 55, 85, 'anthracite', 'Mobilier de jardin'),
  M('canape-jardin', 'Canapé de jardin', 'Extérieur', 'sofa', 180, 80, 75, 'anthracite', 'Mobilier de jardin'),
  M('transat', 'Transat', 'Extérieur', 'bed', 65, 190, 35, 'beige', 'Mobilier de jardin'),
  M('barbecue', 'Barbecue', 'Extérieur', 'cabinet', 120, 55, 100, 'noir', 'Aménagements'),
  M('spa', 'Spa 200 × 200', 'Extérieur', 'bathtub', 200, 200, 90, 'blanc', 'Aménagements'),
];

export const WALL_COLORS = [
  { id: 'blanc', name: 'Blanc', hex: '#EDEBE3' },
  { id: 'blanc-casse', name: 'Blanc cassé', hex: '#E8E0D0' },
  { id: 'gris-clair', name: 'Gris clair', hex: '#C9CACC' },
  { id: 'beige', name: 'Beige', hex: '#D8C7A8' },
  { id: 'bleu-nuit', name: 'Bleu nuit', hex: '#2E3F5C' },
  { id: 'bleu-ciel', name: 'Bleu ciel', hex: '#A9C6E0' },
  { id: 'vert-sauge', name: 'Vert sauge', hex: '#A3B49A' },
  { id: 'terracotta', name: 'Terracotta', hex: '#C0714F' },
  { id: 'anthracite', name: 'Anthracite', hex: '#3A3D42' },
];

export const COLORS = [
  { id: 'blanc', name: 'Blanc', hex: '#F1F0EC' },
  { id: 'chene', name: 'Chêne', hex: '#B88B5E' },
  { id: 'noyer', name: 'Noyer', hex: '#6B4A33' },
  { id: 'gris', name: 'Gris', hex: '#8E9196' },
  { id: 'anthracite', name: 'Anthracite', hex: '#3A3D42' },
  { id: 'beige', name: 'Beige', hex: '#D8C7A8' },
  { id: 'bleu', name: 'Bleu', hex: '#3F6FB5' },
  { id: 'vert', name: 'Vert', hex: '#4F7A45' },
  { id: 'rouge', name: 'Rouge', hex: '#B5413A' },
  { id: 'noir', name: 'Noir', hex: '#1E1F22' },
];

/** Finitions des prises, interrupteurs et lampes (v1.32) : la couleur (hex) est gardée dans item.color. */
export const FINISHES = [
  { id: '', name: 'Blanc (de base)', hex: '#F7F7F5' },
  { id: '#F1EEE6', name: 'Crème', hex: '#F1EEE6' },
  { id: '#B9BCC0', name: 'Alu', hex: '#B9BCC0' },
  { id: '#B89B5E', name: 'Laiton', hex: '#B89B5E' },
  { id: '#8E9196', name: 'Gris', hex: '#8E9196' },
  { id: '#3A3D42', name: 'Anthracite', hex: '#3A3D42' },
  { id: '#1E1F22', name: 'Noir', hex: '#1E1F22' },
  { id: '#B88B5E', name: 'Bois', hex: '#B88B5E' },
];

export const FLOORS = [
  { id: 'parquet-clair', name: 'Parquet clair', hex: '#C79F72', pattern: 'planks' },
  { id: 'parquet-fonce', name: 'Parquet foncé', hex: '#7A5236', pattern: 'planks' },
  { id: 'carrelage-blanc', name: 'Carrelage blanc', hex: '#E6E4DF', pattern: 'tiles' },
  { id: 'carrelage-gris', name: 'Carrelage gris', hex: '#8F9196', pattern: 'tiles' },
  { id: 'beton', name: 'Béton ciré', hex: '#A4A39F', pattern: 'plain' },
  { id: 'moquette', name: 'Moquette beige', hex: '#CDBB9C', pattern: 'carpet' },
  { id: 'terrasse', name: 'Terrasse bois', hex: '#9A7350', pattern: 'planks' },
  { id: 'pelouse', name: 'Pelouse', hex: '#5C8C4D', pattern: 'grass' },
];

const isHex = (s) => typeof s === 'string' && /^#[0-9A-Fa-f]{6}$/.test(s);
// Matières depuis une photo (v1.28) : gardées dans le projet (project.textures), id « photo:<id> ».
let photoSource = () => [];
export function setPhotoSource(fn) { photoSource = fn; }
export const photos = () => (photoSource() || []).filter((t) => t && t.id && t.data);
/** La matière photo d'un id « photo:… » (ou null). */
export function photo(id) {
  if (typeof id !== 'string' || !id.startsWith('photo:')) return null;
  const t = photos().find((x) => 'photo:' + x.id === id);
  return t ? { id, name: t.name || 'Photo', hex: isHex(t.hex) ? t.hex : '#B0B0B0', pattern: 'photo', img: t.data, size: Math.max(+t.size || 100, 5) } : null;
}
export const wallColor = (id) => (isHex(id) ? id : photo(id)?.hex || (WALL_COLORS.find((c) => c.id === id) || WALL_COLORS[0]).hex);
export const color = (id) => (isHex(id) ? id : (COLORS.find((c) => c.id === id) || COLORS[0]).hex);
/** Sol : « parquet-clair » ou, avec sa vraie couleur, « parquet-clair#9A7450 » (comme l'app Mac). */
export function floor(id) {
  const ph = photo(id); if (ph) return ph;
  const [base, hex] = String(id || '').split('#');
  const f = FLOORS.find((x) => x.id === base) || FLOORS[0];
  return hex && /^[0-9A-Fa-f]{6}$/.test(hex) ? { ...f, hex: '#' + hex } : f;
}
/** Objets perso (« Mes objets »), remplis par library.js. */
export const CUSTOM = [];
/** Les autres modèles de la même catégorie (v1.59) : pour changer de type de meuble sans le reposer. */
export const variants = (id) => { const m = model(id); return m ? [...MODELS, ...CUSTOM].filter((x) => x.category === m.category) : []; };
/** Change le modèle d'un meuble posé : nom, forme et tailles du nouveau modèle ; la couleur suit si c'était celle du modèle d'avant. */
export function setModel(f, id) {
  const old = model(f.model), m = model(id); if (!m) return;
  if (!old || f.color === old.color) f.color = m.color;
  Object.assign(f, { model: m.id, name: m.name, shape: m.shape, width: m.width, depth: m.depth, height: m.height });
}
export const model = (id) => MODELS.find((m) => m.id === id) || CUSTOM.find((m) => m.id === id);
