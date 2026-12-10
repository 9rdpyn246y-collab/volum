// Dossier PDF de pro (même mise en page que l'app Mac, Sources/PdfExport.swift) :
// page de garde, légende et nomenclature, puis pour chaque plan choisi le plan de la maison et / ou le plan électrique,
// à l'échelle (1/20 à 1/200) si le plan tient sur la page. Cadre avec repères et cartouche sur chaque page.
import { renderPrint, PAL } from './plan.js';
import { findRooms, centroid } from './model.js';
import { USAGES, usageOf, isSpot } from './norms.js';
import * as Elec from './electric.js';
import * as Sym from './symbols.js';
import { levelName } from './building.js';

export const SCALES = [0, 20, 50, 100, 200];
export const SCALE_LABELS = ['Ajustée à la page', '1/20', '1/50', '1/100', '1/200'];

let jsPDFReady = null;
function loadJsPDF() {
  if (window.jspdf) return Promise.resolve(window.jspdf.jsPDF);
  jsPDFReady ||= new Promise((ok, ko) => {
    const s = document.createElement('script');
    s.src = new URL('../vendor/jspdf.umd.min.js', import.meta.url).href;
    s.onload = () => ok(window.jspdf.jsPDF); s.onerror = () => ko(new Error('jsPDF introuvable'));
    document.head.append(s);
  });
  return jsPDFReady;
}

export const planLabel = (p) => (p.level != null ? `${p.name} (${levelName(p.level)})` : p.name);
const today = () => new Date().toLocaleDateString('fr-FR');
const rgb = (hex) => { const v = parseInt(hex.slice(1), 16); return [(v >> 16) & 255, (v >> 8) & 255, v & 255]; };
const fr2 = (v) => v.toFixed(2).replace('.', ',');

/**
 * opts : { plans: [plan], content: 0 maison | 1 électrique | 2 les deux, scale: index de SCALES, a3, landscape,
 *          cover, legend, info: { titre, client, adresse, auteur, indice, modification }, projectName, image (dataURL 3D) }
 * Rend un Blob PDF.
 */
export async function makeDossier(opts) {
  const jsPDF = await loadJsPDF();
  const short = opts.a3 ? 842 : 595, long = opts.a3 ? 1191 : 842;
  const W = opts.landscape ? long : short, H = opts.landscape ? short : long;
  const doc = new jsPDF({ unit: 'pt', format: [W, H], orientation: opts.landscape ? 'landscape' : 'portrait', compress: true });
  const info = opts.info || {};
  const title = info.titre || opts.projectName || 'Projet';
  const M = 20, BAND = 12, BLOCK = 62;
  const area = { x: M + 6, y: M + BAND + 6, w: W - 2 * M - 12, h: H - 2 * M - BAND - BLOCK - 12 };

  const pages = [];
  if (opts.cover) pages.push({ kind: 'cover' });
  if (opts.legend) pages.push({ kind: 'legend' });
  for (const p of opts.plans) {
    if (opts.content !== 1) pages.push({ kind: 'plan', plan: p, electric: false });
    if (opts.content >= 1) pages.push({ kind: 'plan', plan: p, electric: true });
  }
  if (opts.elevations && opts.plans[0]) { pages.push({ kind: 'facades', plan: opts.plans[0] }); pages.push({ kind: 'coupe', plan: opts.plans[0] }); }
  const EV = opts.elevations ? await import('./elevation.js') : null;
  const pageTitle = (pg) => pg.kind === 'cover' ? 'Page de garde' : pg.kind === 'legend' ? 'Légende et nomenclature'
    : pg.kind === 'facades' ? 'Façades' : pg.kind === 'coupe' ? 'Coupe A-A'
    : (pg.electric ? 'Plan électrique — ' : 'Plan — ') + planLabel(pg.plan);

  // ---- petits outils ----
  const font = (size, style = 'normal', color = PAL.text) => { doc.setFont('helvetica', style); doc.setFontSize(size); doc.setTextColor(...rgb(color)); };
  const fit = (t, maxW) => { let s = String(t ?? ''); if (!maxW) return s; while (s.length > 3 && doc.getTextWidth(s) > maxW) s = s.slice(0, -2) + '…'; return s; };
  const text = (t, x, y, size, style, color, maxW) => { font(size, style, color); doc.text(fit(t, maxW), x, y, { baseline: 'top' }); };
  const line = (x1, y1, x2, y2, w = 0.5, c = PAL.ink) => { doc.setLineWidth(w); doc.setDrawColor(...rgb(c)); doc.line(x1, y1, x2, y2); };
  const fillRect = (x, y, w, h, c) => { doc.setFillColor(...rgb(c)); doc.rect(x, y, w, h, 'F'); };

  function frame() {
    line(M, M, W - M, M, 1); line(W - M, M, W - M, H - M, 1); line(W - M, H - M, M, H - M, 1); line(M, H - M, M, M, 1);
    line(M, M + BAND, W - M, M + BAND);
    const cols = opts.a3 ? 12 : 8, cw = (W - 2 * M) / cols;
    for (let k = 0; k < cols; k++) {
      if (k) line(M + cw * k, M, M + cw * k, M + BAND);
      font(7, 'normal', PAL.dim); doc.text(String(k + 1), M + cw * (k + 0.5), M + 2.5, { baseline: 'top', align: 'center' });
    }
  }

  function titleBlock(pg, n, used) {
    const top = H - M - BLOCK, bottom = H - M, full = W - 2 * M;
    line(M, top, W - M, top, 1);
    const widths = [0.24, 0.30, 0.21, 0.15, 0.10].map((f) => f * full);
    const xs = [M]; for (const w of widths) xs.push(xs[xs.length - 1] + w);
    for (const x of xs.slice(1, -1)) line(x, top, x, bottom);
    const rowH = BLOCK / 4, c0 = xs[0], c0w = widths[0], sub = [c0w * 0.16, c0w * 0.56, c0w * 0.28];
    for (let r = 1; r < 4; r++) line(c0, top + rowH * r, c0 + c0w, top + rowH * r, 0.3, PAL.dim);
    line(c0 + sub[0], top, c0 + sub[0], bottom, 0.3, PAL.dim); line(c0 + sub[0] + sub[1], top, c0 + sub[0] + sub[1], bottom, 0.3, PAL.dim);
    text('Ind.', c0 + 3, top + 4, 7, 'bold'); text('Modification', c0 + sub[0] + 3, top + 4, 7, 'bold'); text('Date', c0 + sub[0] + sub[1] + 3, top + 4, 7, 'bold');
    text(info.indice || 'A', c0 + 3, top + rowH + 4, 7.5); text(info.modification || 'Première diffusion', c0 + sub[0] + 3, top + rowH + 4, 7.5, 'normal', PAL.text, sub[1] - 6);
    text(today(), c0 + sub[0] + sub[1] + 3, top + rowH + 4, 7.5);
    const c1 = xs[1] + 6, c1w = widths[1] - 12;
    text('PROJET', c1, top + 5, 6.5, 'bold', PAL.dim); text(title, c1, top + 14, 12, 'bold', PAL.ink, c1w); text(pageTitle(pg), c1, top + 35, 9, 'normal', PAL.text, c1w);
    const c2 = xs[2] + 6, c2w = widths[2] - 12;
    text('CLIENT', c2, top + 5, 6.5, 'bold', PAL.dim); text(info.client || '—', c2, top + 15, 9, 'bold', PAL.text, c2w); text(info.adresse || '', c2, top + 29, 7.5, 'normal', PAL.text, c2w);
    const c3 = xs[3] + 6, c3w = widths[3] - 12;
    text('Dessiné par : ' + (info.auteur || '—'), c3, top + 6, 7.5, 'normal', PAL.text, c3w);
    text('Date : ' + today(), c3, top + 21, 7.5);
    text('Échelle : ' + (pg.kind === 'plan' ? (used ? '1/' + used : 'ajustée (voir barre)') : '—'), c3, top + 36, 7.5, 'bold');
    text('Cotes en cm', c3, top + 49, 6.5, 'normal', PAL.dim);
    const c4 = xs[4], c4w = widths[4];
    font(11, 'bold', PAL.ink); doc.text('VOLUM', c4 + c4w / 2, top + 7, { baseline: 'top', align: 'center', charSpace: 1.5 });
    const lw = doc.getTextWidth('VOLUM') + 6; fillRect(c4 + c4w / 2 - lw / 2, top + 21, lw, 2, PAL.accent);
    font(7, 'normal', PAL.dim); doc.text('Page', c4 + c4w / 2, top + 30, { baseline: 'top', align: 'center' });
    font(11, 'bold', PAL.ink); doc.text(`${n} / ${pages.length}`, c4 + c4w / 2, top + 40, { baseline: 'top', align: 'center' });
  }

  function cover() {
    const leftW = area.w * 0.45, x = area.x + 10;
    text('DOSSIER DE PLANS', x, area.y + 20, 10, 'bold', PAL.accent);
    text(title, x, area.y + 36, 26, 'bold', PAL.ink, leftW);
    fillRect(x, area.y + 74, 60, 3, PAL.accent);
    let y = area.y + 96;
    for (const [k, v] of [['Client', info.client], ['Adresse', info.adresse], ['Dessiné par', info.auteur], ['Date', today()], ['Indice', info.indice]]) {
      if (!v) continue;
      text(k.toUpperCase(), x, y, 7, 'bold', PAL.dim); text(v, x, y + 10, 11, 'normal', PAL.text, leftW); y += 32;
    }
    y += 8; text('SOMMAIRE', x, y, 7, 'bold', PAL.dim); y += 13;
    pages.forEach((pg, k) => { if (y > area.y + area.h - 12) return; text(String(k + 1), x, y, 8.5, 'bold'); text(pageTitle(pg), x + 20, y, 8.5, 'normal', PAL.text, leftW - 20); y += 13; });
    const ix = area.x + leftW + 20, iy = area.y + 10, iw = area.w - leftW - 30, ih = area.h - 20;
    doc.setFillColor(246, 247, 249); doc.roundedRect(ix, iy, iw, ih, 6, 6, 'F');
    let img = opts.image, iwh = opts.imageSize;
    if (!img && opts.plans[0]) { const cv = renderPrint(opts.plans[0], iw, ih, 0, { dims: false, areas: true, furniture: true, openings: true, outlets: false, switches: false, lamps: false, floorColor: true }, 3); img = cv.toDataURL('image/png'); iwh = [iw, ih]; }
    if (img) {
      const [w0, h0] = iwh || [iw, ih]; const k = Math.min(iw / w0, ih / h0); const w = w0 * k, h = h0 * k;
      doc.addImage(img, 'PNG', ix + (iw - w) / 2, iy + (ih - h) / 2, w, h);
    }
  }

  // symboles de la légende (mêmes que sur le plan)
  function symbol(kind, cx, cy) {
    const E = rgb(PAL.electric);
    doc.setLineWidth(1); doc.setDrawColor(...E); doc.setFillColor(...E);
    const arc = (x, y, r, a0, a1, n = 12) => { const pts = []; for (let k = 0; k <= n; k++) { const a = a0 + (a1 - a0) * k / n; pts.push([x + r * Math.cos(a), y + r * Math.sin(a)]); } return pts; };
    const poly = (pts, style) => { const rel = pts.slice(1).map((p, k) => [p[0] - pts[k][0], p[1] - pts[k][1]]); doc.lines(rel, pts[0][0], pts[0][1], [1, 1], style, style === 'F'); };
    if (kind === 'door') { doc.setDrawColor(...rgb(PAL.ink)); line(cx - 6, cy + 5, cx - 6, cy - 6, 1); poly(arc(cx - 6, cy + 5, 11, -Math.PI / 2, 0), 'S'); }
    else if (kind === 'window') { line(cx - 8, cy - 2, cx + 8, cy - 2, 0.8); line(cx - 8, cy + 2, cx + 8, cy + 2, 0.8); }
    else if (kind === 'outlet') poly(arc(cx, cy, 5, Math.PI, 2 * Math.PI), 'F');
    else if (kind === 'switch') { doc.circle(cx, cy, 3, 'F'); line(cx, cy, cx + 6, cy - 6, 1, PAL.electric); }
    else if (kind === 'lamp') { doc.circle(cx, cy, 6, 'S'); line(cx - 4, cy - 4, cx + 4, cy + 4, 1, PAL.electric); line(cx - 4, cy + 4, cx + 4, cy - 4, 1, PAL.electric); }
    else if (kind === 'spot') { doc.circle(cx, cy, 4.5, 'S'); doc.circle(cx, cy, 1.5, 'F'); }
    else if (Sym.symbol(kind)) {   // symbole normalisé (v1.30)
      const k = 0.62, X = (x) => cx + x * k, Y = (y) => cy + y * k;
      for (const o of Sym.symbol(kind).ops) {
        if (o[0] === 'l') line(X(o[1]), Y(o[2]), X(o[3]), Y(o[4]), 0.9, PAL.electric);
        else if (o[0] === 'c') doc.circle(X(o[1]), Y(o[2]), o[3] * k, 'S');
        else if (o[0] === 'C') doc.circle(X(o[1]), Y(o[2]), o[3] * k, 'F');
        else if (o[0] === 'r') doc.rect(X(o[1]), Y(o[2]), o[3] * k, o[4] * k, 'S');
        else if (o[0] === 'a') poly(arc(X(o[1]), Y(o[2]), o[3] * k, o[4] * Math.PI / 180, o[5] * Math.PI / 180), 'S');
        else if (o[0] === 't') { doc.setFontSize(Math.max(o[3] * k, 3)); doc.setTextColor(...E); doc.text(String(o[4]), X(o[1]), Y(o[2]), { align: 'center', baseline: 'middle' }); }
      }
    }
  }

  function legend() {
    const items = opts.plans.flatMap((p) => p.items);
    const count = (k, spot) => items.filter((i) => i.kind === k && (spot == null || isSpot(i) === spot)).length;
    const rows = [
      ['door', 'Porte', "Bloc-porte, sens d'ouverture", count('door')], ['window', 'Fenêtre', 'Menuiserie dans le mur', count('window')],
    ];
    // symboles électriques normalisés (NF EN 60617) réellement posés
    const used = new Map();
    for (const i of items) { const s = Sym.symbolOf(i); if (s) used.set(s.id, (used.get(s.id) || 0) + 1); }
    for (const s of Sym.SYMBOLS) if (used.has(s.id)) rows.push([s.id, s.name, s.group + (s.amps ? ` · ${s.amps} A` : ''), used.get(s.id)]);
    const x0 = area.x + 6, cx = [x0, x0 + 40, x0 + 150, x0 + 300], tw = 340;
    let y = area.y + 8;
    text('Légende des symboles', x0, y, 13, 'bold', PAL.ink); y += 24;
    fillRect(x0, y, tw, 16, '#F6F7F9');
    ['Symbole', 'Désignation', 'Description', 'Qté'].forEach((t, k) => text(t, cx[k] + 4, y + 4, 7.5, 'bold')); y += 16;
    for (const [k, name, desc, n] of rows) {
      symbol(k, cx[0] + 20, y + 9);
      text(name, cx[1] + 4, y + 5, 8.5, 'bold'); text(desc, cx[2] + 4, y + 5, 8); text(String(n), cx[3] + 4, y + 5, 8.5, 'bold');
      y += 18; line(x0, y, x0 + tw, y, 0.3, PAL.dim);
    }
    // tableau électrique
    const rx = area.x + area.w * 0.5, cw = Math.min(area.x + area.w - rx - 6, 360);
    const ccx = [rx, rx + 22, rx + 150, rx + 225, rx + 270, rx + 310];
    let ry = area.y + 8;
    text('Tableau électrique', rx, ry, 13, 'bold', PAL.ink); ry += 24;
    fillRect(rx, ry, cw, 16, '#F6F7F9');
    ['', 'Circuit', 'Type', 'Calibre', 'Points', 'Plan'].forEach((t, k) => text(t, ccx[k] + 4, ry + 4, 7.5, 'bold')); ry += 16;
    const circuits = opts.plans.flatMap((p) => (p.circuits || []).map((c) => [p, c]));
    if (!circuits.length) { text('Aucun circuit : « Proposer les circuits » dans le panneau de droite les crée.', rx + 4, ry + 5, 8, 'normal', PAL.dim, cw - 8); ry += 20; }
    for (const [p, c] of circuits) {
      if (ry > area.y + area.h - 120) break;
      fillRect(ccx[0] + 6, ry + 4, 10, 10, c.color || PAL.electric);
      const n = Elec.countOf(c, p), lim = Elec.maxPoints(c);
      text(c.name, ccx[1] + 4, ry + 5, 8, 'bold', PAL.text, 124); text(Elec.kindLabel(c.kind), ccx[2] + 4, ry + 5, 8, 'normal', PAL.text, 72);
      text(c.amps + ' A', ccx[3] + 4, ry + 5, 8); text(`${n} / ${lim}`, ccx[4] + 4, ry + 5, 8, n > lim ? 'bold' : 'normal', n > lim ? '#D93025' : PAL.text);
      text(p.name, ccx[5] + 4, ry + 5, 8, 'normal', PAL.text, Math.max(cw - (ccx[5] - rx) - 8, 20));
      ry += 18; line(rx, ry, rx + cw, ry, 0.3, PAL.dim);
    }
    // pièces et surfaces
    ry += 16; text('Pièces et surfaces', rx, ry, 13, 'bold', PAL.ink); ry += 24;
    let total = 0;
    for (const p of opts.plans) {
      const rooms = findRooms(p);
      for (const r of rooms) {
        if (ry > area.y + area.h - 24) break;
        const u = usageOf(r, p, rooms.length).u;
        text(`${USAGES[u].short} — ${planLabel(p)}`, rx + 4, ry, 8, 'normal', PAL.text, cw - 80);
        text(fr2(r.area / 10000) + ' m²', rx + cw - 60, ry, 8, 'bold');
        total += r.area / 10000; ry += 14;
      }
    }
    if (total > 0) { line(rx, ry, rx + cw, ry); text('Total', rx + 4, ry + 3, 8.5, 'bold'); text(fr2(total) + ' m²', rx + cw - 60, ry + 3, 8.5, 'bold'); }
  }

  /** Le plan à l'échelle voulue s'il tient, sinon l'échelle suivante, sinon ajusté. Rend l'échelle utilisée (0 = ajustée). */
  function planPage(pg) {
    const p = pg.plan;
    const o = { ...(opts.options || {}), electric: pg.electric };
    if (pg.electric) Object.assign(o, { furniture: false, floorColor: false, outlets: true, switches: true, lamps: true });
    const b = p.walls.length ? p.walls.flatMap((w) => [w.a, w.b]) : [];
    let used = 0, ptPerCm = 0;
    const want = SCALES[opts.scale] || 0;
    if (want && b.length) {
      const xs = b.map((q) => q.x), ys = b.map((q) => q.y);
      const w = Math.max(...xs) - Math.min(...xs) + 160, h = Math.max(...ys) - Math.min(...ys) + 160;
      for (const den of SCALES) {
        if (den < want) continue;
        const k = 72 / 2.54 / den;
        if (w * k <= area.w && h * k <= area.h) { used = den; ptPerCm = k; break; }
      }
    }
    const cv = renderPrint(p, area.w, area.h, ptPerCm, o, 4);
    doc.addImage(cv.toDataURL('image/png'), 'PNG', area.x, area.y, area.w, area.h);
    text(pg.electric ? 'Plan électrique : chaque élément porte la couleur de son circuit ; pointillés = interrupteur vers lampes. Légende complète : page « Légende et nomenclature ».'
      : 'Cotes en centimètres. Légende complète : page « Légende et nomenclature ».', area.x, area.y + area.h - 4, 7, 'normal', PAL.dim);
    return used;
  }

  // façades (4 vues sur une page) ou coupe, dessinées dans une image
  function elevPage(pg) {
    const res = 3, cv = document.createElement('canvas');
    cv.width = Math.round(area.w * res); cv.height = Math.round(area.h * res);
    const g = cv.getContext('2d'); g.scale(res, res); g.fillStyle = '#fff'; g.fillRect(0, 0, area.w, area.h);
    const views = pg.kind === 'coupe' ? ['coupe'] : ['nord', 'sud', 'est', 'ouest'];
    views.forEach((v, k) => {
      const cols = views.length > 1 ? 2 : 1, cw = area.w / cols, ch = area.h / (views.length > 1 ? 2 : 1);
      const x = (k % cols) * cw, y = Math.floor(k / cols) * ch;
      EV.drawElevation(g, EV.elevationShapes(opts.project, pg.plan, v), x + 4, y + 4, cw - 8, ch - 8, EV.VIEWS.find((q) => q.id === v).label);
    });
    doc.addImage(cv.toDataURL('image/png'), 'PNG', area.x, area.y, area.w, area.h);
  }

  pages.forEach((pg, k) => {
    if (k) doc.addPage([W, H], opts.landscape ? 'landscape' : 'portrait');
    frame();
    let used = 0;
    if (pg.kind === 'cover') cover(); else if (pg.kind === 'legend') legend(); else if (pg.kind === 'facades' || pg.kind === 'coupe') elevPage(pg); else used = planPage(pg);
    titleBlock(pg, k + 1, used);
  });
  return { blob: doc.output('blob'), pages: pages.length };
}
