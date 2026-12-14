// Outils pro du plan électrique (v1.33), comme les logiciels d'électricien :
//  - longueur de câble de chaque circuit, calculée sur les positions 3D des éléments (hauteurs comprises) et le mode de pose ;
//  - le tableau électrique en rangées de modules de 18 mm, relié au schéma (repères ID1, Q1…) ;
//  - la nomenclature (matériel) et le devis ;
//  - le plan électrique repéré (3.2 = circuit Q3, point 2) et les renvois cliquables plan ↔ schéma ↔ tableau dans le PDF.
// Le même fichier sert au site et à l'app Mac (chargé avec schema.js dans la fenêtre « Schéma électrique »).
// Tout ce qui est en haut de ce fichier a un nom à lui (le Mac colle les fichiers dans un seul script).
import { panelOf, pointsOf, cableName, sectionFor, folioOf, cartouche, text, line } from './schema.js';
import { symbol, symbolOf, svgOps, lampStyle } from './symbols.js';

const epEsc = (s) => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const epNum = (v, d = 2) => (Math.round(v * 10 ** d) / 10 ** d).toLocaleString('fr-FR', { minimumFractionDigits: d, maximumFractionDigits: d });
const epEur = (v) => epNum(v, 2) + ' €';

export const MODES = [['encastre', 'Encastré (gaine ICTA)'], ['tube', 'Sous tube IRL'], ['apparent', 'Apparent (moulure)']];
export const modeName = (m) => (MODES.find((x) => x[0] === m) || MODES[0])[1];
export const modeOf = (plan, c) => c?.mode || panelOf(plan).mode || 'encastre';

/** Repère d'un circuit (Q1, Q2…, dans l'ordre du tableau) et d'un différentiel (ID1…). */
export const circuitRef = (plan, c) => 'Q' + ((plan.circuits || []).indexOf(c) + 1);
export const rcdRef = (plan, r) => 'ID' + (panelOf(plan).rcds.indexOf(r) + 1);
/** Repère d'un point : « 3.2 » = circuit Q3, 2e point. */
export function pointRefs(plan) {
  const m = new Map();
  (plan.circuits || []).forEach((c, k) => pointsOf(plan, c).forEach((p, j) => { if (!m.has(p.id)) m.set(p.id, `${k + 1}.${j + 1}`); }));
  return m;
}

// ---------- positions 3D (cm) ----------
export const ceilingOf = (plan) => ((plan.walls || []).length ? Math.max(...plan.walls.map((w) => +w.height || 250)) : 250);
function epWall(w) { const dx = w.b.x - w.a.x, dy = w.b.y - w.a.y, L = Math.hypot(dx, dy) || 1; return { d: { x: dx / L, y: dy / L }, n: { x: dy / L, y: -dx / L }, L }; }
/** Position 3D d'un élément du plan : sur la face du mur (prises, interrupteurs), au plafond (lampes). */
export function itemPos(plan, i) {
  if (i.kind === 'lamp' || !i.wallID) return i.pos ? { x: +i.pos.x, y: +i.pos.y, z: i.kind === 'lamp' ? ceilingOf(plan) : +i.elevation || 0 } : null;
  const w = (plan.walls || []).find((x) => x.id === i.wallID); if (!w) return null;
  const { d, n } = epWall(w), s = (i.side || 1) * (w.thickness || 10) / 2;
  return { x: w.a.x + d.x * i.t + n.x * s, y: w.a.y + d.y * i.t + n.y * s, z: +i.elevation || 0, wall: w };
}
/** Le tableau : posé sur le plan (panel.pos), sinon au début du premier mur. Centre à 1,40 m du sol. */
export function panelPos(plan) {
  const p = panelOf(plan).pos;
  if (p && isFinite(p.x) && isFinite(p.y)) return { x: +p.x, y: +p.y, z: 140, set: true };
  const w = (plan.walls || [])[0];
  if (!w) return { x: 0, y: 0, z: 140, set: false };
  const { d, n } = epWall(w), s = (w.thickness || 10) / 2;
  return { x: w.a.x + d.x * 40 + n.x * s, y: w.a.y + d.y * 40 + n.y * s, z: 140, set: false };
}

// ---------- longueurs de câble ----------
// Le câble suit les murs (à angle droit) : il monte au plafond pour l'éclairage, descend au sol (dalle, plinthe) pour les
// prises et les appareils. On relie le tableau au point le plus proche, puis de point en point (le plus proche à chaque fois).
// On ajoute la marge du mode de pose (courbes, gaine) et 30 cm de câble dans chaque boîte (raccordement).
const MARGE = { encastre: 1.1, tube: 1.08, apparent: 1.05 };
const routeZ = (plan, c, mode) => (c.kind === 'eclairage' ? ceilingOf(plan) : mode === 'encastre' ? 0 : 10);
const epSeg = (a, b, zr) => Math.abs(a.z - zr) + Math.abs(a.x - b.x) + Math.abs(a.y - b.y) + Math.abs(b.z - zr);

/** Pour chaque circuit : longueur (m), points placés / estimés, et le chemin (pour le dessin). */
export function cableRuns(plan) {
  const start = panelPos(plan), items = new Map((plan.items || []).map((i) => [i.id, i]));
  return (plan.circuits || []).map((c, k) => {
    const mode = modeOf(plan, c), zr = routeZ(plan, c, mode), pts = pointsOf(plan, c);
    const placed = [], loose = [];
    for (const p of pts) { const it = p.ref === 'item' ? items.get(p.id) : null; const pos = it && itemPos(plan, it); if (pos) placed.push({ ...pos, id: p.id }); else loose.push(p); }
    const path = [start]; let len = 0, cur = start; const rest = [...placed];
    while (rest.length) {
      let bi = 0, bd = Infinity;
      rest.forEach((q, j) => { const d = epSeg(cur, q, zr); if (d < bd) { bd = d; bi = j; } });
      len += bd; cur = rest.splice(bi, 1)[0]; path.push(cur);
    }
    // points ajoutés dans le schéma seulement (sans place sur le plan) : longueur moyenne d'un tronçon, au moins 6 m
    const avg = placed.length ? len / placed.length : 600;
    const extraN = loose.reduce((n, p) => n + (p.count || 1), 0);
    len += extraN * Math.max(avg, 600);
    const n = placed.length + extraN;
    const m = n ? (len * (MARGE[mode] || 1.1) + 30 * n + 50) / 100 : 0;
    return { c, k, ref: 'Q' + (k + 1), mode, zr, length: Math.ceil(m * 2) / 2, placed: placed.length, estimated: extraN, path, section: c.section || sectionFor(c.amps) };
  });
}

// ---------- tableau : rangées de modules de 18 mm ----------
export const ROW_SIZES = [13, 18, 24];
/** Disposition du tableau : une rangée (au moins) par différentiel, 20 % de réserve (NF C 15-100). */
export function panelLayout(plan) {
  const pn = panelOf(plan), size = ROW_SIZES.includes(+pn.rowSize) ? +pn.rowSize : 13, circuits = plan.circuits || [];
  const groups = [];
  if (pn.surge) groups.push([{ kind: 'surge', w: 2, label: 'Parafoudre' }]);
  pn.rcds.forEach((r, k) => groups.push([{ kind: 'rcd', w: 2, r, ref: r.name || 'ID ' + (k + 1) }, ...circuits.filter((c) => c.rcd === r.id).map((c) => ({ kind: 'brk', w: c.amps >= 40 ? 2 : 1, c, ref: circuitRef(plan, c) }))]));
  const loose = circuits.filter((c) => !pn.rcds.some((r) => r.id === c.rcd));
  if (loose.length) groups.push(loose.map((c) => ({ kind: 'brk', w: c.amps >= 40 ? 2 : 1, c, ref: circuitRef(plan, c) })));
  const rows = [];
  for (const g of groups) {
    let row = []; rows.push(row); let used = 0;
    for (const b of g) { if (used + b.w > size) { row = []; rows.push(row); used = 0; } row.push(b); used += b.w; }
  }
  const used = rows.reduce((n, r) => n + r.reduce((m, b) => m + b.w, 0), 0);
  // place libre : au moins 20 % du total (réserve pour plus tard)
  let nrows = Math.max(rows.length, 1);
  while (nrows * size - used < 0.2 * nrows * size) nrows++;
  while (rows.length < nrows) rows.push([]);
  return { size, rows, used, total: nrows * size, free: nrows * size - used };
}

const MOD = 34;   // un module de 18 mm dessiné
/** Le tableau dessiné (SVG). sel = sélection du schéma ; withHits = zones cliquables (éditeur). */
export function panelSVG(plan, sel = '', withHits = true) {
  const L = panelLayout(plan), w = L.size * MOD + 60, rowH = 132, h = L.rows.length * rowH + 70;
  let s = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}" width="${w}" height="${h}" class="vs-panel">`;
  s += `<rect x="4" y="4" width="${w - 8}" height="${h - 8}" rx="14" fill="#F4F5F7" stroke="#1F242B" stroke-width="1.6"/>`;
  s += text(w / 2, 26, `Tableau ${L.rows.length} rangée${L.rows.length > 1 ? 's' : ''} × ${L.size} modules — ${L.used} utilisés, ${L.free} libres`, { size: 12, weight: 700 });
  L.rows.forEach((row, ri) => {
    const y = 44 + ri * rowH, x0 = 30;
    s += `<rect x="${x0 - 6}" y="${y}" width="${L.size * MOD + 12}" height="${rowH - 14}" rx="6" fill="#fff" stroke="#C9CED6"/>`;
    s += `<line x1="${x0}" y1="${y + 16}" x2="${x0 + L.size * MOD}" y2="${y + 16}" stroke="#B8860B" stroke-width="3"/>`;   // peigne
    let x = x0;
    for (const b of row) {
      const bw = b.w * MOD - 4, on = (b.c && (sel === 'circuit:' + b.c.id || sel.startsWith('pt:' + b.c.id + ':'))) || (b.r && sel === 'rcd:' + b.r.id);
      const col = b.c?.color || (b.kind === 'rcd' ? '#3B82F5' : '#7A828F');
      s += `<rect x="${x + 2}" y="${y + 24}" width="${bw}" height="${rowH - 46}" rx="4" fill="${on ? '#EEF4FF' : '#FAFBFC'}" stroke="${on ? '#3B82F5' : '#1F242B'}" stroke-width="${on ? 2 : 1}"/>`;
      s += `<rect x="${x + 2}" y="${y + 24}" width="${bw}" height="6" fill="${col}"/>`;
      s += `<rect x="${x + bw / 2 - 4}" y="${y + 46}" width="10" height="18" rx="2" fill="#1F242B"/>`;   // manette
      const ref = b.ref || (b.kind === 'surge' ? 'F' : ''), sub = b.kind === 'rcd' ? `${b.r.amps} A ${b.r.type}` : b.kind === 'brk' ? `${b.c.amps} A` : '';
      s += text(x + 2 + bw / 2, y + 42, ref, { size: 9.5, weight: 700 });
      s += text(x + 2 + bw / 2, y + 78, sub, { size: 8.5 });
      const name = b.kind === 'rcd' ? `${b.r.sens} mA` : b.kind === 'surge' ? 'Parafoudre' : b.c.name;
      s += text(x + 2 + bw / 2, y + 92, name.length > b.w * 6 ? name.slice(0, b.w * 6 - 1) + '…' : name, { size: 7, color: '#333B45' });
      if (withHits && (b.c || b.r)) s += `<rect class="vs-hit" data-sel="${b.c ? 'circuit:' + b.c.id : 'rcd:' + b.r.id}" x="${x + 2}" y="${y + 24}" width="${bw}" height="${rowH - 46}" fill="transparent"/>`;
      x += b.w * MOD;
    }
    for (; x < x0 + L.size * MOD - 1; x += MOD) s += `<rect x="${x + 2}" y="${y + 24}" width="${MOD - 4}" height="${rowH - 46}" rx="4" fill="none" stroke="#C9CED6" stroke-dasharray="4 3"/>`;
  });
  return s + '</svg>';
}

// ---------- nomenclature et devis ----------
// Prix indicatifs HT (France, fin 2026), modifiables ligne par ligne dans le devis (panel.prices).
const SYM_PRICE = { prise: 6, 'prise-double': 12, 'prise-commandee': 10, 'prise-etanche': 12, usb: 25, point: 5, applique: 5, spot: 15, reglette: 20, ruban: 8, 'point-attente': 3, exterieur: 15,
  interrupteur: 6, double: 9, 'va-et-vient': 7, poussoir: 7, variateur: 25, detecteur: 30, telerupteur: 25, sonnette: 25, alarme: 30, 'borne-ve': 650 };
const CONDUIT = { encastre: ['Gaine ICTA', 0.35, 0.45, 0.6], tube: ['Tube IRL', 0.8, 1.0, 1.4], apparent: ['Moulure 32 × 12', 2.5, 2.5, 3.5] };
const CABLE_PRICE = { 1.5: 0.75, 2.5: 1.1, 4: 2, 6: 2.9, 10: 5, 16: 8 };
const conduitDiam = (s) => (s <= 1.5 ? 16 : s <= 2.5 ? 20 : 25);

/** La liste du matériel et de la main d'œuvre. Chaque ligne : { key, cat, name, qty, unit, pu } (pu = prix unitaire HT). */
export function bom(plan) {
  const pn = panelOf(plan), prices = pn.prices || {}, rate = +pn.rate || 45, L = panelLayout(plan), runs = cableRuns(plan);
  const lines = [], add = (key, cat, name, qty, unit, pu) => {
    if (!(qty > 0)) return;
    const l = lines.find((x) => x.key === key);
    if (l) l.qty += qty; else lines.push({ key, cat, name, qty, unit, pu: prices[key] != null ? +prices[key] : pu });
  };
  add(`coffret-${L.rows.length}x${L.size}`, 'Tableau', `Coffret ${L.rows.length} rangée${L.rows.length > 1 ? 's' : ''} de ${L.size} modules (avec réserve)`, 1, 'u', 10 + 25 * L.rows.length * L.size / 13);
  add('peigne', 'Tableau', 'Peigne d\'alimentation (une rangée)', L.rows.filter((r) => r.length).length, 'u', 8);
  add('bornier', 'Tableau', 'Bornier de terre et répartiteur', 1, 'u', 12);
  if (pn.surge) add('parafoudre', 'Tableau', 'Parafoudre', 1, 'u', 60);
  for (const r of pn.rcds) add(`id-${r.amps}-${r.type}-${r.sens}`, 'Tableau', `Interrupteur différentiel ${r.amps} A ${r.sens} mA type ${r.type}`, 1, 'u', (r.type === 'A' ? 75 : r.type === 'F' ? 110 : 45) + (r.amps >= 63 ? 20 : 0));
  for (const c of plan.circuits || []) add(`dj-${c.amps}`, 'Tableau', `Disjoncteur ${c.amps} A courbe C (phase + neutre)`, 1, 'u', c.amps >= 40 ? 18 : c.amps >= 25 ? 12 : 9);
  for (const r of runs) {
    if (!r.length) continue;
    add('cable-' + r.section, 'Câbles et conduits', cableName({ section: r.section }), r.length, 'm', CABLE_PRICE[r.section] ?? 2);
    const cd = CONDUIT[r.mode] || CONDUIT.encastre, dm = conduitDiam(r.section);
    add(`conduit-${r.mode}-${dm}`, 'Câbles et conduits', r.mode === 'apparent' ? cd[0] : `${cd[0]} Ø${dm}`, r.length, 'm', cd[dm === 16 ? 1 : dm === 20 ? 2 : 3]);
  }
  let points = 0;
  for (const c of plan.circuits || []) {
    const mode = modeOf(plan, c);
    for (const p of pointsOf(plan, c)) {
      const n = p.count || 1, s = p.sym || symbol('prise'); points += n;
      if (mode !== 'apparent') {
        if (s.kind === 'lamp') add('boite-dcl', 'Appareillage', 'Boîte DCL (point lumineux)', n, 'u', 3.5);
        else add('boite', 'Appareillage', 'Boîte d\'encastrement Ø 67', n, 'u', 1.2);
      }
      const spec = s.group === 'Circuits spécialisés';
      add('sym-' + s.id, 'Appareillage', spec ? `${s.name} : ${c.amps >= 32 ? 'sortie de câble 32 A' : 'prise spécialisée'}` : s.name + (mode === 'apparent' ? ' (saillie)' : ''), n, 'u', SYM_PRICE[s.id] ?? (spec ? (c.amps >= 32 ? 8 : 6) : 8));
    }
  }
  // luminaires et ampoules posés sur le plan, selon leur type (v1.57)
  for (const i of plan.items || []) {
    if (i.kind !== 'lamp') continue;
    const st = lampStyle(i), sock = i.socket || st.socket, w = +i.watts > 0 ? +i.watts : st.watts, k = [2700, 3000, 4000, 6500].includes(+i.kelvin) ? +i.kelvin : 2700;
    const key = `lum-${i.style || 'suspension'}-${sock}-${w}-${k}`;
    if (st.perMeter) {
      add(key, 'Luminaires et ampoules', `${st.supply} ${w} W, ${k} K`, Math.round(+i.width || 200) / 100, 'm', st.price);
      add('lum-alim-ruban', 'Luminaires et ampoules', 'Alimentation de ruban LED', 1, 'u', 25);
    } else add(key, 'Luminaires et ampoules', `${st.supply} · ${sock} ${w} W ${k} K`, 1, 'u', st.price);
  }
  add('mo-tableau', 'Main d\'œuvre', 'Pose et câblage du tableau', 3 + 0.25 * (plan.circuits || []).length, 'h', rate);
  add('mo-points', 'Main d\'œuvre', `Pose des points (${points}), passage des câbles`, Math.round(points * 0.75 * 4) / 4 + Math.round(runs.reduce((n, r) => n + r.length, 0) / 40 * 4) / 4, 'h', rate);
  add('mo-essais', 'Main d\'œuvre', 'Essais, mesure de terre, mise en service', 2, 'h', rate);
  for (const l of lines) l.qty = Math.round(l.qty * 100) / 100;
  return lines;
}
export const VATS = [[10, '10 % (rénovation)'], [20, '20 % (neuf)'], [5.5, '5,5 %']];
export function totals(plan, lines = bom(plan)) {
  const ht = lines.reduce((n, l) => n + l.qty * l.pu, 0), vat = +panelOf(plan).vat || 10;
  return { ht, vat, tva: ht * vat / 100, ttc: ht * (1 + vat / 100) };
}
/** Nomenclature + devis en CSV (pour un tableur). */
export function bomCSV(plan) {
  const lines = bom(plan), t = totals(plan, lines), q = (v) => `"${String(v).replace(/"/g, '""')}"`, n = (v) => String(Math.round(v * 100) / 100).replace('.', ',');
  const out = [['Catégorie', 'Désignation', 'Quantité', 'Unité', 'Prix unitaire HT', 'Total HT'].map(q).join(';')];
  for (const l of lines) out.push([q(l.cat), q(l.name), n(l.qty), q(l.unit), n(l.pu), n(l.qty * l.pu)].join(';'));
  out.push(['', q('Total HT'), '', '', '', n(t.ht)].join(';'), ['', q(`TVA ${n(t.vat)} %`), '', '', '', n(t.tva)].join(';'), ['', q('Total TTC'), '', '', '', n(t.ttc)].join(';'));
  return '﻿' + out.join('\r\n');
}

// ---------- plan électrique repéré ----------
/**
 * Le plan électrique en SVG : murs, chaque point avec son symbole et son repère (3.2), le tableau, le chemin des câbles.
 * opts : { w, h, sel, filter (id d'un circuit ou ''), hits (zones cliquables), links (tableau rempli de zones {x,y,w,h,href}),
 *          pageOf (id circuit → numéro de page du schéma), routes (dessiner les câbles) }
 */
export function planSVG(plan, opts = {}) {
  const W0 = opts.w || 1000, H0 = opts.h || 640, walls = plan.walls || [];
  const xs = [], ys = [];
  for (const w of walls) { xs.push(w.a.x, w.b.x); ys.push(w.a.y, w.b.y); }
  for (const i of plan.items || []) if (i.pos && i.kind === 'lamp') { xs.push(i.pos.x); ys.push(i.pos.y); }
  const pp = panelPos(plan); xs.push(pp.x); ys.push(pp.y);
  const minX = Math.min(...xs) - 60, maxX = Math.max(...xs) + 60, minY = Math.min(...ys) - 60, maxY = Math.max(...ys) + 60;
  const k = Math.min(W0 / Math.max(maxX - minX, 1), H0 / Math.max(maxY - minY, 1));
  const ox = (opts.x || 0) + (W0 - (maxX - minX) * k) / 2, oy = (opts.y || 0) + (H0 - (maxY - minY) * k) / 2;
  const X = (x) => Math.round((ox + (x - minX) * k) * 10) / 10, Y = (y) => Math.round((oy + (y - minY) * k) * 10) / 10;
  const refs = pointRefs(plan), circ = new Map(), byId = new Map((plan.circuits || []).map((c) => [c.id, c]));
  for (const c of plan.circuits || []) for (const p of pointsOf(plan, c)) if (!circ.has(p.id)) circ.set(p.id, c);
  const dim = (c) => opts.filter && (!c || c.id !== opts.filter);
  let s = `<g class="vs-plan" stroke="none" data-k="${k}" data-minx="${minX}" data-miny="${minY}" data-ox="${ox}" data-oy="${oy}">`;
  // murs
  for (const w of walls) {
    const { n } = epWall(w), t = (w.thickness || 10) / 2, q = [[w.a, t], [w.b, t], [w.b, -t], [w.a, -t]].map(([p, o]) => `${X(p.x + n.x * o)},${Y(p.y + n.y * o)}`).join(' ');
    s += `<polygon points="${q}" fill="#9AA1AC" stroke="#1F242B" stroke-width="0.8"/>`;
  }
  // ouvertures : on efface le mur
  for (const i of plan.items || []) {
    if (i.kind !== 'door' && i.kind !== 'window') continue;
    const w = walls.find((x) => x.id === i.wallID); if (!w) continue;
    const { d } = epWall(w), a = { x: w.a.x + d.x * (i.t - i.width / 2), y: w.a.y + d.y * (i.t - i.width / 2) }, b = { x: w.a.x + d.x * (i.t + i.width / 2), y: w.a.y + d.y * (i.t + i.width / 2) };
    s += `<line x1="${X(a.x)}" y1="${Y(a.y)}" x2="${X(b.x)}" y2="${Y(b.y)}" stroke="#fff" stroke-width="${Math.max((w.thickness || 10) * k - 1, 1)}"/>`;
    if (i.kind === 'window') s += `<line x1="${X(a.x)}" y1="${Y(a.y)}" x2="${X(b.x)}" y2="${Y(b.y)}" stroke="#1F242B" stroke-width="0.8"/>`;
  }
  // chemins des câbles (à angle droit, vus de dessus)
  if (opts.routes !== false) for (const r of cableRuns(plan)) {
    if (r.path.length < 2) continue;
    let d = `M${X(r.path[0].x)} ${Y(r.path[0].y)}`;
    for (let j = 1; j < r.path.length; j++) d += ` L${X(r.path[j].x)} ${Y(r.path[j - 1].y)} L${X(r.path[j].x)} ${Y(r.path[j].y)}`;
    s += `<path d="${d}" fill="none" stroke="${r.c.color || '#E0A100'}" stroke-width="1.4" stroke-dasharray="5 3" opacity="${dim(r.c) ? 0.12 : 0.75}"/>`;
  }
  // tableau
  s += `<rect x="${X(pp.x) - 13}" y="${Y(pp.y) - 9}" width="26" height="18" fill="#1F242B" rx="2"/>` + text(X(pp.x), Y(pp.y) + 3.5, 'TGBT', { size: 7, weight: 700, color: '#fff' });
  if (opts.links) opts.links.push({ x: X(pp.x) - 13, y: Y(pp.y) - 9, w: 26, h: 18, href: '#vs-tableau' });
  // les points
  for (const i of plan.items || []) {
    if (i.kind !== 'outlet' && i.kind !== 'lamp' && i.kind !== 'lightSwitch') continue;
    const sym = symbolOf(i), p = itemPos(plan, i); if (!sym || !p) continue;
    const c = circ.get(i.id) || byId.get(i.circuit), col = c?.color || '#7A828F', op = dim(c) ? 0.15 : 1;
    let rot = 0, lx = X(p.x), ly = Y(p.y);
    if (i.kind !== 'lamp' && p.wall) { const { n } = epWall(p.wall), nx = n.x * (i.side || 1), ny = n.y * (i.side || 1); rot = Math.atan2(nx, -ny) * 180 / Math.PI; lx += nx * 10; ly += ny * 10; }
    const on = opts.sel && c && opts.sel === 'pt:' + c.id + ':' + i.id;
    s += `<g opacity="${op}">${svgOps(sym.ops, lx, ly, 0.62, rot, on ? '#3B82F5' : col, on ? 2.2 : 1.5)}`;
    const ref = refs.get(i.id);
    if (ref) {
      const tx = lx + (i.kind === 'lamp' ? 11 : 0) + (p.wall ? (epWall(p.wall).n.x * (i.side || 1)) * 14 : 0), ty = ly - (i.kind === 'lamp' ? 9 : 0) + (p.wall ? (epWall(p.wall).n.y * (i.side || 1)) * 14 : 0);
      s += `<rect x="${tx - 10}" y="${ty - 6}" width="20" height="11" rx="2" fill="#fff" stroke="${col}" stroke-width="0.6"/>` + text(tx, ty + 2.6, ref, { size: 7, weight: 700, color: '#1F242B' });
      if (opts.links && c && opts.pageOf) opts.links.push({ x: tx - 10, y: ty - 6, w: 20, h: 11, href: '#vs-sch-' + opts.pageOf(c.id) });
    }
    s += '</g>';
    if (opts.hits && c) s += `<circle class="vs-hit" data-sel="pt:${c.id}:${i.id}" cx="${lx}" cy="${ly}" r="11" fill="transparent"/>`;
  }
  return s + '</g>';
}

/** Coordonnées du plan (cm) d'un point du SVG du plan (pour poser le tableau), collées à la face du mur le plus proche. */
export function planCoords(g, x, y, plan) {
  const k = +g.dataset.k, minX = +g.dataset.minx, minY = +g.dataset.miny, ox = +g.dataset.ox, oy = +g.dataset.oy;
  const p = { x: minX + (x - ox) / k, y: minY + (y - oy) / k };
  let best = null, bd = 120;
  for (const w of plan?.walls || []) {
    const { d, n, L } = epWall(w), t = Math.max(0, Math.min(L, (p.x - w.a.x) * d.x + (p.y - w.a.y) * d.y));
    const q = { x: w.a.x + d.x * t, y: w.a.y + d.y * t }, side = (p.x - q.x) * n.x + (p.y - q.y) * n.y >= 0 ? 1 : -1, dist = Math.hypot(p.x - q.x, p.y - q.y);
    if (dist < bd) { bd = dist; const o = side * ((w.thickness || 10) / 2 + 2); best = { x: q.x + n.x * o, y: q.y + n.y * o }; }
  }
  const r = best || p;
  return { x: Math.round(r.x), y: Math.round(r.y) };
}

// ---------- pages du dossier imprimé (A3 paysage, comme le schéma) ----------
const PW = 1190, PH = 842;
const frame = () => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${PW} ${PH}" width="${PW}" height="${PH}" class="vs-page"><rect width="${PW}" height="${PH}" fill="#fff"/><rect x="12" y="12" width="${PW - 24}" height="${PH - 24}" fill="none" stroke="#1F242B" stroke-width="1.6"/>`;

/** Page « Plan électrique repéré » : renvois vers les pages du schéma. */
export function planPage(plan, info, pageOf, links) {
  let s = frame() + text(40, 44, 'Plan électrique — repérage des points', { size: 16, weight: 700, anchor: 'start' });
  s += text(40, 62, 'Repère 3.2 = circuit Q3, 2e point du schéma. Clique un repère pour aller au schéma. Tirets : chemin des câbles.', { size: 9, anchor: 'start', color: '#5A6270' });
  s += planSVG(plan, { x: 30, y: 74, w: 880, h: 660, pageOf, links });
  // légende : chaque circuit, sa longueur, sa page du schéma
  let y = 92; const runs = cableRuns(plan);
  s += text(930, 84, 'Circuits', { size: 11, weight: 700, anchor: 'start' });
  for (const r of runs) {
    if (y > 720) { s += text(930, y, '…', { size: 9, anchor: 'start' }); break; }
    s += `<rect x="930" y="${y - 7}" width="10" height="10" fill="${r.c.color || '#E0A100'}"/>` + text(946, y + 2, `${r.ref} ${r.c.name}`.slice(0, 30), { size: 8.5, anchor: 'start', weight: 700 });
    s += text(946, y + 13, `${r.length ? epNum(r.length, 1) + ' m' : '—'} · ${cableName({ section: r.section })} · schéma p. ${pageOf(r.c.id)}`, { size: 7.5, anchor: 'start', color: '#5A6270' });
    links.push({ x: 926, y: y - 9, w: 230, h: 26, href: '#vs-sch-' + pageOf(r.c.id) });
    y += 30;
  }
  return s;
}
/** Page « Tableau » : rangées de modules ; chaque module renvoie au schéma. */
export function panelPage(plan, info, pageOf, links) {
  const L = panelLayout(plan), svg = panelSVG(plan, '', false), w = L.size * MOD + 60, h = L.rows.length * 132 + 70;
  const k = Math.min(1100 / w, 600 / h, 1.6), ox = (PW - w * k) / 2, oy = 80;
  let s = frame() + text(40, 44, 'Tableau électrique — implantation des modules (18 mm)', { size: 16, weight: 700, anchor: 'start' });
  s += text(40, 62, 'Repères identiques au schéma unifilaire (ID = interrupteur différentiel, Q = disjoncteur). Clique un module pour aller au schéma.', { size: 9, anchor: 'start', color: '#5A6270' });
  s += `<g transform="translate(${ox} ${oy}) scale(${k})">${svg.replace(/^<svg[^>]*>/, '').replace(/<\/svg>$/, '')}</g>`;
  L.rows.forEach((row, ri) => {
    let x = 30;
    for (const b of row) { if (b.c) links.push({ x: ox + (x + 2) * k, y: oy + (44 + ri * 132 + 24) * k, w: (b.w * MOD - 4) * k, h: 86 * k, href: '#vs-sch-' + pageOf(b.c.id) }); x += b.w * MOD; }
  });
  s += text(40, PH - 100, `Réserve : ${L.free} modules libres sur ${L.total} (au moins 20 % exigés par la NF C 15-100).`, { size: 10, anchor: 'start' });
  return s;
}
/** Pages « Nomenclature et devis ». */
export function bomPages(plan, info) {
  const lines = bom(plan), t = totals(plan, lines), per = 34, pages = [];
  for (let p = 0; p * per < lines.length || p === 0; p++) {
    const part = lines.slice(p * per, (p + 1) * per), last = (p + 1) * per >= lines.length;
    let s = frame() + text(40, 44, 'Nomenclature et devis' + (p ? ' (suite)' : ''), { size: 16, weight: 700, anchor: 'start' });
    s += text(40, 62, 'Prix indicatifs hors taxes, modifiables dans Volum. Longueurs de câble calculées sur les positions des éléments.', { size: 9, anchor: 'start', color: '#5A6270' });
    const cols = [40, 200, 760, 850, 920, 1040], heads = ['Catégorie', 'Désignation', 'Quantité', 'Unité', 'PU HT', 'Total HT'];
    let y = 92;
    heads.forEach((hd, j) => { s += text(cols[j] + (j >= 2 ? 60 : 0), y, hd, { size: 9, weight: 700, anchor: j >= 2 ? 'end' : 'start' }); });
    s += line(40, y + 6, PW - 40, y + 6, 1);
    for (const l of part) {
      y += 18;
      s += text(cols[0], y, l.cat, { size: 8.5, anchor: 'start', color: '#5A6270' }) + text(cols[1], y, l.name.slice(0, 90), { size: 9, anchor: 'start' });
      s += text(cols[2] + 60, y, epNum(l.qty, l.unit === 'u' ? 0 : 2), { size: 9, anchor: 'end' }) + text(cols[3] + 60, y, l.unit, { size: 9, anchor: 'end' });
      s += text(cols[4] + 60, y, epEur(l.pu), { size: 9, anchor: 'end' }) + text(cols[5] + 60, y, epEur(l.qty * l.pu), { size: 9, anchor: 'end', weight: 700 });
      s += line(40, y + 6, PW - 40, y + 6, 0.3);
    }
    if (last) {
      y += 30;
      s += text(cols[4] + 60, y, 'Total HT', { size: 10, anchor: 'end', weight: 700 }) + text(cols[5] + 60, y, epEur(t.ht), { size: 10, anchor: 'end', weight: 700 });
      s += text(cols[4] + 60, y + 18, `TVA ${epNum(t.vat, t.vat % 1 ? 1 : 0)} %`, { size: 10, anchor: 'end' }) + text(cols[5] + 60, y + 18, epEur(t.tva), { size: 10, anchor: 'end' });
      s += text(cols[4] + 60, y + 38, 'Total TTC', { size: 12, anchor: 'end', weight: 800 }) + text(cols[5] + 60, y + 38, epEur(t.ttc), { size: 12, anchor: 'end', weight: 800 });
    }
    pages.push(s);
  }
  return pages;
}

/** Vérifie les calculs (test anti-plantage du Mac). Rend '' si tout va bien, sinon l'erreur. */
export function elecProSelfTest(plan) {
  const runs = cableRuns(plan), L = panelLayout(plan), lines = bom(plan), t = totals(plan, lines);
  if ((plan.circuits || []).length && !runs.some((r) => r.length > 0)) return 'longueurs nulles';
  if (L.free < 0.2 * L.total - 0.01) return 'réserve du tableau';
  if (!(t.ttc >= t.ht && t.ht > 0)) return 'devis';
  if (!bomCSV(plan).includes('Total TTC')) return 'csv';
  return '';
}
