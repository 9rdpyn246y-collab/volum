// Types de lampes et d'ampoules (v1.57) : même code que Sources/Lights.swift sur Mac.
// Une lampe garde son type dans `style` (absent = suspension, comme les fichiers d'avant la v1.57 ; "spot" = spot encastré),
// et son ampoule dans `socket` (culot), `watts` (puissance LED) et `kelvin` (teinte) : absents = ceux du type.
// `angle` (degrés) = sens d'une réglette ou d'un ruban LED sur le plan (absent = 0, vers la droite).
// Une applique ou un hublot se colle au mur le plus proche (à moins de 60 cm) en 3D et sur le plan.
import { P, add, mul, wallNormal, wallPoint, wallProject } from './model.js';
import { LAMP_STYLES } from './symbols.js';

// place : 'hang' (pend sous le plafond), 'ceiling' (contre le plafond), 'wall' (sur un mur), 'strip' (ruban, à la hauteur choisie)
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
].map((t) => ({ ...LAMP_STYLES[t.id], ...t }));
export const SOCKETS = ['E27', 'E14', 'B22', 'GU10', 'GU5.3', 'G9', 'LED intégrée'];
export const TINTS = [
  { k: 2700, name: 'Blanc chaud (2700 K)', hex: '#FFD9A6' },
  { k: 3000, name: 'Blanc doux (3000 K)', hex: '#FFE4BE' },
  { k: 4000, name: 'Blanc neutre (4000 K)', hex: '#FFF3E4' },
  { k: 6500, name: 'Lumière du jour (6500 K)', hex: '#EEF3FF' },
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
