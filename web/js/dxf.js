// Export DXF du plan (même dessin que l'app Mac, Sources/DxfExport.swift).
// DXF « R12 » en texte : s'ouvre dans AutoCAD, DraftSight, LibreCAD, SketchUp, ArchiCAD, Revit…
// Unité : le centimètre (comme dans Volum). L'axe y est retourné (dans un DXF, y monte).
import { dist, wallLength, wallDir, wallNormal, wallPoint, add, sub, mul, P, findRooms, centroid, furnCorners, ITEM_KINDS, fmtCm } from './model.js';
import { USAGES, usageOf } from './norms.js';

// calques : nom, couleur AutoCAD (1 rouge, 2 jaune, 3 vert, 4 cyan, 5 bleu, 6 magenta, 7 noir/blanc, 8 gris)
export const LAYERS = [
  ['MURS', 7], ['PORTES', 1], ['FENETRES', 4], ['MOBILIER', 8], ['ELECTRICITE', 6], ['COTES', 5], ['PIECES', 3], ['STRUCTURE', 2], ['PARCELLE', 3],
];

function fmt(n) { const v = Math.round(n * 1000) / 1000; return (Object.is(v, -0) ? 0 : v).toString(); }
function txt(s) { return String(s).replace(/[\r\n]+/g, ' '); }
// le fichier est écrit en Windows-1252 ($DWGCODEPAGE ANSI_1252) : les accents s'affichent partout
const CP1252 = { 0x20AC: 0x80, 0x2019: 0x92, 0x2018: 0x91, 0x201C: 0x93, 0x201D: 0x94, 0x2013: 0x96, 0x2014: 0x97, 0x0152: 0x8C, 0x0153: 0x9C, 0x2026: 0x85 };
export function toCP1252(str) {
  const out = new Uint8Array(str.length);
  for (let k = 0; k < str.length; k++) { const c = str.charCodeAt(k); out[k] = c < 0x80 || (c >= 0xA0 && c <= 0xFF) ? c : CP1252[c] || 0x3F; }
  return out;
}

class Writer {
  constructor() { this.out = []; }
  pair(code, v) { this.out.push(String(code), String(v)); }
  line(layer, a, b) {
    if (Math.hypot(a.x - b.x, a.y - b.y) < 0.01) return;
    this.pair(0, 'LINE'); this.pair(8, layer);
    this.pair(10, fmt(a.x)); this.pair(20, fmt(-a.y)); this.pair(30, 0);
    this.pair(11, fmt(b.x)); this.pair(21, fmt(-b.y)); this.pair(31, 0);
  }
  poly(layer, pts, closed = true) { for (let k = 0; k < pts.length - (closed ? 0 : 1); k++) this.line(layer, pts[k], pts[(k + 1) % pts.length]); }
  circle(layer, c, r) { this.pair(0, 'CIRCLE'); this.pair(8, layer); this.pair(10, fmt(c.x)); this.pair(20, fmt(-c.y)); this.pair(30, 0); this.pair(40, fmt(r)); }
  // angles en degrés, dans le repère du plan (y vers le bas) : on les retourne
  arc(layer, c, r, a0, a1) {
    this.pair(0, 'ARC'); this.pair(8, layer); this.pair(10, fmt(c.x)); this.pair(20, fmt(-c.y)); this.pair(30, 0); this.pair(40, fmt(r));
    this.pair(50, fmt(-a1)); this.pair(51, fmt(-a0));
  }
  text(layer, p, h, s, angle = 0) {
    this.pair(0, 'TEXT'); this.pair(8, layer);
    this.pair(10, fmt(p.x)); this.pair(20, fmt(-p.y)); this.pair(30, 0); this.pair(40, fmt(h)); this.pair(1, txt(s));
    if (angle) this.pair(50, fmt(angle));
    this.pair(72, 1); this.pair(73, 2); this.pair(11, fmt(p.x)); this.pair(21, fmt(-p.y)); this.pair(31, 0);
  }
}

const deg = (v) => Math.atan2(v.y, v.x) * 180 / Math.PI;

/** Rend le texte d'un fichier DXF pour ce plan. */
import { parcelPoints } from './terrain.js';
export function planToDXF(plan) {
  const w = new Writer();
  // en-tête : unité centimètre
  w.pair(0, 'SECTION'); w.pair(2, 'HEADER');
  w.pair(9, '$ACADVER'); w.pair(1, 'AC1009');
  w.pair(9, '$DWGCODEPAGE'); w.pair(3, 'ANSI_1252');
  w.pair(9, '$INSUNITS'); w.pair(70, 5);
  w.pair(0, 'ENDSEC');
  w.pair(0, 'SECTION'); w.pair(2, 'TABLES');
  w.pair(0, 'TABLE'); w.pair(2, 'LAYER'); w.pair(70, LAYERS.length);
  for (const [name, color] of LAYERS) { w.pair(0, 'LAYER'); w.pair(2, name); w.pair(70, 0); w.pair(62, color); w.pair(6, 'CONTINUOUS'); }
  w.pair(0, 'ENDTAB'); w.pair(0, 'ENDSEC');
  w.pair(0, 'SECTION'); w.pair(2, 'ENTITIES');

  // murs : les deux faces, coupées aux portes et fenêtres, et les bouts
  for (const wall of plan.walls) {
    const L = wallLength(wall); if (L < 0.5) continue;
    const n = mul(wallNormal(wall), wall.thickness / 2);
    const gaps = plan.items.filter((i) => i.wallID === wall.id && ITEM_KINDS[i.kind]?.opening)
      .map((i) => [Math.max(i.t - i.width / 2, 0), Math.min(i.t + i.width / 2, L)]).sort((a, b) => a[0] - b[0]);
    let t = 0;
    const segs = [];
    for (const [g0, g1] of gaps) { if (g0 > t) segs.push([t, g0]); t = Math.max(t, g1); }
    if (t < L) segs.push([t, L]);
    // un bout relié à un autre mur : on prolonge les faces jusqu'à l'angle (pas de trait de fin)
    const joined = (p) => plan.walls.find((o) => o !== wall && (dist(o.a, p) < 2 || dist(o.b, p) < 2));
    const ja = joined(wall.a), jb = joined(wall.b);
    // la face du côté intérieur de l'angle s'arrête sur l'autre mur, celle de l'extérieur va jusqu'au coin
    const away = (o, p) => { const q = dist(o.a, p) < 2 ? o.b : o.a; const l = Math.max(dist(q, p), 0.001); return P((q.x - p.x) / l, (q.y - p.y) / l); };
    const ext = (t, k) => {
      const end = t <= 0 ? (ja ? [ja, wall.a, -1] : null) : t >= L ? (jb ? [jb, wall.b, 1] : null) : null;
      if (!end) return t;
      const [o, p, sgn] = end, d = away(o, p), dot = (n.x * k * d.x + n.y * k * d.y) / Math.max(wall.thickness / 2, 0.001);
      return t + sgn * (dot > 0.2 ? -1 : dot < -0.2 ? 1 : 0) * o.thickness / 2;
    };
    for (const [s0, s1] of segs) for (const k of [1, -1]) w.line('MURS', add(wallPoint(wall, ext(s0, k)), mul(n, k)), add(wallPoint(wall, ext(s1, k)), mul(n, k)));
    const caps = [...(ja ? [] : [0]), ...(jb ? [] : [L]), ...gaps.flat().filter((g) => g > 0.01 && g < L - 0.01)];
    for (const tt of caps) w.line('MURS', add(wallPoint(wall, tt), n), sub(wallPoint(wall, tt), n));

    // cote de longueur, à l'extérieur du mur
    const dir = wallDir(wall), off = mul(wallNormal(wall), wall.thickness / 2 + 30);
    const a = add(wall.a, off), b = add(wall.b, off);
    w.line('COTES', a, b);
    for (const p of [a, b]) w.line('COTES', add(p, mul(add(dir, wallNormal(wall)), 5)), sub(p, mul(add(dir, wallNormal(wall)), 5)));
    let ang = -deg(dir); if (ang > 90) ang -= 180; if (ang <= -90) ang += 180;
    w.text('COTES', add(mul(add(a, b), 0.5), mul(wallNormal(wall), 12)), 12, fmtCm(L), ang);
  }

  // portes et fenêtres
  for (const i of plan.items) {
    if (!ITEM_KINDS[i.kind]?.opening) continue;
    const wall = plan.walls.find((x) => x.id === i.wallID); if (!wall) continue;
    const L = wallLength(wall), t0 = Math.max(i.t - i.width / 2, 0), t1 = Math.min(i.t + i.width / 2, L);
    const n = mul(wallNormal(wall), wall.thickness / 2);
    if (i.kind === 'window') {
      for (const k of [-0.6, 0, 0.6]) w.line('FENETRES', add(wallPoint(wall, t0), mul(n, k)), add(wallPoint(wall, t1), mul(n, k)));
    } else {
      const side = i.side || 1, r = t1 - t0, wn = wallNormal(wall), dir = wallDir(wall);
      const hinge = add(wallPoint(wall, t0), mul(n, side));
      w.line('PORTES', hinge, add(hinge, mul(wn, side * r)));
      const a0 = deg(dir), a1 = deg(mul(wn, side));
      // l'arc va du mur au battant, dans le bon sens
      let d = a1 - a0; while (d > 180) d -= 360; while (d < -180) d += 360;
      d > 0 ? w.arc('PORTES', hinge, r, a0, a0 + d) : w.arc('PORTES', hinge, r, a0 + d, a0);
    }
  }

  // prises, interrupteurs, lampes
  for (const i of plan.items) {
    if (ITEM_KINDS[i.kind]?.opening) continue;
    if (i.kind === 'lamp') {
      const r = i.style === 'spot' ? 5 : 12;
      w.circle('ELECTRICITE', i.pos, r);
      if (i.style !== 'spot') { const k = r * 0.7; w.line('ELECTRICITE', add(i.pos, P(-k, -k)), add(i.pos, P(k, k))); w.line('ELECTRICITE', add(i.pos, P(-k, k)), add(i.pos, P(k, -k))); }
      continue;
    }
    const wall = plan.walls.find((x) => x.id === i.wallID); if (!wall) continue;
    const nn = mul(wallNormal(wall), i.side || 1);
    const base = add(wallPoint(wall, i.t), mul(nn, wall.thickness / 2));
    const c = add(base, mul(nn, 12));
    w.line('ELECTRICITE', base, c);
    if (i.kind === 'outlet') { const a = deg(nn); w.arc('ELECTRICITE', add(c, mul(nn, 8)), 8, a - 90, a + 90); }
    else { w.circle('ELECTRICITE', c, 5); w.line('ELECTRICITE', c, add(c, P(nn.x * 10 - nn.y * 10, nn.y * 10 + nn.x * 10))); }
  }

  // parcelle (v1.26)
  if (plan.terrain) w.poly('PARCELLE', parcelPoints(plan.terrain));

  // meubles
  for (const f of plan.furniture) {
    const lay = f.shape === 'column' || f.shape === 'beam' ? 'STRUCTURE' : 'MOBILIER';
    w.poly(lay, furnCorners(f));
    const ang = -(f.rotation || 0);
    w.text(lay, f.pos, Math.max(6, Math.min(12, Math.min(f.width, f.depth) / 6)), f.name || '', ((ang % 180) + 270) % 180 - 90);
  }

  // pièces : nom + surface
  const rooms = findRooms(plan);
  for (const r of rooms) {
    const u = usageOf(r, plan, rooms.length).u;
    const c = centroid(r.pts);
    w.text('PIECES', c, 16, USAGES[u].short);
    w.text('PIECES', add(c, P(0, 22)), 11, (r.area / 10000).toFixed(2).replace('.', ',') + ' m2');
  }

  w.pair(0, 'ENDSEC'); w.pair(0, 'EOF');
  return w.out.join('\r\n') + '\r\n';
}

// ---------- import : un DXF comme fond de plan (calque gris à décalquer) ----------
// Lit les traits du dessin (LINE, LWPOLYLINE, POLYLINE, CIRCLE, ARC) et les met en centimètres, y vers le bas.
// Rend { segs: [[x1, y1, x2, y2], …], unit } ; les blocs (INSERT) et les textes sont ignorés.
export const UNDERLAY_MAX = 30000;
export function parseDXF(text, plan) {
  const lines = text.split(/\r\n|\r|\n/);
  const pairs = [];
  for (let k = 0; k + 1 < lines.length; k += 2) pairs.push([parseInt(lines[k].trim(), 10), lines[k + 1].trim()]);
  let section = '', insunits = 0;
  const raw = [];
  const seg = (a, b) => { if (raw.length < UNDERLAY_MAX && (a[0] !== b[0] || a[1] !== b[1])) raw.push([a[0], a[1], b[0], b[1]]); };
  const arcPts = (cx, cy, r, a0, a1) => {
    while (a1 <= a0) a1 += 360;
    const n = Math.max(4, Math.ceil((a1 - a0) / 10)), out = [];
    for (let k = 0; k <= n; k++) { const a = (a0 + (a1 - a0) * k / n) * Math.PI / 180; out.push([cx + r * Math.cos(a), cy + r * Math.sin(a)]); }
    return out;
  };
  const chain = (pts, closed) => { for (let k = 0; k + 1 < pts.length; k++) seg(pts[k], pts[k + 1]); if (closed && pts.length > 2) seg(pts[pts.length - 1], pts[0]); };
  let poly = null; // POLYLINE en cours (R12)
  for (let k = 0; k < pairs.length; k++) {
    const [code, val] = pairs[k];
    if (code !== 0) continue;
    if (val === 'SECTION') { section = pairs[k + 1]?.[1] || ''; continue; }
    if (val === 'ENDSEC') { section = ''; continue; }
    // les codes de cette entité
    const e = []; let j = k + 1;
    for (; j < pairs.length && pairs[j][0] !== 0; j++) e.push(pairs[j]);
    if (section === 'HEADER') continue;
    if (section !== 'ENTITIES') continue;
    const num = (c) => { const p = e.find((x) => x[0] === c); return p ? parseFloat(p[1]) : 0; };
    const flag = num(70);
    if (val === 'LINE') seg([num(10), num(20)], [num(11), num(21)]);
    else if (val === 'CIRCLE') chain(arcPts(num(10), num(20), num(40), 0, 360), false);
    else if (val === 'ARC') chain(arcPts(num(10), num(20), num(40), num(50), num(51)), false);
    else if (val === 'LWPOLYLINE') {
      const pts = []; let x = null;
      for (const [c, v] of e) { if (c === 10) x = parseFloat(v); else if (c === 20 && x !== null) { pts.push([x, parseFloat(v)]); x = null; } }
      chain(pts, flag & 1);
    } else if (val === 'POLYLINE') poly = { pts: [], closed: flag & 1 };
    else if (val === 'VERTEX' && poly) poly.pts.push([num(10), num(20)]);
    else if (val === 'SEQEND' && poly) { chain(poly.pts, poly.closed); poly = null; }
  }
  // $INSUNITS dans l'en-tête
  for (let k = 0; k < pairs.length; k++) if (pairs[k][0] === 9 && pairs[k][1] === '$INSUNITS') { insunits = parseInt(pairs[k + 1]?.[1], 10) || 0; break; }
  if (!raw.length) return { segs: [], unit: '' };
  let lo = [Infinity, Infinity], hi = [-Infinity, -Infinity];
  for (const s of raw) for (const [x, y] of [[s[0], s[1]], [s[2], s[3]]]) { lo = [Math.min(lo[0], x), Math.min(lo[1], y)]; hi = [Math.max(hi[0], x), Math.max(hi[1], y)]; }
  const size = Math.max(hi[0] - lo[0], hi[1] - lo[1]);
  const UNITS = { 1: [2.54, 'pouces'], 2: [30.48, 'pieds'], 4: [0.1, 'mm'], 5: [1, 'cm'], 6: [100, 'm'] };
  // sans unité dans le fichier, on devine d'après la taille du dessin
  const [s, unit] = UNITS[insunits] || (size > 5000 ? [0.1, 'mm (deviné)'] : size < 100 ? [100, 'm (deviné)'] : [1, 'cm (deviné)']);
  let segs = raw.map(([x1, y1, x2, y2]) => [x1 * s, -y1 * s, x2 * s, -y2 * s]);
  // on le pose sur le plan : s'il tombe loin des murs, on cale son coin sur celui du plan (ou sur 0, 0)
  const ulo = { x: lo[0] * s, y: -hi[1] * s }, uhi = { x: hi[0] * s, y: -lo[1] * s };
  const pb = plan && plan.walls.length ? { min: { x: Math.min(...plan.walls.flatMap((w) => [w.a.x, w.b.x])), y: Math.min(...plan.walls.flatMap((w) => [w.a.y, w.b.y])) }, max: { x: Math.max(...plan.walls.flatMap((w) => [w.a.x, w.b.x])), y: Math.max(...plan.walls.flatMap((w) => [w.a.y, w.b.y])) } } : null;
  const target = pb || { min: { x: 0, y: 0 }, max: { x: 0, y: 0 } };
  const far = uhi.x < target.min.x - 1000 || ulo.x > target.max.x + 1000 || uhi.y < target.min.y - 1000 || ulo.y > target.max.y + 1000;
  if (far) { const dx = target.min.x - ulo.x, dy = target.min.y - ulo.y; segs = segs.map(([a, b, c, d]) => [a + dx, b + dy, c + dx, d + dy]); }
  segs = segs.map((q) => q.map((v) => Math.round(v * 10) / 10));
  return { segs, unit };
}
