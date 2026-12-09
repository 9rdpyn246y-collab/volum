// Dessin précis (v1.27) : saisie de longueur / angle / coordonnées, accrochages fins
// (extrémité, milieu, intersection, perpendiculaire, sur le mur), lignes de construction, décalage, arcs.
// Même logique que Sources/Precise.swift.
import { P, add, sub, mul, dist } from './model.js';

export const KINDS = {
  end: 'Extrémité', mid: 'Milieu', inter: 'Intersection', perp: 'Perpendiculaire', on: 'Sur le mur', guide: 'Sur la ligne',
};
const RANK = { end: 0, inter: 1, mid: 2, perp: 3, on: 4, guide: 5 };

const num = (s) => { const v = parseFloat(String(s).trim().replace(',', '.')); return Number.isFinite(v) ? v : NaN; };

/**
 * Lit ce qui est tapé pendant le tracé, depuis le dernier point :
 *  « 350 » = 350 cm vers la souris ; « 350<30 » = 350 cm à 30° (0° = à droite, sens inverse des aiguilles d'une montre) ;
 *  « 120;-40 » = 120 cm à droite et 40 cm vers le bas (le haut est positif, comme en DAO).
 */
export function parseEntry(text, last, toward) {
  const t = String(text || '').replace(/\s+/g, '').replace(/^@/, '');
  if (!t || !last) return null;
  if (t.includes(';')) {
    const [a, b] = t.split(';'); const dx = num(a), dy = num(b);
    if (Number.isNaN(dx) || Number.isNaN(dy) || (dx === 0 && dy === 0)) return null;
    return P(last.x + dx, last.y - dy);
  }
  if (t.includes('<')) {
    const [a, b] = t.split('<'); const L = num(a), A = num(b);
    if (!(L > 0) || Number.isNaN(A)) return null;
    const r = A * Math.PI / 180;
    return P(last.x + Math.cos(r) * L, last.y - Math.sin(r) * L);
  }
  const L = num(t); if (!(L > 0)) return null;
  let d = toward ? sub(toward, last) : P(1, 0); let l = Math.hypot(d.x, d.y);
  if (l < 1e-6) { d = P(1, 0); l = 1; }
  return add(last, mul(d, L / l));
}
/** Texte d'aide qui suit la saisie. */
export function entryLabel(text) {
  if (!text) return 'tape une longueur (350), 350<30 (angle) ou 120;-40';
  if (text.includes(';')) return `Décalage : ${text.replace(';', ' ; ')} cm  ↵`;
  if (text.includes('<')) { const [l, a] = text.split('<'); return `Longueur ${l} cm, angle ${a || '…'}°  ↵`; }
  return `Longueur : ${text} cm  ↵`;
}
export const ENTRY_CHARS = /^[0-9,.<;\-@]$/;

/** Ligne de construction : [x1, y1, x2, y2] (droite infinie passant par les deux points). */
export const guidesOf = (plan) => (Array.isArray(plan?.guides) ? plan.guides.filter((g) => g.length === 4 && (g[0] !== g[2] || g[1] !== g[3])) : []);

function lineInter(a, b, c, d) {
  const r = sub(b, a), s = sub(d, c), den = r.x * s.y - r.y * s.x;
  if (Math.abs(den) < 1e-9) return null;
  const q = sub(c, a), t = (q.x * s.y - q.y * s.x) / den, u = (q.x * r.y - q.y * r.x) / den;
  return { p: add(a, mul(r, t)), t, u };
}
function footOn(a, b, p, clamp) {
  const d = sub(b, a), L2 = d.x * d.x + d.y * d.y; if (L2 < 1e-9) return { p: a, t: 0 };
  let t = ((p.x - a.x) * d.x + (p.y - a.y) * d.y) / L2; if (clamp) t = Math.min(Math.max(t, 0), 1);
  return { p: add(a, mul(d, t)), t };
}

/**
 * Accrochage fin : le meilleur point près de p (rayon r en cm), ou null.
 * Ordre : extrémité, intersection, milieu, perpendiculaire (depuis `from`), sur le mur, sur une ligne de construction.
 */
export function snapPoint(plan, p, r, { from = null, exclude = null } = {}) {
  const walls = (plan?.walls || []).filter((w) => w !== exclude);
  const guides = guidesOf(plan).map((g) => [P(g[0], g[1]), P(g[2], g[3])]);
  const cands = [];
  const push = (q, kind) => { const d = dist(q, p); if (d < r) cands.push({ p: P(q.x, q.y), kind, d }); };
  for (const w of walls) { push(w.a, 'end'); push(w.b, 'end'); push(mul(add(w.a, w.b), 0.5), 'mid'); }
  // intersections : axes des murs entre eux, avec les lignes de construction, et des lignes entre elles
  const segs = walls.map((w) => ({ a: w.a, b: w.b, seg: true })).filter((s) => dist(s.a, s.b) > 1).concat(guides.map(([a, b]) => ({ a, b, seg: false })));
  const near = segs.filter((s) => dist(footOn(s.a, s.b, p, s.seg).p, p) < r);
  for (let i = 0; i < near.length; i++) for (let j = i + 1; j < near.length; j++) {
    const x = lineInter(near[i].a, near[i].b, near[j].a, near[j].b); if (!x) continue;
    const ok = (s, t) => !s.seg || (t > -0.02 && t < 1.02);
    if (ok(near[i], x.t) && ok(near[j], x.u)) push(x.p, 'inter');
  }
  if (from) for (const w of walls) {
    const f = footOn(w.a, w.b, from, false);
    if (f.t > 0.001 && f.t < 0.999 && dist(f.p, from) > 1) push(f.p, 'perp');
  }
  for (const w of walls) { const f = footOn(w.a, w.b, p, true); if (f.t > 0 && f.t < 1) push(f.p, 'on'); }
  for (const [a, b] of guides) push(footOn(a, b, p, false).p, 'guide');
  if (!cands.length) return null;
  // les accrochages forts gagnent s'ils sont assez près (60 % du rayon)
  cands.sort((x, y) => {
    const sx = x.d < r * 0.6 ? RANK[x.kind] : 10 + RANK[x.kind], sy = y.d < r * 0.6 ? RANK[y.kind] : 10 + RANK[y.kind];
    return sx - sy || x.d - y.d;
  });
  const best = cands[0];
  return { p: P(Math.round(best.p.x * 10) / 10, Math.round(best.p.y * 10) / 10), kind: best.kind };
}

/** Copie parallèle d'un mur, décalée de d cm (côté de la normale si d > 0). */
export function offsetSegment(a, b, d) {
  const L = dist(a, b) || 1, n = P(-(b.y - a.y) / L, (b.x - a.x) / L);
  return [add(a, mul(n, d)), add(b, mul(n, d))];
}

/** Points d'un arc de a à b passant par m (cercle par 3 points). Segments d'environ `seg` cm (6 à 48). */
export function arcPoints(a, m, b, seg = 40) {
  const x = lineInter(mul(add(a, m), 0.5), add(mul(add(a, m), 0.5), P(-(m.y - a.y), m.x - a.x)),
    mul(add(m, b), 0.5), add(mul(add(m, b), 0.5), P(-(b.y - m.y), b.x - m.x)));
  if (!x) return [a, b];
  const c = x.p, R = dist(c, a); if (R > 1e5) return [a, b];
  const ang = (q) => Math.atan2(q.y - c.y, q.x - c.x);
  const a0 = ang(a), am = ang(m), a1 = ang(b);
  const norm = (v) => { let t = v % (2 * Math.PI); if (t < 0) t += 2 * Math.PI; return t; };
  let sweep = norm(a1 - a0); // sens direct
  if (norm(am - a0) > sweep) sweep -= 2 * Math.PI; // m n'est pas sur ce côté : sens inverse
  const n = Math.min(48, Math.max(6, Math.ceil(Math.abs(sweep) * R / seg)));
  const pts = [];
  for (let k = 0; k <= n; k++) { const t = a0 + sweep * k / n; pts.push(k === 0 ? a : k === n ? b : P(c.x + R * Math.cos(t), c.y + R * Math.sin(t))); }
  return pts;
}

/** Vérification rapide (même test que le Mac). */
export function selfTest() {
  const o = P(0, 0), errs = [];
  const near = (q, x, y) => Math.abs(q.x - x) < 0.01 && Math.abs(q.y - y) < 0.01;
  if (!near(parseEntry('350<90', o), 0, -350)) errs.push('angle');
  if (!near(parseEntry('120;-40', o), 120, 40)) errs.push('coordonnées');
  if (!near(parseEntry('2,5', o, P(0, 10)), 0, 2.5)) errs.push('longueur');
  const plan = { walls: [{ a: P(0, 0), b: P(400, 0) }, { a: P(200, -100), b: P(200, 300) }], guides: [[0, 100, 10, 100]] };
  const s1 = snapPoint(plan, P(203, 2), 10); if (!s1 || s1.kind !== 'mid' && s1.kind !== 'inter') errs.push('milieu/intersection');
  const s2 = snapPoint(plan, P(198, 101), 10); if (!s2 || s2.kind !== 'inter') errs.push('intersection ligne');
  const s3 = snapPoint(plan, P(50, 3), 10, { from: P(50, 200) }); if (!s3 || !near(s3.p, 50, 0)) errs.push('perpendiculaire');
  const [oa] = offsetSegment(P(0, 0), P(100, 0), 20); if (!near(oa, 0, 20)) errs.push('décalage');
  const arc = arcPoints(P(0, 0), P(100, -100), P(200, 0));
  if (arc.length < 7 || !arc.every((q) => Math.abs(dist(q, P(100, 0)) - 100) < 0.01)) errs.push('arc');
  return errs;
}
