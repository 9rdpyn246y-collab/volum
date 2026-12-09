// building.js — plusieurs étages et toit (v1.18), comme l'app Mac (Building.swift).
import { uid, findRooms, bounds, wallLength } from './model.js';
import { slabOf } from './structure.js';

export const SLAB = 20;
export const levelName = (l) => (l === 0 ? 'Rez-de-chaussée' : l < 0 ? (l === -1 ? 'Sous-sol' : `Sous-sol ${-l}`) : (l === 1 ? '1er étage' : `${l}e étage`));
export const wallHeight = (p) => (p.walls.length ? Math.max(...p.walls.map((w) => w.height)) : 250);
export const levels = (project) => project.plans.filter((p) => p.level != null).sort((a, b) => a.level - b.level);

export function elevation(plan, project) {
  if (plan.level == null) return 0;
  // chaque niveau a son plancher (plan.slab, 20 cm par défaut) : celui du dessous d'un étage, ou celui du rez-de-chaussée pour un sous-sol
  const l = plan.level;
  let z = 0;
  for (const p of levels(project)) {
    if (l >= 0) {
      if (p.level >= 0 && p.level < l) z += wallHeight(p);
      if (p.level > 0 && p.level <= l) z += slabOf(p);
    } else {
      if (p.level < 0 && p.level >= l) z -= wallHeight(p);
      if (p.level <= 0 && p.level > l) z -= slabOf(p);
    }
  }
  return z;
}
export function below(plan, project) {
  if (plan.level == null || !project) return null;
  const l = levels(project).filter((p) => p.level < plan.level);
  return l[l.length - 1] || null;
}

/** Nouveau niveau au-dessus (ou en dessous) : mêmes murs qui font le tour, sans portes ni meubles. */
export function newLevel(plan, project, up) {
  const used = new Set(project.plans.map((p) => p.level).filter((l) => l != null));
  let l = (plan.level ?? 0) + (up ? 1 : -1);
  while (used.has(l)) l += up ? 1 : -1;
  const rooms = findRooms(plan);
  const inRoom = new Set(rooms.flatMap((r) => r.walls.map((w) => w.id)));
  const walls = plan.walls.filter((w) => !rooms.length || inRoom.has(w.id)).map((w) => ({ id: uid(), a: { ...w.a }, b: { ...w.b }, thickness: w.thickness, height: w.height, ...(w.layers ? { layers: w.layers.map((l) => ({ ...l })), composition: w.composition } : {}) }));
  return { id: uid(), name: levelName(l), type: plan.type, walls, items: [], furniture: [], floor: plan.floor, wallColor: plan.wallColor, photos: [], rooms: [], versions: [], circuits: [], level: l };
}

/** Le toit en données simples (en m) : pans (tuiles) et pignons ou croupes. null = pas de toit. */
export function roofShape(plan) {
  const b = plan.roof && bounds(plan); if (!b) return null;
  const over = 30 + Math.max(15, ...plan.walls.map((w) => w.thickness)) / 2;
  const x0 = (b.min.x - over) / 100, x1 = (b.max.x + over) / 100, z0 = (b.min.y - over) / 100, z1 = (b.max.y + over) / 100;
  const y0 = wallHeight(plan) / 100;
  if (plan.roof === 'plat') return { flat: { x0, x1, z0, z1, y0 } };
  const pitch = (plan.roofPitch ?? 35) * Math.PI / 180;
  const alongX = (x1 - x0) >= (z1 - z0);
  const half = alongX ? (z1 - z0) / 2 : (x1 - x0) / 2;
  const top = y0 + Math.tan(pitch) * half, cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  const inset = plan.roof === 'quatre-pans' ? half : 0;
  const r1 = alongX ? [x0 + inset, top, cz] : [cx, top, z0 + inset], r2 = alongX ? [x1 - inset, top, cz] : [cx, top, z1 - inset];
  const c00 = [x0, y0, z0], c10 = [x1, y0, z0], c11 = [x1, y0, z1], c01 = [x0, y0, z1];
  const slopes = alongX ? [[c00, c10, r2, r1], [c01, r1, r2, c11]] : [[c00, r1, r2, c01], [c10, c11, r2, r1]];
  const ends = alongX ? [[c00, r1, c01], [c10, c11, r2]] : [[c00, c10, r1], [c01, r2, c11]];
  return { slopes, ends, hip: plan.roof === 'quatre-pans', ridge: [r1, r2], rect: [x0, x1, z0, z1] };
}
