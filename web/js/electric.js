// electric.js — le plan électrique (v1.17), comme l'app Mac (Electric.swift) :
// circuits du tableau, et quel interrupteur commande quelles lampes.
// NF C 15-100 : éclairage 10 A → 8 points au plus ; prises 16 A → 8, 20 A → 12 ; spécialisé → 1 appareil.
import { uid, findRooms, wallPoint, wallNormal, add, mul, dist } from './model.js';
import { pointIn, itemPoint } from './norms.js';

export const COLORS = ['#E0A100', '#2F7DE1', '#D9480F', '#2E9D5B', '#9C36B5', '#0C8599', '#C2255C', '#5C7CFA', '#74B816', '#862E9C'];
export const kindLabel = (k) => (k === 'eclairage' ? 'Éclairage' : k === 'prises' ? 'Prises' : 'Spécialisé');
export const maxPoints = (c) => (c.kind === 'eclairage' ? 8 : c.kind === 'prises' ? (c.amps >= 20 ? 12 : 8) : 1);
export const defaultAmps = (k) => (k === 'eclairage' ? 10 : k === 'prises' ? 20 : 32);
export const pointsOf = (c, p) => p.items.filter((i) => i.circuit === c.id && i.kind !== 'lightSwitch');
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
  p.circuits = [];
  for (const i of p.items) delete i.circuit;
  const rooms = findRooms(p);
  const order = (a, b) => {
    const pa = itemPoint(a, p), pb = itemPoint(b, p);
    const ra = roomIndex(pa, rooms), rb = roomIndex(pb, rooms);
    const xa = ra < 0 ? 1e9 : ra, xb = rb < 0 ? 1e9 : rb;
    return xa !== xb ? xa - xb : (pa.x + pa.y) - (pb.x + pb.y);
  };
  for (const [kind, ik] of [['eclairage', 'lamp'], ['prises', 'outlet']]) {
    let cur = null, n = 0;
    for (const it of p.items.filter((i) => i.kind === ik).sort(order)) {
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
  return p.circuits.length;
}

/** Ce qui ne va pas dans le plan électrique. */
export function check(p) {
  const out = [];
  const elec = p.items.filter(isElectric);
  if (!elec.length) return out;
  const circuits = p.circuits || [];
  if (!circuits.length) return ['Aucun circuit : « Proposer les circuits » les crée pour toi.'];
  for (const c of circuits) { const n = pointsOf(c, p).length, mx = maxPoints(c); if (n > mx) out.push(`${c.name} : ${n} points, ${mx} au plus en ${c.amps} A.`); }
  const loose = elec.filter((i) => i.kind !== 'lightSwitch' && !circuits.some((c) => c.id === i.circuit)).length;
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
