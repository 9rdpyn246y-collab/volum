// Schéma électrique (v1.30) : schéma unifilaire de toute l'installation, aux normes (NF C 15-100, symboles NF EN 60617),
// sans le dessin de la maison : câble d'alimentation, compteur, disjoncteur de branchement, terre, parafoudre, interrupteurs
// différentiels, disjoncteurs, câbles et chaque circuit jusqu'à ses prises, lampes et commandes. Avec son éditeur.
// Le même fichier sert au site et à l'app Mac (fenêtre « Schéma électrique », chargé dans un WKWebView) :
// il ne dépend que de symbols.js (importé par noms, pour pouvoir être collé tel quel côté Mac).
import { SYMBOLS, BOARD, GROUPS, symbol, symbolOf, svgOps, iconSVG } from './symbols.js';
import { MODES, ROW_SIZES, VATS, circuitRef, cableRuns, panelLayout, panelSVG, planSVG, planCoords, bom, totals, bomCSV, planPage, panelPage, bomPages, modeName } from './elecpro.js';

// identifiant au format UUID (lu tel quel par l'app Mac), même hors d'une page sécurisée (sans crypto.randomUUID)
const uidS = () => (globalThis.crypto?.randomUUID ? crypto.randomUUID() : 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, (c) => { const r = Math.random() * 16 | 0; return (c === 'x' ? r : (r & 3) | 8).toString(16); })).toUpperCase();
const esc = (s) => String(s ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const fr = (v) => String(Math.round(v * 100) / 100).replace('.', ',');
const eur = (v) => (Math.round(v * 100) / 100).toLocaleString('fr-FR', { minimumFractionDigits: 2, maximumFractionDigits: 2 }) + ' €';

export const KINDS = [['eclairage', 'Éclairage'], ['prises', 'Prises'], ['specialise', 'Spécialisé']];
const kindName = (k) => (KINDS.find((x) => x[0] === k) || KINDS[2])[1];
export const AMPS = [2, 10, 16, 20, 25, 32, 40];
export const SECTIONS = [1.5, 2.5, 4, 6, 10, 16];
const COLORS = ['#E0A100', '#2F7DE1', '#D9480F', '#2E9D5B', '#9C36B5', '#0C8599', '#C2255C', '#5C7CFA', '#74B816', '#862E9C'];

/** Section conseillée (cuivre) selon le calibre du disjoncteur (NF C 15-100). */
export const sectionFor = (amps) => (amps <= 16 ? 1.5 : amps <= 20 ? 2.5 : amps <= 25 ? 4 : amps <= 32 ? 6 : amps <= 40 ? 10 : 16);
/** Section minimale pour un calibre (au-dessous : non conforme). */
const minSection = (amps, kind) => (amps <= 10 ? 1.5 : amps <= 16 ? (kind === 'prises' ? 1.5 : 1.5) : amps <= 20 ? 2.5 : amps <= 25 ? 4 : amps <= 32 ? 6 : 10);
export const cableName = (c) => `U1000 R2V 3G${fr(c.section || sectionFor(c.amps))}`;
const maxPoints = (c) => (c.kind === 'eclairage' ? 8 : c.kind === 'prises' ? (c.amps >= 20 ? 12 : 8) : 1);

/** Le tableau du plan, rempli avec les valeurs courantes s'il manque quelque chose (ne modifie pas le plan). */
export function panelOf(plan) {
  const p = plan.panel || {};
  return {
    supply: p.supply ?? 'Câble de branchement 2 × 16 mm² alu (ENEDIS)',
    power: p.power ?? '9 kVA monophasé 230 V',
    meter: p.meter ?? 'Compteur Linky',
    mainAmps: p.mainAmps ?? 45,
    mainSens: p.mainSens ?? 500,
    headCable: p.headCable ?? 'Câble de liaison 2 × 10 mm² Cu',
    surge: p.surge ?? false,
    earthCable: p.earthCable ?? 'Conducteur de terre 16 mm² Cu',
    earthOhm: p.earthOhm ?? 100,
    rcds: Array.isArray(p.rcds) ? p.rcds : [],
    folios: p.folios === 'piece' ? 'piece' : 'auto',
    // v1.33 : mode de pose, place du tableau, taille des rangées, prix du devis, taux horaire, TVA
    mode: ['encastre', 'tube', 'apparent'].includes(p.mode) ? p.mode : 'encastre',
    pos: p.pos && isFinite(p.pos.x) && isFinite(p.pos.y) ? p.pos : null,
    rowSize: +p.rowSize || 13,
    prices: p.prices && typeof p.prices === 'object' ? p.prices : {},
    rate: +p.rate || 45,
    vat: +p.vat || 10,
  };
}

/** Les points d'un circuit, dans l'ordre du schéma : commandes, puis lampes / prises / appareils, puis ajouts du schéma. */
export function pointsOf(plan, c) {
  const items = (plan.items || []).filter((i) => i.circuit === c.id && (i.kind === 'outlet' || i.kind === 'lamp' || i.kind === 'lightSwitch'));
  const rank = (i) => (i.kind === 'lightSwitch' ? 0 : 1);
  const pts = items.sort((a, b) => rank(a) - rank(b)).map((i) => ({ ref: 'item', id: i.id, sym: symbolOf(i), label: i.label || '', controls: i.controls || [] }));
  for (const e of c.extras || []) pts.push({ ref: 'extra', id: e.id, sym: symbol(e.symbol) || symbol('prise'), label: e.label || '', count: e.count || 1, controls: e.controls || [] });
  return pts;
}
/** Toutes les lampes du schéma (posées sur le plan ou ajoutées), numérotées L1, L2… dans l'ordre des circuits. */
export function lampsOf(plan) {
  const out = [], seen = new Set();
  for (const c of plan.circuits || []) for (const p of pointsOf(plan, c)) if (p.sym?.kind === 'lamp' && !seen.has(p.id)) { seen.add(p.id); out.push({ ...p, circuit: c }); }
  for (const i of plan.items || []) if (i.kind === 'lamp' && !seen.has(i.id)) { seen.add(i.id); out.push({ ref: 'item', id: i.id, sym: symbolOf(i), label: i.label || '', circuit: null }); }
  return out.map((l, k) => ({ ...l, tag: 'L' + (k + 1) }));
}
const needsTypeA = (plan, c) => pointsOf(plan, c).some((p) => p.sym?.typeA);
const countPoints = (plan, c) => pointsOf(plan, c).filter((p) => p.sym?.kind !== 'lightSwitch').reduce((n, p) => n + (p.count || 1), 0);

/**
 * Complète le tableau : chaque circuit sur un interrupteur différentiel 30 mA (8 circuits au plus par ID ;
 * type A pour la plaque de cuisson, le lave-linge et la borne de recharge). Modifie le plan.
 */
export function ensurePanel(plan) {
  plan.circuits = plan.circuits || [];
  const pn = plan.panel = { ...panelOf(plan), rcds: [...panelOf(plan).rcds] };
  const count = (r) => plan.circuits.filter((c) => c.rcd === r.id).length;
  const newRcd = (type) => { const r = { id: uidS(), name: `ID ${pn.rcds.length + 1}`, amps: 40, type, sens: 30 }; pn.rcds.push(r); return r; };
  for (const c of plan.circuits) {
    if (!c.section) c.section = sectionFor(c.amps);
    if (c.rcd && pn.rcds.some((r) => r.id === c.rcd)) continue;
    const t = needsTypeA(plan, c) ? 'A' : 'AC';
    const ok = pn.rcds.filter((x) => (t === 'A' ? x.type === 'A' : true) && count(x) < 8).sort((x, y) => count(x) - count(y));
    const r = ok[0] || newRcd(t);
    if (t === 'A' && r.type !== 'A') r.type = 'A';
    c.rcd = r.id;
  }
  if (pn.rcds.length < 2 && plan.circuits.length) {   // au moins 2 ID 30 mA dans un logement : on partage les circuits
    const r2 = newRcd('AC'), movable = plan.circuits.filter((c) => !needsTypeA(plan, c));
    movable.slice(Math.ceil(movable.length / 2)).forEach((c) => { c.rcd = r2.id; });
    if (!movable.length || plan.circuits.every((c) => c.rcd !== r2.id)) { const c = movable[movable.length - 1]; if (c && plan.circuits.filter((x) => x.rcd !== r2.id).length > 1) c.rcd = r2.id; }
  }
  return plan;
}

/** Ce qui n'est pas conforme ou à vérifier (NF C 15-100). */
export function checkSchema(plan) {
  const out = [], pn = panelOf(plan), circuits = plan.circuits || [];
  if (!circuits.length) return ['Aucun circuit : ajoute des circuits, ou « Proposer les circuits » depuis le plan.'];
  if (pn.rcds.length < 2) out.push('Il faut au moins 2 interrupteurs différentiels 30 mA.');
  for (const r of pn.rcds) {
    const n = circuits.filter((c) => c.rcd === r.id).length;
    if (n > 8) out.push(`${r.name} : ${n} circuits, 8 au plus par différentiel.`);
    if (r.sens > 30) out.push(`${r.name} : ${r.sens} mA, il faut 30 mA pour les circuits du logement.`);
  }
  for (const c of circuits) {
    const n = countPoints(plan, c), mx = maxPoints(c);
    if (n > mx) out.push(`${c.name} : ${n} points, ${mx} au plus${c.kind === 'specialise' ? ' (un appareil par circuit spécialisé)' : ` en ${c.amps} A`}.`);
    if ((c.section || sectionFor(c.amps)) < minSection(c.amps, c.kind)) out.push(`${c.name} : câble de ${fr(c.section)} mm² trop fin pour ${c.amps} A (au moins ${fr(minSection(c.amps, c.kind))} mm²).`);
    if (c.kind === 'eclairage' && c.amps > 16) out.push(`${c.name} : 16 A au plus pour l'éclairage.`);
    const r = pn.rcds.find((x) => x.id === c.rcd);
    if (!r) out.push(`${c.name} : pas d'interrupteur différentiel.`);
    else if (needsTypeA(plan, c) && r.type === 'AC') out.push(`${c.name} : sur un différentiel de type A (plaque de cuisson, lave-linge, borne de recharge).`);
    if (pointsOf(plan, c).some((p) => p.sym?.id === 'plaque') && c.amps < 32) out.push(`${c.name} : la plaque de cuisson demande 32 A et 6 mm².`);
  }
  const loose = (plan.items || []).filter((i) => (i.kind === 'outlet' || i.kind === 'lamp') && !symbolOf(i)?.weak && !circuits.some((c) => c.id === i.circuit)).length;
  if (loose) out.push(`${loose} élément${loose > 1 ? 's' : ''} du plan sans circuit.`);
  if (!circuits.some((c) => c.kind === 'eclairage')) out.push('Aucun circuit d\'éclairage.');
  if (!circuits.some((c) => c.kind === 'prises')) out.push('Aucun circuit de prises.');
  return out;
}

// ---------- dessin du schéma (SVG, format A3 paysage) ----------
const W = 1190, H = 842, M = 24, CART = 64;
const STEP = 74;      // écart entre deux circuits
const ROW = 36;       // écart entre deux symboles d'un circuit

export function text(x, y, s, { size = 9, anchor = 'middle', weight = 400, rot = 0, color = '#1F242B' } = {}) {
  return `<text x="${x}" y="${y}" stroke="none" font-size="${size}" text-anchor="${anchor}" font-weight="${weight}" fill="${color}" font-family="Helvetica, Arial, sans-serif"${rot ? ` transform="rotate(${rot} ${x} ${y})"` : ''}>${esc(s)}</text>`;
}
export const line = (x1, y1, x2, y2, w = 1.2, dash = '') => `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="#1F242B" stroke-width="${w}"${dash ? ` stroke-dasharray="${dash}"` : ''}/>`;
const hit = (sel, x, y, w, h, on) => `<rect class="vs-hit${on ? ' on' : ''}" data-sel="${esc(sel)}" x="${x}" y="${y}" width="${w}" height="${h}" rx="4" fill="transparent" stroke="none"/>`;

export function cartouche(info, page, pages, plan) {
  const y = H - M - CART, x0 = M, w = W - 2 * M;
  let s = `<rect x="${x0}" y="${y}" width="${w}" height="${CART}" fill="#fff" stroke="#1F242B" stroke-width="1.2"/>`;
  const cols = [0, 260, 520, 760, 960, w];
  for (const c of cols.slice(1, -1)) s += line(x0 + c, y, x0 + c, y + CART, 0.8);
  // révisions
  s += line(x0, y + 16, x0 + 260, y + 16, 0.6) + line(x0, y + 32, x0 + 260, y + 32, 0.6) + line(x0, y + 48, x0 + 260, y + 48, 0.6);
  s += text(x0 + 6, y + 12, 'Indice', { size: 7.5, anchor: 'start', weight: 700 }) + text(x0 + 50, y + 12, 'Modification', { size: 7.5, anchor: 'start', weight: 700 }) + text(x0 + 200, y + 12, 'Date', { size: 7.5, anchor: 'start', weight: 700 });
  s += text(x0 + 6, y + 28, info.indice || 'A', { size: 8, anchor: 'start' }) + text(x0 + 50, y + 28, info.modification || 'Première diffusion', { size: 8, anchor: 'start' }) + text(x0 + 200, y + 28, info.date, { size: 8, anchor: 'start' });
  s += text(x0 + 6, y + 44, 'Dessiné par', { size: 7.5, anchor: 'start', weight: 700 }) + text(x0 + 70, y + 44, info.auteur || '', { size: 8, anchor: 'start' });
  s += text(x0 + 6, y + 60, 'Norme', { size: 7.5, anchor: 'start', weight: 700 }) + text(x0 + 70, y + 60, 'NF C 15-100 · symboles NF EN 60617', { size: 8, anchor: 'start' });
  s += text(x0 + 390, y + 24, info.titre || 'Projet', { size: 13, weight: 700 }) + text(x0 + 390, y + 42, plan.name || '', { size: 9 }) + text(x0 + 390, y + 56, info.client ? 'Client : ' + info.client : '', { size: 8 });
  s += text(x0 + 640, y + 26, info.kindTitle || 'SCHÉMA UNIFILAIRE', { size: 12, weight: 700 }) + text(x0 + 640, y + 44, info.folio ? 'Folio : ' + info.folio : 'Installation électrique', { size: 9 }) + text(x0 + 640, y + 57, info.adresse || '', { size: 7.5 });
  s += text(x0 + 860, y + 30, 'Volum', { size: 16, weight: 800, color: '#3B82F5' }) + text(x0 + 860, y + 48, 'plans et 3D', { size: 8, color: '#7A828F' });
  s += text(x0 + 960 + (w - 960) / 2, y + 18, 'Page', { size: 8, weight: 700 }) + text(x0 + 960 + (w - 960) / 2, y + 44, `${page} / ${info.pageTotal || pages}`, { size: 18, weight: 700 });
  return s;
}

/** Répartit les différentiels sur des pages (A3) : rend [[rcd, circuits]…] par page. */
/** Les pièces (folios) des circuits, dans l'ordre : le nom écrit sur chaque circuit, « Autres » sinon. */
export const folioOf = (c) => (c.folio || '').trim() || 'Autres';
export function foliosOf(plan) { return [...new Set((plan.circuits || []).map(folioOf))]; }

/**
 * Répartit les différentiels sur des folios (pages A3) : rend des pages [[rcd, circuits]…] (page.folio = nom de la pièce).
 * Mode « auto » : tout à la suite, un seul folio si tout tient. Mode « piece » : un folio (ou plus) par pièce,
 * chaque folio redonne le différentiel de ses circuits.
 */
function paginate(plan, pn) {
  const all = plan.circuits || [];
  const lots = pn.folios === 'piece' ? foliosOf(plan).map((f) => [f, all.filter((c) => folioOf(c) === f)]) : [['', all]];
  const pages = []; let used = 0;
  const first = 230, avail = W - M - 30;
  for (const [folio, circuits] of lots) {
    const groups = pn.rcds.map((r) => [r, circuits.filter((c) => c.rcd === r.id)]).filter((g) => g[1].length || !folio);
    const loose = circuits.filter((c) => !pn.rcds.some((r) => r.id === c.rcd));
    if (loose.length) groups.push([null, loose]);
    const open = () => { const p = []; p.folio = folio; pages.push(p); used = 0; };
    open();
    for (const g of groups) {
      const need = Math.max(g[1].length, 1) * STEP + 26;
      const start = pages.length === 1 ? first : 90;
      if (used && start + used + need > avail) open();
      pages[pages.length - 1].push(g); used += need;
    }
  }
  return pages.length ? pages : [Object.assign([], { folio: '' })];
}

/** Le schéma : une liste de pages SVG (chaînes). sel = sélection courante (pour l'éditeur). */
/** Numéro de la page du schéma où est chaque circuit (1, 2…). */
export function schemaPageOf(plan) {
  const pages = paginate(plan, panelOf(plan)), m = new Map();
  pages.forEach((g, pi) => { for (const [, cs] of g) for (const c of cs) if (!m.has(c.id)) m.set(c.id, pi + 1); });
  return (id) => m.get(id) || 1;
}

export function schemaPages(plan, info = {}, sel = '', links = null) {
  const pn = panelOf(plan), pages = paginate(plan, pn), out = [];
  const date = info.date || new Date().toLocaleDateString('fr-FR');
  const BUS = 236, RCDY = 282, SUB = 330, BRK = 374, PT0 = 540, BOTTOM = H - M - CART - 14;
  pages.forEach((groups, pi) => {
    const lk = links ? (links[pi] = []) : null;
    let s = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${W} ${H}" width="${W}" height="${H}" class="vs-page"><rect width="${W}" height="${H}" fill="#fff"/>`;
    s += `<rect x="${M / 2}" y="${M / 2}" width="${W - M}" height="${H - M}" fill="none" stroke="#1F242B" stroke-width="1.6"/>`;
    let x = 90;
    if (pi === 0) {
      // arrivée : réseau, câble de branchement, compteur, disjoncteur de branchement, parafoudre, terre
      const ax = 90;
      s += text(ax, 34, 'Réseau ENEDIS', { size: 9, weight: 700 }) + text(ax, 46, pn.power, { size: 8 });
      s += line(ax, 52, ax, 66) + text(ax + 8, 62, pn.supply, { size: 7.5, anchor: 'start' });
      s += svgOps(BOARD.compteur, ax, 86, 1, 0, '#1F242B', 1.2) + text(ax + 16, 86, pn.meter, { size: 8, anchor: 'start' });
      s += line(ax, 106, ax, 126) + text(ax + 8, 120, pn.headCable, { size: 7.5, anchor: 'start' });
      s += svgOps(BOARD.agcp, ax, 146, 1, 0, '#1F242B', 1.2);
      s += text(ax + 14, 140, 'Disjoncteur de branchement', { size: 8, anchor: 'start', weight: 700 }) + text(ax + 14, 152, `${pn.mainAmps} A · ${pn.mainSens} mA (AGCP)`, { size: 8, anchor: 'start' });
      s += line(ax, 166, ax, BUS);
      if (pn.surge) s += line(ax, 196, ax - 40, 196) + svgOps(BOARD.parafoudre, ax - 40, 216, 0.8, 0, '#1F242B', 1.1) + text(ax - 40, 244, 'Parafoudre', { size: 7.5 });
      // terre
      s += line(40, BUS + 40, 40, BUS + 60) + text(32, BUS + 34, 'Barrette de terre', { size: 7.5, anchor: 'start' });
      s += svgOps(BOARD.terre, 40, BUS + 80, 1, 0, '#1F242B', 1.2) + text(32, BUS + 106, pn.earthCable, { size: 7, anchor: 'start' }) + text(32, BUS + 118, `Prise de terre ≤ ${pn.earthOhm} Ω`, { size: 7, anchor: 'start' });
      s += hit('earth', 20, BUS + 24, 150, 104, sel === 'earth');
      s += hit('main', ax - 60, 20, 230, 196, sel === 'main');
      x = 230;
      s += line(ax, BUS, x, BUS, 2.4);
    } else {
      if (!groups.folio || pages[pi - 1]?.folio === groups.folio) s += text(40, BUS - 8, `Suite de la page ${pi}`, { size: 8, anchor: 'start', color: '#7A828F' });
      else s += text(40, BUS - 8, `Alimentation : tableau, page 1`, { size: 8, anchor: 'start', color: '#7A828F' });
      x = 90; s += line(40, BUS, x, BUS, 2.4);
    }
    if (groups.folio) s += text(W - M - 14, 40, 'Folio : ' + groups.folio, { size: 15, anchor: 'end', weight: 700 });
    if (lk) { s += text(W - M - 14, 58, 'Voir : plan électrique · tableau · devis', { size: 8.5, anchor: 'end', color: '#3B82F5' }); lk.push({ x: W - M - 190, y: 49, w: 86, h: 12, href: '#vs-plan' }, { x: W - M - 100, y: 49, w: 40, h: 12, href: '#vs-tableau' }, { x: W - M - 54, y: 49, w: 40, h: 12, href: '#vs-devis' }); }
    for (const [r, cs] of groups) {
      const n = Math.max(cs.length, 1), gx = x + 10, gw = n * STEP;
      const rx = gx + gw / 2 - STEP / 2 + (n === 1 ? 0 : STEP / 2) - (n === 1 ? 0 : STEP / 2);
      const cx0 = gx + STEP / 2 - 10;
      s += line(x - 16, BUS, gx + gw, BUS, 2.4);
      if (r) {
        const ix = cx0;
        s += line(ix, BUS, ix, RCDY - 20) + svgOps(BOARD.differentiel, ix, RCDY, 1, 0, '#1F242B', 1.2) + line(ix, RCDY + 20, ix, SUB);
        s += text(ix + 14, RCDY - 8, r.name, { size: 8.5, anchor: 'start', weight: 700 }) + text(ix + 14, RCDY + 4, `${r.amps} A · ${r.sens} mA`, { size: 8, anchor: 'start' }) + text(ix + 14, RCDY + 15, `type ${r.type}`, { size: 8, anchor: 'start' });
        s += hit('rcd:' + r.id, ix - 34, BUS + 4, 120, SUB - BUS - 8, sel === 'rcd:' + r.id);
        if (lk) lk.push({ x: ix - 34, y: BUS + 4, w: 120, h: SUB - BUS - 8, href: '#vs-tableau' });
      } else {
        s += line(cx0, BUS, cx0, SUB, 1.2, '4 3') + text(cx0 + 8, RCDY, 'Sans différentiel', { size: 8, anchor: 'start', color: '#E5484D' });
      }
      s += line(cx0, SUB, cx0 + (cs.length - 1) * STEP, SUB, 1.8);
      cs.forEach((c, k) => {
        const cx = cx0 + k * STEP, on = sel === 'circuit:' + c.id;
        s += hit('circuit:' + c.id, cx - 30, SUB + 4, STEP - 8, BOTTOM - SUB - 4, on);
        s += line(cx, SUB, cx, BRK - 20) + svgOps(BOARD.disjoncteur, cx, BRK, 1, 0, '#1F242B', 1.2);
        s += text(cx + 12, BRK - 16, circuitRef(plan, c), { size: 9.5, anchor: 'start', weight: 800, color: '#3B82F5' });   // repère du tableau et du plan (v1.33)
        if (lk) lk.push({ x: cx + 10, y: BRK - 26, w: 26, h: 13, href: '#vs-plan' });
        s += text(cx + 12, BRK - 4, `${c.amps} A`, { size: 9, anchor: 'start', weight: 700 }) + text(cx + 12, BRK + 7, c.amps <= 2 ? 'C2' : 'C' + c.amps, { size: 7.5, anchor: 'start', color: '#7A828F' });
        s += line(cx, BRK + 20, cx, PT0 - 14);
        s += `<circle cx="${cx}" cy="${BRK + 30}" r="3" fill="${c.color || '#1F242B'}"/>`;
        const cut = (t, n) => (t.length > n ? t.slice(0, n - 1) + '…' : t);
        s += text(cx - 5, PT0 - 22, cableName(c), { size: 7.5, anchor: 'start', rot: -90 });
        s += text(cx + 11, PT0 - 22, cut(c.name, 24), { size: 9, anchor: 'start', rot: -90, weight: 700 });
        // les points du circuit, de haut en bas (resserrés s'il y en a beaucoup)
        const pts = pointsOf(plan, c), room = BOTTOM - PT0 + 12, tags = new Map(lampsOf(plan).map((l) => [l.id, l.tag]));
        const row = Math.max(22, Math.min(ROW, room / Math.max(pts.length, 1))), kk = Math.min(1, row / 32), rows = Math.floor(room / row);
        const shown = pts.length > rows ? pts.slice(0, rows - 1) : pts;
        shown.forEach((p, j) => {
          const py = PT0 + j * row, psel = 'pt:' + c.id + ':' + p.id, hh = 12 * kk;
          if (j) s += line(cx, py - row + hh, cx, py - hh);
          s += svgOps(p.sym?.ops || [], cx, py, kk, 180, '#1F242B', 1.2) + hit(psel, cx - 16, py - row / 2, 32, row, sel === psel);
          // repère des lampes (L1…) et, pour une commande, les lampes qu'elle allume (→ L1 L2)
          const ctl = p.sym?.kind === 'lightSwitch' ? p.controls.map((id) => tags.get(id)).filter(Boolean) : [];
          const lab = [tags.get(p.id) || '', p.count > 1 ? `×${p.count}` : '', ctl.length ? '→ ' + ctl.join(' ') : '', p.label || ''].filter(Boolean).join(' ');
          if (lab) s += text(cx + 14 * kk + 2, py + 3, cut(lab, 14), { size: 7, anchor: 'start', color: '#333B45' });
          s += text(cx - 14 * kk - 3, py + 3, circuitRef(plan, c).slice(1) + '.' + (j + 1), { size: 6.5, anchor: 'end', color: '#7A828F' });   // repère du point sur le plan
          if (lk && p.ref === 'item') lk.push({ x: cx - 16, y: py - row / 2, w: 32, h: row, href: '#vs-plan' });
        });
        if (pts.length > shown.length) s += text(cx, PT0 + shown.length * row, `+ ${pts.length - shown.length}`, { size: 9, weight: 700 });
        if (!pts.length) s += text(cx, PT0, 'vide', { size: 8, color: '#7A828F' });
      });
      x = gx + gw + 16;
    }
    s += cartouche({ ...info, date, folio: groups.folio }, pi + 1, pages.length, plan);
    out.push(s + '</svg>');
  });
  return out;
}

/**
 * Le dossier à imprimer (PDF), en A3 paysage : schéma unifilaire, plan électrique repéré, tableau, nomenclature et devis.
 * Renvois cliquables : repère Q3 du schéma → plan ; repère 3.2 du plan → page du schéma ; module du tableau → schéma.
 */
export function printHTML(plan, info = {}) {
  const date = info.date || new Date().toLocaleDateString('fr-FR');
  const schLinks = [], sch = schemaPages(plan, { ...info, date }, '', schLinks), pageOf = schemaPageOf(plan);
  const bp = bomPages(plan, info), total = sch.length + 2 + bp.length;
  const pages = sch.map((svg, k) => ({ id: 'vs-sch-' + (k + 1), svg, links: schLinks[k] || [] }));
  const extra = (id, kindTitle, make) => { const links = []; const body = make(links); pages.push({ id, links, svg: body + cartouche({ ...info, date, kindTitle, pageTotal: total }, pages.length + 1, total, plan) + '</svg>' }); };
  extra('vs-plan', 'PLAN ÉLECTRIQUE', (links) => planPage(plan, info, pageOf, links));
  extra('vs-tableau', 'TABLEAU ÉLECTRIQUE', (links) => panelPage(plan, info, pageOf, links));
  bp.forEach((b, k) => extra(k ? 'vs-devis-' + (k + 1) : 'vs-devis', 'NOMENCLATURE ET DEVIS', () => b));
  // les numéros de page du schéma tiennent compte des pages ajoutées
  for (const p of pages.slice(0, sch.length)) p.svg = p.svg.replace(/>(\d+) \/ (\d+)</, (m, a) => `>${a} / ${total}<`);
  const pct = (v, t) => (v / t * 100).toFixed(3) + '%';
  const body = pages.map((p) => `<div class="pg" id="${p.id}">${p.svg}${p.links.map((l) => `<a href="${l.href}" style="left:${pct(l.x, 1190)};top:${pct(l.y, 842)};width:${pct(l.w, 1190)};height:${pct(l.h, 842)}"><span>${l.href.slice(4)}</span></a>`).join('')}</div>`).join('\n');
  return `<!doctype html><html lang="fr"><head><meta charset="utf-8"><title>Dossier électrique — ${esc(plan.name)}</title>
<style>@page{size:A3 landscape;margin:0}body{margin:0}.pg{position:relative;width:420mm;height:297mm;overflow:hidden;page-break-after:always;break-after:page}.pg svg{display:block;width:100%;height:100%}
.pg a{position:absolute;display:block;color:transparent;font-size:1px;overflow:hidden}.pg a:hover{background:rgba(59,130,245,.12)}
@media screen{body{background:#888}.pg{width:100%;height:auto;aspect-ratio:1190/842;margin:0 0 12px;box-shadow:0 2px 8px rgba(0,0,0,.3);background:#fff}}</style></head>
<body>${body}</body></html>`;
}

const CSS = `.vsch{display:grid;grid-template-columns:210px 1fr 260px;height:100%;font:13px -apple-system,"Segoe UI",Helvetica,Arial,sans-serif;color:#1F242B;background:#F6F7F9}
.vsch *{box-sizing:border-box}.vsch-lib,.vsch-side{overflow:auto;padding:10px;background:#fff;border-right:1px solid #E3E6EB}.vsch-side{border-right:0;border-left:1px solid #E3E6EB}
.vsch h4{margin:14px 0 6px;font-size:13px;font-weight:600;color:#1F242B}.vsch h3{margin:0 0 8px;font-size:15px}
.vsch-sym{display:flex;align-items:center;gap:8px;width:100%;border:0;background:none;padding:3px 4px;border-radius:6px;cursor:pointer;text-align:left;font:inherit;font-size:12px;color:#1F242B}
.vsch-sym:hover{background:#EEF4FF}.vsch-sym svg{flex:none;color:#1F242B}
.vsch-main{display:flex;flex-direction:column;min-width:0}.vsch-bar{display:flex;flex-wrap:wrap;gap:6px;padding:8px 10px;background:#fff;border-bottom:1px solid #E3E6EB}
.vsch button.b{border:1px solid #D5D9E0;background:#fff;border-radius:7px;padding:5px 10px;font:inherit;font-size:12.5px;cursor:pointer;color:#1F242B}.vsch button.b:hover{background:#F0F2F5}
.vsch button.p{background:#0071E3;border-color:#0071E3;color:#fff}.vsch button.d{color:#C62828}
.vsch-warn{padding:6px 12px;font-size:12px;color:#A15C00;background:#FFF8E6;border-bottom:1px solid #F3E2B5}.vsch-warn.ok{color:#2E7D32;background:#EEF8EF;border-color:#CFE8D1}
.vsch-pages{flex:1;overflow:auto;padding:14px}.vsch-pages svg{display:block;width:100%;min-width:1250px;height:auto;max-width:1500px;margin:0 auto 14px;box-shadow:0 2px 10px rgba(0,0,0,.12);background:#fff}
.vsch-pages svg *{pointer-events:none}.vsch-pages svg .vs-hit{pointer-events:all;fill:transparent;stroke:none;cursor:pointer}.vs-hit:hover{fill:rgba(59,130,245,.07)}.vs-hit.on{fill:rgba(59,130,245,.13);stroke:#3B82F5;stroke-width:1}
.vsch label{display:block;font-size:11.5px;color:#6E6E73;margin:8px 0 3px}.vsch input,.vsch select{width:100%;padding:5px 7px;border:1px solid #D5D9E0;border-radius:6px;font:inherit;font-size:13px;background:#fff}
.vsch .row{display:flex;gap:6px;margin-top:10px;flex-wrap:wrap}.vsch .muted{color:#6E6E73;font-size:12px}.vsch ul{margin:6px 0;padding-left:16px;font-size:12px}
.vsch-tabs{display:flex;gap:2px;padding:6px 10px 0;background:#fff;border-bottom:1px solid #E3E6EB}.vsch-tabs button{border:0;background:none;padding:7px 12px;font:inherit;font-size:12.5px;cursor:pointer;color:#5A6270;border-bottom:2px solid transparent}.vsch-tabs button.on{color:#1F242B;font-weight:600;border-bottom-color:#0071E3}
.vsch-card{background:#fff;border-radius:10px;box-shadow:0 2px 10px rgba(0,0,0,.08);padding:14px;max-width:1200px;margin:0 auto 14px}.vsch-card svg{min-width:0!important;box-shadow:none!important;margin:0!important;max-width:none!important}
.vsch-t{width:100%;border-collapse:collapse;margin:10px 0;font-size:12.5px}.vsch-t th{text-align:left;font-size:12px;color:#6E6E73;font-weight:600;border-bottom:1px solid #E3E6EB;padding:5px 6px}.vsch-t td{padding:4px 6px;border-bottom:1px solid #F0F2F5}.vsch-t tr[data-sel]{cursor:pointer}.vsch-t tr[data-sel]:hover,.vsch-t tr.on{background:#EEF4FF}
.vsch-t tr.cat td{font-weight:700;background:#F6F7F9;font-size:11.5px}.vsch-t tr.tot td{font-weight:700;border:0}.vsch-t tr.big td{font-size:14px}.vsch-t input{padding:3px 5px}.vsch .dot{display:inline-block;width:9px;height:9px;border-radius:50%;margin-right:5px}.vs-planview.placing{cursor:crosshair}.vs-planview.placing *{pointer-events:none}
.vsch .pt{display:flex;align-items:center;gap:6px;font-size:12px;margin:2px 0}.vsch .pt span{flex:1}.vsch .pt button{border:0;background:none;color:#C62828;cursor:pointer;font-size:14px}
.vsch :focus-visible{outline:3px solid #94C4FC;outline-offset:1px}
@media (prefers-color-scheme:dark){
.vsch{color:#F5F5F7;background:#1C1C1E}.vsch-lib,.vsch-side,.vsch-bar,.vsch-tabs{background:#2C2C2E;border-color:#38383A}.vsch-side{border-left-color:#38383A}.vsch-lib{border-right-color:#38383A}
.vsch h4,.vsch-sym,.vsch-sym svg,.vsch-tabs button.on{color:#F5F5F7}.vsch label,.vsch .muted,.vsch-t th,.vsch-tabs button{color:#98989D}
.vsch-sym:hover,.vsch-t tr[data-sel]:hover,.vsch-t tr.on{background:rgba(10,132,255,.2)}
.vsch button.b{background:#3A3A3C;border-color:#48484A;color:#F5F5F7}.vsch button.b:hover{background:#48484A}.vsch button.d{color:#FF6961}
.vsch input,.vsch select{background:#1C1C1E;border-color:#48484A;color:#F5F5F7}
.vsch-card{background:#F5F5F7;color:#1F242B}.vsch-card .vsch-t th,.vsch-card label,.vsch-card .muted{color:#6E6E73}.vsch-card .vsch-t tr.cat td{background:#EBEBF0}.vsch-card input,.vsch-card select,.vsch-card button.b{background:#fff;border-color:#D5D9E0;color:#1F242B}
.vsch-warn{color:#FFB340;background:#3A2E12;border-color:#5A4518}.vsch-warn.ok{color:#30D158;background:#123A1E;border-color:#1E5A2E}
.vsch-pages svg,.vsch-card{filter:brightness(.94)}}`;

/**
 * Monte l'éditeur dans `el`. opts : { plan, info, edit(fn) ou onChange(plan), onPropose(), getPlan(), onPrint(html) }.
 * Avec edit, l'appli applique chaque modification (annulation) ; sinon le plan est modifié sur place puis onChange.
 */
export function mountSchema(el, opts) {
  let plan = opts.plan, sel = 'main', view = 'schema', filter = '', placing = false;
  if (!document.getElementById('vsch-css')) { const st = document.createElement('style'); st.id = 'vsch-css'; st.textContent = CSS; document.head.append(st); }
  el.innerHTML = '';
  const root = document.createElement('div'); root.className = 'vsch'; el.append(root);
  // opts.edit(fn) : l'appli fait la modification (pour pouvoir l'annuler) ; sinon on modifie le plan ici.
  const edit = (fn) => {
    if (opts.edit) opts.edit((p) => { plan = p; fn(p); });
    else { fn(plan); opts.onChange?.(plan); }
    render();
  };
  const circuit = (id) => (plan.circuits || []).find((c) => c.id === id);
  const rcd = (id) => panelOf(plan).rcds.find((r) => r.id === id);

  function addCircuit(kind, sym) {
    edit((p) => {
      p.circuits = p.circuits || [];
      const used = new Set(p.circuits.map((c) => c.color));
      const amps = sym?.amps || (kind === 'eclairage' ? 10 : kind === 'prises' ? 20 : 20);
      const n = p.circuits.filter((c) => c.kind === kind).length + 1;
      const c = { id: uidS(), name: sym ? sym.name : `${kindName(kind)} ${n}`, kind, amps, color: COLORS.find((x) => !used.has(x)) || COLORS[p.circuits.length % COLORS.length], section: sectionFor(amps), extras: [] };
      const from = sel.startsWith('circuit:') || sel.startsWith('pt:') ? circuit(sel.split(':')[1]) : null;
      if (from?.folio) c.folio = from.folio;   // même pièce que le circuit choisi
      if (sym) c.extras.push({ id: uidS(), symbol: sym.id, label: '' });
      p.circuits.push(c);
      ensurePanel(p);
      sel = 'circuit:' + c.id;
    });
  }
  function addSymbol(id) {
    const s = symbol(id); if (!s) return;
    if (s.weak) { alert('Les prises RJ45 et TV sont des courants faibles : elles ne vont pas sur le tableau électrique. Pose-les sur le plan.'); return; }
    if (s.group === 'Circuits spécialisés') { addCircuit('specialise', s); return; }
    let c = sel.startsWith('circuit:') || sel.startsWith('pt:') ? circuit(sel.split(':')[1]) : null;
    const want = s.kind === 'outlet' ? 'prises' : 'eclairage';
    if (!c || c.kind !== want) c = (plan.circuits || []).find((x) => x.kind === want && countPoints(plan, x) < maxPoints(x));
    if (!c) { addCircuit(want); c = circuit(sel.split(':')[1]); }
    edit(() => { c.extras = c.extras || []; c.extras.push({ id: uidS(), symbol: s.id, label: '' }); sel = 'circuit:' + c.id; });
  }

  function lib() {
    let h = '<h3>Symboles électriques</h3><div class="muted">Clique : ajouté au circuit choisi (un circuit spécialisé pour un appareil).</div>';
    for (const g of GROUPS) {
      h += `<h4>${esc(g)}</h4>`;
      for (const s of SYMBOLS.filter((x) => x.group === g)) h += `<button class="vsch-sym" data-add="${s.id}" title="${esc(s.name)}">${iconSVG(s.id, 26)}<span>${esc(s.name)}</span></button>`;
    }
    return h;
  }
  const opt = (list, v) => list.map(([k, l]) => `<option value="${esc(k)}"${String(k) === String(v) ? ' selected' : ''}>${esc(l)}</option>`).join('');
  // les lampes qu'allume un interrupteur (un va-et-vient, un double… peut en allumer plusieurs)
  function ctlBoxes(p) {
    const lamps = lampsOf(plan);
    if (!lamps.length) return '<label>Allume</label><div class="muted">Aucune lampe : ajoute un point lumineux ou un spot.</div>';
    return '<label>Allume</label>' + lamps.map((l) => `<div class="pt"><input type="checkbox" style="width:auto" data-f="pt.ctl" data-lamp="${esc(l.id)}" ${p.controls.includes(l.id) ? 'checked' : ''}><span><b>${l.tag}</b> ${esc(l.sym?.name || 'Lampe')}${l.label ? ' · ' + esc(l.label) : ''}${l.circuit ? ' <span class="muted">(' + esc(l.circuit.name) + ')</span>' : ''}</span></div>`).join('');
  }
  function side() {
    const pn = panelOf(plan);
    if (sel === 'main') return `<h3>Arrivée et tableau</h3>
      <label>Alimentation</label><input data-f="panel.power" value="${esc(pn.power)}">
      <label>Câble de branchement</label><input data-f="panel.supply" value="${esc(pn.supply)}">
      <label>Compteur</label><input data-f="panel.meter" value="${esc(pn.meter)}">
      <label>Câble compteur → disjoncteur</label><input data-f="panel.headCable" value="${esc(pn.headCable)}">
      <label>Disjoncteur de branchement (calibre)</label><select data-f="panel.mainAmps" data-n>${opt([15, 30, 45, 60, 90].map((a) => [a, a + ' A']), pn.mainAmps)}</select>
      <label>Sensibilité</label><select data-f="panel.mainSens" data-n>${opt([[500, '500 mA'], [300, '300 mA']], pn.mainSens)}</select>
      <label><input type="checkbox" data-f="panel.surge" ${pn.surge ? 'checked' : ''} style="width:auto"> Parafoudre</label>
      <label>Folios</label><select data-f="panel.folios">${opt([['auto', 'À la suite (un seul folio si tout tient)'], ['piece', 'Un folio par pièce']], pn.folios)}</select>
      <label>Pose des câbles (par défaut)</label><select data-f="panel.mode">${opt(MODES, pn.mode)}</select>
      <label>Tableau : modules par rangée</label><select data-f="panel.rowSize" data-n>${opt(ROW_SIZES.map((n) => [n, n + ' modules de 18 mm']), pn.rowSize)}</select>
      <div class="row"><button class="b" data-act="place">${pn.pos ? 'Déplacer le tableau sur le plan' : 'Placer le tableau sur le plan'}</button></div>
      <div class="muted">Clique sur un différentiel, un circuit ou un symbole du schéma pour le modifier.</div>`;
    if (sel === 'earth') return `<h3>Terre</h3>
      <label>Conducteur de terre</label><input data-f="panel.earthCable" value="${esc(pn.earthCable)}">
      <label>Résistance de la prise de terre (Ω)</label><input type="number" data-f="panel.earthOhm" data-n value="${pn.earthOhm}">
      <div class="muted">Avec des différentiels 30 mA, la terre doit faire 100 Ω au plus (NF C 15-100).</div>`;
    if (sel.startsWith('rcd:')) {
      const r = rcd(sel.slice(4)); if (!r) return '';
      const n = (plan.circuits || []).filter((c) => c.rcd === r.id).length;
      return `<h3>Interrupteur différentiel</h3>
        <label>Nom</label><input data-f="rcd.name" value="${esc(r.name)}">
        <label>Calibre</label><select data-f="rcd.amps" data-n>${opt([25, 40, 63].map((a) => [a, a + ' A']), r.amps)}</select>
        <label>Type</label><select data-f="rcd.type">${opt([['AC', 'AC'], ['A', 'A (plaque, lave-linge, borne VE)'], ['F', 'F']], r.type)}</select>
        <label>Sensibilité</label><select data-f="rcd.sens" data-n>${opt([[30, '30 mA'], [300, '300 mA']], r.sens)}</select>
        <div class="muted">${n} circuit${n > 1 ? 's' : ''} (8 au plus).</div>
        <div class="row"><button class="b d" data-act="del-rcd">Supprimer ce différentiel</button></div>`;
    }
    if (sel.startsWith('circuit:') || sel.startsWith('pt:')) {
      const [, cid, pid] = sel.split(':'); const c = circuit(cid); if (!c) return '';
      let h = '';
      if (pid) {
        const p = pointsOf(plan, c).find((x) => x.id === pid);
        if (p) {
          const kind = p.sym?.kind;
          h += `<h3>${esc(p.sym?.name || 'Symbole')}</h3><div class="muted">${p.ref === 'item' ? 'Posé sur le plan.' : 'Ajouté dans le schéma.'}</div>
            <label>Symbole</label><select data-f="pt.symbol">${opt(SYMBOLS.filter((s) => p.ref === 'extra' || s.kind === kind).map((s) => [s.id, s.name]), p.sym?.id)}</select>
            <label>Repère (pièce…)</label><input data-f="pt.label" value="${esc(p.label)}">
            ${p.ref === 'extra' ? `<label>Nombre</label><input type="number" min="1" data-f="pt.count" data-n value="${p.count || 1}">` : ''}
            ${kind === 'lightSwitch' ? ctlBoxes(p) : ''}
            <label>Circuit</label><select data-f="pt.circuit">${opt((plan.circuits || []).map((x) => [x.id, x.name]), c.id)}</select>
            <div class="row"><button class="b d" data-act="del-pt">${p.ref === 'item' ? 'Retirer du circuit' : 'Supprimer'}</button></div><hr style="border:0;border-top:1px solid #E3E6EB;margin:14px 0">`;
        }
      }
      const rcds = panelOf(plan).rcds;
      h += `<h3>Circuit</h3>
        <label>Nom</label><input data-f="c.name" value="${esc(c.name)}">
        <label>Pièce (folio)</label><input data-f="c.folio" value="${esc(c.folio || '')}" list="vsch-folios" placeholder="ex. Chambre"><datalist id="vsch-folios">${foliosOf(plan).filter((f) => f !== 'Autres').map((f) => `<option value="${esc(f)}">`).join('')}</datalist>
        <label>Type</label><select data-f="c.kind">${opt(KINDS, c.kind)}</select>
        <label>Disjoncteur</label><select data-f="c.amps" data-n>${opt(AMPS.map((a) => [a, a + ' A']), c.amps)}</select>
        <label>Câble (section en mm²)</label><select data-f="c.section" data-n>${opt(SECTIONS.map((a) => [a, cableName({ section: a })]), c.section || sectionFor(c.amps))}</select>
        <label>Différentiel</label><select data-f="c.rcd">${opt(rcds.map((r) => [r.id, `${r.name} (${r.amps} A, type ${r.type})`]), c.rcd)}</select>
        <label>Pose du câble</label><select data-f="c.mode">${opt([['', 'Comme le tableau (' + modeName(panelOf(plan).mode) + ')'], ...MODES], c.mode || '')}</select>
        <div class="muted">Repère ${circuitRef(plan, c)} · câble ${(() => { const r = cableRuns(plan).find((x) => x.c.id === c.id); return r && r.length ? fr(r.length) + ' m' + (r.estimated ? ` (dont ${r.estimated} point${r.estimated > 1 ? 's' : ''} sans place sur le plan, estimé)` : '') : '—'; })()}</div>
        <div class="muted">${countPoints(plan, c)} point${countPoints(plan, c) > 1 ? 's' : ''} sur ${maxPoints(c)} au plus.</div>
        <div class="row"><button class="b" data-act="left">◀</button><button class="b" data-act="right">▶</button><button class="b d" data-act="del-circuit">Supprimer le circuit</button></div>`;
      return h;
    }
    return '';
  }

  // les autres vues (v1.33) : plan et câbles, tableau, nomenclature et devis
  function mainView() {
    if (view === 'schema') return schemaPages(plan, opts.info || {}, sel).join('');
    if (view === 'plan') {
      const runs = cableRuns(plan), pn = panelOf(plan), all = runs.reduce((n, r) => n + r.length, 0);
      if (!(plan.walls || []).length) return '<div class="vsch-card">Dessine d\'abord les murs du plan : les longueurs de câble se calculent sur la place des prises, lampes et interrupteurs.</div>';
      return `<div class="vsch-card"><div class="row" style="margin:0 0 8px;align-items:center">
          <b style="flex:1">Plan électrique repéré${placing ? ' — <span style="color:#D9480F">clique sur le plan pour poser le tableau</span>' : ''}</b>
          <select data-local="filter" style="width:auto">${opt([['', 'Tous les circuits'], ...(plan.circuits || []).map((c) => [c.id, circuitRef(plan, c) + ' · ' + c.name])], filter)}</select>
          <button class="b" data-act="place">${pn.pos ? 'Déplacer le tableau' : 'Placer le tableau'}</button></div>
        <svg viewBox="0 0 1000 620" class="vs-planview${placing ? ' placing' : ''}" style="width:100%;height:auto;background:#fff;border:1px solid #E3E6EB;border-radius:8px">${planSVG(plan, { w: 1000, h: 620, sel, filter, hits: true })}</svg>
        ${pn.pos ? '' : '<div class="muted" style="margin-top:6px">Le tableau n\'est pas encore placé : Volum le met au début du premier mur. Place-le pour des longueurs justes.</div>'}
        <table class="vsch-t"><tr><th>Repère</th><th>Circuit</th><th>Pose</th><th>Points</th><th>Câble</th><th style="text-align:right">Longueur</th></tr>
        ${runs.map((r) => `<tr data-sel="circuit:${r.c.id}" class="${sel === 'circuit:' + r.c.id ? 'on' : ''}"><td><span class="dot" style="background:${esc(r.c.color)}"></span><b>${r.ref}</b></td><td>${esc(r.c.name)}</td><td>${esc(modeName(r.mode))}</td><td>${r.placed}${r.estimated ? ` + ${r.estimated} estimé${r.estimated > 1 ? 's' : ''}` : ''}</td><td>${cableName(r.c)}</td><td style="text-align:right"><b>${r.length ? fr(r.length) + ' m' : '—'}</b></td></tr>`).join('')}
        <tr><td></td><td colspan="4"><b>Total</b> (marge de pose et 30 cm par boîte compris)</td><td style="text-align:right"><b>${fr(all)} m</b></td></tr></table>
        <div class="muted">Calcul : du tableau au point le plus proche, puis de point en point, à angle droit le long des murs ; par le plafond pour l'éclairage, par le sol ou la plinthe pour les prises, avec la hauteur de chaque élément (comme dans la 3D).</div></div>`;
    }
    if (view === 'panel') {
      const L = panelLayout(plan);
      return `<div class="vsch-card"><b>Tableau électrique</b> <span class="muted">— ${L.rows.length} rangée${L.rows.length > 1 ? 's' : ''} de ${L.size} modules de 18 mm · ${L.used} utilisés · ${L.free} libres (réserve ≥ 20 %)</span>
        <div style="margin-top:10px;overflow:auto">${panelSVG(plan, sel).replace('<svg ', `<svg style="width:100%;max-width:${panelLayout(plan).size * 34 + 60}px;height:auto" `)}</div>
        <div class="muted">Mêmes repères que le schéma : clique un module pour le modifier. Chaque différentiel commence sa rangée, avec son peigne.</div></div>`;
    }
    const lines = bom(plan), t = totals(plan, lines), pn = panelOf(plan);
    let cat = '';
    return `<div class="vsch-card"><div class="row" style="margin:0 0 8px;align-items:center"><b style="flex:1">Nomenclature et devis</b>
        <label style="margin:0">TVA</label><select data-f="panel.vat" data-n style="width:auto">${opt(VATS, pn.vat)}</select>
        <label style="margin:0">Taux horaire</label><input type="number" data-f="panel.rate" data-n value="${pn.rate}" style="width:70px"> €/h
        <button class="b" data-act="csv">Exporter (tableur)</button></div>
      <table class="vsch-t"><tr><th>Désignation</th><th style="text-align:right">Qté</th><th>Unité</th><th style="text-align:right">PU HT</th><th style="text-align:right">Total HT</th></tr>
      ${lines.map((l) => { const head = l.cat !== cat ? `<tr class="cat"><td colspan="5">${esc(l.cat)}</td></tr>` : ''; cat = l.cat; return head + `<tr><td>${esc(l.name)}</td><td style="text-align:right">${fr(l.qty)}</td><td>${l.unit}</td><td style="text-align:right"><input type="number" step="0.01" data-f="price" data-key="${esc(l.key)}" value="${Math.round(l.pu * 100) / 100}" style="width:80px;text-align:right"></td><td style="text-align:right">${eur(l.qty * l.pu)}</td></tr>`; }).join('')}
      <tr class="tot"><td colspan="4">Total HT</td><td style="text-align:right">${eur(t.ht)}</td></tr>
      <tr class="tot"><td colspan="4">TVA ${fr(t.vat)} %</td><td style="text-align:right">${eur(t.tva)}</td></tr>
      <tr class="tot big"><td colspan="4">Total TTC</td><td style="text-align:right">${eur(t.ttc)}</td></tr></table>
      <div class="muted">Prix indicatifs : change un prix et il est gardé dans le projet. Câbles et conduits : longueurs de l'onglet « Plan et câbles ».</div></div>`;
  }

  function render() {
    const warns = checkSchema(plan);
    root.innerHTML = `<div class="vsch-lib">${lib()}</div>
      <div class="vsch-main"><div class="vsch-bar">
        <button class="b" data-act="add-light">+ Circuit éclairage</button><button class="b" data-act="add-plugs">+ Circuit prises</button>
        <button class="b" data-act="add-rcd">+ Différentiel</button>${opts.onPropose ? '<button class="b" data-act="propose">Proposer depuis le plan</button>' : ''}
        <span style="flex:1"></span><button class="b p" data-act="print">Imprimer / PDF (dossier)</button></div>
        <div class="vsch-tabs">${[['schema', 'Schéma unifilaire'], ['plan', 'Plan et câbles'], ['panel', 'Tableau'], ['bom', 'Nomenclature et devis']].map(([k, l]) => `<button data-view="${k}" class="${view === k ? 'on' : ''}">${l}</button>`).join('')}</div>
        <div class="vsch-warn${warns.length ? '' : ' ok'}">${warns.length ? '⚠︎ ' + warns.map(esc).join(' · ') : '✓ Conforme aux règles vérifiées par Volum (NF C 15-100).'}</div>
        <div class="vsch-pages">${mainView()}</div></div>
      <div class="vsch-side">${side()}</div>`;
  }

  root.addEventListener('click', (e) => {
    if (placing && e.target.closest('.vs-planview')) {
      const svg = e.target.closest('.vs-planview'), g = svg.querySelector('.vs-plan'), pt = svg.createSVGPoint();
      pt.x = e.clientX; pt.y = e.clientY;
      const q = pt.matrixTransform(svg.getScreenCTM().inverse()), at = planCoords(g, q.x, q.y, plan);
      placing = false;
      edit((p) => { p.panel = { ...panelOf(p), ...(p.panel || {}) }; p.panel.pos = at; });
      return;
    }
    const v = e.target.closest('[data-view]'); if (v) { view = v.dataset.view; placing = false; render(); return; }
    const t = e.target.closest('[data-add],[data-act],[data-sel]'); if (!t) return;
    if (t.dataset.add) { addSymbol(t.dataset.add); return; }
    if (t.dataset.sel) { sel = t.dataset.sel; render(); return; }
    const a = t.dataset.act;
    if (a === 'place') { view = 'plan'; placing = !placing; render(); return; }
    if (a === 'csv') { const csv = bomCSV(plan), name = `Devis électricité — ${plan.name || 'plan'}.csv`; if (opts.onSave) opts.onSave(name, csv); else { const u = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' })); const l = document.createElement('a'); l.href = u; l.download = name; l.click(); setTimeout(() => URL.revokeObjectURL(u), 2000); } return; }
    if (a === 'add-light') addCircuit('eclairage');
    else if (a === 'add-plugs') addCircuit('prises');
    else if (a === 'add-rcd') edit((p) => { ensurePanel(p); const r = { id: uidS(), name: `ID ${p.panel.rcds.length + 1}`, amps: 40, type: 'AC', sens: 30 }; p.panel.rcds.push(r); sel = 'rcd:' + r.id; });
    else if (a === 'propose') { opts.onPropose(); if (opts.getPlan) plan = opts.getPlan(); else ensurePanel(plan); sel = 'main'; render(); }
    else if (a === 'print') { const html = printHTML(plan, { ...(opts.info || {}) }); if (opts.onPrint) opts.onPrint(html); else { const w = window.open('', '_blank'); if (w) { w.document.write(html); w.document.close(); setTimeout(() => w.print(), 400); } } }
    else if (a === 'del-rcd') edit((p) => { const id = sel.slice(4); p.panel.rcds = p.panel.rcds.filter((r) => r.id !== id); for (const c of p.circuits || []) if (c.rcd === id) delete c.rcd; ensurePanel(p); sel = 'main'; });
    else if (a === 'del-circuit' || a === 'left' || a === 'right') {
      const id = sel.split(':')[1];
      edit((p) => {
        const k = p.circuits.findIndex((c) => c.id === id); if (k < 0) return;
        if (a === 'del-circuit') { p.circuits.splice(k, 1); for (const i of p.items || []) if (i.circuit === id) delete i.circuit; sel = 'main'; return; }
        const j = k + (a === 'left' ? -1 : 1); if (j < 0 || j >= p.circuits.length) return;
        [p.circuits[k], p.circuits[j]] = [p.circuits[j], p.circuits[k]];
      });
    } else if (a === 'del-pt') {
      const [, cid, pid] = sel.split(':');
      edit((p) => { const c = p.circuits.find((x) => x.id === cid); if (c) c.extras = (c.extras || []).filter((x) => x.id !== pid);
        if (!(p.items || []).some((i) => i.id === pid)) for (const o of [...(p.items || []), ...(p.circuits || []).flatMap((x) => x.extras || [])]) if (o.controls) o.controls = o.controls.filter((x) => x !== pid); const it = (p.items || []).find((i) => i.id === pid); if (it) delete it.circuit; sel = 'circuit:' + cid; });
    }
  });
  root.addEventListener('change', (e) => {
    if (e.target.dataset?.local === 'filter') { filter = e.target.value; render(); return; }
    const f = e.target.dataset?.f; if (!f) return;
    if (f === 'price') { const key = e.target.dataset.key, v = parseFloat(String(e.target.value).replace(',', '.')); edit((p) => { p.panel = { ...panelOf(p), ...(p.panel || {}) }; p.panel.prices = { ...(p.panel.prices || {}) }; if (isFinite(v)) p.panel.prices[key] = v; else delete p.panel.prices[key]; }); return; }
    let v = e.target.type === 'checkbox' ? e.target.checked : e.target.value;
    if (e.target.dataset.n !== undefined) v = parseFloat(String(v).replace(',', '.')) || 0;
    const [scope, key] = f.split('.');
    edit((p) => {
      if (scope === 'panel') { p.panel = { ...panelOf(p), ...(p.panel || {}) }; p.panel[key] = v; }
      else if (scope === 'rcd') { const r = (p.panel?.rcds || []).find((x) => x.id === sel.slice(4)); if (r) r[key] = v; }
      else if (scope === 'c') {
        const c = p.circuits.find((x) => x.id === sel.split(':')[1]); if (!c) return;
        if ((key === 'folio' || key === 'mode') && !String(v).trim()) delete c[key]; else c[key] = String(v).trim && key === 'folio' ? String(v).trim() : v;
        if (key === 'amps') c.section = Math.max(c.section || 0, sectionFor(v)) === (c.section || 0) && (c.section || 0) >= sectionFor(v) ? c.section : sectionFor(v);
      } else if (scope === 'pt') {
        const [, cid, pid] = sel.split(':'); const c = p.circuits.find((x) => x.id === cid); if (!c) return;
        const ex = (c.extras || []).find((x) => x.id === pid), it = (p.items || []).find((i) => i.id === pid);
        const target = ex || it; if (!target) return;
        if (key === 'ctl') {
          const id = e.target.dataset.lamp, set = new Set(target.controls || []);
          if (v) set.add(id); else set.delete(id);
          target.controls = [...set];
        } else if (key === 'circuit') {
          if (ex) { c.extras = c.extras.filter((x) => x !== ex); const d = p.circuits.find((x) => x.id === v); if (d) { d.extras = d.extras || []; d.extras.push(ex); } }
          else it.circuit = v;
          sel = 'pt:' + v + ':' + pid;
        } else if (key === 'symbol') target.symbol = v;
        else if (key === 'count') target.count = Math.max(1, Math.round(v));
        else if (v) target[key] = v; else delete target[key];
      }
    });
  });
  render();
  return { refresh(p) { if (p) plan = p; render(); }, select(s) { sel = s; render(); } };
}
