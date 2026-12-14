// Norms — la norme NF C 15-100 pour un plan juste (même logique que Sources/Norms.swift de l'app Mac) :
// prises et points lumineux par pièce, interrupteur à chaque porte, hauteurs, volumes de la salle de bain.
import { P, add, mul, dist, wallLength, wallNormal, wallPoint, findRooms, centroid, makeItem, furnCorners } from './model.js';
import { lampType } from './lights.js';

export const USAGES = {
  sejour: { label: 'Séjour / salon', short: 'Séjour' },
  chambre: { label: 'Chambre', short: 'Chambre' },
  cuisine: { label: 'Cuisine', short: 'Cuisine' },
  sdb: { label: 'Salle de bain', short: 'Salle de bain' },
  wc: { label: 'WC', short: 'WC' },
  entree: { label: 'Entrée / couloir', short: 'Entrée' },
  bureau: { label: 'Bureau', short: 'Bureau' },
  autre: { label: 'Autre pièce', short: 'Pièce' },
};

export const isSpot = (i) => i.kind === 'lamp' && i.style === 'spot';
/** Point de centre (suspension, ampoule, plafonnier, réglette) : ce que la norme demande au plafond (v1.57). */
export const isCenter = (i) => i.kind === 'lamp' && !!lampType(i).center;

export function pointIn(p, poly) {
  let inside = false;
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    const a = poly[i], b = poly[j];
    if ((a.y > p.y) !== (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) inside = !inside;
  }
  return inside;
}

const m2 = (r) => r.area / 10000;
export const roomCenter = (r) => centroid(r.pts);

/** Type de la pièce : posé par l'utilisateur, sinon deviné (meubles, puis nom du plan). */
export function usageOf(r, plan, count) {
  const tag = [...(plan.rooms || [])].reverse().find((t) => pointIn(t.pos, r.pts));
  if (tag && USAGES[tag.usage]) return { u: tag.usage, guessed: false };
  const shapes = new Set(plan.furniture.filter((f) => pointIn(f.pos, r.pts)).map((f) => f.shape));
  const g = (u) => ({ u, guessed: true });
  if (shapes.has('bathtub') || shapes.has('shower') || (shapes.has('sink') && !shapes.has('fridge'))) return g('sdb');
  if (shapes.has('toilet')) return g('wc');
  if (shapes.has('fridge')) return g('cuisine');
  if (shapes.has('bed')) return g('chambre');
  if (shapes.has('sofa')) return g('sejour');
  if (shapes.has('desk')) return g('bureau');
  if (count === 1) {
    const n = plan.name.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
    const words = [['chambre', 'chambre'], ['salle de bain', 'sdb'], ['sdb', 'sdb'], ['cuisine', 'cuisine'], ['sejour', 'sejour'], ['salon', 'sejour'],
      ['wc', 'wc'], ['toilette', 'wc'], ['entree', 'entree'], ['couloir', 'entree'], ['bureau', 'bureau']];
    const w = words.find(([k]) => n.includes(k));
    if (w) return g(w[1]);
  }
  if (m2(r) <= 4) return g('entree');
  return g('autre');
}

export function outletsNeeded(u, area) {
  switch (u) {
    case 'sejour': return area <= 28 ? Math.max(5, Math.ceil(area / 4)) : 7;
    case 'chambre': return 3;
    case 'cuisine': return area > 4 ? 6 : 3;
    case 'sdb': return 1;
    case 'wc': return 0;
    default: return area > 4 ? 1 : 0;
  }
}

export function itemPoint(i, plan) {
  const w = plan.walls.find((x) => x.id === i.wallID);
  if (!w) return i.pos;
  const side = i.kind === 'door' || i.kind === 'window' ? 1 : i.side;
  return add(wallPoint(w, i.t), mul(wallNormal(w), side * (w.thickness / 2 + 5)));
}

const roomWalls = (r, plan) => plan.walls.filter((w) => r.pts.some((p) => dist(p, w.a) < 3) && r.pts.some((p) => dist(p, w.b) < 3));

function distToFurn(p, f) {
  const c = furnCorners(f);
  if (pointIn(p, c)) return 0;
  let best = Infinity;
  for (let k = 0; k < c.length; k++) {
    const a = c[k], b = c[(k + 1) % c.length];
    const ab = P(b.x - a.x, b.y - a.y), l2 = Math.max(ab.x * ab.x + ab.y * ab.y, 1e-4);
    const t = Math.min(Math.max(((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / l2, 0), 1);
    best = Math.min(best, dist(add(a, mul(ab, t)), p));
  }
  return best;
}

const fr = (v) => v.toFixed(1).replace('.', ',');

/** Liste des points à revoir : { level: 0 conseil, 1 à corriger, 2 interdit ; text ; at }. */
export function checkNorms(plan) {
  const out = [];
  const rooms = findRooms(plan);
  const wet = plan.furniture.filter((f) => f.shape === 'bathtub' || f.shape === 'shower');
  for (const r of rooms) {
    const { u, guessed } = usageOf(r, plan, rooms.length);
    const area = m2(r), c = roomCenter(r);
    const name = USAGES[u].short + (rooms.length > 1 ? ` (${fr(area)} m²)` : '');
    const inside = plan.items.filter((i) => i.kind !== 'door' && i.kind !== 'window' && pointIn(itemPoint(i, plan), r.pts));
    const outlets = inside.filter((i) => i.kind === 'outlet').length;
    const lamps = inside.filter((i) => i.kind === 'lamp');
    const need = outletsNeeded(u, area);
    if (guessed && u === 'autre') out.push({ level: 0, text: `Pièce de ${fr(area)} m² : indique son type pour vérifier les bons minimums.`, at: c });
    if (outlets < need) out.push({ level: 1, text: `${name} : ${outlets} prise${outlets > 1 ? 's' : ''}, il en faut au moins ${need}${u === 'cuisine' && need === 6 ? ' (dont 4 au-dessus du plan de travail)' : ''}.`, at: c });
    if (!lamps.length) out.push({ level: 1, text: `${name} : aucun point lumineux. Il en faut au moins un au plafond (ou une applique).`, at: c });
    else if (['sejour', 'chambre', 'cuisine'].includes(u) && !lamps.some(isCenter)) out.push({ level: 1, text: `${name} : pas de point de centre (suspension, plafonnier…). La norme demande un point au plafond avec une prise DCL.`, at: c });
    const switches = inside.filter((i) => i.kind === 'lightSwitch').map((i) => itemPoint(i, plan));
    for (const w of roomWalls(r, plan)) {
      for (const d of plan.items.filter((i) => i.kind === 'door' && i.wallID === w.id)) {
        const dp = wallPoint(w, d.t);
        if (lamps.length && !switches.some((s) => dist(s, dp) <= d.width / 2 + 100)) {
          out.push({ level: 1, text: `${name} : pas d'interrupteur près de la porte (à poser à côté, côté poignée, entre 90 et 130 cm du sol).`, at: dp });
        }
      }
    }
    if (u === 'sdb') {
      for (const i of inside.filter((x) => x.kind === 'outlet' || x.kind === 'lightSwitch')) {
        const p = itemPoint(i, plan), f = wet.find((x) => distToFurn(p, x) < 60);
        if (f) out.push({ level: 2, text: `Salle de bain : ${i.kind === 'outlet' ? 'prise' : 'interrupteur'} à moins de 60 cm de la ${f.shape === 'bathtub' ? 'baignoire' : 'douche'} (volumes 0, 1 ou 2). C'est interdit : éloigne-la.`, at: p });
      }
      for (const i of lamps.filter((x) => x.elevation < 225)) {
        const f = wet.find((x) => distToFurn(i.pos, x) < 60);
        if (f) out.push({ level: 0, text: `Salle de bain : la lampe au-dessus de la ${f.shape === 'bathtub' ? 'baignoire' : 'douche'} doit être protégée contre l'eau (IP).`, at: i.pos });
      }
    }
  }
  for (const i of plan.items) {
    const p = itemPoint(i, plan);
    const kitchen = rooms.some((r) => pointIn(p, r.pts) && usageOf(r, plan, rooms.length).u === 'cuisine');
    if (i.kind === 'outlet' && i.elevation < 5) out.push({ level: 2, text: `Prise à ${Math.round(i.elevation)} cm du sol : il faut au moins 5 cm.`, at: p });
    else if (i.kind === 'outlet' && i.elevation > 130 && !kitchen) out.push({ level: 1, text: `Prise à ${Math.round(i.elevation)} cm du sol : au-dessus de 130 cm, elle n'est pas accessible à tous.`, at: p });
    if (i.kind === 'lightSwitch' && (i.elevation < 90 || i.elevation > 130)) out.push({ level: 1, text: `Interrupteur à ${Math.round(i.elevation)} cm du sol : il doit être entre 90 et 130 cm.`, at: p });
  }
  const lampCount = plan.items.filter((i) => i.kind === 'lamp').length;
  if (lampCount > 8) out.push({ level: 0, text: `${lampCount} points lumineux : 8 au plus par circuit, il faut donc au moins ${Math.ceil(lampCount / 8)} circuits d'éclairage.`, at: null });
  if (!rooms.length && plan.walls.length) out.push({ level: 0, text: 'Aucune pièce fermée : ferme les murs pour que Volum puisse compter les prises et les lampes de chaque pièce.', at: null });
  return out;
}

/** Ajoute ce qui manque : point de centre, interrupteur à chaque porte, prises réparties. Rend le nombre d'ajouts. */
export function completeNorms(plan) {
  const rooms = findRooms(plan);
  const wet = plan.furniture.filter((f) => f.shape === 'bathtub' || f.shape === 'shower');
  let added = 0;
  for (const r of rooms) {
    const { u } = usageOf(r, plan, rooms.length);
    const rw = roomWalls(r, plan);
    const side = (w) => (pointIn(add(wallPoint(w, wallLength(w) / 2), mul(wallNormal(w), w.thickness / 2 + 5)), r.pts) ? 1 : -1);
    const ceiling = rw.length ? Math.max(...rw.map((w) => w.height)) : 250;
    const lamps = plan.items.filter((i) => i.kind === 'lamp' && pointIn(i.pos, r.pts));
    if (!lamps.length || (['sejour', 'chambre', 'cuisine'].includes(u) && !lamps.some(isCenter))) {
      const l = makeItem('lamp'); l.pos = roomCenter(r); l.elevation = Math.max(ceiling - 20, 10);
      plan.items.push(l); added++;
    }
    for (const w of rw) {
      for (const d of plan.items.filter((i) => i.kind === 'door' && i.wallID === w.id)) {
        const dp = wallPoint(w, d.t);
        if (plan.items.some((i) => i.kind === 'lightSwitch' && pointIn(itemPoint(i, plan), r.pts) && dist(itemPoint(i, plan), dp) <= d.width / 2 + 100)) continue;
        const s = makeItem('lightSwitch'); s.wallID = w.id; s.side = side(w); s.elevation = 110;
        const after = d.t + d.width / 2 + 15, before = d.t - d.width / 2 - 15;
        s.t = after < wallLength(w) - 8 ? after : Math.max(before, 8);
        plan.items.push(s); added++;
      }
    }
    const need = outletsNeeded(u, m2(r));
    const have = plan.items.filter((i) => i.kind === 'outlet' && pointIn(itemPoint(i, plan), r.pts)).map((i) => itemPoint(i, plan));
    if (have.length >= need) continue;
    const spots = [];
    for (const w of rw.filter((x) => wallLength(x) > 70)) {
      const blocked = plan.items.filter((i) => i.wallID === w.id && (i.kind === 'door' || i.kind === 'window')).map((i) => [i.t - i.width / 2 - 20, i.t + i.width / 2 + 20]);
      for (let t = 35; t <= wallLength(w) - 35; t += 20) {
        if (blocked.some(([a, b]) => t > a && t < b)) continue;
        const probe = makeItem('outlet'); probe.wallID = w.id; probe.t = t; probe.side = side(w);
        const p = itemPoint(probe, plan);
        if (pointIn(p, r.pts) && (u !== 'sdb' || !wet.some((f) => distToFurn(p, f) < 60))) spots.push({ w, t, p });
      }
    }
    while (have.length < need && spots.length) {
      let bestK = 0, bestD = -1;
      spots.forEach((s, k) => { const d = have.length ? Math.min(...have.map((h) => dist(h, s.p))) : 1e9; if (d > bestD) { bestD = d; bestK = k; } });
      const s = spots.splice(bestK, 1)[0];
      const o = makeItem('outlet'); o.wallID = s.w.id; o.t = s.t; o.side = side(s.w);
      if (u === 'sdb' || (u === 'cuisine' && have.length >= 2)) o.elevation = 110;
      plan.items.push(o); have.push(s.p); added++;
    }
  }
  return added;
}

export function setUsage(plan, u, p) {
  plan.rooms = plan.rooms || [];
  const r = findRooms(plan).find((x) => pointIn(p, x.pts));
  if (r) { plan.rooms = plan.rooms.filter((t) => !pointIn(t.pos, r.pts)); plan.rooms.push({ pos: roomCenter(r), usage: u }); }
  else plan.rooms.push({ pos: { ...p }, usage: u });
}

export function makeSpot(pos, ceiling) {
  const s = makeItem('lamp');
  Object.assign(s, { style: 'spot', width: 8, height: 2, pos: { ...pos }, elevation: ceiling });
  return s;
}

/** Une grille de spots dans la pièce (~1,5 m entre deux). */
export function spotGrid(plan, r) {
  const xs = r.pts.map((p) => p.x), ys = r.pts.map((p) => p.y);
  const x0 = Math.min(...xs), x1 = Math.max(...xs), y0 = Math.min(...ys), y1 = Math.max(...ys);
  const w = x1 - x0, h = y1 - y0;
  const nx = Math.max(1, Math.round((w - 80) / 150) + 1), ny = Math.max(1, Math.round((h - 80) / 150) + 1);
  const rw = roomWalls(r, plan); const ceiling = rw.length ? Math.max(...rw.map((x) => x.height)) : 250;
  let n = 0;
  for (let i = 0; i < nx; i++) for (let j = 0; j < ny; j++) {
    const q = P(x0 + w * (i + 0.5) / nx, y0 + h * (j + 0.5) / ny);
    if (!pointIn(q, r.pts)) continue;
    plan.items.push(makeSpot(q, ceiling)); n++;
  }
  return n;
}
