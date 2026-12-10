// electric.js — le plan électrique (v1.17), comme l'app Mac (Electric.swift) :
// circuits du tableau, et quel interrupteur commande quelles lampes.
// NF C 15-100 : éclairage 10 A → 8 points au plus ; prises 16 A → 8, 20 A → 12 ; spécialisé → 1 appareil.
import { uid, findRooms, wallPoint, wallNormal, add, mul, dist } from './model.js';
import { pointIn, itemPoint, usageOf, USAGES } from './norms.js';
import { symbolOf } from './symbols.js';
import { ensurePanel } from './schema.js';

export const COLORS = ['#E0A100', '#2F7DE1', '#D9480F', '#2E9D5B', '#9C36B5', '#0C8599', '#C2255C', '#5C7CFA', '#74B816', '#862E9C'];
export const kindLabel = (k) => (k === 'eclairage' ? 'Éclairage' : k === 'prises' ? 'Prises' : 'Spécialisé');
export const maxPoints = (c) => (c.kind === 'eclairage' ? 8 : c.kind === 'prises' ? (c.amps >= 20 ? 12 : 8) : 1);
export const defaultAmps = (k) => (k === 'eclairage' ? 10 : k === 'prises' ? 20 : 32);
export const pointsOf = (c, p) => p.items.filter((i) => i.circuit === c.id && i.kind !== 'lightSwitch');
/** Nombre de points du circuit : posés sur le plan + ajoutés dans le schéma électrique. */
export const countOf = (c, p) => pointsOf(c, p).length + (c.extras || []).reduce((n, e) => n + (e.count || 1), 0);
export const isElectric = (i) => i.kind === 'outlet' || i.kind === 'lamp' || i.kind === 'lightSwitch';

export function newCircuit(kind, p) {
  const n = (p.circuits || []).filter((c) => c.kind === kind).length + 1;
  const used = new Set((p.circuits || []).map((c) => c.color));
  const color = COLORS.find((c) => !used.has(c)) || COLORS[(p.circuits || []).length % COLORS.length];
  return { id: uid(), name: `${kindLabel(kind)} ${n}`, kind, amps: defaultAmps(kind), color };
}

const roomIndex = (pt, rooms) => rooms.findIndex((r) => pointIn(pt, r.inner || r.pts) || pointIn(pt, r.pts));
function switchRoom(i, p, rooms) {
  const w = p.walls.find((x) => x.id === i.wallID);
  if (w) for (const s of [i.side || 1, -(i.side || 1)]) {
    const k = roomIndex(add(wallPoint(w, i.t), mul(wallNormal(w), s * (w.thickness / 2 + 10))), rooms);
    if (k >= 0) return k;
  }
  return roomIndex(itemPoint(i, p), rooms);
}

/** Propose tout le plan électrique. Rend le nombre de circuits. */
export function propose(p) {
  // les circuits faits dans le schéma (sans rien posé sur le plan) sont gardés
  p.circuits = (p.circuits || []).filter((c) => (c.extras || []).length && !p.items.some((i) => i.circuit === c.id));
  for (const i of p.items) delete i.circuit;
  const rooms = findRooms(p);
  const order = (a, b) => {
    const pa = itemPoint(a, p), pb = itemPoint(b, p);
    const ra = roomIndex(pa, rooms), rb = roomIndex(pb, rooms);
    const xa = ra < 0 ? 1e9 : ra, xb = rb < 0 ? 1e9 : rb;
    return xa !== xb ? xa - xb : (pa.x + pa.y) - (pb.x + pb.y);
  };
  // un appareil (lave-linge, four, plaque…) = un circuit spécialisé à lui ; RJ45 / TV = courant faible, hors tableau
  for (const it of p.items.filter((i) => isElectric(i) && symbolOf(i)?.group === 'Circuits spécialisés').sort(order)) {
    const s = symbolOf(it), c = newCircuit('specialise', p);
    c.name = s.name; c.amps = s.amps || 20; p.circuits.push(c); it.circuit = c.id;
  }
  const plain = (i) => !i.circuit && !symbolOf(i)?.weak;
  for (const [kind, ik] of [['eclairage', 'lamp'], ['prises', 'outlet']]) {
    let cur = null, n = 0;
    for (const it of p.items.filter((i) => i.kind === ik && plain(i)).sort(order)) {
      if (!cur || n >= maxPoints(cur)) { cur = newCircuit(kind, p); p.circuits.push(cur); n = 0; }
      it.circuit = cur.id; n++;
    }
  }
  const lamps = p.items.filter((i) => i.kind === 'lamp');
  for (const s of p.items.filter((i) => i.kind === 'lightSwitch')) {
    const r = switchRoom(s, p, rooms);
    let mine = lamps.filter((l) => roomIndex(itemPoint(l, p), rooms) === r);
    if (!mine.length && lamps.length) {
      const sp = itemPoint(s, p);
      mine = [lamps.reduce((a, b) => (dist(itemPoint(a, p), sp) <= dist(itemPoint(b, p), sp) ? a : b))];
    }
    s.controls = mine.map((l) => l.id);
    if (mine[0]?.circuit) s.circuit = mine[0].circuit;
  }
  // folio de chaque circuit (schéma électrique, v1.31) : la pièce où il a le plus de points
  const names = rooms.map((r) => USAGES[usageOf(r, p, rooms.length).u]?.short || 'Pièce');
  const seen = {}; const roomName = names.map((n) => { seen[n] = (seen[n] || 0) + 1; return n; }).map((n, k) => (names.filter((x) => x === n).length > 1 ? `${n} ${names.slice(0, k + 1).filter((x) => x === n).length}` : n));
  for (const c of p.circuits) {
    const votes = {};
    for (const i of p.items) if (i.circuit === c.id) { const k = roomIndex(itemPoint(i, p), rooms); if (k >= 0) votes[k] = (votes[k] || 0) + 1; }
    const best = Object.entries(votes).sort((a, b) => b[1] - a[1])[0];
    if (best) c.folio = roomName[+best[0]]; else if (!c.folio) delete c.folio;
  }
  for (const c of p.circuits) delete c.rcd;
  ensurePanel(p);
  return p.circuits.length;
}

/** Ce qui ne va pas dans le plan électrique. */
export function check(p) {
  const out = [];
  const elec = p.items.filter(isElectric);
  if (!elec.length) return out;
  const circuits = p.circuits || [];
  if (!circuits.length) return ['Aucun circuit : « Proposer les circuits » les crée pour toi.'];
  for (const c of circuits) { const n = countOf(c, p), mx = maxPoints(c); if (n > mx) out.push(`${c.name} : ${n} points, ${mx} au plus en ${c.amps} A.`); }
  const loose = elec.filter((i) => i.kind !== 'lightSwitch' && !symbolOf(i)?.weak && !circuits.some((c) => c.id === i.circuit)).length;
  if (loose) out.push(`${loose} élément${loose > 1 ? 's' : ''} sans circuit.`);
  const lampIds = new Set(p.items.filter((i) => i.kind === 'lamp').map((i) => i.id));
  const controlled = new Set(p.items.filter((i) => i.kind === 'lightSwitch').flatMap((i) => i.controls || []));
  const free = [...lampIds].filter((id) => !controlled.has(id)).length;
  if (free) out.push(`${free} lampe${free > 1 ? 's' : ''} sans interrupteur.`);
  const dead = p.items.filter((i) => i.kind === 'lightSwitch' && !(i.controls || []).some((id) => lampIds.has(id))).length;
  if (dead) out.push(`${dead} interrupteur${dead > 1 ? 's' : ''} ne commande${dead > 1 ? 'nt' : ''} aucune lampe.`);
  return out;
}

export function removeCircuit(p, id) {
  p.circuits = (p.circuits || []).filter((c) => c.id !== id);
  for (const i of p.items) if (i.circuit === id) delete i.circuit;
}

// ---------- filtre du plan (v1.33) : un circuit, une pièce ou un type d'élément ----------
// f : 'c:<id du circuit>' | 'r:<x>,<y>' (un point dans la pièce) | 't:outlet' | 't:lamp' | 't:lightSwitch' | 't:special'
export function elecMatch(i, plan, f, rooms = findRooms(plan)) {
  if (!f || !isElectric(i)) return true;
  const [k, v] = [f.slice(0, 1), f.slice(2)];
  if (k === 'c') return i.circuit === v;
  if (k === 't') return v === 'special' ? symbolOf(i)?.group === 'Circuits spécialisés' : v === 'outlet' ? i.kind === 'outlet' && symbolOf(i)?.group !== 'Circuits spécialisés' : i.kind === v;
  if (k === 'r') { const [x, y] = v.split(',').map(Number), r = rooms.find((q) => pointIn({ x, y }, q.pts)); return !!r && pointIn(itemPoint(i, plan), r.pts); }
  return true;
}
/** Les choix du filtre : [[valeur, nom]…] (circuits, pièces, types). */
export function filterChoices(plan) {
  const rooms = findRooms(plan), out = [['', 'Tout voir']];
  (plan.circuits || []).forEach((c, k) => out.push(['c:' + c.id, `Circuit Q${k + 1} · ${c.name}`]));
  const seen = {};
  rooms.forEach((r) => {
    const u = usageOf(r, plan, rooms.length).u, name = USAGES[u]?.short || 'Pièce'; seen[name] = (seen[name] || 0) + 1;
    const c = r.pts.reduce((a, p) => ({ x: a.x + p.x / r.pts.length, y: a.y + p.y / r.pts.length }), { x: 0, y: 0 });
    let at = c; if (!pointIn(at, r.pts)) at = { x: (r.pts[0].x + r.pts[2 % r.pts.length].x) / 2, y: (r.pts[0].y + r.pts[2 % r.pts.length].y) / 2 };
    out.push([`r:${Math.round(at.x)},${Math.round(at.y)}`, 'Pièce · ' + name + (seen[name] > 1 ? ' ' + seen[name] : '')]);
  });
  out.push(['t:outlet', 'Type · prises'], ['t:lamp', 'Type · lampes'], ['t:lightSwitch', 'Type · interrupteurs'], ['t:special', 'Type · appareils (circuits spécialisés)']);
  return out;
}
