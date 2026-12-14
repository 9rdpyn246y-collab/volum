// Move3D (v1.57) — déplacer les objets directement dans la vue 3D (mode « Éditer »).
// Calculs seuls, en cm du plan : poser un élément sur un mur, poser un meuble au sol (collé au mur s'il est tout près),
// poser une lampe au plafond. Même logique que l'app Mac (Sources/Move3D.swift).
import { wallLength, wallDir, wallNormal, ITEM_KINDS, P, furnAxes } from './model.js';

const snap = (v, g) => Math.round(v / g) * g;
const clamp = (v, a, b) => Math.min(Math.max(v, a), b);
/** Distance à laquelle un meuble vient se coller au mur (cm). */
export const STICK = 12;

/**
 * Pose une porte, une fenêtre, une prise ou un interrupteur sur le mur visé.
 * `hit` = { wall: id, t, y, side } (t et y en cm, side = côté d'où l'on regarde).
 * `height` = vrai pour régler aussi la hauteur (touche ⌥ / Alt), `grabY` = écart entre le pointeur et le bas de l'élément.
 * Rend vrai si l'élément a bougé.
 */
export function placeOnWall(plan, it, hit, { height = false, grabY = 0 } = {}) {
  const w = plan.walls.find((x) => x.id === hit.wall); if (!w) return false;
  const k = ITEM_KINDS[it.kind]; if (!k?.onWall) return false;
  const L = wallLength(w), half = k.opening ? it.width / 2 : 4;
  if (L <= 2 * half) return false;
  const before = JSON.stringify([it.wallID, it.t, it.side, it.elevation]);
  it.wallID = w.id;
  it.t = clamp(snap(hit.t, 5), half, L - half);
  if (!k.opening && hit.side) it.side = hit.side;   // une prise passe du côté d'où on la regarde
  if (height) {
    const top = k.opening ? w.height - it.height : w.height - 5;
    it.elevation = clamp(snap(hit.y - grabY, 5), 0, Math.max(top, 0));
  }
  return JSON.stringify([it.wallID, it.t, it.side, it.elevation]) !== before;
}

/** Pose une lampe (ou un spot) au plafond, au point visé. */
export function placeLamp(it, p) {
  const np = P(snap(p.x, 5), snap(p.y, 5));
  if (it.pos && it.pos.x === np.x && it.pos.y === np.y) return false;
  it.pos = np; return true;
}

/**
 * Pose un meuble au sol, centré sur `p` (cm). S'il arrive à moins de STICK cm d'un mur parallèle, il se colle contre.
 * Rend le mur contre lequel il est collé (ou null).
 */
export function placeFurniture(plan, f, p) {
  f.pos = P(Math.round(p.x), Math.round(p.y));
  if (f.shape === 'rug' || f.shape === 'tree') return null;
  const [u] = furnAxes(f);
  let best = null;
  for (const w of plan.walls) {
    const L = wallLength(w); if (L < 20) continue;
    const d = wallDir(w), n = wallNormal(w);
    const cross = Math.abs(u.x * d.y - u.y * d.x), dot = Math.abs(u.x * d.x + u.y * d.y);
    // le meuble doit être d'équerre avec le mur
    let half, along;
    if (cross < 0.05) { half = f.depth / 2; along = f.width / 2; }        // la largeur longe le mur
    else if (dot < 0.05) { half = f.width / 2; along = f.depth / 2; }      // la profondeur longe le mur
    else continue;
    const rx = f.pos.x - w.a.x, ry = f.pos.y - w.a.y;
    const t = rx * d.x + ry * d.y, s = rx * n.x + ry * n.y;
    if (t < -along + 5 || t > L + along - 5) continue;                      // pas en face de ce mur
    const gap = Math.abs(s) - w.thickness / 2 - half;
    if (gap > STICK || gap < -half) continue;
    if (!best || Math.abs(gap) < Math.abs(best.gap)) best = { w, gap, n, sign: Math.sign(s) || 1 };
  }
  if (!best || Math.abs(best.gap) < 0.5) return best ? best.w : null;
  f.pos = P(Math.round(f.pos.x - best.n.x * best.sign * best.gap), Math.round(f.pos.y - best.n.y * best.sign * best.gap));
  return best.w;
}

/** Ce qu'on peut attraper en 3D : rend { kind: 'item'|'furniture', id } ou null. */
export function grabbable(pick) {
  if (!pick) return null;
  if (pick.kind === 'item') return { kind: 'item', id: pick.id };
  if (pick.kind === 'furn') return { kind: 'furniture', id: pick.id, y: pick.y };
  return null;
}

/** Test automatique (sans 3D) : rend '' si tout va bien, sinon ce qui ne va pas. */
export function selfTest() {
  const plan = { walls: [{ id: 'w', a: P(0, 0), b: P(400, 0), thickness: 20, height: 250 }], items: [], furniture: [] };
  const it = { id: 'i', kind: 'outlet', wallID: null, t: 0, side: 1, width: 8, height: 8, elevation: 30 };
  if (!placeOnWall(plan, it, { wall: 'w', t: 123, y: 80, side: -1 })) return 'prise non posée';
  if (it.t !== 125 || it.side !== -1 || it.elevation !== 30) return 'prise mal posée';
  placeOnWall(plan, it, { wall: 'w', t: 500, y: 82, side: -1 }, { height: true });
  if (it.t !== 396 || it.elevation !== 80) return 'prise : bout du mur ou hauteur';
  const f = { id: 'f', shape: 'cabinet', rotation: 0, width: 100, depth: 60, pos: P(0, 0) };
  // normale du mur (0,0)→(400,0) : (0,-1) ; meuble 8 cm devant le mur côté y < 0 → collé
  if (!placeFurniture(plan, f, P(200, -(10 + 30 + 8))) || f.pos.y !== -40) return 'meuble pas collé au mur';
  if (placeFurniture(plan, f, P(200, -(10 + 30 + 40))) || f.pos.y !== -80) return 'meuble collé trop loin';
  return '';
}
