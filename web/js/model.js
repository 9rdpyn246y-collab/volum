// Modèle de Volum (version web) : mêmes données que l'app Mac (projet.json).
// Toutes les mesures sont en centimètres. x vers la droite, y vers le bas.

export const uid = () =>
  (globalThis.crypto?.randomUUID ? crypto.randomUUID() : 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => { const r = Math.random() * 16 | 0; return (c === 'x' ? r : (r & 3) | 8).toString(16); })).toUpperCase();

// ---- personnalisation (v1.32) : sol pièce par pièce, les deux côtés d'un mur ----
const inPoly = (p, poly) => { let c = false; for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) { const a = poly[i], b = poly[j]; if ((a.y > p.y) !== (b.y > p.y) && p.x < ((b.x - a.x) * (p.y - a.y)) / (b.y - a.y) + a.x) c = !c; } return c; };
/** Le sol d'une pièce (contour pts) : celui posé dans la pièce (plan.floors), sinon le sol du plan. */
export function roomFloorId(plan, pts) {
  const t = [...(plan.floors || [])].reverse().find((f) => f && f.pos && inPoly(f.pos, pts));
  return t ? t.floor : plan.floor;
}
/** Change le sol de la pièce qui contient le point p (ou de tout le plan si p n'est dans aucune pièce). */
export function setRoomFloor(plan, rooms, p, floorId) {
  const r = rooms.find((x) => inPoly(p, x.pts));
  if (!r) { plan.floor = floorId; return false; }
  plan.floors = (plan.floors || []).filter((f) => !inPoly(f.pos, r.pts));
  plan.floors.push({ pos: { x: Math.round(p.x), y: Math.round(p.y) }, floor: floorId });
  return true;
}
/** Couleur d'un côté d'un mur (1 ou -1) : celle du côté, sinon du mur, sinon des murs du plan. */
export const wallSideColor = (plan, w, side) => (side === 1 ? w.colorA : w.colorB) || w.color || plan.wallColor;

// ---- petits calculs de points ----
export const P = (x, y) => ({ x, y });
export const add = (a, b) => P(a.x + b.x, a.y + b.y);
export const sub = (a, b) => P(a.x - b.x, a.y - b.y);
export const mul = (a, k) => P(a.x * k, a.y * k);
export const len = (a) => Math.hypot(a.x, a.y);
export const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);

export const wallLength = (w) => dist(w.a, w.b);
export const wallDir = (w) => { const l = Math.max(wallLength(w), 0.0001); return P((w.b.x - w.a.x) / l, (w.b.y - w.a.y) / l); };
export const wallNormal = (w) => { const d = wallDir(w); return P(d.y, -d.x); };
export const wallPoint = (w, t) => add(w.a, mul(wallDir(w), t));
export function wallProject(w, p) {
  const d = wallDir(w);
  const t = Math.min(Math.max((p.x - w.a.x) * d.x + (p.y - w.a.y) * d.y, 0), wallLength(w));
  return { t, dist: dist(wallPoint(w, t), p) };
}

export const PLAN_TYPES = {
  piece: { label: 'Une pièce', height: 250, thickness: 10 },
  maison: { label: 'Maison complète', height: 250, thickness: 20 },
  exterieur: { label: 'Extérieur', height: 120, thickness: 15 },
};

export const ITEM_KINDS = {
  door: { label: 'Porte', onWall: true, opening: true },
  window: { label: 'Fenêtre', onWall: true, opening: true },
  outlet: { label: 'Prise', onWall: true, opening: false },
  lightSwitch: { label: 'Interrupteur', onWall: true, opening: false },
  lamp: { label: 'Lampe', onWall: false, opening: false },
};

export function makeItem(kind) {
  const i = { id: uid(), kind, wallID: null, t: 0, pos: P(0, 0), width: 80, height: 200, elevation: 0, side: 1 };
  switch (kind) {
    case 'door': Object.assign(i, { width: 83, height: 204, elevation: 0 }); break;
    case 'window': Object.assign(i, { width: 100, height: 115, elevation: 95 }); break;
    case 'outlet': Object.assign(i, { width: 8, height: 8, elevation: 30 }); break;
    case 'lightSwitch': Object.assign(i, { width: 8, height: 8, elevation: 110 }); break;
    case 'lamp': Object.assign(i, { width: 30, height: 20, elevation: 230 }); break;
  }
  return i;
}

export function makeWall(a, b, type) {
  const t = PLAN_TYPES[type] || PLAN_TYPES.piece;
  return { id: uid(), a: { ...a }, b: { ...b }, thickness: t.thickness, height: t.height };
}

export function makePlan(name, type) {
  return { id: uid(), name, type, walls: [], items: [], furniture: [], floor: type === 'exterieur' ? 'pelouse' : 'parquet-clair', wallColor: 'blanc', photos: [], rooms: [], versions: [], circuits: [] };
}

/** Remet des valeurs par défaut (fichiers de l'app Mac, anciennes versions). */
export function normalizePlan(p) {
  const type = PLAN_TYPES[p.type] ? p.type : 'piece';
  return {
    id: p.id || uid(), name: p.name || 'Plan', type,
    walls: (p.walls || []).map((w) => ({ id: w.id || uid(), a: P(+w.a.x, +w.a.y), b: P(+w.b.x, +w.b.y), thickness: w.thickness ?? 10, height: w.height ?? 250, ...(w.color ? { color: w.color } : {}), ...(w.colorA ? { colorA: w.colorA } : {}), ...(w.colorB ? { colorB: w.colorB } : {}), ...(w.hideDim ? { hideDim: true } : {}), ...(w.estimated ? { estimated: true } : {}), ...(Array.isArray(w.layers) && w.layers.length ? { layers: w.layers.map((l) => ({ kind: l.kind || 'beton', name: l.name || 'Couche', thickness: +l.thickness || 1 })), ...(w.composition ? { composition: w.composition } : {}) } : {}) })),
    items: (p.items || []).filter((i) => ITEM_KINDS[i.kind]).map((i) => ({ ...makeItem(i.kind), ...i, pos: i.pos ? P(+i.pos.x, +i.pos.y) : P(0, 0) })),
    furniture: (p.furniture || []).map((f) => ({ rotation: 0, ...f, id: f.id || uid(), pos: P(+f.pos.x, +f.pos.y) })),
    floor: p.floor || (type === 'exterieur' ? 'pelouse' : 'parquet-clair'),
    wallColor: p.wallColor || 'blanc',
    photos: p.photos || [],
    rooms: (p.rooms || []).filter((t) => t && t.pos && t.usage).map((t) => ({ pos: P(+t.pos.x, +t.pos.y), usage: t.usage })),
    ...(Array.isArray(p.floors) && p.floors.length ? { floors: p.floors.filter((t) => t && t.pos && t.floor).map((t) => ({ pos: P(+t.pos.x, +t.pos.y), floor: String(t.floor) })) } : {}),
    circuits: (p.circuits || []).filter((c) => c && c.id).map((c) => ({ id: c.id, name: c.name || 'Circuit', kind: c.kind || 'prises', amps: +c.amps || 16, color: c.color || '#E0A100', ...(c.rcd ? { rcd: c.rcd } : {}), ...(+c.section ? { section: +c.section } : {}), ...(Array.isArray(c.extras) && c.extras.length ? { extras: c.extras.filter((e) => e && e.id && e.symbol).map((e) => ({ id: e.id, symbol: e.symbol, ...(e.label ? { label: String(e.label) } : {}), ...(+e.count > 1 ? { count: Math.round(+e.count) } : {}), ...(Array.isArray(e.controls) && e.controls.length ? { controls: e.controls.map(String) } : {}) })) } : {}), ...(c.folio ? { folio: String(c.folio) } : {}), ...(c.mode ? { mode: String(c.mode) } : {}) })),
    ...(p.panel && typeof p.panel === 'object' ? { panel: { ...p.panel, rcds: (p.panel.rcds || []).filter((r) => r && r.id).map((r) => ({ id: r.id, name: r.name || 'ID', amps: +r.amps || 40, type: r.type || 'AC', sens: +r.sens || 30 })) } } : {}),
    ...(p.level != null ? { level: +p.level } : {}), ...(p.roof ? { roof: p.roof } : {}), ...(p.roofPitch ? { roofPitch: +p.roofPitch } : {}), ...(p.slab != null ? { slab: +p.slab } : {}), ...(p.terrain?.parcel?.length ? { terrain: p.terrain } : {}),
    ...(p.versionName ? { versionName: p.versionName } : {}),
    ...(Array.isArray(p.guides) && p.guides.length ? { guides: p.guides.filter((q) => Array.isArray(q) && q.length === 4).map((q) => q.map(Number)) } : {}),
    ...(Array.isArray(p.underlay) && p.underlay.length ? { underlay: p.underlay.filter((q) => Array.isArray(q) && q.length === 4).map((q) => q.map(Number)) } : {}),
    versions: (p.versions || []).map((v) => {
      const n = normalizePlan({ ...v, type, name: 'v', versions: [] });
      return { id: v.id || uid(), name: v.name || 'Version', date: +v.date || 0, walls: n.walls, items: n.items, furniture: n.furniture, floor: n.floor, wallColor: n.wallColor, rooms: n.rooms };
    }),
  };
}

// ---- versions d'un plan (avant / après travaux) : même format que l'app Mac ----
const clone = (x) => JSON.parse(JSON.stringify(x));
export function snapshot(plan) {
  return clone({ id: uid(), name: plan.versionName || 'Version 1', date: Date.now() / 1000, walls: plan.walls, items: plan.items, furniture: plan.furniture, floor: plan.floor, wallColor: plan.wallColor, rooms: plan.rooms || [] });
}
function loadVersion(plan, v) {
  plan.versionName = v.name;
  for (const k of ['walls', 'items', 'furniture', 'floor', 'wallColor', 'rooms']) plan[k] = clone(v[k]);
}
export function newVersion(plan, name, keep) {
  if (keep) plan.versionName = keep;
  plan.versions = plan.versions || [];
  plan.versions.unshift(snapshot(plan));
  plan.versionName = name;
}
export function switchVersion(plan, id) {
  const k = (plan.versions || []).findIndex((v) => v.id === id);
  if (k < 0) return;
  const target = plan.versions[k];
  plan.versions[k] = snapshot(plan);
  loadVersion(plan, target);
}
export function deleteCurrentVersion(plan) {
  if (!plan.versions?.length) return;
  loadVersion(plan, plan.versions.shift());
}
export function planForVersion(plan, id) {
  const v = (plan.versions || []).find((x) => x.id === id);
  if (!v) return null;
  const p = { ...plan, versions: [] }; loadVersion(p, v); return p;
}

/** Met à l'équerre les murs presque droits (à 7° près) ; les coins partagés restent accrochés. Rend le nombre de murs redressés. */
export function straighten(plan, tolDeg = 7) {
  const walls = plan.walls.filter((w) => wallLength(w) > 1);
  if (!walls.length) return 0;
  const longest = walls.reduce((a, b) => (wallLength(a) >= wallLength(b) ? a : b));
  let ref = Math.atan2(longest.b.y - longest.a.y, longest.b.x - longest.a.x);
  while (ref > Math.PI / 4) ref -= Math.PI / 2;
  while (ref < -Math.PI / 4) ref += Math.PI / 2;
  if (Math.abs(ref) < tolDeg * Math.PI / 180) ref = 0;
  const rot = (p, a) => P(p.x * Math.cos(a) - p.y * Math.sin(a), p.x * Math.sin(a) + p.y * Math.cos(a));
  const verts = [];
  const vid = (p) => { const i = verts.findIndex((q) => dist(q, p) < 1); if (i >= 0) return i; verts.push({ ...p }); return verts.length - 1; };
  const ends = plan.walls.map((w) => [vid(w.a), vid(w.b)]);
  const local = verts.map((p) => rot(p, -ref));
  const px = local.map((_, i) => i), py = local.map((_, i) => i);
  const find = (par, i) => { while (par[i] !== i) { par[i] = par[par[i]]; i = par[i]; } return i; };
  const join = (par, a, b) => { const ra = find(par, a), rb = find(par, b); if (ra !== rb) par[ra] = rb; };
  const tol = Math.tan(tolDeg * Math.PI / 180);
  let fixed = 0;
  for (const [a, b] of ends) {
    if (a === b) continue;
    const dx = local[b].x - local[a].x, dy = local[b].y - local[a].y;
    if (Math.abs(dy) <= tol * Math.abs(dx)) { join(py, a, b); if (Math.abs(dy) > 0.01) fixed++; }
    else if (Math.abs(dx) <= tol * Math.abs(dy)) { join(px, a, b); if (Math.abs(dx) > 0.01) fixed++; }
  }
  const avg = (par, key) => { const s = new Map(); local.forEach((p, i) => { const g = find(par, i); const v = s.get(g) || [0, 0]; v[0] += p[key]; v[1]++; s.set(g, v); }); return s; };
  const sx = avg(px, 'x'), sy = avg(py, 'y');
  const out = local.map((p, i) => { const gx = sx.get(find(px, i)), gy = sy.get(find(py, i)); return rot(P(gx[0] / gx[1], gy[0] / gy[1]), ref); });
  plan.walls.forEach((w, k) => {
    w.a = { ...out[ends[k][0]] }; w.b = { ...out[ends[k][1]] };
    const L = wallLength(w);
    for (const i of plan.items) if (i.wallID === w.id) { const half = ITEM_KINDS[i.kind].opening ? i.width / 2 : 0; i.t = Math.min(Math.max(i.t, half), Math.max(L - half, half)); }
  });
  return fixed;
}

export function addRectangle(plan, w, d, o = P(0, 0)) {
  const c = [o, P(o.x + w, o.y), P(o.x + w, o.y + d), P(o.x, o.y + d)];
  for (let k = 0; k < 4; k++) plan.walls.push(makeWall(c[k], c[(k + 1) % 4], plan.type));
}

/** Coupe un mur en deux à t cm de son début ; les éléments suivent la bonne moitié. */
export function splitWall(plan, id, t) {
  const k = plan.walls.findIndex((w) => w.id === id);
  if (k < 0) return null;
  const w = plan.walls[k];
  if (t <= 5 || t >= wallLength(w) - 5) return null;
  const p = wallPoint(w, t);
  const second = { ...w, id: uid(), a: { ...p }, b: { ...w.b } };
  w.b = { ...p };
  plan.walls.splice(k + 1, 0, second);
  for (const i of plan.items) if (i.wallID === id && i.t > t) { i.wallID = second.id; i.t -= t; }
  return p;
}

export function deleteWall(plan, id) {
  plan.walls = plan.walls.filter((w) => w.id !== id);
  plan.items = plan.items.filter((i) => i.wallID !== id || !ITEM_KINDS[i.kind].onWall);
}

// ---- meubles ----
export function furnAxes(f) {
  const r = (f.rotation || 0) * Math.PI / 180;
  return [P(Math.cos(r), Math.sin(r)), P(-Math.sin(r), Math.cos(r))];
}
export function furnWorld(f, lx, ly) { const [u, v] = furnAxes(f); return add(f.pos, add(mul(u, lx), mul(v, ly))); }
export function furnCorners(f) {
  return [furnWorld(f, -f.width / 2, -f.depth / 2), furnWorld(f, f.width / 2, -f.depth / 2), furnWorld(f, f.width / 2, f.depth / 2), furnWorld(f, -f.width / 2, f.depth / 2)];
}
export function furnContains(f, p) {
  const [u, v] = furnAxes(f); const d = sub(p, f.pos);
  return Math.abs(d.x * u.x + d.y * u.y) <= f.width / 2 && Math.abs(d.x * v.x + d.y * v.y) <= f.depth / 2;
}

export function bounds(plan) {
  let pts = plan.walls.flatMap((w) => [w.a, w.b]);
  pts = pts.concat(plan.items.filter((i) => !ITEM_KINDS[i.kind].onWall).map((i) => i.pos));
  pts = pts.concat(plan.furniture.flatMap(furnCorners));
  if (!pts.length) return null;
  const lo = { ...pts[0] }, hi = { ...pts[0] };
  for (const p of pts) { lo.x = Math.min(lo.x, p.x); lo.y = Math.min(lo.y, p.y); hi.x = Math.max(hi.x, p.x); hi.y = Math.max(hi.y, p.y); }
  return { min: lo, max: hi };
}

// ---- pièces fermées (surface, périmètre) ----
// On suit les murs bout à bout : une suite de murs qui revient à son point de départ forme une pièce.
/** Contour rentré : chaque côté i décalé de d[i] vers l'intérieur (même calcul que Rooms.inset sur Mac). */
export function insetPoly(p, d) {
  const n = p.length;
  let s2 = 0; for (let i = 0; i < n; i++) { const a = p[i], b = p[(i + 1) % n]; s2 += a.x * b.y - b.x * a.y; }
  const sign = s2 < 0 ? -1 : 1;
  const lines = p.map((a, i) => {
    const b = p[(i + 1) % n], l = Math.max(dist(a, b), 0.0001), dir = P((b.x - a.x) / l, (b.y - a.y) / l);
    return [P(a.x - dir.y * sign * d[i], a.y + dir.x * sign * d[i]), dir];
  });
  return p.map((_, i) => {
    const [p1, d1] = lines[(i + n - 1) % n], [p2, d2] = lines[i];
    const den = d1.x * d2.y - d1.y * d2.x;
    if (Math.abs(den) < 1e-9) return p2;
    const t = ((p2.x - p1.x) * d2.y - (p2.y - p1.y) * d2.x) / den;
    return P(p1.x + d1.x * t, p1.y + d1.y * t);
  });
}

export function findRooms(plan) {
  const tol = 3;
  const nodes = [];
  const nodeOf = (p) => {
    for (let k = 0; k < nodes.length; k++) if (dist(nodes[k], p) <= tol) return k;
    nodes.push({ ...p }); return nodes.length - 1;
  };
  const edges = plan.walls.filter((w) => wallLength(w) > 1).map((w) => ({ w, a: nodeOf(w.a), b: nodeOf(w.b) }));
  const adj = nodes.map(() => []);
  edges.forEach((e, k) => { adj[e.a].push(k); adj[e.b].push(k); });
  // faces minimales d'un graphe plan : on tourne toujours le plus à droite possible
  const used = new Set();
  const rooms = [];
  const ang = (from, to) => Math.atan2(nodes[to].y - nodes[from].y, nodes[to].x - nodes[from].x);
  for (let k = 0; k < edges.length; k++) {
    for (const dir of [0, 1]) {
      const key = k + ':' + dir;
      if (used.has(key)) continue;
      const loop = []; const walls = [];
      let e = k, d = dir, ok = false;
      for (let guard = 0; guard < 400; guard++) {
        const kk = e + ':' + d;
        if (used.has(kk)) { ok = kk === key && loop.length > 2; break; }
        used.add(kk);
        const from = d === 0 ? edges[e].a : edges[e].b, to = d === 0 ? edges[e].b : edges[e].a;
        loop.push(from); walls.push(edges[e].w);
        const back = ang(to, from);
        let best = null, bestA = -Infinity;
        for (const n of adj[to]) {
          if (n === e && adj[to].length > 1) continue;
          const nd = edges[n].a === to ? 0 : 1;
          const nt = nd === 0 ? edges[n].b : edges[n].a;
          let a = ang(to, nt) - back; while (a <= 0.0001) a += Math.PI * 2;
          if (a > bestA) { bestA = a; best = [n, nd]; }
        }
        if (!best) break;
        [e, d] = best;
      }
      if (!ok) continue;
      const pts = loop.map((n) => nodes[n]);
      let area = 0;
      for (let i = 0; i < pts.length; i++) { const a = pts[i], b = pts[(i + 1) % pts.length]; area += a.x * b.y - b.x * a.y; }
      area /= 2;
      if (area <= 1) continue; // face extérieure (sens inverse) ou plate
      // surface et périmètre au nu intérieur des murs (contour rentré de la demi-épaisseur de chaque mur, comme sur Mac)
      const inn = insetPoly(pts, walls.map((w) => w.thickness / 2));
      let ia = 0, perim = 0;
      for (let i = 0; i < inn.length; i++) { const a = inn[i], b = inn[(i + 1) % inn.length]; ia += a.x * b.y - b.x * a.y; perim += dist(a, b); }
      rooms.push({ pts, inner: inn, area: Math.abs(ia / 2), axisArea: area, perimeter: perim, walls });
    }
  }
  return rooms;
}

export function centroid(pts) {
  let a = 0, cx = 0, cy = 0;
  for (let i = 0; i < pts.length; i++) {
    const p = pts[i], q = pts[(i + 1) % pts.length]; const c = p.x * q.y - q.x * p.y;
    a += c; cx += (p.x + q.x) * c; cy += (p.y + q.y) * c;
  }
  if (Math.abs(a) < 1e-6) return pts[0];
  return P(cx / (3 * a), cy / (3 * a));
}

export function fmtCm(cm) {
  const v = Math.round(cm * 10) / 10;
  return (Number.isInteger(v) ? String(v) : v.toFixed(1).replace('.', ',')) + ' cm';
}
export function fmtArea(cm2) { return (cm2 / 10000).toFixed(2).replace('.', ',') + ' m²'; }
