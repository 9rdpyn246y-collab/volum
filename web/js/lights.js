// Types de lampes et d'ampoules (v1.59) : même code que Sources/Lights.swift sur Mac.
// Une lampe garde son type dans `style` (absent = suspension, comme les fichiers d'avant la v1.59 ; "spot" = spot encastré),
// et son ampoule dans `socket` (culot), `watts` (puissance LED) et `kelvin` (teinte) : absents = ceux du type.
// `angle` (degrés) = sens d'une réglette ou d'un ruban LED sur le plan (absent = 0, vers la droite).
// Une applique ou un hublot se colle au mur le plus proche (à moins de 60 cm) en 3D et sur le plan.
import { P, add, mul, wallNormal, wallPoint, wallProject } from './model.js';
import { LAMP_STYLES } from './symbols.js';

// place : 'hang' (pend sous le plafond), 'ceiling' (contre le plafond), 'wall' (sur un mur), 'strip' (ruban, à la hauteur choisie),
// 'floor' (posée au sol : lampadaire, borne ; elevation = haut de la lampe)
// Nom, symbole électrique, ampoule par défaut et prix : LAMP_STYLES de web/js/symbols.js. center : compte comme point de centre pour la norme.
export const LAMP_TYPES = [
  { id: '', w: 30, h: 20, place: 'hang', drop: 20, center: true },
  { id: 'ampoule', w: 6, h: 11, place: 'hang', drop: 35, center: true },
  { id: 'plafonnier', w: 35, h: 9, place: 'ceiling', center: true },
  { id: 'spot', w: 8, h: 2, place: 'ceiling', watts: 5 },
  { id: 'applique', w: 20, h: 15, place: 'wall', elev: 180, watts: 5 },
  { id: 'reglette', w: 120, h: 4, place: 'ceiling', center: true, linear: true },
  { id: 'ruban', w: 200, h: 1, place: 'strip', down: 5, linear: true },
  { id: 'hublot', w: 25, h: 12, place: 'wall', elev: 200, watts: 10 },
  // v1.60
  { id: 'lustre', w: 60, h: 40, place: 'hang', drop: 60, center: true },
  { id: 'boule', w: 35, h: 35, place: 'hang', drop: 45, center: true },
  { id: 'spot-saillie', w: 8, h: 10, place: 'ceiling' },
  { id: 'rail', w: 150, h: 4, place: 'ceiling', linear: true },
  { id: 'liseuse', w: 12, h: 12, place: 'wall', elev: 120 },
  { id: 'balisage', w: 8, h: 8, place: 'wall', elev: 30 },
  { id: 'lampadaire', w: 40, h: 30, place: 'floor', elev: 160 },
  { id: 'borne', w: 15, h: 60, place: 'floor', elev: 60 },
].map((t) => ({ ...LAMP_STYLES[t.id], ...t }));
// familles (v1.60) : pour ranger le menu « Type »
const LAMP_FAMILY = { '': 'Suspendues', ampoule: 'Suspendues', lustre: 'Suspendues', boule: 'Suspendues',
  plafonnier: 'Au plafond', spot: 'Au plafond', 'spot-saillie': 'Au plafond', rail: 'Au plafond', reglette: 'Au plafond', ruban: 'Au plafond',
  applique: 'Au mur', liseuse: 'Au mur', balisage: 'Au mur', lampadaire: 'Au sol et dehors', borne: 'Au sol et dehors', hublot: 'Au sol et dehors' };
export const lampFamily = (t) => LAMP_FAMILY[t.id] || 'Autres';
export const SOCKETS = ['E27', 'E14', 'B22', 'GU10', 'GU5.3', 'G9', 'LED intégrée'];
export const TINTS = [
  { k: 2700, name: 'Chaud · 2700 K', hex: '#FFD9A6' },
  { k: 3000, name: 'Doux · 3000 K', hex: '#FFE4BE' },
  { k: 4000, name: 'Neutre · 4000 K', hex: '#FFF3E4' },
  { k: 6500, name: 'Jour · 6500 K', hex: '#EEF3FF' },
];

export const lampType = (i) => LAMP_TYPES.find((t) => t.id === (i.style || '')) || LAMP_TYPES[0];
export const lampName = (i) => lampType(i).name;
export const socketOf = (i) => i.socket || lampType(i).socket;
export const wattsOf = (i) => (i.watts > 0 ? +i.watts : lampType(i).watts);
export const kelvinOf = (i) => (TINTS.some((t) => t.k === i.kelvin) ? i.kelvin : 2700);
export const tintHex = (i) => (TINTS.find((t) => t.k === kelvinOf(i)) || TINTS[0]).hex;
/** Lumens d'une ampoule LED (environ 90 lm par watt). */
export const lumensOf = (i) => Math.round(wattsOf(i) * 90 / 10) * 10;
/** Compte comme point de centre (norme NF C 15-100 : séjour, chambres, cuisine). */
export const isCenter = (i) => i.kind === 'lamp' && !!lampType(i).center;
export const isLinear = (i) => i.kind === 'lamp' && !!lampType(i).linear;
/** « Spot encastré · GU10 · 5 W · 2700 K » (listes, métrés). */
export const bulbText = (i) => `${socketOf(i)} · ${wattsOf(i)} W · ${kelvinOf(i)} K`;

/** Hauteur (du sol) d'une lampe de ce type, sous un plafond à `top` cm. */
export function typeElevation(t, top) {
  if (t.place === 'hang') return Math.max(top - t.drop, 10);
  if (t.place === 'ceiling') return top;
  if (t.place === 'strip') return Math.max(top - t.down, 10);
  if (t.place === 'floor') return Math.min(t.elev, Math.max(top - 10, 10));
  return Math.min(t.elev, Math.max(top - 20, 10));
}

/** Type choisi pour les prochaines lampes posées avec l'outil (gardé pendant la session). */
export let lastLampStyle = '';
export function applyLastLamp(i, top) { if (lastLampStyle) setLampType(i, lastLampStyle, top, false); }

/** Change le type : taille, hauteur et ampoule suivent ; le symbole du plan revient à celui du type. */
export function setLampType(i, id, top = 250, remember = true) {
  const nw = LAMP_TYPES.find((t) => t.id === id) || LAMP_TYPES[0];
  i.width = nw.w; i.height = nw.h; i.elevation = typeElevation(nw, top);
  if (nw.id) i.style = nw.id; else delete i.style;
  delete i.symbol; delete i.socket; delete i.watts;
  if (!nw.linear) delete i.angle;
  if (remember) lastLampStyle = nw.id;
}
/** Le type de lampe qui va avec un symbole choisi dans « Symbole » (ou null s'il n'y en a pas). */
export const typeForSymbol = (sym) => LAMP_TYPES.find((t) => t.sym === sym) || null;

/** Le mur contre lequel se pose une applique / un hublot (à moins de 60 cm), et le point sur sa face. */
export function wallOf(plan, i) {
  if (lampType(i).place !== 'wall' || !i.pos) return null;
  let best = null;
  for (const w of plan.walls || []) {
    const pr = wallProject(w, i.pos); if (pr.dist > w.thickness / 2 + 60) continue;
    if (!best || pr.dist < best.dist) best = { w, t: pr.t, dist: pr.dist };
  }
  if (!best) return null;
  const w = best.w, c = wallPoint(w, best.t), nn = wallNormal(w);
  const s = (i.pos.x - c.x) * nn.x + (i.pos.y - c.y) * nn.y >= 0 ? 1 : -1;
  const n = mul(nn, s);
  return { wall: w, n, face: add(c, mul(n, w.thickness / 2)) };
}

/**
 * Les volumes 3D de la lampe (cm du plan, z = hauteur du sol), pour three.js (site) et SceneKit (Mac) :
 *   { s: 'box', at, l, d, h, ang }   boîte : l le long de la direction ang (radians, sur le plan), d en travers, h en hauteur
 *   { s: 'cyl', at, r, h }           cylindre vertical       { s: 'disc', at, r, axis }   disque tourné vers axis (vecteur du plan)
 *   { s: 'sphere', at, r }           boule                   { s: 'dome', at, r, h }      demi-boule sous le plafond (at = centre du haut)
 *   { s: 'cone', at, r, h }          abat-jour (ouvert en bas)
 * mat : 'glow' (s'allume, teinte de l'ampoule), 'shade' (tissu clair), 'dark', 'white', 'metal'.
 * Et les lumières : { type: 'point' | 'spot', at, power } (power : 1 = ampoule du type).
 */
export function lampParts(plan, i) {
  const t = lampType(i), top = plan.walls?.length ? Math.max(...plan.walls.map((w) => w.height)) : 250;
  const x = +i.pos.x, y = +i.pos.y, W = Math.max(+i.width || t.w, 2), H = Math.max(+i.height || t.h, 0.5);
  const z = Math.min(+i.elevation, top);
  const parts = [], lights = [];
  const at = (px, py, pz) => ({ x: px, y: py, z: pz });
  const power = Math.min(Math.max(Math.sqrt(wattsOf(i) / t.watts), 0.4), 2.5);
  const cord = (from) => { if (top - from > 1) parts.push({ s: 'cyl', at: at(x, y, (top + from) / 2), r: 0.4, h: top - from, mat: 'dark' }); };
  switch (t.id) {
    case 'spot':
      parts.push({ s: 'cyl', at: at(x, y, top - 0.8), r: W / 2, h: 1, mat: 'glow' });
      parts.push({ s: 'cyl', at: at(x, y, top - 0.4), r: W / 2 + 0.8, h: 0.6, mat: 'white' });
      lights.push({ type: 'spot', at: at(x, y, top - 3), power });
      break;
    case 'ampoule':
      cord(z + H / 2 + 4);
      parts.push({ s: 'cyl', at: at(x, y, z + H / 2 + 2), r: 1.8, h: 4, mat: 'dark' });
      parts.push({ s: 'sphere', at: at(x, y, z), r: W / 2, mat: 'glow' });
      lights.push({ type: 'point', at: at(x, y, z - 4), power });
      break;
    case 'plafonnier':
      parts.push({ s: 'dome', at: at(x, y, top), r: W / 2, h: H, mat: 'glow' });
      lights.push({ type: 'point', at: at(x, y, top - H - 10), power });
      break;
    case 'reglette': case 'ruban': {
      const ang = (+i.angle || 0) * Math.PI / 180, d = P(Math.cos(ang), Math.sin(ang));
      if (t.id === 'reglette') {
        parts.push({ s: 'box', at: at(x, y, top - H / 2), l: W, d: 7, h: H, ang, mat: 'white' });
        parts.push({ s: 'box', at: at(x, y, top - H - 0.3), l: W - 2, d: 5, h: 0.6, ang, mat: 'glow' });
      } else parts.push({ s: 'box', at: at(x, y, z), l: W, d: 1.2, h: Math.max(H, 0.4), ang, mat: 'glow' });
      const zl = t.id === 'reglette' ? top - H - 12 : z - 6, n = W > 150 ? 2 : 1;
      for (let k = 0; k < n; k++) { const o = n === 1 ? 0 : (k ? W / 4 : -W / 4); lights.push({ type: 'point', at: at(x + d.x * o, y + d.y * o, zl), power: power / n }); }
      break;
    }
    case 'applique': case 'hublot': {
      const wf = wallOf(plan, i);
      const n = wf ? wf.n : P(0, 1), base = wf ? wf.face : P(x, y), ang = Math.atan2(n.y, n.x) + Math.PI / 2;
      const c = (off) => add(base, mul(n, off));
      if (t.id === 'applique') {
        const b = c(1); parts.push({ s: 'box', at: at(b.x, b.y, z), l: 10, d: 2, h: 14, ang, mat: 'metal' });
        const g = c(2 + W / 4); parts.push({ s: 'box', at: at(g.x, g.y, z), l: W, d: W / 2, h: H, ang, mat: 'glow' });
        const l = c(W / 2 + 10); lights.push({ type: 'point', at: at(l.x, l.y, z), power });
      } else {
        const b = c(2); parts.push({ s: 'disc', at: at(b.x, b.y, z), r: W / 2, h: 4, axis: n, mat: 'dark' });
        const g = c(4.5); parts.push({ s: 'disc', at: at(g.x, g.y, z), r: W / 2 - 2.5, h: 1.5, axis: n, mat: 'glow' });
        const l = c(25); lights.push({ type: 'point', at: at(l.x, l.y, z), power });
      }
      break;
    }
    // v1.60
    case 'lustre': {
      cord(z + H / 2);
      parts.push({ s: 'cyl', at: at(x, y, z), r: 2, h: H, mat: 'metal' });
      const n = 6, R = W / 2 - 4;
      for (let k = 0; k < n; k++) {
        const a = k * 2 * Math.PI / n, px = x + Math.cos(a) * R, py = y + Math.sin(a) * R;
        parts.push({ s: 'box', at: at((x + px) / 2, (y + py) / 2, z - H / 4), l: R, d: 1, h: 1, ang: a, mat: 'metal' });
        parts.push({ s: 'sphere', at: at(px, py, z - H / 4 + 3), r: 3, mat: 'glow' });
      }
      lights.push({ type: 'point', at: at(x, y, z - H / 2 - 5), power });
      break;
    }
    case 'boule':
      cord(z + W / 2);
      parts.push({ s: 'sphere', at: at(x, y, z), r: W / 2, mat: 'glow' });
      lights.push({ type: 'point', at: at(x, y, z - W / 2 - 5), power });
      break;
    case 'spot-saillie':
      parts.push({ s: 'cyl', at: at(x, y, top - H / 2), r: W / 2, h: H, mat: 'white' });
      parts.push({ s: 'cyl', at: at(x, y, top - H - 0.3), r: W / 2 - 1, h: 0.6, mat: 'glow' });
      lights.push({ type: 'spot', at: at(x, y, top - H - 3), power });
      break;
    case 'rail': {
      const ang = (+i.angle || 0) * Math.PI / 180, d = P(Math.cos(ang), Math.sin(ang));
      parts.push({ s: 'box', at: at(x, y, top - 1.5), l: W, d: 3.5, h: 3, ang, mat: 'dark' });
      for (const o of [-W / 3, 0, W / 3]) {
        const px = x + d.x * o, py = y + d.y * o;
        parts.push({ s: 'cyl', at: at(px, py, top - 8), r: 3.5, h: 9, mat: 'dark' });
        parts.push({ s: 'cyl', at: at(px, py, top - 12.8), r: 2.8, h: 0.6, mat: 'glow' });
        lights.push({ type: 'spot', at: at(px, py, top - 15), power: power / 3 });
      }
      break;
    }
    case 'liseuse': case 'balisage': {
      const wf = wallOf(plan, i);
      const n = wf ? wf.n : P(0, 1), base = wf ? wf.face : P(x, y), ang = Math.atan2(n.y, n.x) + Math.PI / 2;
      const c = (off) => add(base, mul(n, off));
      if (t.id === 'liseuse') {
        const b = c(1); parts.push({ s: 'disc', at: at(b.x, b.y, z), r: 4, h: 2, axis: n, mat: 'metal' });
        const g = c(10); parts.push({ s: 'box', at: at(g.x, g.y, z + 4), l: 1.2, d: 18, h: 1.2, ang, mat: 'metal' });
        const hd = c(18); parts.push({ s: 'cyl', at: at(hd.x, hd.y, z + 2), r: W / 4, h: 6, mat: 'dark' });
        parts.push({ s: 'cyl', at: at(hd.x, hd.y, z - 1.2), r: W / 4 - 0.5, h: 0.5, mat: 'glow' });
        lights.push({ type: 'spot', at: at(hd.x, hd.y, z - 3), power });
      } else {
        const b = c(0.3); parts.push({ s: 'box', at: at(b.x, b.y, z), l: W, d: 0.6, h: H, ang, mat: 'white' });
        const g = c(0.7); parts.push({ s: 'box', at: at(g.x, g.y, z - H / 6), l: W - 2, d: 0.3, h: H / 3, ang, mat: 'glow' });
        const l = c(15); lights.push({ type: 'point', at: at(l.x, l.y, z - 10), power });
      }
      break;
    }
    case 'lampadaire':
      parts.push({ s: 'cyl', at: at(x, y, 1), r: 14, h: 2, mat: 'metal' });
      parts.push({ s: 'cyl', at: at(x, y, (z - H / 2) / 2 + 1), r: 1.2, h: Math.max(z - H / 2 - 2, 1), mat: 'metal' });
      parts.push({ s: 'cyl', at: at(x, y, z), r: W / 2, h: H, mat: 'shade' });   // abat-jour droit
      parts.push({ s: 'sphere', at: at(x, y, z - H / 4), r: 3.5, mat: 'glow' });
      lights.push({ type: 'point', at: at(x, y, z - H / 2 - 5), power });
      break;
    case 'borne':
      parts.push({ s: 'cyl', at: at(x, y, (z - 10) / 2), r: W / 2, h: Math.max(z - 10, 1), mat: 'dark' });
      parts.push({ s: 'cyl', at: at(x, y, z - 5), r: W / 2 - 1, h: 10, mat: 'glow' });
      parts.push({ s: 'cyl', at: at(x, y, z + 0.5), r: W / 2 + 1, h: 1, mat: 'dark' });
      lights.push({ type: 'point', at: at(x, y, z - 5), power });
      break;
    default: // suspension (abat-jour)
      cord(z + H / 2);
      parts.push({ s: 'cone', at: at(x, y, z), r: W / 2, h: H, mat: 'shade' });
      parts.push({ s: 'sphere', at: at(x, y, z - H / 2 + 3), r: 3.5, mat: 'glow' });
      lights.push({ type: 'point', at: at(x, y, z - 12), power });
  }
  return { parts, lights };
}

/** Sur le plan : le symbole est tourné vers le mur (applique, hublot), une réglette ou un ruban est dessiné à sa longueur. */
export function planShape(plan, i) {
  const t = lampType(i);
  if (t.linear) {
    const ang = (+i.angle || 0) * Math.PI / 180, d = P(Math.cos(ang), Math.sin(ang)), W = +i.width || t.w;
    return { line: [add(i.pos, mul(d, -W / 2)), add(i.pos, mul(d, W / 2))], dashed: t.id === 'ruban' };
  }
  const wf = wallOf(plan, i);
  if (wf) return { at: wf.face, n: wf.n };
  return null;
}
