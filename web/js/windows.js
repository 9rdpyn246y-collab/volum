// Types de fenêtres (v1.59) : même code que Sources/Windows.swift sur Mac.
// Une fenêtre garde son type dans `style` (absent = battante 2 vantaux, comme les fichiers d'avant la v1.59),
// `side` = côté où elle s'ouvre (l'intérieur), `hand` = côté des gonds d'une fenêtre à 1 vantail (comme une porte : voir doors.js).
import { add, mul, wallLength, wallDir, wallNormal, wallPoint } from './model.js';

// swing : vantaux à la française (1 ou 2), tilt : bascule (soufflet, oscillo), slide : coulissante (2 vantaux), fixed : châssis fixe,
// low : descend jusqu'au sol (porte-fenêtre, baie) ; transom : imposte fixe en haut ; sash : guillotine (traverse au milieu). (v1.60)
export const WINDOW_TYPES = [
  { id: '', name: 'Battante 2 vantaux', w: 100, h: 115, e: 95, swing: 2 },
  { id: 'battant1', name: 'Battante 1 vantail', w: 60, h: 95, e: 110, swing: 1 },
  { id: 'oscillo', name: 'Oscillo-battante', w: 80, h: 125, e: 90, swing: 1, tilt: true },
  { id: 'soufflet', name: 'À soufflet', w: 80, h: 50, e: 160, tilt: true },
  { id: 'coulissante', name: 'Coulissante', w: 140, h: 125, e: 90, slide: true },
  { id: 'fixe', name: 'Fixe', w: 100, h: 100, e: 100, fixed: true },
  { id: 'porte-fenetre', name: 'Porte-fenêtre', w: 120, h: 215, e: 0, swing: 2, low: true },
  { id: 'baie', name: 'Baie vitrée coulissante', w: 240, h: 215, e: 0, slide: true, low: true },
  // v1.60
  { id: 'oscillo2', name: 'Oscillo-battante 2 vantaux', w: 120, h: 135, e: 85, swing: 2, tilt: true },
  { id: 'imposte', name: 'Battante avec imposte', w: 100, h: 160, e: 70, swing: 2, transom: true },
  { id: 'guillotine', name: 'À guillotine', w: 80, h: 140, e: 85, fixed: true, sash: true },
  { id: 'porte-fenetre1', name: 'Porte-fenêtre 1 vantail', w: 80, h: 215, e: 0, swing: 1, low: true },
  { id: 'baie-galandage', name: 'Baie à galandage', w: 200, h: 215, e: 0, slide: true, low: true },
];
// familles (v1.60) : pour ranger le menu « Type »
const WINDOW_FAMILY = { '': 'Battantes', battant1: 'Battantes', oscillo: 'Battantes', oscillo2: 'Battantes', imposte: 'Battantes', soufflet: 'Battantes',
  coulissante: 'Coulissantes', guillotine: 'Coulissantes', fixe: 'Fixes', 'porte-fenetre': 'Portes-fenêtres et baies', 'porte-fenetre1': 'Portes-fenêtres et baies',
  baie: 'Portes-fenêtres et baies', 'baie-galandage': 'Portes-fenêtres et baies' };
export const windowFamily = (t) => WINDOW_FAMILY[t.id] || 'Autres';
export const windowType = (i) => WINDOW_TYPES.find((t) => t.id === (i.style || '')) || WINDOW_TYPES[0];
export const windowName = (i) => windowType(i).name;
/** « Fenêtre battante 2 vantaux », « Porte-fenêtre », « Baie vitrée coulissante »… (métrés, titre du panneau). */
export const windowLabel = (i) => { const t = windowType(i); return t.low ? t.name : 'Fenêtre ' + t.name.charAt(0).toLowerCase() + t.name.slice(1); };
export const hasHand = (i) => windowType(i).swing === 1;
export const hasSide = (i) => !windowType(i).fixed && !windowType(i).slide;
const hand = (i) => (i.hand === -1 ? -1 : 1);
const sideOf = (i) => (i.side === -1 ? -1 : 1);

/** Type choisi pour les prochaines fenêtres posées avec l'outil (gardé pendant la session). */
export let lastWindowStyle = '';
export function applyLastWindow(i) { if (lastWindowStyle) setWindowType(i, lastWindowStyle, false); }

/** Change le type : largeur, hauteur et allège suivent si elles étaient celles du type d'avant. */
export function setWindowType(i, id, remember = true) {
  const old = windowType(i), nw = WINDOW_TYPES.find((t) => t.id === id) || WINDOW_TYPES[0];
  if (Math.round(i.width) === old.w) i.width = nw.w;
  if (Math.round(i.height) === old.h) i.height = nw.h;
  if (Math.round(i.elevation || 0) === old.e) i.elevation = nw.e;
  if (nw.id) i.style = nw.id; else delete i.style;
  if (nw.swing !== 1) delete i.hand;
  if (remember) lastWindowStyle = nw.id;
}

/**
 * Le symbole de la fenêtre sur le plan, en traits (cm du plan) : { pts, style }.
 * style : 'frame' (dormant, vitrage), 'thin' (vantail ouvert, flèche), 'arc' (débattement, pointillé), 'hidden' (bascule, tirets).
 */
export function windowSymbol(w, i) {
  const L = wallLength(w), t0 = Math.max(i.t - i.width / 2, 0), t1 = Math.min(i.t + i.width / 2, L), W = t1 - t0;
  const T = w.thickness, n = wallNormal(w), d = wallDir(w), s = sideOf(i), h = hand(i), ty = windowType(i), m = (t0 + t1) / 2;
  const at = (t, off) => add(wallPoint(w, t), mul(n, off));
  const out = [], push = (pts, style) => out.push({ pts, style });
  for (const t of [t0, t1]) push([at(t, T / 2), at(t, -T / 2)], 'frame');
  const swing = (tH, u, r) => {
    const hinge = at(tH, s * T / 2);
    push([hinge, add(hinge, mul(n, s * r))], 'thin');
    const arc = []; for (let k = 0; k <= 16; k++) { const a = k / 16 * Math.PI / 2; arc.push(add(hinge, add(mul(d, u * Math.cos(a) * r), mul(n, s * Math.sin(a) * r)))); }
    push(arc, 'arc');
  };
  if (ty.fixed) { push([at(t0, 0), at(t1, 0)], 'frame'); return out; }
  if (ty.slide) {
    // deux vantaux décalés qui se croisent au milieu, flèches de coulissement
    push([at(t0, -2), at(m + 5, -2)], 'frame'); push([at(m - 5, 2), at(t1, 2)], 'frame');
    const arr = (ta, tb, off) => { const a = at(ta, off), b = at(tb, off), k = tb > ta ? 1 : -1; push([a, b], 'thin'); push([add(b, add(mul(d, -k * 5), mul(n, 3))), b, add(b, add(mul(d, -k * 5), mul(n, -3)))], 'thin'); };
    arr(m - W * 0.15, m - W * 0.35, -T / 2 - 6); arr(m + W * 0.15, m + W * 0.35, T / 2 + 6);
    return out;
  }
  for (const k of [-0.3, 0.3]) push([at(t0, k * T), at(t1, k * T)], 'frame');
  if (ty.swing === 2) { swing(t0, 1, W / 2); swing(t1, -1, W / 2); }
  else if (ty.swing === 1) { const tS = h === 1 ? t0 : t1; swing(tS, h, W); }
  if (ty.tilt) { const o = s * (T / 2 + Math.min(12, W / 5)); push([at(t0 + 4, s * T / 2), at(t0 + 4, o), at(t1 - 4, o), at(t1 - 4, s * T / 2)], 'hidden'); }
  return out;
}

/**
 * La fenêtre en 3D, en boîtes dans le repère du mur (comme doorParts) : t, y, off, dt, dy, dz (cm).
 * mat : 'frame' (menuiserie blanche), 'glass' (vitre), 'metal' (poignée).
 */
export function windowParts(w, i, t0, t1, y0, y1) {
  const s = sideOf(i), h = hand(i), ty = windowType(i), m = (t0 + t1) / 2, out = [];
  const box = (ta, tb, ya, yb, off, dz, mat = 'frame') => { if (tb - ta > 0.2 && yb - ya > 0.2) out.push({ t: (ta + tb) / 2, y: (ya + yb) / 2, off, dt: tb - ta, dy: yb - ya, dz, mat }); };
  const fw = ty.fixed ? 4 : 5, fd = 6;
  const frame = (a, b, ya, yb, off, dz, k = fw) => { box(a, b, ya, ya + k, off, dz); box(a, b, yb - k, yb, off, dz); box(a, a + k, ya, yb, off, dz); box(b - k, b, ya, yb, off, dz); };
  const knob = (t, y) => box(t - 1, t + 1, y - 7, y + 7, s * (fd / 2 + 1.2), 2.4, 'metal');
  const yk = ty.low ? y0 + 105 : (y0 + y1) / 2;
  if (ty.slide) {
    // dormant + deux vantaux coulissants qui se recouvrent au milieu
    frame(t0, t1, y0, y1, 0, fd + 4, 4);
    for (const [a, b, off] of [[t0 + 4, m + 3, -2.2], [m - 3, t1 - 4, 2.2]]) {
      frame(a, b, y0 + 4, y1 - 4, off, 3, 5);
      box(a + 5, b - 5, y0 + 9, y1 - 9, off, 1, 'glass');
    }
    box(m + 3 - 6, m + 3 - 4, yk - 10, yk + 10, -2.2 - 2.5, 1.5, 'metal'); box(m - 3 + 4, m - 3 + 6, yk - 10, yk + 10, 2.2 + 2.5, 1.5, 'metal');
    return out;
  }
  frame(t0, t1, y0, y1, 0, fd);
  if (ty.low) box(t0 + fw, t1 - fw, y0 + fw, y0 + 18, 0, fd - 1);   // soubassement de la porte-fenêtre
  box(t0 + fw, t1 - fw, (ty.low ? y0 + 18 : y0 + fw), y1 - fw, 0, 2, 'glass');
  const yt = ty.transom ? y1 - Math.min(40, (y1 - y0) / 3) : y1;   // imposte (v1.60)
  if (ty.transom) box(t0 + fw, t1 - fw, yt - 3, yt + 3, 0, fd);
  if (ty.sash) { const ym = (y0 + y1) / 2; box(t0 + fw, t1 - fw, ym - 2.5, ym + 2.5, 0, fd + 2); box(m - 5, m + 5, ym - 4, ym - 2.5, 3, 1.5, 'metal'); }
  if (ty.swing === 2) { box(m - 3, m + 3, y0, yt, 0, fd); knob(m + 4.5, Math.min(yk, yt - 15)); }
  else if (ty.swing === 1) knob(h === 1 ? t1 - fw - 3 : t0 + fw + 3, yk);
  else if (ty.tilt) box(m - 7, m + 7, y1 - fw - 3, y1 - fw - 1, s * (fd / 2 + 1.2), 2.4, 'metal');
  return out;
}

/** Type IFC (IfcWindowTypePartitioningEnum) : un, deux vantaux. */
export const ifcPartitioning = (i) => { const t = windowType(i); return t.swing === 2 || t.slide ? 'DOUBLE_PANEL_VERTICAL' : 'SINGLE_PANEL'; };
