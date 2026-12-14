// Catalogue des meubles (vraies dimensions) et matières — mêmes valeurs que l'app Mac.

export const CATEGORIES = ['Chambre', 'Salon', 'Bureau', 'Cuisine', 'Salle de bain', 'Bâtiment', 'Extérieur'];

const M = (id, name, category, shape, width, depth, height, color) => ({ id, name, category, shape, width, depth, height, color });

export const MODELS = [
  M('lit-90', 'Lit simple 90 × 190', 'Chambre', 'bed', 90, 190, 50, 'blanc'),
  M('lit-140', 'Lit double 140 × 190', 'Chambre', 'bed', 140, 190, 50, 'blanc'),
  M('lit-160', 'Lit 160 × 200', 'Chambre', 'bed', 160, 200, 50, 'blanc'),
  M('lit-180', 'Lit 180 × 200', 'Chambre', 'bed', 180, 200, 50, 'blanc'),
  M('chevet', 'Table de chevet', 'Chambre', 'nightstand', 45, 40, 55, 'chene'),
  M('armoire-2', 'Armoire 2 portes', 'Chambre', 'cabinet', 100, 60, 200, 'blanc'),
  M('armoire-3', 'Armoire 3 portes', 'Chambre', 'cabinet', 150, 60, 200, 'blanc'),
  M('commode', 'Commode', 'Chambre', 'cabinet', 80, 45, 85, 'chene'),
  M('etagere', 'Étagère', 'Chambre', 'shelf', 80, 30, 180, 'chene'),

  M('canape-3', 'Canapé 3 places', 'Salon', 'sofa', 210, 90, 85, 'gris'),
  M('canape-2', 'Canapé 2 places', 'Salon', 'sofa', 160, 90, 85, 'gris'),
  M('canape-4', 'Canapé 4 places', 'Salon', 'sofa', 260, 95, 85, 'beige'),   // v1.59
  M('fauteuil', 'Fauteuil', 'Salon', 'armchair', 80, 80, 85, 'bleu'),
  M('table-basse', 'Table basse', 'Salon', 'table', 110, 60, 40, 'chene'),
  M('meuble-tv', 'Meuble TV', 'Salon', 'cabinet', 160, 40, 50, 'anthracite'),
  M('tapis', 'Tapis 200 × 140', 'Salon', 'rug', 200, 140, 1, 'beige'),

  M('bureau-120', 'Bureau 120 × 60', 'Bureau', 'desk', 120, 60, 75, 'chene'),
  M('bureau-140', 'Bureau 140 × 70', 'Bureau', 'desk', 140, 70, 75, 'blanc'),
  M('chaise', 'Chaise', 'Bureau', 'chair', 45, 50, 90, 'anthracite'),
  M('chaise-bureau', 'Chaise de bureau', 'Bureau', 'armchair', 60, 60, 110, 'anthracite'),
  M('bibliotheque', 'Bibliothèque', 'Bureau', 'shelf', 100, 35, 200, 'blanc'),

  M('table-160', 'Table 160 × 90', 'Cuisine', 'table', 160, 90, 75, 'chene'),
  M('frigo', 'Réfrigérateur', 'Cuisine', 'fridge', 60, 65, 180, 'blanc'),
  M('plan-travail', 'Meuble bas + plan de travail', 'Cuisine', 'cabinet', 120, 60, 90, 'blanc'),
  M('ilot', 'Îlot central', 'Cuisine', 'cabinet', 180, 90, 90, 'blanc'),   // v1.59
  M('colonne-four', 'Colonne four', 'Cuisine', 'cabinet', 60, 60, 215, 'blanc'),
  M('frigo-us', 'Réfrigérateur américain', 'Cuisine', 'fridge', 90, 70, 180, 'gris'),

  M('douche', 'Douche 90 × 90', 'Salle de bain', 'shower', 90, 90, 200, 'blanc'),
  M('douche-italienne', 'Douche à l\'italienne 140 × 90', 'Salle de bain', 'shower', 140, 90, 200, 'blanc'),   // v1.59
  M('baignoire', 'Baignoire', 'Salle de bain', 'bathtub', 170, 75, 55, 'blanc'),
  M('lavabo', 'Meuble lavabo', 'Salle de bain', 'sink', 60, 45, 85, 'blanc'),
  M('double-vasque', 'Meuble double vasque', 'Salle de bain', 'sink', 120, 50, 85, 'chene'),   // v1.59
  M('wc', 'WC', 'Salle de bain', 'toilet', 38, 65, 80, 'blanc'),

  M('escalier-droit', 'Escalier droit', 'Bâtiment', 'stairs', 90, 360, 270, 'chene'),
  M('escalier-large', 'Escalier large', 'Bâtiment', 'stairs', 120, 380, 270, 'blanc'),
  M('escalier-beton', 'Escalier béton (sous-sol)', 'Bâtiment', 'stairs', 90, 360, 250, 'gris'),
  M('poteau-beton', 'Poteau béton 20 × 20', 'Bâtiment', 'column', 20, 20, 250, 'gris'),
  M('poteau-bois', 'Poteau bois 15 × 15', 'Bâtiment', 'column', 15, 15, 250, 'chene'),
  M('poutre-beton', 'Poutre béton 20 × 30', 'Bâtiment', 'beam', 400, 20, 30, 'gris'),
  M('poutre-bois', 'Poutre bois 12 × 22', 'Bâtiment', 'beam', 400, 12, 22, 'chene'),
  M('ipn', 'Poutre acier IPN 200', 'Bâtiment', 'beam', 400, 9, 20, 'anthracite'),
  M('arbre', 'Arbre', 'Extérieur', 'tree', 300, 300, 450, 'vert'),
  M('table-jardin', 'Table de jardin', 'Extérieur', 'table', 180, 90, 75, 'anthracite'),
  M('transat', 'Transat', 'Extérieur', 'bed', 65, 190, 35, 'beige'),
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
