// Symboles électriques normalisés (NF EN 60617 / CEI 60617), v1.30. Utilisés sur le plan, dans le schéma unifilaire
// et dans la bibliothèque « Symboles électriques ». Le même tableau est copié pour l'app Mac par scripts/gen-symbols.mjs
// (Sources/SymbolsData.swift) : ne modifier que ce fichier, puis relancer le script.
//
// Chaque symbole est dessiné dans un carré de −12 à 12 (y vers le bas) ; le raccordement (le mur, ou la ligne du circuit)
// arrive par le bas (y = 12). Opérations :
//   ['l', x1, y1, x2, y2]        trait
//   ['c', cx, cy, r]             cercle (trait)
//   ['C', cx, cy, r]             disque plein
//   ['a', cx, cy, r, a0, a1]     arc de a0 à a1 degrés (0 = droite, 90 = bas), sens des aiguilles d'une montre
//   ['r', x, y, w, h]            rectangle (trait)
//   ['t', x, y, taille, texte]   texte centré

const X = (cx, cy, r) => { const k = r * 0.7071; return [['l', cx - k, cy - k, cx + k, cy + k], ['l', cx - k, cy + k, cx + k, cy - k]]; };
// prise de courant : demi-cercle tourné vers le haut, avec la ligne d'arrivée ; + barre de terre (2P+T)
const SOCKET = [['a', 0, 4, 8, 180, 360], ['l', -8, 4, 8, 4], ['l', 0, 4, 0, 12]];
const EARTH_BAR = [['l', -8, -6, 8, -6]];
const sw = (n, two = false) => {   // interrupteur : petit cercle + levier avec n tirets (et de l'autre côté pour un va-et-vient)
  const o = [['c', 0, 6, 2.6], ['l', 0, 8.6, 0, 12], ['l', 1.9, 4.2, 9, -4]];
  for (let k = 0; k < n; k++) o.push(['l', 9 - k * 2.6, -4 + k * 2.6, 11.6 - k * 2.6, -1.4 + k * 2.6]);
  if (two) o.push(['l', -2.3, 7.2, -10, 11], ['l', -10, 11, -11.2, 8.4]);
  return o;
};
const appliance = (txt) => [['c', 0, 0, 10], ['t', 0, 0.5, txt.length > 3 ? 6 : txt.length > 2 ? 7 : 8.5, txt], ['l', 0, 10, 0, 12]];

export const SYMBOLS = [
  // prises (circuit prises 16 / 20 A)
  { id: 'prise', name: 'Prise 2P+T', group: 'Prises', kind: 'outlet', ops: [...SOCKET, ...EARTH_BAR] },
  { id: 'prise-double', name: 'Prise double 2P+T', group: 'Prises', kind: 'outlet', ops: [...SOCKET, ...EARTH_BAR, ['t', 10, -9, 7, '2']] },
  { id: 'prise-commandee', name: 'Prise commandée', group: 'Prises', kind: 'outlet', ops: [...SOCKET, ...EARTH_BAR, ['l', -4, 12, 4, 7]] },
  { id: 'prise-etanche', name: 'Prise étanche (IP44)', group: 'Prises', kind: 'outlet', ops: [...SOCKET, ...EARTH_BAR, ['t', 0, -10.5, 5, 'IP44']] },
  { id: 'usb', name: 'Prise USB', group: 'Prises', kind: 'outlet', ops: [...SOCKET, ...EARTH_BAR, ['t', 0, 0.5, 5, 'USB']] },
  // v1.60 : plus de types de prises
  { id: 'prise-usbc', name: 'Prise USB-C', group: 'Prises', kind: 'outlet', ops: [...SOCKET, ...EARTH_BAR, ['t', 0, 0.5, 4.5, 'USB-C']] },
  { id: 'prise-triple', name: 'Prise triple 2P+T', group: 'Prises', kind: 'outlet', ops: [...SOCKET, ...EARTH_BAR, ['t', 10, -9, 7, '3']] },
  { id: 'prise-sol', name: 'Prise de sol', group: 'Prises', kind: 'outlet', ops: [...SOCKET, ...EARTH_BAR, ['r', -11, -10, 22, 22]] },
  { id: 'prise-rasoir', name: 'Prise rasoir (salle de bain)', group: 'Prises', kind: 'outlet', ops: [...SOCKET, ['t', 0, -9, 5, 'RAS']] },
  { id: 'prise-exterieure', name: 'Prise extérieure (IP55)', group: 'Prises', kind: 'outlet', ops: [...SOCKET, ...EARTH_BAR, ['t', 0, -10.5, 5, 'IP55']] },
  // éclairage
  { id: 'point', name: 'Point lumineux (plafond)', group: 'Éclairage', kind: 'lamp', ops: [['c', 0, 0, 9], ...X(0, 0, 9)] },
  { id: 'applique', name: 'Applique murale', group: 'Éclairage', kind: 'lamp', ops: [['c', 0, 0, 7], ...X(0, 0, 7), ['l', -9, 10, 9, 10], ['l', 0, 7, 0, 10]] },
  { id: 'spot', name: 'Spot encastré', group: 'Éclairage', kind: 'lamp', ops: [['c', 0, 0, 6], ['C', 0, 0, 2]] },
  { id: 'reglette', name: 'Réglette (tube)', group: 'Éclairage', kind: 'lamp', ops: [['l', -11, 0, 11, 0], ['l', -11, -4, -11, 4], ['l', 11, -4, 11, 4]] },
  { id: 'ruban', name: 'Ruban LED', group: 'Éclairage', kind: 'lamp', ops: [['l', -11, 0, -7, 0], ['l', -3, 0, 1, 0], ['l', 5, 0, 9, 0], ['C', -9, 0, 1.4], ['C', -1, 0, 1.4], ['C', 7, 0, 1.4], ['t', 0, -7, 5, 'LED']] },
  { id: 'point-attente', name: 'Point d\'attente (DCL)', group: 'Éclairage', kind: 'lamp', ops: [['c', 0, 0, 9], ...X(0, 0, 9), ['t', 0, -12, 5, 'DCL']] },
  { id: 'exterieur', name: 'Éclairage extérieur', group: 'Éclairage', kind: 'lamp', ops: [['c', 0, 0, 9], ...X(0, 0, 9), ['l', -12, 12, 12, 12]] },
  // commandes
  { id: 'interrupteur', name: 'Interrupteur simple', group: 'Commandes', kind: 'lightSwitch', ops: sw(1) },
  { id: 'double', name: 'Interrupteur double', group: 'Commandes', kind: 'lightSwitch', ops: sw(2) },
  { id: 'va-et-vient', name: 'Va-et-vient', group: 'Commandes', kind: 'lightSwitch', ops: sw(1, true) },
  { id: 'poussoir', name: 'Bouton poussoir', group: 'Commandes', kind: 'lightSwitch', ops: [['c', 0, 2, 6], ['c', 0, 2, 2.4], ['l', 0, 8, 0, 12]] },
  { id: 'variateur', name: 'Variateur', group: 'Commandes', kind: 'lightSwitch', ops: [...sw(1), ['l', -9, 2, -3, -6], ['l', -3, -6, -6.5, -5], ['l', -3, -6, -3.5, -2.4]] },
  { id: 'detecteur', name: 'Détecteur de mouvement', group: 'Commandes', kind: 'lightSwitch', ops: [['r', -7, -4, 14, 12], ['a', 0, -4, 5, 180, 360], ['a', 0, -4, 9, 200, 340], ['l', 0, 8, 0, 12]] },
  { id: 'commande-volet', name: 'Commande de volet roulant', group: 'Commandes', kind: 'lightSwitch', ops: [['r', -7, -7, 14, 14], ['l', -3.5, -1, 0, -4.5], ['l', 0, -4.5, 3.5, -1], ['l', -3.5, 1, 0, 4.5], ['l', 0, 4.5, 3.5, 1], ['l', 0, 7, 0, 12]] },   // v1.60
  { id: 'thermostat', name: 'Thermostat', group: 'Commandes', kind: 'lightSwitch', ops: [['r', -8, -7, 16, 14], ['t', 0, 0.5, 6.5, '°C'], ['l', 0, 7, 0, 12]] },   // v1.60
  { id: 'interrupteur-carte', name: 'Interrupteur à voyant', group: 'Commandes', kind: 'lightSwitch', ops: [...sw(1), ['C', -6, -3, 1.6]] },   // v1.60
  { id: 'telerupteur', name: 'Télérupteur', group: 'Commandes', kind: 'lightSwitch', board: true, ops: [['r', -9, -6, 18, 12], ['t', 0, 0.5, 7, 'TL'], ['l', 0, 6, 0, 12], ['l', 0, -12, 0, -6]] },
  // circuits spécialisés (un appareil par circuit)
  { id: 'lave-linge', name: 'Lave-linge', group: 'Circuits spécialisés', kind: 'outlet', amps: 20, typeA: true, ops: appliance('LL') },
  { id: 'lave-vaisselle', name: 'Lave-vaisselle', group: 'Circuits spécialisés', kind: 'outlet', amps: 20, ops: appliance('LV') },
  { id: 'seche-linge', name: 'Sèche-linge', group: 'Circuits spécialisés', kind: 'outlet', amps: 20, ops: appliance('SL') },
  { id: 'four', name: 'Four', group: 'Circuits spécialisés', kind: 'outlet', amps: 20, ops: appliance('FOUR') },
  { id: 'congelateur', name: 'Congélateur', group: 'Circuits spécialisés', kind: 'outlet', amps: 20, ops: appliance('CONG') },
  { id: 'plaque', name: 'Plaque de cuisson (32 A)', group: 'Circuits spécialisés', kind: 'outlet', amps: 32, typeA: true, ops: [['r', -11, -8, 22, 16], ['c', -5, -2, 3], ['c', 5, -2, 3], ['c', -5, 4, 2], ['c', 5, 4, 2], ['l', 0, 8, 0, 12]] },
  { id: 'chauffe-eau', name: 'Chauffe-eau', group: 'Circuits spécialisés', kind: 'outlet', amps: 20, ops: [['c', 0, 0, 10], ['l', -5, -8.6, -5, 8.6], ['l', 0, -10, 0, 10], ['l', 5, -8.6, 5, 8.6], ['t', 0, -13.5, 5, 'CE'], ['l', 0, 10, 0, 12]] },
  { id: 'vmc', name: 'VMC', group: 'Circuits spécialisés', kind: 'outlet', amps: 2, ops: [['c', 0, 0, 10], ['t', 0, 0.5, 9, 'M'], ['t', 0, -13.5, 5, 'VMC'], ['l', 0, 10, 0, 12]] },
  { id: 'radiateur', name: 'Radiateur électrique', group: 'Circuits spécialisés', kind: 'outlet', amps: 16, ops: [['r', -11, -6, 22, 12], ['l', -7, -6, -7, 6], ['l', -3.5, -6, -3.5, 6], ['l', 0, -6, 0, 6], ['l', 3.5, -6, 3.5, 6], ['l', 7, -6, 7, 6], ['l', 0, 6, 0, 12]] },
  { id: 'volet', name: 'Volet roulant', group: 'Circuits spécialisés', kind: 'outlet', amps: 16, ops: [['r', -10, -10, 20, 20], ['l', -10, -10, 10, 10], ['t', 3, -4, 6, 'M'], ['l', 0, 10, 0, 12]] },
  { id: 'borne-ve', name: 'Borne de recharge (voiture)', group: 'Circuits spécialisés', kind: 'outlet', amps: 32, typeA: true, ops: appliance('VE') },
  { id: 'sonnette', name: 'Sonnette', group: 'Circuits spécialisés', kind: 'outlet', amps: 2, ops: [['a', 0, 2, 8, 180, 360], ['l', -8, 2, 8, 2], ['l', 0, 2, 0, 12], ['l', -3, 2, -3, -6]] },
  { id: 'alarme', name: 'Alarme', group: 'Circuits spécialisés', kind: 'outlet', amps: 2, ops: appliance('AL') },
  // v1.60
  { id: 'seche-serviettes', name: 'Sèche-serviettes', group: 'Circuits spécialisés', kind: 'outlet', amps: 16, ops: [['r', -8, -10, 16, 20], ['l', -8, -5, 8, -5], ['l', -8, 0, 8, 0], ['l', -8, 5, 8, 5], ['l', 0, 10, 0, 12]] },
  { id: 'climatisation', name: 'Climatisation', group: 'Circuits spécialisés', kind: 'outlet', amps: 20, ops: appliance('CLIM') },
  { id: 'hotte', name: 'Hotte', group: 'Circuits spécialisés', kind: 'outlet', amps: 16, ops: appliance('HO') },
  { id: 'pompe-chaleur', name: 'Pompe à chaleur', group: 'Circuits spécialisés', kind: 'outlet', amps: 32, ops: appliance('PAC') },
  { id: 'interphone', name: 'Interphone / visiophone', group: 'Circuits spécialisés', kind: 'outlet', amps: 2, ops: appliance('INT') },
  // courants faibles (pas sur le tableau électrique)
  { id: 'rj45', name: 'Prise RJ45 (réseau)', group: 'Communication', kind: 'outlet', weak: true, ops: [['r', -8, -6, 16, 12], ['t', 0, 0.5, 5.5, 'RJ45'], ['l', 0, 6, 0, 12]] },
  { id: 'tv', name: 'Prise TV', group: 'Communication', kind: 'outlet', weak: true, ops: [['r', -8, -6, 16, 12], ['t', 0, 0.5, 6.5, 'TV'], ['l', 0, 6, 0, 12]] },
  { id: 'hdmi', name: 'Prise HDMI', group: 'Communication', kind: 'outlet', weak: true, ops: [['r', -9, -6, 18, 12], ['t', 0, 0.5, 5, 'HDMI'], ['l', 0, 6, 0, 12]] },   // v1.60
  { id: 'fibre', name: 'Prise fibre optique', group: 'Communication', kind: 'outlet', weak: true, ops: [['r', -8, -6, 16, 12], ['t', 0, 0.5, 5.5, 'FO'], ['l', 0, 6, 0, 12]] },   // v1.60
];

/** Symboles du tableau et de l'arrivée (schéma unifilaire), dessinés sur un trait vertical de y = −20 à y = 20. */
export const BOARD = {
  // disjoncteur : contact à fermeture + croix au contact fixe (CEI 60617-07-13-05)
  disjoncteur: [['l', 0, -20, 0, -8], ...X(0, -8, 3.2), ['l', 0, 8, -8, -6], ['l', 0, 8, 0, 20]],
  // interrupteur différentiel : interrupteur-sectionneur + tore de détection relié au mécanisme
  differentiel: [['l', 0, -20, 0, -8], ['l', -3, -8, 3, -8], ['l', 0, 6, -8, -6], ['l', 0, 6, 0, 20], ['c', 0, 13, 4.5], ['l', -4.5, 13, -10, 13], ['l', -10, 13, -10, 0], ['l', -10, 0, -5, 0]],
  // disjoncteur de branchement (AGCP) : disjoncteur différentiel
  agcp: [['l', 0, -20, 0, -8], ...X(0, -8, 3.2), ['l', 0, 6, -8, -6], ['l', 0, 6, 0, 20], ['c', 0, 13, 4.5], ['l', -4.5, 13, -10, 13], ['l', -10, 13, -10, 0], ['l', -10, 0, -5, 0]],
  compteur: [['l', 0, -20, 0, -9], ['r', -11, -9, 22, 18], ['t', 0, 0.5, 7, 'kWh'], ['l', 0, 9, 0, 20]],
  terre: [['l', 0, -20, 0, 2], ['l', -9, 2, 9, 2], ['l', -6, 6, 6, 6], ['l', -3, 10, 3, 10]],
  parafoudre: [['l', 0, -20, 0, -8], ['r', -5, -8, 10, 16], ['l', 2.5, -12, -2.5, -2], ['l', -2.5, -2, 2.5, 2], ['l', 2.5, 2, -2.5, 12], ['l', 0, 8, 0, 20]],
  contacteur: [['l', 0, -20, 0, -7], ['r', -9, -7, 18, 14], ['t', 0, 0.5, 6, 'HC'], ['l', 0, 7, 0, 20]],
};

/** Types de lampes (v1.59) : symbole, ampoule par défaut et prix indicatif HT du luminaire (devis). Le reste (taille, 3D) est dans
 *  web/js/lights.js ; même liste dans Sources/Lights.swift. Ici pour que le schéma et le devis (aussi chargés sur Mac) les aient. */
export const LAMP_STYLES = {
  '': { sym: 'point', name: 'Suspension', socket: 'E27', watts: 8, price: 35, supply: 'Suspension avec abat-jour' },
  ampoule: { sym: 'point', name: 'Ampoule (douille)', socket: 'E27', watts: 8, price: 9, supply: 'Douille et ampoule' },
  plafonnier: { sym: 'point', name: 'Plafonnier', socket: 'LED intégrée', watts: 18, price: 45, supply: 'Plafonnier LED' },
  spot: { sym: 'spot', name: 'Spot encastré', socket: 'GU10', watts: 5, price: 4, supply: 'Ampoule' },
  applique: { sym: 'applique', name: 'Applique murale', socket: 'E14', watts: 5, price: 40, supply: 'Applique murale' },
  reglette: { sym: 'reglette', name: 'Réglette LED', socket: 'LED intégrée', watts: 18, price: 30, supply: 'Réglette LED' },
  ruban: { sym: 'ruban', name: 'Ruban LED', socket: 'LED intégrée', watts: 20, price: 12, perMeter: true, supply: 'Ruban LED' },
  hublot: { sym: 'exterieur', name: 'Hublot (extérieur, IP44)', socket: 'E27', watts: 10, price: 30, supply: 'Hublot extérieur IP44' },
  // v1.60
  lustre: { sym: 'point', name: 'Lustre', socket: 'E14', watts: 20, price: 120, supply: 'Lustre' },
  boule: { sym: 'point', name: 'Suspension boule', socket: 'E27', watts: 8, price: 45, supply: 'Suspension boule' },
  'spot-saillie': { sym: 'spot', name: 'Spot en saillie (orientable)', socket: 'GU10', watts: 5, price: 18, supply: 'Spot en saillie' },
  rail: { sym: 'reglette', name: 'Rail de spots', socket: 'GU10', watts: 15, price: 60, supply: 'Rail 3 spots' },
  liseuse: { sym: 'applique', name: 'Liseuse (lecture)', socket: 'LED intégrée', watts: 3, price: 35, supply: 'Liseuse murale' },
  balisage: { sym: 'applique', name: 'Balisage encastré (mur)', socket: 'LED intégrée', watts: 2, price: 20, supply: 'Balisage LED encastré' },
  lampadaire: { sym: 'point-attente', name: 'Lampadaire', socket: 'E27', watts: 10, price: 60, supply: 'Lampadaire' },
  borne: { sym: 'exterieur', name: 'Borne de jardin', socket: 'LED intégrée', watts: 6, price: 50, supply: 'Borne de jardin IP44' },
};
export const lampStyle = (i) => LAMP_STYLES[i.style || ''] || LAMP_STYLES[''];
export const symbol = (id) => SYMBOLS.find((s) => s.id === id) || null;
/** Le symbole d'un élément du plan (prise, lampe, interrupteur), avec ceux d'avant la v1.30. */
export function symbolOf(i) {
  if (i.symbol && symbol(i.symbol)) return symbol(i.symbol);
  if (i.kind === 'lamp') return symbol(lampStyle(i).sym) || symbol('point');   // le symbole du type de lampe (v1.59)
  if (i.kind === 'lightSwitch') return symbol('interrupteur');
  if (i.kind === 'outlet') return symbol('prise');
  return null;
}
export const GROUPS = [...new Set(SYMBOLS.map((s) => s.group))];

/** Le symbole en SVG (éléments seulement), centré en (x, y), à l'échelle k, tourné de rot degrés. */
export function svgOps(ops, x, y, k = 1, rot = 0, color = 'currentColor', width = 1.4) {
  const f = (v) => Math.round(v * 100) / 100;
  let s = `<g transform="translate(${f(x)} ${f(y)}) rotate(${f(rot)}) scale(${k})" stroke="${color}" fill="none" stroke-width="${f(width / k)}" stroke-linecap="round">`;
  for (const o of ops) {
    if (o[0] === 'l') s += `<line x1="${o[1]}" y1="${o[2]}" x2="${o[3]}" y2="${o[4]}"/>`;
    else if (o[0] === 'c') s += `<circle cx="${o[1]}" cy="${o[2]}" r="${o[3]}"/>`;
    else if (o[0] === 'C') s += `<circle cx="${o[1]}" cy="${o[2]}" r="${o[3]}" fill="${color}"/>`;
    else if (o[0] === 'r') s += `<rect x="${o[1]}" y="${o[2]}" width="${o[3]}" height="${o[4]}"/>`;
    else if (o[0] === 'a') {
      const [, cx, cy, r, a0, a1] = o, p = (a) => [f(cx + r * Math.cos(a * Math.PI / 180)), f(cy + r * Math.sin(a * Math.PI / 180))];
      const [x0, y0] = p(a0), [x1, y1] = p(a1);
      s += `<path d="M${x0} ${y0} A${r} ${r} 0 ${a1 - a0 > 180 ? 1 : 0} 1 ${x1} ${y1}"/>`;
    } else if (o[0] === 't') s += `<text x="${o[1]}" y="${o[2]}" font-size="${o[3]}" fill="${color}" stroke="none" text-anchor="middle" dominant-baseline="middle" font-family="Helvetica, Arial, sans-serif" font-weight="600"${rot ? ` transform="rotate(${f(-rot)} ${o[1]} ${o[2]})"` : ''}>${o[4]}</text>`;   // texte toujours à l'endroit
  }
  return s + '</g>';
}
/** Petite icône SVG autonome (bibliothèque, listes). */
export const iconSVG = (id, size = 28) => {
  const s = symbol(id); const ops = s ? s.ops : BOARD[id] || [];
  return `<svg viewBox="-15 -17 30 32" width="${size}" height="${size}" aria-hidden="true">${svgOps(ops, 0, 0, 1, 0, 'currentColor', 1.3)}</svg>`;
};

/** Dessine le symbole sur un canvas 2D (plan) : centre (x, y) en pixels, k pixels par unité, rot en radians. */
export function drawOps(g, ops, x, y, k, rot, color, width = 1.5) {
  g.save(); g.translate(x, y); g.rotate(rot); g.scale(k, k);
  g.strokeStyle = color; g.fillStyle = color; g.lineWidth = width / k; g.lineCap = 'round';
  for (const o of ops) {
    g.beginPath();
    if (o[0] === 'l') { g.moveTo(o[1], o[2]); g.lineTo(o[3], o[4]); g.stroke(); }
    else if (o[0] === 'c') { g.arc(o[1], o[2], o[3], 0, Math.PI * 2); g.stroke(); }
    else if (o[0] === 'C') { g.arc(o[1], o[2], o[3], 0, Math.PI * 2); g.fill(); }
    else if (o[0] === 'r') { g.rect(o[1], o[2], o[3], o[4]); g.stroke(); }
    else if (o[0] === 'a') { g.arc(o[1], o[2], o[3], o[4] * Math.PI / 180, o[5] * Math.PI / 180); g.stroke(); }
    else if (o[0] === 't') {   // texte toujours à l'endroit
      g.save(); g.translate(o[1], o[2]); g.rotate(-rot);
      g.font = `600 ${o[3]}px Helvetica, Arial, sans-serif`; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(o[4], 0, 0); g.restore();
    }
  }
  g.restore();
}
