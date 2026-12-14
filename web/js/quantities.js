// quantities.js — v1.24 : métrés et quantités de tout le projet (pièces, menuiseries, murs, matériaux, structure,
// électricité, mobilier). Même calcul que l'app Mac (Sources/Quantities.swift). Sortie : des tableaux + un CSV pour Excel / Numbers.
import { doorLabel } from './doors.js';
import { windowLabel } from './windows.js';
import { findRooms, wallLength, dist } from './model.js';
import { usageOf, USAGES, isSpot } from './norms.js';
import { lampName, socketOf, wattsOf, kelvinOf, isLinear } from './lights.js';
import * as Bld from './building.js';
import { MATERIALS, COMPOSITIONS, slabOf, isStructure } from './structure.js';
import * as Ter from './terrain.js';

const f2 = (v) => (Math.round(v * 100) / 100).toFixed(2).replace('.', ',');
const f3 = (v) => (Math.round(v * 1000) / 1000).toFixed(3).replace('.', ',');
const cmTxt = (v) => String(Math.round(v * 10) / 10).replace('.', ',');

const levelLabel = (p) => (p.level != null ? Bld.levelName(p.level) : p.name);
const sortedPlans = (project) => [...project.plans].sort((a, b) => (a.level ?? 1e9) - (b.level ?? 1e9));
const isOpening = (i) => i.kind === 'door' || i.kind === 'window';

/** Les pièces d'un plan, mesurées (cm, cm²). */
export function measureRooms(plan) {
  const rooms = findRooms(plan);
  const names = new Map();
  return rooms.map((r) => {
    const inner = r.inner, area = r.area;
    let per = 0, walls = 0;
    inner.forEach((q, k) => {
      const l = dist(q, inner[(k + 1) % inner.length]), w = r.walls[k];
      per += l; walls += l * w.height;
      for (const it of plan.items) if (it.wallID === w.id && isOpening(it)) walls -= it.width * it.height;
    });
    const h = Math.min(...r.walls.map((w) => w.height));
    const u = usageOf(r, plan, rooms.length).u;
    const base = USAGES[u].short, n = (names.get(base) || 0) + 1; names.set(base, n);
    return { name: base, n, area, perimeter: per, wallArea: Math.max(walls, 0), height: h };
  }).map((r, k, all) => ({ ...r, name: all.filter((x) => x.name === r.name).length > 1 ? `${r.name} ${r.n}` : r.name }));
}

/** Tous les tableaux de métrés du projet : [{ title, cols, rows, total, note }]. Les nombres sont déjà écrits à la française. */
export function quantities(project) {
  const plans = sortedPlans(project);
  const out = [];

  // 1. pièces
  {
    const rows = []; let sol = 0, murs = 0, hab = 0;
    for (const p of plans) {
      if (p.type === 'exterieur') continue;
      for (const r of measureRooms(p).sort((a, b) => a.name.localeCompare(b.name, 'fr'))) {
        const h = r.height >= 180 ? r.area : 0;
        sol += r.area; murs += r.wallArea; hab += h;
        rows.push([levelLabel(p), r.name, f2(r.area / 1e4), f2(r.perimeter / 100), f2(r.height / 100), f2(r.wallArea / 1e4), f2(r.area / 1e4), f2(h / 1e4)]);
      }
    }
    out.push({ title: 'Pièces et surfaces', cols: ['Niveau', 'Pièce', 'Sol (m²)', 'Périmètre (m)', 'Hauteur (m)', 'Murs à peindre (m²)', 'Plafond (m²)', 'Habitable / Carrez (m²)'],
      rows, total: rows.length ? ['Total', '', f2(sol / 1e4), '', '', f2(murs / 1e4), f2(sol / 1e4), f2(hab / 1e4)] : null,
      note: 'Surfaces au nu intérieur des murs. Murs à peindre : portes et fenêtres déduites. Habitable / Carrez : pièces de 1,80 m de haut ou plus (Volum ne dessine pas encore les plafonds en pente).' });
  }

  // 2. portes et fenêtres
  {
    const groups = new Map();
    for (const p of plans) for (const i of p.items) {
      if (!isOpening(i)) continue;
      const k = [i.kind, i.style || '', Math.round(i.width), Math.round(i.height), i.kind === 'window' ? Math.round(i.elevation || 0) : 0].join('|');
      const g = groups.get(k) || { i, n: 0, levels: new Set() }; g.n++; g.levels.add(levelLabel(p)); groups.set(k, g);
    }
    const list = [...groups.values()].sort((a, b) => (a.i.kind === b.i.kind ? b.i.width - a.i.width : a.i.kind === 'door' ? -1 : 1));
    let n = 0, s = 0;
    const rows = list.map((g) => { n += g.n; s += g.n * g.i.width * g.i.height; return [g.i.kind === 'door' ? doorLabel(g.i) : windowLabel(g.i), `${Math.round(g.i.width)} × ${Math.round(g.i.height)}`, g.i.kind === 'window' ? cmTxt(g.i.elevation || 0) : '—', String(g.n), f2(g.n * g.i.width * g.i.height / 1e4), [...g.levels].join(', ')]; });
    out.push({ title: 'Portes et fenêtres', cols: ['Type', 'Largeur × hauteur (cm)', 'Allège (cm)', 'Quantité', 'Surface (m²)', 'Niveaux'], rows, total: rows.length ? ['Total', '', '', String(n), f2(s / 1e4), ''] : null });
  }

  // 3. murs par composition, 4. matériaux des murs
  {
    const types = new Map(), mats = new Map();
    for (const p of plans) for (const w of p.walls) {
      const L = wallLength(w); if (L < 1) continue;
      let face = L * w.height;
      for (const i of p.items) if (i.wallID === w.id && isOpening(i)) face -= Math.min(i.width, L) * i.height;
      face = Math.max(face, 0);
      const comp = w.layers?.length ? (COMPOSITIONS.find((c) => c.id === w.composition)?.name || 'Mur en couches importé') : `Mur simple ${cmTxt(w.thickness)} cm`;
      const t = types.get(comp) || { len: 0, face: 0, thick: w.thickness, n: 0 }; t.len += L; t.face += face; t.n++; types.set(comp, t);
      const layers = w.layers?.length ? w.layers : [{ kind: '', name: `Mur simple ${cmTxt(w.thickness)} cm`, thickness: w.thickness }];
      for (const l of layers) {
        const name = l.kind ? (MATERIALS[l.kind]?.name || l.name) : l.name;
        const m = mats.get(name) || { face: 0, vol: 0 }; m.face += face; m.vol += face * l.thickness; mats.set(name, m);
      }
    }
    let tl = 0, tf = 0, tv = 0;
    const rows = [...types.entries()].sort((a, b) => b[1].len - a[1].len).map(([name, t]) => { tl += t.len; tf += t.face; tv += t.face * t.thick; return [name, String(t.n), f2(t.len / 100), cmTxt(t.thick), f2(t.face / 1e4), f3(t.face * t.thick / 1e6)]; });
    out.push({ title: 'Murs', cols: ['Composition', 'Nombre', 'Longueur (m)', 'Épaisseur (cm)', 'Surface (m²)', 'Volume (m³)'], rows,
      total: rows.length ? ['Total', '', f2(tl / 100), '', f2(tf / 1e4), f3(tv / 1e6)] : null,
      note: 'Longueur sur l\'axe des murs, surface d\'une face, portes et fenêtres déduites.' });
    const mrows = [...mats.entries()].sort((a, b) => b[1].vol - a[1].vol).map(([name, m]) => [name, f2(m.face / 1e4), f3(m.vol / 1e6)]);
    out.push({ title: 'Matériaux des murs', cols: ['Matière', 'Surface (m²)', 'Volume (m³)'], rows: mrows, total: null });
  }

  // 5. structure : planchers, poteaux, poutres
  {
    const rows = [];
    for (const p of plans) {
      if (p.level == null || p.type === 'exterieur') continue;
      const s = measureRooms(p).reduce((a, r) => a + r.area, 0); if (!s) continue;
      const t = slabOf(p);
      rows.push([p.level === 0 ? 'Dalle' : 'Plancher', levelLabel(p), '1', f2(s / 1e4), cmTxt(t), f3(s * t / 1e6)]);
    }
    const groups = new Map();
    for (const p of plans) for (const f of p.furniture) {
      if (!isStructure(f)) continue;
      const k = f.name + '|' + Math.round(f.width) + '|' + Math.round(f.depth) + '|' + Math.round(f.height);
      const g = groups.get(k) || { f, n: 0, levels: new Set() }; g.n++; g.levels.add(levelLabel(p)); groups.set(k, g);
    }
    for (const g of groups.values()) {
      const v = g.f.width * g.f.depth * g.f.height / 1e6;
      rows.push([g.f.shape === 'column' ? 'Poteau' : 'Poutre', g.f.name, String(g.n), '', `${Math.round(g.f.width)} × ${Math.round(g.f.depth)} × ${Math.round(g.f.height)}`, f3(v * g.n)]);
    }
    const tv = rows.reduce((s, r) => s + parseFloat(r[5].replace(',', '.')), 0);
    out.push({ title: 'Structure', cols: ['Élément', 'Niveau / nom', 'Quantité', 'Surface (m²)', 'Épaisseur ou taille (cm)', 'Volume (m³)'], rows, total: rows.length ? ['Total', '', '', '', '', f3(tv)] : null,
      note: 'Planchers : un par niveau, sous les pièces. Pour un plan seul, choisis un niveau (panneau du plan → Étages) pour compter sa dalle.' });
  }

  // 6. électricité
  {
    const rows = []; const tot = [0, 0, 0, 0, 0];
    for (const p of plans) {
      const c = [p.items.filter((i) => i.kind === 'outlet').length, p.items.filter((i) => i.kind === 'lightSwitch').length,
        p.items.filter((i) => i.kind === 'lamp' && !isSpot(i)).length, p.items.filter((i) => isSpot(i)).length, (p.circuits || []).length];
      if (!c.some(Boolean)) continue;
      c.forEach((v, k) => { tot[k] += v; });
      rows.push([levelLabel(p), ...c.map(String)]);
    }
    out.push({ title: 'Électricité', cols: ['Niveau', 'Prises', 'Interrupteurs', 'Points lumineux', 'Spots', 'Circuits'], rows, total: rows.length > 1 ? ['Total', ...tot.map(String)] : null });
  }

  // luminaires et ampoules, par type (v1.57) : de quoi faire la liste des achats
  {
    const groups = new Map();
    for (const p of plans) for (const i of p.items) {
      if (i.kind !== 'lamp') continue;
      const k = [lampName(i), socketOf(i), wattsOf(i), kelvinOf(i)].join('|');
      const g = groups.get(k) || { i, n: 0, len: 0 }; g.n++; if (isLinear(i)) g.len += +i.width || 0; groups.set(k, g);
    }
    const rows = [...groups.values()].map((g) => [lampName(g.i), socketOf(g.i), `${wattsOf(g.i)} W`, `${kelvinOf(g.i)} K`, String(g.n), g.len ? (g.len / 100).toFixed(2).replace('.', ',') + ' m' : '']);
    if (rows.length) out.push({ title: 'Luminaires et ampoules', cols: ['Type', 'Culot', 'Puissance (LED)', 'Teinte', 'Quantité', 'Longueur'], rows, total: null });
  }

  // terrain (v1.26) : parcelle, emprise, CES, reculs, dénivelé
  {
    const base = plans.find((p) => p.terrain) ;
    const rows = [];
    if (base) {
      const t = base.terrain, pts = Ter.parcelPoints(t), area = Ter.polyArea(pts) / 1e4, emp = Ter.footprint(base), c = Ter.houseCenter(base);
      const hs = pts.map((q) => Ter.heightAt(t, c, q)), sb = Ter.setbacks(base, t).filter(Boolean).map((x) => x.d);
      rows.push(['Parcelle', t.ref || 'Parcelle', f2(area) + (t.area ? ` (cadastre : ${t.area})` : '')]);
      rows.push(['Emprise au sol (murs compris)', levelLabel(base), f2(emp)]);
      rows.push(['Coefficient d\'emprise au sol (CES)', '', f2(area ? emp / area * 100 : 0) + ' %']);
      rows.push(['Espace libre', '', f2(Math.max(area - emp, 0))]);
      if (sb.length) rows.push(['Plus petit recul aux limites', '', f2(Math.min(...sb) / 100) + ' m']);
      if (t.slope) rows.push(['Pente / dénivelé de la parcelle', String(t.slope).replace('.', ',') + ' %', f2((Math.max(...hs) - Math.min(...hs)) / 100) + ' m']);
    }
    out.push({ title: 'Terrain', cols: ['Mesure', 'Détail', 'Valeur (m²)'], rows, total: null, note: rows.length ? 'Emprise : pièces et murs du rez-de-chaussée (sans débords de toit ni terrasses).' : 'Pas de parcelle : panneau du plan → Terrain et parcelle.' });
  }

  // 7. mobilier
  {
    const groups = new Map();
    for (const p of plans) for (const f of p.furniture) {
      if (isStructure(f)) continue;
      const g = groups.get(f.name) || { n: 0, f }; g.n++; groups.set(f.name, g);
    }
    const rows = [...groups.entries()].sort((a, b) => a[0].localeCompare(b[0], 'fr')).map(([name, g]) => [name, `${Math.round(g.f.width)} × ${Math.round(g.f.depth)} × ${Math.round(g.f.height)}`, String(g.n)]);
    out.push({ title: 'Mobilier et escaliers', cols: ['Élément', 'Taille (cm)', 'Quantité'], rows, total: rows.length ? ['Total', '', String([...groups.values()].reduce((s, g) => s + g.n, 0))] : null });
  }
  return out;
}

/** CSV pour Excel / Numbers en français : séparateur « ; », BOM UTF-8. */
export function quantitiesCSV(tables, title = 'Volum') {
  const esc = (v) => (/[;"\n]/.test(v) ? '"' + v.replace(/"/g, '""') + '"' : v);
  const lines = [esc('Métrés — ' + title), ''];
  for (const t of tables) {
    lines.push(esc(t.title), t.cols.map(esc).join(';'));
    for (const r of t.rows) lines.push(r.map(esc).join(';'));
    if (t.total) lines.push(t.total.map(esc).join(';'));
    if (!t.rows.length) lines.push('(rien)');
    lines.push('');
  }
  return '﻿' + lines.join('\r\n');
}
