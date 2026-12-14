// IFC (BIM : ArchiCAD, Revit, BIMcollab, Solibri…) — même logique que l'app Mac (Sources/Ifc.swift).
// Export : IFC4 en texte (STEP). Un étage Volum = un IfcBuildingStorey ; murs (IfcWall, axe + volume), portes et fenêtres
// (IfcDoor / IfcWindow dans une IfcOpeningElement), pièces (IfcSpace), meubles (IfcFurniture), prises, interrupteurs, lampes.
// Import : les étages, les murs (axe ou volume rectangulaire), leur épaisseur et hauteur, les portes et les fenêtres.
import { ifcOperation, styleFromIfc } from './doors.js';
import { lampName } from './lights.js';
import { windowLabel, ifcPartitioning } from './windows.js';
import { uid, P, dist, wallLength, wallDir, wallProject, findRooms, centroid, makePlan, makeItem, furnCorners } from './model.js';
import { USAGES, usageOf } from './norms.js';
import { levelName, elevation } from './building.js';
import { MATERIALS, slabOf, baseOf, isStructure } from './structure.js';

// ---------- identifiants IFC (22 caractères, base 64 propre à l'IFC) ----------
const B64 = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_$';
export function ifcGuid(id) {
  const hex = String(id || uid()).replace(/[^0-9a-fA-F]/g, '').padEnd(32, '0').slice(0, 32);
  const bits = [...hex].map((c) => parseInt(c, 16).toString(2).padStart(4, '0')).join('');
  let out = B64[parseInt(bits.slice(0, 2), 2)];
  for (let k = 2; k < 128; k += 6) out += B64[parseInt(bits.slice(k, k + 6), 2)];
  return out;
}

// ---------- écriture STEP ----------
const num = (v) => {
  const r = Math.round(v * 1e6) / 1e6;
  if (Number.isInteger(r)) return r + '.';
  let s = r.toString(); if (s.includes('e')) s = r.toFixed(6); return s;
};
const str = (s) => {
  if (s == null || s === '') return '$';
  let o = '';
  for (const ch of String(s)) {
    const c = ch.codePointAt(0);
    if (ch === "'") o += "''"; else if (ch === '\\') o += '\\\\';
    else if (c >= 32 && c < 127) o += ch;
    else o += '\\X2\\' + c.toString(16).toUpperCase().padStart(4, '0') + '\\X0\\';
  }
  return "'" + o + "'";
};

/** Rend le texte IFC4 du projet. Mesures Volum en cm, IFC en mètres ; y du plan retourné (dans l'IFC, y monte). */
export function projectToIFC(project, name = 'Volum') {
  const L = [];
  let n = 0;
  const add = (s) => { n += 1; L.push(`#${n}=${s};`); return `#${n}`; };
  const pt3 = (x, y, z) => add(`IFCCARTESIANPOINT((${num(x)},${num(y)},${num(z)}))`);
  const pt2 = (x, y) => add(`IFCCARTESIANPOINT((${num(x)},${num(y)}))`);
  const dir3 = (x, y, z) => add(`IFCDIRECTION((${num(x)},${num(y)},${num(z)}))`);
  const ax3 = (o, z, x) => add(`IFCAXIS2PLACEMENT3D(${o},${z || '$'},${x || '$'})`);
  const place = (rel, x, y, z, dx = 1, dy = 0) => add(`IFCLOCALPLACEMENT(${rel || '$'},${ax3(pt3(x, y, z), dir3(0, 0, 1), dir3(dx, dy, 0))})`);
  const m = (cm) => cm / 100;

  const origin = pt3(0, 0, 0);
  const world = ax3(origin);
  const ctx = add(`IFCGEOMETRICREPRESENTATIONCONTEXT($,'Model',3,1.E-05,${world},$)`);
  const body = add(`IFCGEOMETRICREPRESENTATIONSUBCONTEXT('Body','Model',*,*,*,*,${ctx},$,.MODEL_VIEW.,$)`);
  const axisCtx = add(`IFCGEOMETRICREPRESENTATIONSUBCONTEXT('Axis','Model',*,*,*,*,${ctx},$,.GRAPH_VIEW.,$)`);
  const units = add(`IFCUNITASSIGNMENT((${[
    add('IFCSIUNIT(*,.LENGTHUNIT.,$,.METRE.)'), add('IFCSIUNIT(*,.AREAUNIT.,$,.SQUARE_METRE.)'),
    add('IFCSIUNIT(*,.VOLUMEUNIT.,$,.CUBIC_METRE.)'), add('IFCSIUNIT(*,.PLANEANGLEUNIT.,$,.RADIAN.)')].join(',')}))`);
  const proj = add(`IFCPROJECT('${ifcGuid()}',$,${str(name)},$,$,$,$,(${ctx}),${units})`);
  const sitePl = add(`IFCLOCALPLACEMENT($,${world})`);
  const site = add(`IFCSITE('${ifcGuid()}',$,'Terrain',$,$,${sitePl},$,$,.ELEMENT.,$,$,$,$,$)`);
  const bldPl = add(`IFCLOCALPLACEMENT(${sitePl},${world})`);
  const bld = add(`IFCBUILDING('${ifcGuid()}',$,${str(name)},$,$,${bldPl},$,$,.ELEMENT.,$,$,$)`);
  add(`IFCRELAGGREGATES('${ifcGuid()}',$,$,$,${proj},(${site}))`);
  add(`IFCRELAGGREGATES('${ifcGuid()}',$,$,$,${site},(${bld}))`);

  // une boîte extrudée (profil rectangle centré en (cx, cy), tourné de dx, dy) → représentation « Body »
  const box = (cx, cy, w, d, h, z0 = 0, dx = 1, dy = 0) => {
    const prof = add(`IFCRECTANGLEPROFILEDEF(.AREA.,$,${add(`IFCAXIS2PLACEMENT2D(${pt2(cx, cy)},${add(`IFCDIRECTION((${num(dx)},${num(dy)}))`)})`)},${num(w)},${num(d)})`);
    const solid = add(`IFCEXTRUDEDAREASOLID(${prof},${ax3(pt3(0, 0, z0))},${dir3(0, 0, 1)},${num(h)})`);
    return add(`IFCSHAPEREPRESENTATION(${body},'Body','SweptSolid',(${solid}))`);
  };

  // matières des murs en couches (v1.23) : une IfcMaterial par matière, un jeu de couches par mur
  const mats = new Map();
  const matOf = (l) => { const k = l.kind + '|' + l.name; if (!mats.has(k)) mats.set(k, add(`IFCMATERIAL(${str(l.name)},$,${str((MATERIALS[l.kind] || {}).name || l.name)})`)); return mats.get(k); };
  const wallMaterial = (w, wall) => {
    if (!w.layers?.length) return;
    // dans l'IFC, les couches vont du côté -Y vers +Y du mur ; dans Volum la 1re couche est du côté +normale (= +Y)
    const ls = [...w.layers].reverse().map((l) => add(`IFCMATERIALLAYER(${matOf(l)},${num(m(l.thickness))},$,${str(l.name)},$,$,$)`));
    const set = add(`IFCMATERIALLAYERSET((${ls.join(',')}),${str(w.composition || 'Mur')},$)`);
    const usage = add(`IFCMATERIALLAYERSETUSAGE(${set},.AXIS2.,.POSITIVE.,${num(-m(w.thickness) / 2)},$)`);
    add(`IFCRELASSOCIATESMATERIAL('${ifcGuid()}',$,$,$,(${wall}),${usage})`);
  };

  const plans = project.plans;
  const storeys = [];
  for (const plan of plans) {
    const z = m(elevation(plan, project));
    const stPl = place(bldPl, 0, 0, z);
    const lname = plan.level != null ? levelName(plan.level) + ' — ' + plan.name : plan.name;
    const st = add(`IFCBUILDINGSTOREY('${ifcGuid(plan.id)}',$,${str(lname)},$,$,${stPl},$,$,.ELEMENT.,${num(z)})`);
    storeys.push(st);
    const inside = [], spaces = [];

    for (const w of plan.walls) {
      const len = wallLength(w); if (len < 1) continue;
      const d = wallDir(w);
      const wp = place(stPl, m(w.a.x), -m(w.a.y), 0, d.x, -d.y);
      const axis = add(`IFCSHAPEREPRESENTATION(${axisCtx},'Axis','Curve2D',(${add(`IFCPOLYLINE((${pt2(0, 0)},${pt2(m(len), 0)}))`)}))`);
      const shape = add(`IFCPRODUCTDEFINITIONSHAPE($,$,(${axis},${box(m(len) / 2, 0, m(len), m(w.thickness), m(w.height))}))`);
      const wall = add(`IFCWALL('${ifcGuid(w.id)}',$,'Mur',$,$,${wp},${shape},$,.STANDARD.)`);
      inside.push(wall);
      wallMaterial(w, wall);
      for (const i of plan.items) {
        if (i.wallID !== w.id || (i.kind !== 'door' && i.kind !== 'window')) continue;
        const t0 = Math.max(i.t - i.width / 2, 0), wd = Math.min(i.width, len - t0);
        const op = place(wp, m(t0), 0, m(i.elevation || 0));
        const opShape = add(`IFCPRODUCTDEFINITIONSHAPE($,$,(${box(m(wd) / 2, 0, m(wd), m(w.thickness) + 0.02, m(i.height))}))`);
        const opening = add(`IFCOPENINGELEMENT('${ifcGuid()}',$,'Ouverture',$,$,${op},${opShape},$,.OPENING.)`);
        add(`IFCRELVOIDSELEMENT('${ifcGuid()}',$,$,$,${wall},${opening})`);
        const fp = place(op, 0, 0, 0);
        const fShape = add(`IFCPRODUCTDEFINITIONSHAPE($,$,(${box(m(wd) / 2, 0, m(wd), i.kind === 'door' ? 0.05 : 0.07, m(i.height))}))`);
        const el = i.kind === 'door'
          ? add(`IFCDOOR('${ifcGuid(i.id)}',$,'Porte',$,$,${fp},${fShape},$,${num(m(i.height))},${num(m(wd))},.DOOR.,.${ifcOperation(w, i)}.,$)`)
          : add(`IFCWINDOW('${ifcGuid(i.id)}',$,${str(windowLabel(i))},$,$,${fp},${fShape},$,${num(m(i.height))},${num(m(wd))},.WINDOW.,.${ifcPartitioning(i)}.,$)`);
        add(`IFCRELFILLSELEMENT('${ifcGuid()}',$,$,$,${opening},${el})`);
        inside.push(el);
      }
    }

    // prises, interrupteurs, lampes
    for (const i of plan.items) {
      if (i.kind === 'door' || i.kind === 'window') continue;
      let p = i.pos;
      if (i.kind !== 'lamp') { const w = plan.walls.find((x) => x.id === i.wallID); if (!w) continue; const d = wallDir(w); p = P(w.a.x + d.x * i.t, w.a.y + d.y * i.t); }
      const ep = place(stPl, m(p.x), -m(p.y), m(i.elevation || 0));
      const e = i.kind === 'outlet' ? add(`IFCOUTLET('${ifcGuid(i.id)}',$,'Prise',$,$,${ep},$,$,.POWEROUTLET.)`)
        : i.kind === 'lightSwitch' ? add(`IFCSWITCHINGDEVICE('${ifcGuid(i.id)}',$,'Interrupteur',$,$,${ep},$,$,.TOGGLESWITCH.)`)
        : add(`IFCLIGHTFIXTURE('${ifcGuid(i.id)}',$,${str(lampName(i))},$,$,${ep},$,$,.POINTSOURCE.)`);
      inside.push(e);
    }

    // meubles, poteaux et poutres
    for (const f of plan.furniture) {
      const r = (f.rotation || 0) * Math.PI / 180;
      const fp = place(stPl, m(f.pos.x), -m(f.pos.y), m(baseOf(f, plan)), Math.cos(r), -Math.sin(r));
      const shape = add(`IFCPRODUCTDEFINITIONSHAPE($,$,(${box(0, 0, m(f.width), m(f.depth), m(f.height || 50))}))`);
      if (f.shape === 'column') inside.push(add(`IFCCOLUMN('${ifcGuid(f.id)}',$,${str(f.name)},$,$,${fp},${shape},$,.COLUMN.)`));
      else if (f.shape === 'beam') inside.push(add(`IFCBEAM('${ifcGuid(f.id)}',$,${str(f.name)},$,$,${fp},${shape},$,.BEAM.)`));
      else inside.push(add(`IFCFURNITURE('${ifcGuid(f.id)}',$,${str(f.name)},$,$,${fp},${shape},$,$)`));
    }

    // pièces
    const rooms = findRooms(plan);
    const hgt = plan.walls.length ? Math.max(...plan.walls.map((w) => w.height)) : 250;
    for (const r of rooms) {
      const u = usageOf(r, plan, rooms.length).u;
      const sp = place(stPl, 0, 0, 0);
      const pts = r.pts.map((q) => pt2(m(q.x), -m(q.y)));
      const poly = add(`IFCPOLYLINE((${[...pts, pts[0]].join(',')}))`);
      const prof = add(`IFCARBITRARYCLOSEDPROFILEDEF(.AREA.,$,${poly})`);
      const solid = add(`IFCEXTRUDEDAREASOLID(${prof},${ax3(pt3(0, 0, 0))},${dir3(0, 0, 1)},${num(m(hgt))})`);
      const shape = add(`IFCPRODUCTDEFINITIONSHAPE($,$,(${add(`IFCSHAPEREPRESENTATION(${body},'Body','SweptSolid',(${solid}))`)}))`);
      // plancher sous la pièce (dalle), épaisseur du niveau
      const t = m(slabOf(plan));
      const slabSolid = add(`IFCEXTRUDEDAREASOLID(${prof},${ax3(pt3(0, 0, -t))},${dir3(0, 0, 1)},${num(t)})`);
      const slabShape = add(`IFCPRODUCTDEFINITIONSHAPE($,$,(${add(`IFCSHAPEREPRESENTATION(${body},'Body','SweptSolid',(${slabSolid}))`)}))`);
      inside.push(add(`IFCSLAB('${ifcGuid()}',$,${str(plan.level === 0 || plan.level == null ? 'Dalle' : 'Plancher')},$,$,${place(stPl, 0, 0, 0)},${slabShape},$,.FLOOR.)`));
      spaces.push(add(`IFCSPACE('${ifcGuid()}',$,${str(USAGES[u].short)},$,$,${sp},${shape},${str(USAGES[u].label + ' — ' + (r.area / 10000).toFixed(2).replace('.', ',') + ' m²')},.ELEMENT.,.INTERNAL.,$)`));
    }
    if (inside.length) add(`IFCRELCONTAINEDINSPATIALSTRUCTURE('${ifcGuid()}',$,$,$,(${inside.join(',')}),${st})`);
    if (spaces.length) add(`IFCRELAGGREGATES('${ifcGuid()}',$,$,$,${st},(${spaces.join(',')}))`);
  }
  if (storeys.length) add(`IFCRELAGGREGATES('${ifcGuid()}',$,$,$,${bld},(${storeys.join(',')}))`);

  const date = new Date().toISOString().slice(0, 19);
  return ['ISO-10303-21;', 'HEADER;', "FILE_DESCRIPTION(('ViewDefinition [ReferenceView_V1.2]'),'2;1');",
    `FILE_NAME(${str(name + '.ifc')},'${date}',(''),(''),'Volum','Volum','');`, "FILE_SCHEMA(('IFC4'));", 'ENDSEC;', 'DATA;',
    ...L, 'ENDSEC;', 'END-ISO-10303-21;', ''].join('\n');
}

// ---------- lecture ----------
/** Découpe le texte STEP en entités : Map id → { type, args } (args = arbre de valeurs). */
export function parseSTEP(text) {
  const ents = new Map();
  const data = text.slice(Math.max(text.indexOf('DATA;'), 0));
  const re = /#(\d+)\s*=\s*([A-Z0-9_]+)\s*\(/gi;
  let mm;
  while ((mm = re.exec(data))) {
    const id = +mm[1], type = mm[2].toUpperCase();
    let k = re.lastIndex;
    const [args, end] = readList(data, k);
    ents.set(id, { type, args });
    re.lastIndex = end;
  }
  return ents;
}
function readList(s, k) {
  // s[k-1] === '(' ; lit jusqu'à la parenthèse fermante
  const out = [];
  while (k < s.length) {
    const c = s[k];
    if (c === ')') return [out, k + 1];
    if (c === ',' || c === ' ' || c === '\n' || c === '\r' || c === '\t') { k++; continue; }
    if (c === '(') { const [l, e] = readList(s, k + 1); out.push(l); k = e; continue; }
    if (c === "'") {
      let v = ''; k++;
      while (k < s.length) { if (s[k] === "'") { if (s[k + 1] === "'") { v += "'"; k += 2; continue; } k++; break; } v += s[k++]; }
      out.push({ s: decodeStr(v) }); continue;
    }
    if (c === '#') { let e = k + 1; while (/\d/.test(s[e])) e++; out.push({ ref: +s.slice(k + 1, e) }); k = e; continue; }
    if (c === '$' || c === '*') { out.push(null); k++; continue; }
    if (c === '.') { const e = s.indexOf('.', k + 1); out.push({ e: s.slice(k + 1, e) }); k = e + 1; continue; }
    if (/[A-Za-z]/.test(c)) { // valeur typée : IFCLABEL('x')
      let e = k; while (/[A-Za-z0-9_]/.test(s[e])) e++;
      if (s[e] === '(') { const [l, e2] = readList(s, e + 1); out.push(l[0] ?? null); k = e2; continue; }
      k = e; continue;
    }
    let e = k; while (e < s.length && /[-+0-9.Ee]/.test(s[e])) e++;
    out.push(parseFloat(s.slice(k, e))); k = Math.max(e, k + 1);
  }
  return [out, k];
}
function decodeStr(v) {
  return v.replace(/\\X2\\([0-9A-F]+)\\X0\\/gi, (_, hx) => hx.match(/.{4}/g).map((q) => String.fromCharCode(parseInt(q, 16))).join(''))
    .replace(/\\X\\([0-9A-F]{2})/gi, (_, hx) => String.fromCharCode(parseInt(hx, 16))).replace(/\\\\/g, '\\');
}

/** Lit un IFC : rend { plans, counts } (un plan Volum par étage, en cm). */
export function importIFC(text, type = 'maison') {
  const E = parseSTEP(text);
  const get = (r) => (r && r.ref != null ? E.get(r.ref) : null);
  const of = (...types) => [...E.entries()].filter(([, e]) => types.includes(e.type));
  // unité de longueur
  let unit = 1;
  for (const [, e] of of('IFCSIUNIT')) if (e.args[1]?.e === 'LENGTHUNIT') { const pre = e.args[2]?.e; unit = pre === 'MILLI' ? 0.001 : pre === 'CENTI' ? 0.01 : pre === 'DECI' ? 0.1 : 1; }
  for (const [, e] of of('IFCCONVERSIONBASEDUNIT')) if (e.args[1]?.e === 'LENGTHUNIT' && /FOOT/i.test(e.args[2]?.s || '')) unit = 0.3048;
  const cm = (v) => v * unit * 100;

  // repères : matrice 3×3 (colonnes x, y, z) + origine
  const vec = (r) => { const e = get(r); return e ? e.args[0].map(Number) : null; };
  const norm = (v) => { const l = Math.hypot(...v) || 1; return v.map((q) => q / l); };
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  const axis3 = (r) => {
    const e = get(r); if (!e) return { o: [0, 0, 0], x: [1, 0, 0], y: [0, 1, 0], z: [0, 0, 1] };
    const o = (vec(e.args[0]) || [0, 0, 0]).concat([0, 0, 0]).slice(0, 3);
    if (e.type === 'IFCAXIS2PLACEMENT2D') { const x = norm((vec(e.args[1]) || [1, 0]).concat([0]).slice(0, 3)); return { o, x, y: cross([0, 0, 1], x), z: [0, 0, 1] }; }
    const z = norm(vec(e.args[1]) || [0, 0, 1]);
    let x = vec(e.args[2]) || [1, 0, 0]; x = norm(x.map((q, k) => q - z[k] * (x[0] * z[0] + x[1] * z[1] + x[2] * z[2])));
    return { o, x, y: cross(z, x), z };
  };
  const apply = (T, p) => [0, 1, 2].map((k) => T.o[k] + T.x[k] * p[0] + T.y[k] * p[1] + T.z[k] * (p[2] || 0));
  const compose = (A, B) => ({ o: apply(A, B.o), x: [0, 1, 2].map((k) => A.x[k] * B.x[0] + A.y[k] * B.x[1] + A.z[k] * B.x[2]),
    y: [0, 1, 2].map((k) => A.x[k] * B.y[0] + A.y[k] * B.y[1] + A.z[k] * B.y[2]), z: [0, 1, 2].map((k) => A.x[k] * B.z[0] + A.y[k] * B.z[1] + A.z[k] * B.z[2]) });
  const cache = new Map();
  const placement = (r, depth = 0) => {
    const e = get(r); if (!e || depth > 50) return axis3(null);
    if (cache.has(r.ref)) return cache.get(r.ref);
    const T = e.type === 'IFCLOCALPLACEMENT' ? compose(e.args[0] ? placement(e.args[0], depth + 1) : axis3(null), axis3(e.args[1])) : axis3(null);
    cache.set(r.ref, T); return T;
  };

  // étages
  const storeys = of('IFCBUILDINGSTOREY').map(([id, e]) => ({ id, name: e.args[2]?.s || 'Étage', z: cm(typeof e.args[9] === 'number' ? e.args[9] : placement(e.args[5]).o[2]), els: new Set() }));
  storeys.sort((a, b) => a.z - b.z);
  for (const [, e] of of('IFCRELCONTAINEDINSPATIALSTRUCTURE')) {
    const st = storeys.find((s) => s.id === e.args[5]?.ref);
    if (st) for (const r of e.args[4] || []) if (r?.ref) st.els.add(r.ref);
  }
  if (!storeys.length) storeys.push({ id: 0, name: 'Plan', z: 0, els: null });
  const storeyOf = (id) => storeys.find((s) => s.els && s.els.has(id)) || storeys[0];

  // épaisseur par les couches de matériaux
  const layerThick = new Map(), layerList = new Map();
  for (const [, e] of of('IFCRELASSOCIATESMATERIAL')) {
    let mat = get(e.args[5]);
    if (mat?.type === 'IFCMATERIALLAYERSETUSAGE') mat = get(mat.args[0]);
    if (mat?.type === 'IFCMATERIALLAYERSET') {
      const ls = (mat.args[0] || []).map(get).filter(Boolean);
      const t = ls.reduce((s, l) => s + (l.args[1] || 0), 0);
      const list = ls.map((l) => ({ name: l.args[3]?.s || get(l.args[0])?.args[0]?.s || 'Couche', thickness: Math.round(cm(l.args[1] || 0) * 100) / 100 })).filter((l) => l.thickness > 0)
        .map((l) => ({ kind: guessKind(l.name), ...l })).reverse();
      for (const r of e.args[4] || []) if (r?.ref) { layerThick.set(r.ref, t); if (list.length > 1) layerList.set(r.ref, list); }
    }
  }
  // points d'une courbe : IfcPolyline ou IfcIndexedPolyCurve (IFC4)
  const curvePts = (c) => {
    if (!c) return [];
    if (c.type === 'IFCPOLYLINE') return (c.args[0] || []).map((r) => vec(r)).filter(Boolean);
    if (c.type === 'IFCINDEXEDPOLYCURVE') { const l = get(c.args[0]); return l ? (l.args[0] || []).map((q) => q.map(Number)) : []; }
    return [];
  };
  const reps = (e) => { const pds = get(e.args[6]); return pds ? (pds.args[2] || []).map(get).filter(Boolean) : []; };
  const items = (rep) => (rep.args[3] || []).map(get).filter(Boolean);

  const plans = storeys.map((s, k) => {
    const p = makePlan(s.name.replace(/^(Rez-de-chaussée|Sous-sol \d+|Sous-sol|\d+(er|e) étage) — /, '') || s.name, type);
    return p;
  });
  // niveaux : celui le plus proche de 0 = rez-de-chaussée
  const g = storeys.reduce((b, s, k) => (Math.abs(s.z) < Math.abs(storeys[b].z) ? k : b), 0);
  if (storeys.length > 1) plans.forEach((p, k) => { p.level = k - g; });
  const planOf = (id) => plans[storeys.indexOf(storeyOf(id))];
  const counts = { walls: 0, doors: 0, windows: 0 };

  for (const [id, e] of of('IFCWALL', 'IFCWALLSTANDARDCASE', 'IFCWALLELEMENTEDCASE')) {
    const T = placement(e.args[5]);
    let a = null, b = null, thick = layerThick.get(id), height = null;
    for (const rep of reps(e)) {
      const ident = rep.args[1]?.s;
      for (const it of items(rep)) {
        if (ident === 'Axis' && (it.type === 'IFCPOLYLINE' || it.type === 'IFCINDEXEDPOLYCURVE')) {
          const pts = curvePts(it);
          if (pts.length >= 2) { a = apply(T, pts[0]); b = apply(T, pts[pts.length - 1]); }
        }
        if (it.type === 'IFCEXTRUDEDAREASOLID') {
          height = it.args[3];
          const prof = get(it.args[0]);
          if (prof?.type === 'IFCARBITRARYCLOSEDPROFILEDEF' && !a) {
            // contour du mur vu de dessus : son grand côté donne l'axe, la largeur donne l'épaisseur
            const pts = curvePts(get(prof.args[2]));
            if (pts.length >= 3) {
              let best = null;
              for (let k = 0; k < pts.length; k++) { const q = pts[(k + 1) % pts.length], l = Math.hypot(q[0] - pts[k][0], q[1] - pts[k][1]); if (!best || l > best.l) best = { l, d: [(q[0] - pts[k][0]) / (l || 1), (q[1] - pts[k][1]) / (l || 1)] }; }
              const [dx, dy] = best.d, along = pts.map((q) => q[0] * dx + q[1] * dy), across = pts.map((q) => -q[0] * dy + q[1] * dx);
              const a0 = Math.min(...along), a1 = Math.max(...along), c0 = Math.min(...across), c1 = Math.max(...across), cc = (c0 + c1) / 2;
              const S = compose(T, axis3(it.args[1]));
              a = apply(S, [a0 * dx - cc * dy, a0 * dy + cc * dx, 0]); b = apply(S, [a1 * dx - cc * dy, a1 * dy + cc * dx, 0]);
              thick ??= c1 - c0;
            }
          }
          if (prof?.type === 'IFCRECTANGLEPROFILEDEF') {
            thick ??= prof.args[4];
            if (!a) {
              const P2 = axis3(prof.args[2]), S = compose(T, axis3(it.args[1]));
              const half = prof.args[3] / 2;
              a = apply(S, apply(P2, [-half, 0, 0])); b = apply(S, apply(P2, [half, 0, 0]));
            }
          }
        }
      }
    }
    if (!a || !b) continue;
    const w = { id: uid(), a: P(cm(a[0]), -cm(a[1])), b: P(cm(b[0]), -cm(b[1])), thickness: Math.max(cm(thick || 0.2), 1), height: Math.max(cm(height || 2.5), 10) };
    if (dist(w.a, w.b) < 1) continue;
    if (layerList.has(id)) w.layers = layerList.get(id);
    planOf(id).walls.push(w); counts.walls++;
  }

  for (const [id, e] of of('IFCDOOR', 'IFCWINDOW', 'IFCDOORSTANDARDCASE', 'IFCWINDOWSTANDARDCASE')) {
    const door = e.type.startsWith('IFCDOOR');
    const T = placement(e.args[5]);
    const wRaw = e.args[9] || (door ? 0.83 : 1) / unit, hRaw = e.args[8] || (door ? 2.04 : 1.15) / unit;
    const wd = cm(wRaw), ht = cm(hRaw);
    const c3 = apply(T, [wRaw / 2, 0, 0]);
    let plan = planOf(id);
    // une porte est souvent rangée sous son mur : on prend l'étage dont l'altitude est la plus proche
    if (!storeyOf(id).els?.has(id)) plan = plans[storeys.reduce((bk, s, k) => (Math.abs(cm(c3[2]) - s.z) < Math.abs(cm(c3[2]) - storeys[bk].z) ? k : bk), 0)];
    const c = P(cm(c3[0]), -cm(c3[1]));
    let best = null;
    for (const w of plan.walls) { const pr = wallProject(w, c); if (pr.dist < w.thickness + 40 && (!best || pr.dist < best.pr.dist)) best = { w, pr }; }
    if (!best) continue;
    const it = makeItem(door ? 'door' : 'window');
    const st = storeys[plans.indexOf(plan)];
    Object.assign(it, { wallID: best.w.id, t: Math.min(Math.max(best.pr.t, wd / 2), wallLength(best.w) - wd / 2), width: wd, height: ht, elevation: Math.max(0, Math.round(cm(T.o[2]) - st.z)) });
    if (door) { it.elevation = 0; const st = styleFromIfc(e.args[11]); if (st) it.style = st; }
    plan.items.push(it); door ? counts.doors++ : counts.windows++;
  }
  // poteaux et poutres : boîte englobante de leur volume (profil rectangle extrudé)
  counts.columns = 0; counts.beams = 0;
  for (const [id, e] of of('IFCCOLUMN', 'IFCBEAM', 'IFCCOLUMNSTANDARDCASE', 'IFCBEAMSTANDARDCASE')) {
    const T = placement(e.args[5]);
    let pts = [];
    for (const rep of reps(e)) for (const it of items(rep)) {
      if (it.type !== 'IFCEXTRUDEDAREASOLID') continue;
      const prof = get(it.args[0]); if (prof?.type !== 'IFCRECTANGLEPROFILEDEF') continue;
      const S = compose(T, axis3(it.args[1])), P2 = axis3(prof.args[2]), dir = vec(it.args[2]) || [0, 0, 1], hgt = it.args[3] || 0;
      for (const sx of [-1, 1]) for (const sy of [-1, 1]) for (const k of [0, 1]) {
        const q = apply(P2, [sx * prof.args[3] / 2, sy * prof.args[4] / 2, 0]);
        pts.push(apply(S, [q[0] + dir[0] * hgt * k, q[1] + dir[1] * hgt * k, (dir[2] ?? 0) * hgt * k]));
      }
    }
    if (!pts.length) continue;
    const xs = pts.map((q) => cm(q[0])), ys = pts.map((q) => -cm(q[1])), zs = pts.map((q) => cm(q[2]));
    const plan = planOf(id), st = storeys[plans.indexOf(plan)];
    const beam = e.type.startsWith('IFCBEAM');
    const f = { id: uid(), model: beam ? 'poutre-beton' : 'poteau-beton', name: e.args[2]?.s || (beam ? 'Poutre' : 'Poteau'), shape: beam ? 'beam' : 'column', color: 'gris', rotation: 0,
      pos: P((Math.min(...xs) + Math.max(...xs)) / 2, (Math.min(...ys) + Math.max(...ys)) / 2),
      width: Math.max(Math.max(...xs) - Math.min(...xs), 1), depth: Math.max(Math.max(...ys) - Math.min(...ys), 1), height: Math.max(Math.max(...zs) - Math.min(...zs), 1),
      elevation: Math.max(0, Math.round(Math.min(...zs) - st.z)) };
    plan.furniture.push(f); beam ? counts.beams++ : counts.columns++;
  }
  // épaisseur des planchers
  for (const [id, e] of of('IFCSLAB')) {
    const plan = planOf(id); if (plan.slab != null) continue;
    for (const rep of reps(e)) for (const it of items(rep)) if (it.type === 'IFCEXTRUDEDAREASOLID') { const t = cm(it.args[3] || 0); if (t >= 5 && t <= 80) plan.slab = Math.round(t * 10) / 10; }
  }
  return { plans: plans.filter((p) => p.walls.length), counts };
}

/** Devine la matière d'une couche importée d'après son nom. */
function guessKind(name) {
  const n = name.toLowerCase();
  const tests = [['isolant', /isol|laine|polystyr|pse|pir|ouate|insul|mineral wool/], ['placo', /pl[aâ]tre|placo|gypse|gypsum|ba13|plaster/], ['brique', /brique|brick/],
    ['parpaing', /parpaing|bloc|block|agglo/], ['beton', /b[eé]ton|concrete/], ['bardage', /bardage|cladding|siding/], ['bois', /bois|wood|timber|ossature/],
    ['air', /air/], ['enduit', /enduit|render|cr[eé]pi|mortier/], ['pierre', /pierre|stone/]];
  for (const [k, re] of tests) if (re.test(n)) return k;
  return 'beton';
}
