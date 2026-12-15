// Types de portes (v1.46) : même code que Sources/Doors.swift sur Mac.
// Une porte garde son type dans `style` (absent = simple battant, comme les fichiers d'avant la v1.46),
// `side` = côté où elle s'ouvre (battant) ou côté du rail (coulissante en applique),
// `hand` = côté des gonds / côté où elle se range en coulissant (1 = début du mur, -1 = fin ; absent = 1),
// `leaf` = largeur du vantail principal d'une porte double battant (absent = moitié).
import { P, add, sub, mul, wallLength, wallDir, wallNormal, wallPoint } from './model.js';

export const DOOR_TYPES = [
  { id: 'battant', name: 'Simple battant', w: 83, h: 204, swing: true },
  { id: 'double', name: 'Double battant', w: 140, h: 204, swing: true, leaf: true },
  { id: 'va-et-vient', name: 'Va-et-vient', w: 83, h: 204, swing: true, both: true },
  { id: 'coulissante', name: 'Coulissante en applique', w: 83, h: 204, slide: true },
  { id: 'coulissante-double', name: 'Coulissante double', w: 160, h: 204, slide: true, two: true },
  { id: 'galandage', name: 'À galandage', w: 83, h: 204, pocket: true },
  { id: 'galandage-double', name: 'Galandage double', w: 160, h: 204, pocket: true, two: true },
  { id: 'pliante', name: 'Pliante (accordéon)', w: 80, h: 204, fold: true },
  { id: 'garage', name: 'Porte de garage', w: 240, h: 200, garage: true },
  // v1.60
  { id: 'entree', name: 'Porte d\'entrée', w: 90, h: 215, swing: true, front: true },
  { id: 'vitree', name: 'Porte vitrée', w: 83, h: 204, swing: true, glass: true },
  { id: 'atelier', name: 'Porte atelier (verrière)', w: 83, h: 204, swing: true, glass: true, grid: true },
  { id: 'double-vitree', name: 'Double porte vitrée', w: 140, h: 204, swing: true, leaf: true, glass: true },
];
// familles (v1.60) : pour ranger le menu « Type »
const DOOR_FAMILY = { battant: 'Battantes', double: 'Battantes', 'va-et-vient': 'Battantes', entree: 'Battantes',
  vitree: 'Vitrées', 'double-vitree': 'Vitrées', atelier: 'Vitrées',
  coulissante: 'Coulissantes', 'coulissante-double': 'Coulissantes', galandage: 'Coulissantes', 'galandage-double': 'Coulissantes',
  pliante: 'Autres', garage: 'Autres' };
export const doorFamily = (t) => DOOR_FAMILY[t.id] || 'Autres';
export const doorType = (i) => DOOR_TYPES.find((d) => d.id === i.style) || DOOR_TYPES[0];
export const doorName = (i) => doorType(i).name;
/** « Porte coulissante en applique », « Porte de garage »… (métrés, nomenclature). */
export const doorLabel = (i) => { const t = doorType(i); return t.garage ? t.name : 'Porte ' + t.name.charAt(0).toLowerCase() + t.name.slice(1); };
const hand = (i) => (i.hand === -1 ? -1 : 1);
const sideOf = (i) => (i.side === -1 ? -1 : 1);

/** Type choisi pour les prochaines portes posées avec l'outil (gardé pendant la session). */
export let lastDoorStyle = '';
export function applyLastStyle(i) { if (lastDoorStyle) setDoorType(i, lastDoorStyle, false); }

/** Change le type : la largeur et la hauteur suivent si elles étaient celles du type d'avant. */
export function setDoorType(i, id, remember = true) {
  const old = doorType(i), nw = DOOR_TYPES.find((d) => d.id === id) || DOOR_TYPES[0];
  if (Math.round(i.width) === old.w) i.width = nw.w;
  if (Math.round(i.height) === old.h) i.height = nw.h;
  if (nw.id === 'battant') delete i.style; else i.style = nw.id;
  if (!nw.leaf) delete i.leaf;
  if (remember) lastDoorStyle = nw.id === 'battant' ? '' : nw.id;
}

/** Largeur du vantail principal (double battant). */
export const mainLeaf = (i) => { const W = i.width; return Math.min(Math.max(i.leaf ?? W / 2, 20), Math.max(W - 20, 20)); };

// ---- gauche / droite (y vers le bas, comme le plan à l'écran) ----
const rightOf = (f) => P(-f.y, f.x);
const dot = (a, b) => a.x * b.x + a.y * b.y;
/** « gauche » ou « droite » : gonds vus depuis le côté où l'on pousse (battant), ou sens où elle coulisse vue depuis le côté du rail. */
export function handOf(w, i) {
  const t = doorType(i), n = wallNormal(w), d = wallDir(w), s = sideOf(i);
  const toHinge = mul(d, -hand(i));   // du milieu de la porte vers les gonds / vers où elle se range
  const facing = t.swing || t.fold ? mul(n, s) : mul(n, -s);
  return dot(toHinge, rightOf(facing)) > 0 ? 'droite' : 'gauche';
}
export function setHand(w, i, lr) { i.hand = 1; if (handOf(w, i) !== lr) i.hand = -1; if (i.hand === 1) delete i.hand; }
/** Ce que le panneau écrit pour le sens : « Poussant gauche », « Coulisse vers la droite »… */
export function handText(w, i) {
  const t = doorType(i), lr = handOf(w, i);
  if (t.swing || t.fold) return (t.both ? 'Gonds à ' : t.fold ? 'Se replie à ' : 'Poussant ') + lr;
  return 'Coulisse vers la ' + lr;
}
/** La porte a-t-elle un sens gauche / droite ? un côté (intérieur / extérieur) ? */
export const hasHand = (i) => { const t = doorType(i); return !t.two && !t.garage; };
export const hasSide = (i) => { const t = doorType(i); return !t.pocket && !t.both; };

/**
 * Le symbole de la porte sur le plan, en traits (cm du plan) : { pts, style }.
 * style : 'leaf' (vantail, trait épais), 'arc' (débattement, pointillé), 'hidden' (caché / position ouverte, tirets), 'thin' (rail, flèche),
 * 'cut' (creux du galandage dans le mur : surface à vider, à dessiner en premier, pas de trait).
 */
export function doorSymbol(w, i) {
  const L = wallLength(w), t0 = Math.max(i.t - i.width / 2, 0), t1 = Math.min(i.t + i.width / 2, L), W = t1 - t0;
  const T = w.thickness, n = wallNormal(w), d = wallDir(w), s = sideOf(i), h = hand(i), ty = doorType(i);
  const at = (t, off) => add(wallPoint(w, t), mul(n, off));
  const out = [];
  const push = (pts, style) => out.push({ pts, style });
  const rect = (ta, tb, oa, ob) => [at(ta, oa), at(tb, oa), at(tb, ob), at(ta, ob), at(ta, oa)];
  const arrow = (ta, tb, off) => {
    const a = at(ta, off), b = at(tb, off), k = tb > ta ? 1 : -1;
    push([a, b], 'thin');
    push([add(b, add(mul(d, -k * 6), mul(n, 4))), b, add(b, add(mul(d, -k * 6), mul(n, -4)))], 'thin');
  };
  // battant : charnière sur la face du mur, vantail ouvert à 90°, arc du débattement
  const swing = (tH, u, r, sd, off) => {
    const hinge = at(tH, off);
    push([hinge, add(hinge, mul(n, sd * r))], 'leaf');
    const arc = [];
    for (let k = 0; k <= 16; k++) { const a = k / 16 * Math.PI / 2; arc.push(add(hinge, add(mul(d, u * Math.cos(a) * r), mul(n, sd * Math.sin(a) * r)))); }
    push(arc, 'arc');
  };
  const tS = h === 1 ? t0 : t1, tE = h === 1 ? t1 : t0;
  switch (ty.id) {
    case 'double': case 'double-vitree': { const a = Math.min(mainLeaf(i), W - 5); swing(tS, h, a, s, s * T / 2); swing(tE, -h, W - a, s, s * T / 2); break; }
    case 'va-et-vient': swing(tS, h, W, 1, 0); swing(tS, h, W, -1, 0); break;
    case 'coulissante': case 'coulissante-double': {
      const o0 = s * (T / 2 + 1), o1 = s * (T / 2 + 5), rail = s * (T / 2 + 7);
      if (ty.two) {
        const m = (t0 + t1) / 2;
        push(rect(t0 - 5, m, o0, o1), 'leaf'); push(rect(m, t1 + 5, o0, o1), 'leaf');
        push(rect(t0 - W / 2 - 5, t0, o0, o1), 'hidden'); push(rect(t1, t1 + W / 2 + 5, o0, o1), 'hidden');
        push([at(t0 - W / 2 - 5, rail), at(t1 + W / 2 + 5, rail)], 'thin');
        arrow(m - 4, m - Math.min(W / 4, 30), s * (T / 2 + 14)); arrow(m + 4, m + Math.min(W / 4, 30), s * (T / 2 + 14));
      } else {
        push(rect(t0 - 5, t1 + 5, o0, o1), 'leaf');
        const a = h === 1 ? t0 - W : t1, b = h === 1 ? t0 + 5 : t1 + W;
        push(rect(h === 1 ? t0 - W - 5 : t1 - 5, h === 1 ? t0 + 5 : t1 + W + 5, o0, o1), 'hidden');
        push([at(Math.min(a, t0) - 5, rail), at(Math.max(b, t1) + 5, rail)], 'thin');
        const m = (t0 + t1) / 2; arrow(m + h * Math.min(W / 4, 25), m - h * Math.min(W / 4, 25), s * (T / 2 + 14));
      }
      break;
    }
    case 'galandage': case 'galandage-double': {
      const half = Math.min(2.5, T / 2 - 0.5), skin = Math.max(T / 2 - 1.5, half + 0.5);
      if (ty.two) {
        out.unshift({ pts: rect(t0 - W / 2, t0, -skin, skin), style: 'cut' }, { pts: rect(t1, t1 + W / 2, -skin, skin), style: 'cut' });
        const m = (t0 + t1) / 2;
        push(rect(t0, m - 0.5, -2, 2), 'leaf'); push(rect(m + 0.5, t1, -2, 2), 'leaf');
        for (const o of [-half, half]) { push([at(t0 - W / 2, o), at(t0, o)], 'hidden'); push([at(t1, o), at(t1 + W / 2, o)], 'hidden'); }
        arrow(m - 4, m - Math.min(W / 4, 30), T / 2 + 10); arrow(m + 4, m + Math.min(W / 4, 30), T / 2 + 10);
      } else {
        out.unshift({ pts: rect(Math.min(tS, tS - h * W), Math.max(tS, tS - h * W), -skin, skin), style: 'cut' });
        push(rect(t0, t1, -2, 2), 'leaf');
        for (const o of [-half, half]) push([at(tS - h * W, o), at(tS, o)], 'hidden');
        const m = (t0 + t1) / 2; arrow(m + h * Math.min(W / 4, 25), m - h * Math.min(W / 4, 25), s * (T / 2 + 10));
      }
      break;
    }
    case 'pliante': {
      const N = Math.max(2, Math.round(W / 22) & ~1 || 2), pw = W / N, dep = Math.min(pw * 0.55, 14);
      const pts = []; for (let k = 0; k <= N; k++) pts.push(at(tS + h * k * pw, s * (T / 2 + (k % 2 ? dep : 0))));
      push(pts, 'leaf');
      push([at(tS, s * T / 2), at(tE, s * T / 2)], 'arc');
      break;
    }
    case 'garage': {
      push(rect(t0, t1, -2, 2), 'leaf');
      const D = Math.min(Math.max(i.height, 150), 300);
      push(rect(t0, t1, s * T / 2, s * (T / 2 + D)), 'hidden');
      push([at(t0, s * (T / 2 + D)), at(t1, s * T / 2)], 'hidden');
      break;
    }
    default: swing(tS, h, W, s, s * T / 2);
  }
  return out;
}

/**
 * La porte en 3D, en boîtes dans le repère du mur : t (le long du mur, cm), y (hauteur, cm), off (vers la normale, cm), dt / dy / dz (tailles, cm).
 * mat : 'door' (bois), 'garage' (tôle laquée), 'groove' (rainures), 'metal' (poignée, rail).
 */
export function doorParts(w, i, t0, t1, y0, y1) {
  const T = w.thickness, s = sideOf(i), h = hand(i), ty = doorType(i), W = t1 - t0, Hh = y1 - y0;
  const out = [];
  const box = (ta, tb, ya, yb, off, dz, mat = 'door') => { if (tb - ta > 0.2 && yb - ya > 0.2) out.push({ t: (ta + tb) / 2, y: (ya + yb) / 2, off, dt: tb - ta, dy: yb - ya, dz, mat }); };
  const knob = (t, off) => box(t - 6, t + 6, y0 + 99, y0 + 101.5, off, 3, 'metal');
  const tS = h === 1 ? t0 : t1, tE = h === 1 ? t1 : t0, m = (t0 + t1) / 2;
  // vantail vitré (v1.60) : cadre + vitre (+ petits bois façon atelier)
  const glassLeaf = (a, b) => {
    const k = ty.grid ? 4 : 10, fm = ty.grid ? 'groove' : 'door';
    box(a, b, y0, y0 + (ty.grid ? 4 : 22), 0, 4, fm); box(a, b, y1 - 0.5 - k, y1 - 0.5, 0, 4, fm);
    box(a, a + k, y0, y1 - 0.5, 0, 4, fm); box(b - k, b, y0, y1 - 0.5, 0, 4, fm);
    box(a + k, b - k, y0 + (ty.grid ? 4 : 22), y1 - 0.5 - k, 0, 1.5, 'glass');
    if (ty.grid) {
      for (let r = 1; r < 4; r++) { const y = y0 + 4 + r * (Hh - 8.5) / 4; box(a + k, b - k, y - 1, y + 1, 0, 3, 'groove'); }
      const tm = (a + b) / 2; box(tm - 1, tm + 1, y0 + 4, y1 - 0.5 - k, 0, 3, 'groove');
    }
  };
  switch (ty.id) {
    case 'double': case 'double-vitree': {
      const a = Math.min(mainLeaf(i), W - 5), tm = tS + h * a;
      const leaf = (p, q) => (ty.glass ? glassLeaf(p, q) : box(p, q, y0, y1 - 0.5, 0, 4));
      leaf(Math.min(tS, tm) + 1, Math.max(tS, tm) - 0.3);
      leaf(Math.min(tE, tm) + 0.3, Math.max(tE, tm) - 1);
      for (const o of [-3.5, 3.5]) knob(tm - h * 8, o);
      break;
    }
    case 'coulissante': case 'coulissante-double': {
      const off = s * (T / 2 + 3);
      if (ty.two) { box(t0 - 5, m - 0.3, y0, y1 + 3, off, 4); box(m + 0.3, t1 + 5, y0, y1 + 3, off, 4); }
      else box(t0 - 5, t1 + 5, y0, y1 + 3, off, 4);
      const r0 = ty.two ? t0 - W / 2 - 5 : h === 1 ? t0 - W - 5 : t0 - 5, r1 = ty.two ? t1 + W / 2 + 5 : h === 1 ? t1 + 5 : t1 + W + 5;
      box(r0, r1, y1 + 4, y1 + 9, off, 6, 'metal');
      const grip = (t) => box(t - 1, t + 1, y0 + 85, y0 + 125, s * (T / 2 + 6), 2, 'metal');
      if (ty.two) { grip(m - 8); grip(m + 8); } else grip(tE - h * 8);
      break;
    }
    case 'galandage': case 'galandage-double':
      if (ty.two) { box(t0 + 1, m - 0.3, y0, y1 - 0.5, 0, 4); box(m + 0.3, t1 - 1, y0, y1 - 0.5, 0, 4); for (const o of [-2.2, 2.2]) { box(m - 5, m - 3, y0 + 95, y0 + 110, o, 0.6, 'metal'); box(m + 3, m + 5, y0 + 95, y0 + 110, o, 0.6, 'metal'); } }
      else { box(t0 + 1, t1 - 1, y0, y1 - 0.5, 0, 4); for (const o of [-2.2, 2.2]) box(tE - h * 6 - 1, tE - h * 6 + 1, y0 + 95, y0 + 110, o, 0.6, 'metal'); }
      break;
    case 'pliante': {
      const N = Math.max(2, Math.round(W / 22) & ~1 || 2), pw = (W - 2) / N;
      for (let k = 0; k < N; k++) box(t0 + 1 + k * pw + 0.3, t0 + 1 + (k + 1) * pw - 0.3, y0, y1 - 0.5, (k % 2 ? 1 : -1) * 0.8, 3);
      for (const o of [-2.5, 2.5]) knob(tE - h * 6, o);
      break;
    }
    case 'garage': {
      box(t0 + 1, t1 - 1, y0, y1 - 0.5, 0, 4, 'garage');
      const n = Math.max(3, Math.round(Hh / 50));
      for (let k = 1; k < n; k++) box(t0 + 1, t1 - 1, y0 + k * Hh / n - 0.8, y0 + k * Hh / n + 0.8, 0, 4.8, 'groove');
      break;
    }
    default: // simple battant, va-et-vient, porte d'entrée, porte vitrée (v1.60)
      if (ty.glass) glassLeaf(t0 + 1, t1 - 1);
      else box(t0 + 1, t1 - 1, y0, y1 - 0.5, 0, ty.front ? 6 : 4);
      if (ty.front) for (const k of [0.3, 0.5, 0.7]) box(t0 + 12, t1 - 12, y0 + Hh * k - 0.6, y0 + Hh * k + 0.6, 0, 6.6, 'groove');
      if (!ty.both) for (const o of [-3.5, 3.5]) knob(tE - h * 8, o);
      else for (const o of [-2.5, 2.5]) box(tE - h * 22 - 10, tE - h * 22 + 10, y0 + 95, y0 + 130, o, 0.6, 'metal');   // plaques de poussée
  }
  return out;
}

/** Type IFC (IfcDoorTypeOperationEnum) et retour. */
export function ifcOperation(w, i) {
  const t = doorType(i), lr = handOf(w, i) === 'gauche' ? 'LEFT' : 'RIGHT';
  switch (t.id) {
    case 'double': case 'double-vitree': return 'DOUBLE_DOOR_SINGLE_SWING';
    case 'va-et-vient': return 'DOUBLE_SWING_' + lr;
    case 'coulissante': case 'galandage': return 'SLIDING_TO_' + lr;
    case 'coulissante-double': case 'galandage-double': return 'DOUBLE_DOOR_SLIDING';
    case 'pliante': return 'FOLDING_TO_' + lr;
    case 'garage': return 'ROLLINGUP';
    default: return 'SINGLE_SWING_' + lr;
  }
}
export function styleFromIfc(op) {
  const o = String((op && op.e) || (typeof op === 'string' ? op : '')).replace(/\./g, '').toUpperCase();
  if (o === 'DOUBLE_DOOR_SINGLE_SWING' || o === 'DOUBLE_DOOR_DOUBLE_SWING') return 'double';
  if (o.startsWith('DOUBLE_SWING')) return 'va-et-vient';
  if (o.startsWith('SLIDING')) return 'coulissante';
  if (o === 'DOUBLE_DOOR_SLIDING') return 'coulissante-double';
  if (o.includes('FOLDING')) return 'pliante';
  if (o === 'ROLLINGUP') return 'garage';
  return '';
}
