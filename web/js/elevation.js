// Façades et coupe générées depuis le plan (même calcul que l'app Mac, Sources/Elevation.swift).
// Façade nord / sud / est / ouest : le bâtiment vu de loin depuis ce côté (tous les étages, portes, fenêtres, toit).
// Coupe A-A : le bâtiment coupé à mi-profondeur (ligne est-ouest), vu vers le nord : murs coupés en noir, planchers, niveaux.
import { wallLength, wallDir, wallNormal, wallPoint, add, sub, mul, bounds, furnCorners } from './model.js';
import * as Bld from './building.js';
import { slabOf, baseOf, isStructure } from './structure.js';
import * as Ter from './terrain.js';

export const VIEWS = [
  { id: 'nord', label: 'Façade nord' }, { id: 'sud', label: 'Façade sud' },
  { id: 'est', label: 'Façade est' }, { id: 'ouest', label: 'Façade ouest' }, { id: 'coupe', label: 'Coupe A-A' },
];

export const STYLE = {
  wall: ['#F4F1EA', '#1F242B'], gable: ['#F4F1EA', '#1F242B'], roof: ['#B4614A', '#6E3324'], window: ['#CFE3F7', '#1F242B'],
  door: ['#B98A5A', '#1F242B'], cut: ['#1F242B', '#1F242B'], slab: ['#7A828F', '#1F242B'], ground: ['#DCEBD2', '#5F8A4E'],
};

/** Les plans du bâtiment (tous les étages si le plan en fait partie) avec leur altitude (cm). */
function buildingPlans(project, plan) {
  const list = plan.level != null && project ? Bld.levels(project) : [plan];
  return list.map((p) => ({ p, z0: project ? Bld.elevation(p, project) : 0 }));
}

/** Formes 2D (u horizontal, z vertical, en cm) de la vue, de la plus lointaine à la plus proche. */
export function elevationShapes(project, plan, view) {
  const all = buildingPlans(project, plan);
  const b0 = all.map(({ p }) => bounds(p)).filter(Boolean);
  if (!b0.length) return null;
  const cy = (Math.min(...b0.map((b) => b.min.y)) + Math.max(...b0.map((b) => b.max.y))) / 2;
  const U = { nord: (q) => -q.x, sud: (q) => q.x, est: (q) => -q.y, ouest: (q) => q.y, coupe: (q) => q.x }[view];
  const D = { nord: (q) => q.y, sud: (q) => -q.y, est: (q) => -q.x, ouest: (q) => q.x, coupe: (q) => cy - q.y }[view];
  const shapes = [];
  const levels = [];
  // terrain (v1.26) : la parcelle vue de côté, en bande verte, derrière tout le reste
  const ter = Ter.terrainOf(plan, project);
  if (ter) {
    const base = all.find(({ p }) => p.level == null || p.level === 0)?.p || plan;
    // autour de la maison (3 m de chaque côté), pour garder l'échelle du dessin
    const c = Ter.houseCenter(base), bb = bounds(base) || { min: c, max: c };
    const pts = [[bb.min.x - 300, bb.min.y - 300], [bb.max.x + 300, bb.min.y - 300], [bb.max.x + 300, bb.max.y + 300], [bb.min.x - 300, bb.max.y + 300]].map(([x, y]) => ({ x, y }));
    let q = pts.map((p) => [U(p), Ter.heightAt(ter, c, p)]);
    if (view === 'coupe') {
      // coupe : le profil du terrain le long de la ligne de coupe
      const xs = pts.map((p) => p.x); const x0 = Math.min(...xs), x1 = Math.max(...xs);
      q = [[x0, Ter.heightAt(ter, c, { x: x0, y: cy })], [x1, Ter.heightAt(ter, c, { x: x1, y: cy })]];
    }
    const hull = convexHull(q.flatMap(([u, z]) => [[u, z], [u, z - 40]]));
    if (hull.length >= 3) shapes.push({ kind: 'ground', d: 1e9, pts: hull });
  }
  let top = 0;
  for (const { p, z0 } of all) {
    const h = Bld.wallHeight(p);
    levels.push({ z: z0, label: p.level != null ? Bld.levelName(p.level) : p.name });
    top = Math.max(top, z0 + h);
    for (const w of p.walls) {
      const L = wallLength(w); if (L < 1) continue;
      const n = mul(wallNormal(w), w.thickness / 2);
      const corners = [add(w.a, n), add(w.b, n), sub(w.b, n), sub(w.a, n)];
      if (view === 'coupe') {
        // mur coupé par la ligne y = cy ?
        const xs = [];
        for (let k = 0; k < 4; k++) {
          const a = corners[k], c = corners[(k + 1) % 4];
          if ((a.y - cy) * (c.y - cy) < 0 || a.y === cy) xs.push(a.y === c.y ? a.x : a.x + (c.x - a.x) * (cy - a.y) / (c.y - a.y));
        }
        if (xs.length >= 2) {
          const u0 = Math.min(...xs), u1 = Math.max(...xs);
          // position le long du mur à la coupe, pour les ouvertures traversées
          const d = wallDir(w), tc = Math.abs(d.y) > 1e-6 ? (cy - w.a.y) / d.y : null;
          const gaps = tc == null ? [] : p.items.filter((i) => i.wallID === w.id && (i.kind === 'door' || i.kind === 'window') && Math.abs(i.t - tc) <= i.width / 2)
            .map((i) => [z0 + (i.elevation || 0), z0 + (i.elevation || 0) + i.height]);
          let z = z0;
          for (const [g0, g1] of gaps.sort((a, c) => a[0] - c[0])) { if (g0 > z) shapes.push({ kind: 'cut', d: -1, pts: rect(u0, u1, z, g0) }); z = Math.max(z, g1); }
          if (z < z0 + w.height) shapes.push({ kind: 'cut', d: -1, pts: rect(u0, u1, z, z0 + w.height) });
          continue;
        }
        if (corners.some((q) => D(q) < 0)) continue; // devant la coupe : on ne le voit pas
      }
      const us = corners.map(U), depth = corners.reduce((s, q) => s + D(q), 0) / 4;
      const u0 = Math.min(...us), u1 = Math.max(...us);
      shapes.push({ kind: 'wall', d: depth, pts: rect(u0, u1, z0, z0 + w.height) });
      if (u1 - u0 < w.thickness * 1.5) continue; // vu de profil : pas d'ouvertures
      // face visible : celle tournée vers nous
      for (const i of p.items) {
        if (i.wallID !== w.id || (i.kind !== 'door' && i.kind !== 'window')) continue;
        const t0 = Math.max(i.t - i.width / 2, 0), t1 = Math.min(i.t + i.width / 2, L);
        const a = U(wallPoint(w, t0)), c = U(wallPoint(w, t1));
        const e = z0 + (i.kind === 'door' ? 0 : i.elevation || 0);
        shapes.push({ kind: i.kind, d: depth - 0.01, pts: rect(Math.min(a, c), Math.max(a, c), e, e + i.height) });
      }
    }
    // poteaux et poutres (v1.23) : coupés en noir s'ils traversent la coupe
    for (const f of p.furniture) {
      if (!isStructure(f)) continue;
      const cs = furnCorners(f), us = cs.map(U), ys = cs.map((q) => q.y);
      const e0 = z0 + baseOf(f, p), e1 = e0 + f.height;
      if (view === 'coupe' && Math.min(...ys) <= cy && Math.max(...ys) >= cy) { shapes.push({ kind: 'cut', d: -1, pts: rect(Math.min(...us), Math.max(...us), e0, e1) }); continue; }
      if (view === 'coupe' && cs.some((q) => D(q) < 0)) continue;
      shapes.push({ kind: 'wall', d: cs.reduce((s, q) => s + D(q), 0) / 4, pts: rect(Math.min(...us), Math.max(...us), e0, e1) });
    }
    // planchers entre les étages (bandeau en façade, plancher coupé dans la coupe)
    if (p.walls.length && all.length > 1 && (view === 'coupe' || z0 > Math.min(...all.map((q) => q.z0)))) {
      const cs = p.walls.flatMap((w) => { const n = mul(wallNormal(w), w.thickness / 2); return [add(w.a, n), sub(w.a, n), add(w.b, n), sub(w.b, n)]; });
      const us = cs.map(U);
      const front = Math.min(...cs.map(D));
      shapes.push({ kind: view === 'coupe' ? 'slab' : 'wall', d: view === 'coupe' ? -0.5 : front - 0.02, pts: rect(Math.min(...us), Math.max(...us), z0 - slabOf(p), z0) });
    }
    // toit
    const r = Bld.roofShape(p);
    if (r) {
      const P3 = (v) => ({ u: U({ x: v[0] * 100, y: v[2] * 100 }), z: z0 + v[1] * 100, d: D({ x: v[0] * 100, y: v[2] * 100 }) });
      if (r.flat) {
        const f = r.flat, cs = [[f.x0, f.z0], [f.x1, f.z0], [f.x1, f.z1], [f.x0, f.z1]].map(([x, y]) => ({ x: x * 100, y: y * 100 }));
        const us = cs.map(U);
        shapes.push({ kind: 'roof', d: cs.reduce((s, q) => s + D(q), 0) / 4, pts: rect(Math.min(...us), Math.max(...us), z0 + f.y0 * 100, z0 + f.y0 * 100 + 25) });
      } else {
        for (const [faces, kind] of [[r.slopes, 'roof'], [r.ends, 'gable']]) {
          for (const f of faces) {
            const q = f.map(P3);
            if (view === 'coupe' && q.every((v) => v.d < 0)) continue;
            shapes.push({ kind, d: q.reduce((s, v) => s + v.d, 0) / q.length, pts: q.map((v) => [v.u, v.z]) });
          }
        }
      }
    }
  }
  shapes.sort((a, b) => b.d - a.d);
  const pts = shapes.flatMap((s) => s.pts);
  const box = { u0: Math.min(...pts.map((q) => q[0])), u1: Math.max(...pts.map((q) => q[0])), z0: Math.min(0, ...pts.map((q) => q[1])), z1: Math.max(...pts.map((q) => q[1])) };
  const seen = new Set();
  levels.push({ z: top, label: null });
  return { shapes, box, levels: levels.filter((l) => { const k = Math.round(l.z); if (seen.has(k)) return false; seen.add(k); return true; }) };
}

const rect = (u0, u1, z0, z1) => [[u0, z0], [u1, z0], [u1, z1], [u0, z1]];

/** Dessine la vue dans un contexte 2D, dans le cadre (x, y, w, h) en unités du contexte. Rend l'échelle (unités par cm). */
export function drawElevation(g, ev, x, y, w, h, title) {
  if (!ev) { g.fillStyle = '#7A828F'; g.font = '13px sans-serif'; g.fillText('Rien à montrer : dessine d\'abord des murs.', x + 10, y + 20); return 0; }
  const { box } = ev, mL = 104, mR = 20, mT = title ? 34 : 16, mB = 30;
  const k = Math.min((w - mL - mR) / Math.max(box.u1 - box.u0, 50), (h - mT - mB) / Math.max(box.z1 - box.z0, 50));
  const ox = x + mL + ((w - mL - mR) - (box.u1 - box.u0) * k) / 2, oy = y + h - mB;
  const V = (u, z) => [ox + (u - box.u0) * k, oy - (z - box.z0) * k];
  g.save();
  if (title) { g.fillStyle = '#1F242B'; g.font = '600 14px ui-sans-serif, -apple-system, sans-serif'; g.textBaseline = 'top'; g.textAlign = 'left'; g.fillText(title, x + 8, y + 8); }
  // sol
  g.strokeStyle = '#1F242B'; g.lineWidth = 1.5; g.beginPath(); const [gx0, gy] = V(box.u0 - 100, 0), [gx1] = V(box.u1 + 100, 0); g.moveTo(Math.max(gx0, x + mL - 20), gy); g.lineTo(Math.min(gx1, x + w - 6), gy); g.stroke();
  for (const s of ev.shapes) {
    const [fill, stroke] = STYLE[s.kind];
    g.beginPath(); s.pts.forEach((q, i) => { const [vx, vy] = V(q[0], q[1]); i ? g.lineTo(vx, vy) : g.moveTo(vx, vy); }); g.closePath();
    g.fillStyle = fill; g.fill(); g.strokeStyle = stroke; g.lineWidth = s.kind === 'cut' ? 1 : 0.8; g.stroke();
    if (s.kind === 'window') { // croisillon
      const [a, , c] = s.pts; const [x0, y0] = V(a[0], a[1]), [x1, y1] = V(c[0], c[1]);
      g.beginPath(); g.moveTo((x0 + x1) / 2, y0); g.lineTo((x0 + x1) / 2, y1); g.lineWidth = 0.6; g.stroke();
    }
  }
  // niveaux : repères à gauche
  g.font = '10px ui-sans-serif, -apple-system, sans-serif'; g.textAlign = 'right'; g.textBaseline = 'middle';
  for (const l of ev.levels) {
    const [, vy] = V(0, l.z), lx = x + mL - 8;
    g.fillStyle = '#3B82F5'; g.beginPath(); g.moveTo(lx, vy); g.lineTo(lx - 5, vy - 6); g.lineTo(lx + 5, vy - 6); g.closePath(); g.fill();
    g.fillStyle = '#1F242B'; g.fillText((l.z >= 0 ? '+' : '') + (l.z / 100).toFixed(2).replace('.', ','), lx - 8, vy - 3);
    if (l.label) { g.fillStyle = '#7A828F'; g.fillText(l.label, lx - 8, vy + 8); }
  }
  g.restore();
  return k;
}

/** Enveloppe convexe de points [u, z]. */
function convexHull(pts) {
  const p = [...pts].sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  if (p.length < 3) return p;
  const cr = (o, a, b) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
  const lo = [], up = [];
  for (const q of p) { while (lo.length >= 2 && cr(lo[lo.length - 2], lo[lo.length - 1], q) <= 0) lo.pop(); lo.push(q); }
  for (const q of p.reverse()) { while (up.length >= 2 && cr(up[up.length - 2], up[up.length - 1], q) <= 0) up.pop(); up.push(q); }
  return lo.slice(0, -1).concat(up.slice(0, -1));
}
