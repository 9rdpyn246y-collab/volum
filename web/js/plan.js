// PlanCanvas — la feuille de plan 2D : grille, murs et cotes, portes, fenêtres, prises, interrupteurs, lampes, meubles.
// Souris, trackpad et écran tactile.
import {
  P, add, sub, mul, dist, wallLength, wallDir, wallNormal, wallPoint, wallProject, makeWall, makeItem,
  ITEM_KINDS, furnCorners, furnContains, bounds, findRooms, centroid, fmtCm, fmtArea, splitWall, deleteWall, addRectangle, uid, roomFloorId,
} from './model.js';
import * as Cat from './catalog.js';
import { editor } from './editor.js';
import { checkNorms, usageOf, USAGES, isSpot, itemPoint } from './norms.js';
import * as Elec from './electric.js';
import { elecMatch } from './electric.js';
import { symbolOf, drawOps } from './symbols.js';
import { doorSymbol, applyLastStyle } from './doors.js';
import * as Lights from './lights.js';
import { windowSymbol, applyLastWindow } from './windows.js';
import * as Bld from './building.js';
import { planForVersion } from './model.js';
import { isStructure, layerColor, layerTotal } from './structure.js';
import * as Ter from './terrain.js';
import * as Pre from './precise.js';

export const PAL = {
  accent: '#0071E3', accentLight: '#94C4FC', electric: '#C77700', warn: '#9A6700', sheet: '#FFFFFF',
  ink: '#1F242B', text: '#333B45', dim: '#6E6E73',
};
// v1.35 : mode sombre (suit le réglage du Mac / de l'iPhone). L'impression et le PDF restent toujours clairs.
const DARK = {
  accent: '#0A84FF', accentLight: '#409CFF', electric: '#FF9F0A', warn: '#FFB340', sheet: '#1C1C1E',
  ink: '#E5E5EA', text: '#D1D1D6', dim: '#98989D',
};
const darkMQ = typeof matchMedia === 'function' ? matchMedia('(prefers-color-scheme: dark)') : null;
export const isDark = () => !!darkMQ?.matches;
// texte avec un liseré couleur feuille : reste lisible quand il passe sur un meuble ou un autre texte
function haloText(g, t, x, y, maxW) {
  g.save(); g.lineJoin = 'round'; g.lineWidth = 3; g.strokeStyle = rgba(PAL.sheet, 0.85); g.strokeText(t, x, y, maxW); g.restore();
  g.fillText(t, x, y, maxW);
}
// raccourcit un texte avec « … » pour qu'il tienne dans maxW
function fitText(g, t, maxW) {
  if (g.measureText(t).width <= maxW) return t;
  while (t.length > 1 && g.measureText(t + '…').width > maxW) t = t.slice(0, -1);
  return t.length > 1 ? t + '…' : '';
}
const rgba = (hex, a) => {
  const v = parseInt(hex.slice(1), 16);
  return `rgba(${(v >> 16) & 255},${(v >> 8) & 255},${v & 255},${a})`;
};

export class PlanCanvas {
  constructor(canvas, { onLength } = {}) {
    this.cv = canvas;
    this.g = canvas.getContext('2d');
    this.scale = 1.5; // px par cm
    this.off = P(80, 80);
    this.drag = null;
    this.hover = null;
    this.chain = null; // crayon : { start, last }
    this.typed = ''; // longueur tapée au clavier pendant le tracé
    this.onLength = onLength || (() => {});
    this.pointers = new Map();
    this.fitted = false;
    this.bind();
    new ResizeObserver(() => this.resize()).observe(canvas);
    darkMQ?.addEventListener?.('change', () => this.draw());
    editor.on((w) => { if (w === 'open' || w === 'plan') { this.chain = null; this.fit(); } this.draw(); });
  }

  // ---------- repères ----------
  toView(p) { return P(this.off.x + p.x * this.scale, this.off.y + p.y * this.scale); }
  toPlan(v) { return P((v.x - this.off.x) / this.scale, (v.y - this.off.y) / this.scale); }
  cm(px) { return px / this.scale; }

  resize() {
    const r = this.cv.getBoundingClientRect();
    if (!r.width || !r.height) return;
    const dpr = window.devicePixelRatio || 1;
    this.cv.width = Math.round(r.width * dpr); this.cv.height = Math.round(r.height * dpr);
    this.w = r.width; this.h = r.height; this.dpr = dpr;
    if (!this.fitted) this.fit(); else this.draw();
  }

  fit() {
    const plan = editor.plan;
    if (!plan || !this.w || this.w < 120 || this.h < 120) return;
    this.fitted = true;
    let b = bounds(plan);
    if (!b && plan.underlay?.length) {
      const xs = plan.underlay.flatMap((q) => [q[0], q[2]]), ys = plan.underlay.flatMap((q) => [q[1], q[3]]);
      b = { min: P(Math.min(...xs), Math.min(...ys)), max: P(Math.max(...xs), Math.max(...ys)) };
    }
    b = b || { min: P(0, 0), max: P(400, 300) };
    // la parcelle compte dans le cadrage
    const tp = Ter.parcelPoints(Ter.terrainOf(plan, editor.project));
    if (tp.length && editor.layers?.terrain !== false) {
      b = { min: P(Math.min(b.min.x, ...tp.map((q) => q.x)), Math.min(b.min.y, ...tp.map((q) => q.y))), max: P(Math.max(b.max.x, ...tp.map((q) => q.x)), Math.max(b.max.y, ...tp.map((q) => q.y))) };
    }
    const bw = Math.max(b.max.x - b.min.x, 200), bh = Math.max(b.max.y - b.min.y, 200);
    const mx = Math.min(160, this.w * 0.25), my = Math.min(160, this.h * 0.25);
    this.scale = Math.min((this.w - mx) / bw, (this.h - my) / bh, 4);
    this.scale = Math.max(this.scale, 0.05);
    const cx = (b.min.x + b.max.x) / 2, cy = (b.min.y + b.max.y) / 2;
    this.off = P(this.w / 2 - cx * this.scale, this.h / 2 - cy * this.scale);
    this.draw();
  }

  zoomAt(v, k) {
    const before = this.toPlan(v);
    this.scale = Math.min(Math.max(this.scale * k, 0.05), 12);
    const after = this.toView(before);
    this.off = P(this.off.x + v.x - after.x, this.off.y + v.y - after.y);
    this.draw();
  }

  // ---------- recherche sous le pointeur ----------
  hitItem(p) {
    const plan = editor.plan; const r = this.cm(14);
    let best = null;
    for (const i of plan.items) {
      let c;
      if (ITEM_KINDS[i.kind].onWall) {
        const w = plan.walls.find((x) => x.id === i.wallID); if (!w) continue;
        if (ITEM_KINDS[i.kind].opening) {
          const pr = wallProject(w, p);
          if (Math.abs(pr.t - i.t) <= i.width / 2 && pr.dist <= w.thickness / 2 + this.cm(6)) return i;
          continue;
        }
        c = add(wallPoint(w, i.t), mul(wallNormal(w), i.side * (w.thickness / 2 + this.cm(14))));
      } else c = i.pos;
      const d = dist(c, p);
      if (d < r && (!best || d < best[1])) best = [i, d];
    }
    return best?.[0] || null;
  }
  hitWall(p, extra = 6) {
    let best = null;
    for (const w of editor.plan.walls) {
      const d = wallProject(w, p).dist;
      if (d <= w.thickness / 2 + this.cm(extra) && (!best || d < best[1])) best = [w, d];
    }
    return best?.[0] || null;
  }
  hitEnd(p) {
    const r = this.cm(10);
    for (const w of editor.plan.walls) {
      if (dist(w.a, p) < r) return { w, end: 'a' };
      if (dist(w.b, p) < r) return { w, end: 'b' };
    }
    return null;
  }
  hitFurniture(p) {
    const f = editor.plan.furniture;
    for (const rug of [false, true]) for (let k = f.length - 1; k >= 0; k--) if ((f[k].shape === 'rug') === rug && furnContains(f[k], p)) return f[k];
    return null;
  }

  /** Aimante un point : bouts de murs proches, sinon grille de 5 cm (1 cm si très zoomé). */
  snap(p, { exclude = null, from = null } = {}) {
    const r = this.cm(12);
    this.snapKind = null;
    for (const w of editor.plan.walls) {
      if (w === exclude) continue;
      for (const e of [w.a, w.b]) if (dist(e, p) < r) { this.snapKind = { p: { ...e }, kind: 'end' }; return { ...e }; }
    }
    // dessin précis (v1.27) : milieu, intersection, perpendiculaire, sur le mur, lignes de construction
    if (['wall', 'arc', 'guide', 'measure'].includes(editor.tool)) {
      const s = Pre.snapPoint(editor.plan, p, r, { from, exclude });
      if (s) { this.snapKind = s; return s.p; }
    }
    if (from) {
      // angles droits et 45° quand on est proche
      const d = sub(p, from); const L = Math.hypot(d.x, d.y);
      if (L > 1) {
        const a = Math.atan2(d.y, d.x); const step = Math.PI / 4;
        const ra = Math.round(a / step) * step;
        if (Math.abs(a - ra) < 0.07) p = add(from, P(Math.cos(ra) * L, Math.sin(ra) * L));
      }
    }
    const g = this.scale > 4 ? 1 : 5;
    return P(Math.round(p.x / g) * g, Math.round(p.y / g) * g);
  }

  // ---------- événements ----------
  bind() {
    const cv = this.cv;
    const pos = (e) => { const r = cv.getBoundingClientRect(); return P(e.clientX - r.left, e.clientY - r.top); };

    cv.addEventListener('wheel', (e) => {
      e.preventDefault();
      const v = pos(e);
      const isMouseWheel = e.deltaMode !== 0 || (e.deltaX === 0 && Math.abs(e.deltaY) >= 40 && Number.isInteger(e.deltaY));
      if (e.ctrlKey || e.metaKey || isMouseWheel) this.zoomAt(v, Math.exp(-e.deltaY * (e.ctrlKey ? 0.01 : 0.0018)));
      else { this.off = P(this.off.x - e.deltaX, this.off.y - e.deltaY); this.draw(); }
    }, { passive: false });

    cv.addEventListener('pointerdown', (e) => {
      cv.setPointerCapture(e.pointerId);
      this.pointers.set(e.pointerId, pos(e));
      if (this.pointers.size === 2) { // pincer pour zoomer (tactile)
        const [a, b] = [...this.pointers.values()];
        this.drag = { type: 'pinch', d: dist(a, b), mid: mul(add(a, b), 0.5) };
        return;
      }
      if (this.pointers.size > 2) return;
      this.down(pos(e), e);
    });
    cv.addEventListener('pointermove', (e) => {
      if (this.pointers.has(e.pointerId)) this.pointers.set(e.pointerId, pos(e));
      if (this.drag?.type === 'pinch' && this.pointers.size === 2) {
        const [a, b] = [...this.pointers.values()];
        const d = dist(a, b), mid = mul(add(a, b), 0.5);
        this.off = P(this.off.x + mid.x - this.drag.mid.x, this.off.y + mid.y - this.drag.mid.y);
        this.zoomAt(mid, d / Math.max(this.drag.d, 1));
        this.drag.d = d; this.drag.mid = mid;
        return;
      }
      this.move(pos(e), e);
      const v = pos(e), mark = (this.normMarks || []).find((n) => Math.abs(n.v.x - v.x) < 11 && Math.abs(n.v.y - v.y) < 11);
      const tip = mark ? mark.text : '';
      if (cv.title !== tip) cv.title = tip;
    });
    const up = (e) => {
      this.pointers.delete(e.pointerId);
      if (this.drag?.type === 'pinch') { if (this.pointers.size === 0) this.drag = null; return; }
      this.up(pos(e), e);
    };
    cv.addEventListener('pointerup', up);
    cv.addEventListener('pointercancel', up);
    cv.addEventListener('pointerleave', () => { if (!this.drag) { this.hover = null; this.draw(); } });
    cv.addEventListener('dblclick', () => { if (editor.tool === 'wall') this.endChain(); });
    cv.addEventListener('contextmenu', (e) => e.preventDefault());
  }

  down(v, e) {
    const plan = editor.plan; if (!plan) return;
    const p = this.toPlan(v);
    if (e.button === 1 || e.button === 2 || this.spaceDown) { this.drag = { type: 'pan', v, off: { ...this.off } }; return; }
    const tool = editor.tool;

    // relier un interrupteur à des lampes (v1.31) : chaque clic sur une lampe l'ajoute ou l'enlève
    if (editor.linking) {
      const s = plan.items.find((x) => x.id === editor.linking), it = this.hitItem(p);
      if (s && it?.kind === 'lamp') {
        editor.change(() => { const c = new Set(s.controls || []); if (c.has(it.id)) c.delete(it.id); else c.add(it.id); s.controls = [...c]; if (!s.circuit && it.circuit) s.circuit = it.circuit; });
      } else if (!it || it.id !== s?.id) editor.setLinking(null);
      this.draw(); return;
    }

    if (tool === 'select') {
      const sel = editor.sel;
      // bout du mur sélectionné (ou de n'importe quel mur)
      const end = this.hitEnd(p);
      if (end && (sel?.kind === 'wall' || true) && !this.hitItem(p)) {
        editor.snapshot();
        const pt = end.w[end.end];
        const linked = [];
        for (const w of plan.walls) for (const k of ['a', 'b']) if (dist(w[k], pt) < 2) linked.push([w, k]);
        editor.select({ kind: 'wall', id: end.w.id });
        this.drag = { type: 'end', linked, wall: end.w, moved: false };
        return;
      }
      const item = this.hitItem(p);
      if (item) { editor.snapshot(); editor.select({ kind: 'item', id: item.id }); this.drag = { type: 'item', item, moved: false }; return; }
      const f = this.hitFurniture(p);
      if (f) { editor.snapshot(); editor.select({ kind: 'furniture', id: f.id }); this.drag = { type: 'furn', f, grab: sub(p, f.pos), moved: false }; return; }
      const w = this.hitWall(p);
      if (w) {
        editor.snapshot();
        editor.select({ kind: 'wall', id: w.id });
        const linked = [];
        for (const o of plan.walls) if (o !== w) for (const k of ['a', 'b']) {
          if (dist(o[k], w.a) < 2) linked.push([o, k, 'a']);
          else if (dist(o[k], w.b) < 2) linked.push([o, k, 'b']);
        }
        this.drag = { type: 'wall', w, start: p, a: { ...w.a }, b: { ...w.b }, linked, moved: false };
        return;
      }
      editor.select(null);
      this.drag = { type: 'pan', v, off: { ...this.off } };
      return;
    }

    if (tool === 'measure') {
      const s = this.snap(p);
      this.measure = { a: s, b: { ...s } };
      this.drag = { type: 'measure' };
      this.draw(); return;
    }
    if (tool === 'room') {
      const s = this.snap(p);
      this.drag = { type: 'room', a: s, b: s };
      return;
    }

    if (tool === 'guide') {
      const s = this.snap(p, { from: this.guideA });
      if (!this.guideA) { this.guideA = s; this.draw(); return; }
      if (dist(s, this.guideA) < 1) return;
      const a = this.guideA; this.guideA = null;
      editor.change((plan) => { plan.guides = [...(plan.guides || []), [a.x, a.y, s.x, s.y].map((v) => Math.round(v * 10) / 10)]; });
      return;
    }
    if (tool === 'arc') {
      const s = this.snap(p, { from: this.arcPts?.[this.arcPts.length - 1] });
      this.arcPts = [...(this.arcPts || []), s];
      if (this.arcPts.length === 3) {
        const [a, b, m] = this.arcPts; this.arcPts = null;
        const pts = Pre.arcPoints(a, m, b);
        if (pts.length > 2) editor.change((plan) => { for (let k = 0; k + 1 < pts.length; k++) plan.walls.push({ ...makeWall(pts[k], pts[k + 1], plan.type), hideDim: true }); });
        else this.flash('Les trois points sont alignés : pas d\'arc');
      }
      this.draw(); return;
    }
    if (tool === 'wall') {
      const s = this.snap(p, { from: this.chain?.last });
      if (!this.chain) { this.chain = { start: s, last: s, count: 0 }; this.typed = ''; this.onLength(''); this.draw(); return; }
      this.addChainWall(s);
      return;
    }

    if (['door', 'window', 'outlet', 'lightSwitch'].includes(tool)) {
      const w = this.hitWall(p, 30);
      if (!w) { this.flash('Clique sur un mur'); return; }
      const pr = wallProject(w, p);
      editor.change((plan) => {
        const i = makeItem(tool);
        if (tool === 'door') applyLastStyle(i);   // le dernier type de porte choisi (v1.46)
        if (tool === 'window') applyLastWindow(i);   // et de fenêtre (v1.58)
        i.wallID = w.id;
        i.t = Math.min(Math.max(pr.t, i.width / 2), wallLength(w) - i.width / 2);
        const n = wallNormal(w);
        i.side = ((p.x - wallPoint(w, pr.t).x) * n.x + (p.y - wallPoint(w, pr.t).y) * n.y) >= 0 ? 1 : -1;
        const ps = editor.placingSymbol; if (ps && ps.kind === tool) i.symbol = ps.id;
        plan.items.push(i);
        editor.sel = { kind: 'item', id: i.id };
      });
      return;
    }

    if (tool === 'lamp') {
      editor.change((plan) => {
        const i = makeItem('lamp'); i.pos = this.snap(p);
        const ps = editor.placingSymbol, top = plan.walls.length ? Math.max(...plan.walls.map((x) => x.height)) : 250;
        if (ps && ps.kind === 'lamp') {
          // symbole de la bibliothèque : le type de lampe qui va avec (v1.57)
          const t = Lights.typeForSymbol(ps.id); if (t) Lights.setLampType(i, t.id, top, false);
          if (!t) i.symbol = ps.id;
        } else Lights.applyLastLamp(i, top);   // le dernier type de lampe choisi
        plan.items.push(i); editor.sel = { kind: 'item', id: i.id };
      });
      return;
    }

    if (tool === 'furniture' && editor.placing) {
      const m = editor.placing;
      editor.change((plan) => {
        const f = { id: uid(), model: m.id, name: m.name, shape: m.shape, pos: this.snap(p), rotation: 0, width: m.width, depth: m.depth, height: m.height, color: m.color };
        plan.furniture.push(f);
        editor.sel = { kind: 'furniture', id: f.id };
      });
      editor.setTool('select');
    }
  }

  move(v, e) {
    const plan = editor.plan; if (!plan) return;
    const p = this.toPlan(v);
    this.hover = p;
    const d = this.drag;
    if (d) {
      if (d.type === 'pan') { this.off = P(d.off.x + v.x - d.v.x, d.off.y + v.y - d.v.y); }
      else if (d.type === 'room') { d.b = this.snap(p); }
      else if (d.type === 'measure') { this.measure.b = this.snap(p, { from: this.measure.a }); }
      else if (d.type === 'end') {
        const s = this.snap(p, { exclude: d.wall });
        for (const [w, k] of d.linked) w[k] = { ...s };
        d.moved = true; editor.emit('live');
      } else if (d.type === 'wall') {
        let dv = sub(p, d.start); const g = 5; dv = P(Math.round(dv.x / g) * g, Math.round(dv.y / g) * g);
        d.w.a = add(d.a, dv); d.w.b = add(d.b, dv);
        for (const [o, k, which] of d.linked) o[k] = { ...d.w[which] };
        d.moved = true; editor.emit('live');
      } else if (d.type === 'item') {
        const i = d.item;
        if (ITEM_KINDS[i.kind].onWall) {
          const w = this.hitWall(p, 40) || plan.walls.find((x) => x.id === i.wallID);
          if (w) {
            const pr = wallProject(w, p);
            i.wallID = w.id;
            const half = ITEM_KINDS[i.kind].opening ? i.width / 2 : 4;
            i.t = Math.min(Math.max(Math.round(pr.t), half), wallLength(w) - half);
            if (!ITEM_KINDS[i.kind].opening) {
              const n = wallNormal(w), q = wallPoint(w, pr.t);
              i.side = ((p.x - q.x) * n.x + (p.y - q.y) * n.y) >= 0 ? 1 : -1;
            }
          }
        } else i.pos = this.snap(p);
        d.moved = true; editor.emit('live');
      } else if (d.type === 'furn') {
        const np = sub(p, d.grab); d.f.pos = P(Math.round(np.x), Math.round(np.y));
        d.moved = true; editor.emit('live');
      }
      this.draw();
      return;
    }
    // curseur
    let cur = 'default';
    if (editor.tool === 'select') {
      if (this.hitEnd(p)) cur = 'move';
      else if (this.hitItem(p) || this.hitFurniture(p) || this.hitWall(p)) cur = 'pointer';
      else cur = 'grab';
    } else cur = 'crosshair';
    this.cv.style.cursor = cur;
    this.draw();
  }

  up(v) {
    const d = this.drag; this.drag = null;
    if (!d) return;
    if (d.type === 'room') {
      const x0 = Math.min(d.a.x, d.b.x), y0 = Math.min(d.a.y, d.b.y), w = Math.abs(d.b.x - d.a.x), h = Math.abs(d.b.y - d.a.y);
      if (w >= 30 && h >= 30) editor.change((plan) => addRectangle(plan, w, h, P(x0, y0)));
      else this.flash('Fais glisser pour dessiner une pièce');
    } else if (['end', 'wall', 'item', 'furn'].includes(d.type)) {
      if (d.moved) editor.changed(); else editor.undoStack.pop();
    }
    this.draw();
  }

  addChainWall(s) {
    const c = this.chain;
    if (dist(s, c.last) < 1) { this.endChain(); return; }
    editor.change((plan) => plan.walls.push(makeWall(c.last, s, plan.type)));
    c.last = s; c.count++;
    this.typed = ''; this.onLength('');
    if (dist(s, c.start) < 1 && c.count > 1) this.endChain();
  }
  endChain() { this.chain = null; this.typed = ''; this.onLength(null); this.draw(); }

  /** Clavier pendant le tracé au crayon : longueur en cm puis Entrée. */
  key(e) {
    if (e.key === 'Escape' && (this.guideA || this.arcPts)) { this.guideA = null; this.arcPts = null; this.draw(); return true; }
    if (editor.tool !== 'wall' || !this.chain) return false;
    if (Pre.ENTRY_CHARS.test(e.key)) { this.typed += e.key === '.' ? ',' : e.key; this.onLength(this.typed); this.draw(); return true; }
    if (e.key === 'Backspace' && this.typed) { this.typed = this.typed.slice(0, -1); this.onLength(this.typed); this.draw(); return true; }
    if (e.key === 'Enter') {
      const c = this.chain;
      const q = Pre.parseEntry(this.typed, c.last, this.hover ? this.snap(this.hover, { from: c.last }) : null);
      if (q) this.addChainWall(P(Math.round(q.x * 10) / 10, Math.round(q.y * 10) / 10));
      else this.endChain();
      return true;
    }
    if (e.key === 'Escape') { this.endChain(); return true; }
    return false;
  }

  flash(msg) { this.flashMsg = { msg, t: performance.now() }; this.draw(); setTimeout(() => this.draw(), 1600); }

  // ---------- dessin ----------
  /** Entoure en bleu, quelques secondes, ce que l'IA vient d'ajouter ou de modifier. */
  highlightIds(ids) {
    this.highlight = new Set(ids); this.draw();
    clearTimeout(this._hl); this._hl = setTimeout(() => { this.highlight = null; this.draw(); }, 6000);
  }
  /** Plan électrique : couleur du circuit autour de chaque élément, liens interrupteur → lampes, légende. */
  /** L'étage du dessous en gris clair, et ses escaliers en bleu. */
  /** Fond de plan DXF importé : traits gris fins, à décalquer. */
  /** Lignes de construction (v1.27) : droites infinies en tirets fins, jamais imprimées. */
  drawGuides(plan) {
    const gs = Pre.guidesOf(plan); if (!gs.length) return;
    const g = this.g, R = (this.w + this.h) / this.scale * 2;
    g.strokeStyle = rgba('#8B5CF6', 0.7); g.lineWidth = 1; g.setLineDash([8, 3, 2, 3]);
    for (const q of gs) {
      const a = P(q[0], q[1]), b = P(q[2], q[3]), L = dist(a, b), u = P((b.x - a.x) / L, (b.y - a.y) / L);
      const c = this.toPlan(P(this.w / 2, this.h / 2)), t = (c.x - a.x) * u.x + (c.y - a.y) * u.y;
      const p0 = this.toView(add(a, mul(u, t - R))), p1 = this.toView(add(a, mul(u, t + R)));
      g.beginPath(); g.moveTo(p0.x, p0.y); g.lineTo(p1.x, p1.y); g.stroke();
    }
    g.setLineDash([]);
  }
  /** Repère d'accrochage (carré, triangle, croix…) avec son nom, et aperçus des outils Arc et Ligne. */
  drawPrecise(plan) {
    const g = this.g, tool = editor.tool;
    if (!['wall', 'arc', 'guide', 'measure'].includes(tool) || !this.hover) return;
    const from = tool === 'guide' ? this.guideA : tool === 'arc' ? this.arcPts?.[this.arcPts.length - 1] : tool === 'wall' ? this.chain?.last : null;
    const h = this.snap(this.hover, { from });
    const k = this.snapKind;
    if (tool === 'guide' && this.guideA) {
      const a = this.toView(this.guideA), b = this.toView(h);
      g.strokeStyle = '#8B5CF6'; g.lineWidth = 1.2; g.setLineDash([8, 3, 2, 3]); g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); g.stroke(); g.setLineDash([]);
    }
    if (tool === 'arc' && this.arcPts?.length) {
      const pts = this.arcPts.length === 1 ? [this.arcPts[0], h] : Pre.arcPoints(this.arcPts[0], h, this.arcPts[1]);
      g.strokeStyle = PAL.accent; g.lineWidth = Math.max(PLAN_THICK(plan) * this.scale, 2); g.globalAlpha = 0.45; g.lineCap = 'round';
      g.beginPath(); pts.forEach((q, i) => { const v = this.toView(q); i ? g.lineTo(v.x, v.y) : g.moveTo(v.x, v.y); }); g.stroke();
      g.globalAlpha = 1; g.lineCap = 'butt';
      for (const q of this.arcPts) { const v = this.toView(q); g.fillStyle = PAL.accent; g.beginPath(); g.arc(v.x, v.y, 4, 0, Math.PI * 2); g.fill(); }
    }
    if (!k || k.kind === 'end' && tool === 'wall') return;
    const v = this.toView(k.p), c = '#E5484D';
    g.strokeStyle = c; g.lineWidth = 1.6; g.beginPath();
    if (k.kind === 'end') g.rect(v.x - 5, v.y - 5, 10, 10);
    else if (k.kind === 'mid') { g.moveTo(v.x, v.y - 6); g.lineTo(v.x + 6, v.y + 5); g.lineTo(v.x - 6, v.y + 5); g.closePath(); }
    else if (k.kind === 'inter') { g.moveTo(v.x - 5, v.y - 5); g.lineTo(v.x + 5, v.y + 5); g.moveTo(v.x + 5, v.y - 5); g.lineTo(v.x - 5, v.y + 5); }
    else if (k.kind === 'perp') { g.moveTo(v.x - 6, v.y + 5); g.lineTo(v.x + 6, v.y + 5); g.moveTo(v.x - 2, v.y + 5); g.lineTo(v.x - 2, v.y - 6); }
    else { g.arc(v.x, v.y, 5, 0, Math.PI * 2); }
    g.stroke();
    g.font = '600 10px ui-sans-serif, -apple-system, "Segoe UI", sans-serif'; g.textAlign = 'left'; g.textBaseline = 'middle';
    const t = Pre.KINDS[k.kind], tw = g.measureText(t).width;
    g.fillStyle = rgba(PAL.sheet, 0.92); g.fillRect(v.x + 9, v.y - 17, tw + 8, 14);
    g.fillStyle = c; g.fillText(t, v.x + 13, v.y - 10);
  }
  /** Parcelle (tirets verts, longueur des côtés), reculs de la maison, pente du terrain et nord (v1.26). */
  drawTerrain(plan, t) {
    const pts = Ter.parcelPoints(t); if (pts.length < 3) return;
    const g = this.g, green = '#2E8B57';
    this.path(pts.map((q) => this.toView(q)));
    g.fillStyle = rgba('#7FB069', 0.10); g.fill();
    g.setLineDash([10, 4, 2, 4]); g.strokeStyle = green; g.lineWidth = 1.6; g.stroke(); g.setLineDash([]);
    // longueur de chaque côté, à l'extérieur
    const c = pts.reduce((a, q) => P(a.x + q.x / pts.length, a.y + q.y / pts.length), P(0, 0));
    g.font = '600 11px ui-sans-serif, -apple-system, "Segoe UI", sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle';
    pts.forEach((a, i) => {
      const b = pts[(i + 1) % pts.length], L = dist(a, b); if (L * this.scale < 40) return;
      const mid = P((a.x + b.x) / 2, (a.y + b.y) / 2), n = P((b.y - a.y) / L, -(b.x - a.x) / L);
      const out = (mid.x - c.x) * n.x + (mid.y - c.y) * n.y >= 0 ? 1 : -1;
      const v = this.toView(P(mid.x + n.x * out * this.cm(14), mid.y + n.y * out * this.cm(14)));
      g.fillStyle = green; g.fillText((L / 100).toFixed(2).replace('.', ',') + ' m', v.x, v.y);
    });
    // reculs : distance de la maison à chaque limite
    for (const s of Ter.setbacks(plan, t)) {
      if (!s || s.d < 1 || s.d * this.scale < 26) continue;
      const a = this.toView(s.from), b = this.toView(s.to);
      g.strokeStyle = rgba(green, 0.8); g.lineWidth = 1; g.setLineDash([3, 3]); g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); g.stroke(); g.setLineDash([]);
      for (const q of [a, b]) { g.beginPath(); g.arc(q.x, q.y, 2.2, 0, Math.PI * 2); g.fillStyle = green; g.fill(); }
      const txt = 'recul ' + (s.d / 100).toFixed(2).replace('.', ',') + ' m', tw = g.measureText(txt).width, m = P((a.x + b.x) / 2, (a.y + b.y) / 2);
      g.fillStyle = rgba(PAL.sheet, 0.9); roundRect(g, m.x - tw / 2 - 3, m.y - 8, tw + 6, 16, 3); g.fill();
      g.fillStyle = green; g.fillText(txt, m.x, m.y + 0.5);
    }
    // nom de la parcelle et surface
    const top = pts.reduce((a, q) => (q.y < a.y ? q : a), pts[0]), tv = this.toView(c);
    const area = t.area || Ter.polyArea(pts) / 1e4;
    g.fillStyle = rgba(green, 0.9); g.font = '600 12px ui-sans-serif, -apple-system, "Segoe UI", sans-serif';
    const label = (t.ref || 'Parcelle') + ' · ' + Math.round(area) + ' m²';
    const lv = this.toView(P(c.x, top.y)), ly = Math.max(lv.y + 16, 14); g.fillText(label, tv.x, ly);
    // pente : flèche qui descend
    if (t.slope) {
      const a = (t.slopeDir || 0) * Math.PI / 180, d = P(Math.sin(a), -Math.cos(a)), L = 46;
      const p0 = P(tv.x - d.x * L / 2, ly + 40 - d.y * L / 2), p1 = P(p0.x + d.x * L, p0.y + d.y * L);
      g.strokeStyle = green; g.fillStyle = green; g.lineWidth = 2; g.beginPath(); g.moveTo(p0.x, p0.y); g.lineTo(p1.x, p1.y); g.stroke();
      const hx = -d.x * 9, hy = -d.y * 9; g.beginPath(); g.moveTo(p1.x, p1.y); g.lineTo(p1.x + hx - d.y * 5, p1.y + hy + d.x * 5); g.lineTo(p1.x + hx + d.y * 5, p1.y + hy - d.x * 5); g.closePath(); g.fill();
      g.font = '600 11px ui-sans-serif, -apple-system, sans-serif'; g.fillText('pente ' + String(t.slope).replace('.', ',') + ' %', (p0.x + p1.x) / 2, Math.max(p0.y, p1.y) + 12);
    }
    // nord
    const nx = this.w - 34, ny = 40;
    g.fillStyle = PAL.ink; g.beginPath(); g.moveTo(nx, ny - 16); g.lineTo(nx + 7, ny + 6); g.lineTo(nx, ny + 1); g.lineTo(nx - 7, ny + 6); g.closePath(); g.fill();
    g.font = '700 11px ui-sans-serif, -apple-system, sans-serif'; g.fillText('N', nx, ny - 24);
  }

  drawUnderlay(segs) {
    const g = this.g; g.save(); g.lineWidth = 1; g.strokeStyle = 'rgba(122,130,143,.55)'; g.beginPath();
    for (const [x1, y1, x2, y2] of segs) { const a = this.toView({ x: x1, y: y1 }), b = this.toView({ x: x2, y: y2 }); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); }
    g.stroke(); g.restore();
  }
  drawLevelBelow(lb) {
    const g = this.g; g.save();
    g.setLineDash([4, 3]); g.lineWidth = 1;
    for (const w of lb.walls) {
      const L = Math.hypot(w.b.x - w.a.x, w.b.y - w.a.y) || 1, nx = -(w.b.y - w.a.y) / L * w.thickness / 2, ny = (w.b.x - w.a.x) / L * w.thickness / 2;
      const pts = [{ x: w.a.x + nx, y: w.a.y + ny }, { x: w.b.x + nx, y: w.b.y + ny }, { x: w.b.x - nx, y: w.b.y - ny }, { x: w.a.x - nx, y: w.a.y - ny }].map((p) => this.toView(p));
      g.beginPath(); pts.forEach((p, k) => (k ? g.lineTo(p.x, p.y) : g.moveTo(p.x, p.y))); g.closePath();
      g.fillStyle = 'rgba(122,130,143,.12)'; g.fill(); g.strokeStyle = 'rgba(122,130,143,.45)'; g.stroke();
    }
    for (const f of lb.furniture.filter((x) => x.shape === 'stairs')) {
      const pts = furnCorners(f).map((p) => this.toView(p));
      g.beginPath(); pts.forEach((p, k) => (k ? g.lineTo(p.x, p.y) : g.moveTo(p.x, p.y))); g.closePath();
      g.strokeStyle = rgba(PAL.accent, .6); g.lineWidth = 1.5; g.stroke();
    }
    g.setLineDash([]); g.font = '500 11px ui-sans-serif, -apple-system, sans-serif'; g.fillStyle = PAL.dim; g.textBaseline = 'bottom'; g.textAlign = 'left';
    g.fillText('Étage du dessous : ' + lb.name, 14, this.cv.clientHeight - 30);
    g.restore();
  }
  /** Le toit vu de dessus : débord en pointillés et faîtage. */
  drawRoof(plan) {
    const r = Bld.roofShape(plan); if (!r) return;
    const g = this.g, V = (x, z) => this.toView({ x: x * 100, y: z * 100 });
    g.save(); g.setLineDash([8, 4]); g.lineWidth = 1.2; g.strokeStyle = 'rgba(156,74,51,.7)';
    const [x0, x1, z0, z1] = r.flat ? [r.flat.x0, r.flat.x1, r.flat.z0, r.flat.z1] : r.rect;
    const c = [V(x0, z0), V(x1, z0), V(x1, z1), V(x0, z1)];
    g.beginPath(); c.forEach((p, k) => (k ? g.lineTo(p.x, p.y) : g.moveTo(p.x, p.y))); g.closePath(); g.stroke();
    if (!r.flat) {
      const a = V(r.ridge[0][0], r.ridge[0][2]), b = V(r.ridge[1][0], r.ridge[1][2]);
      g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y);
      if (r.hip) { g.moveTo(c[0].x, c[0].y); g.lineTo(a.x, a.y); g.lineTo(c[3].x, c[3].y); g.moveTo(c[1].x, c[1].y); g.lineTo(b.x, b.y); g.lineTo(c[2].x, c[2].y); }
      g.stroke();
    }
    g.restore();
  }
  /** Les lampes qu'allume un interrupteur : traits en pointillés (et, en mode « relier », les lampes à cliquer). */
  drawLinks(plan, s) {
    if (!s) return;
    const g = this.g, a = this.toView(itemPoint(s, plan));
    g.save();
    for (const l of plan.items.filter((i) => i.kind === 'lamp')) {
      const on = (s.controls || []).includes(l.id), b = this.toView(itemPoint(l, plan));
      if (on) {
        const m = { x: (a.x + b.x) / 2 - (b.y - a.y) * 0.15, y: (a.y + b.y) / 2 + (b.x - a.x) * 0.15 };
        g.beginPath(); g.moveTo(a.x, a.y); g.quadraticCurveTo(m.x, m.y, b.x, b.y);
        g.setLineDash([5, 3]); g.lineWidth = 1.8; g.strokeStyle = PAL.accent; g.stroke();
      }
      if (editor.linking) { g.setLineDash(on ? [] : [3, 3]); g.beginPath(); g.arc(b.x, b.y, 13, 0, Math.PI * 2); g.lineWidth = 2; g.strokeStyle = on ? PAL.accent : PAL.dim; g.stroke(); }
    }
    if (editor.linking && this.hover) {
      const h = this.toView(this.hover); g.setLineDash([2, 4]); g.lineWidth = 1.2; g.strokeStyle = PAL.accent;
      g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(h.x, h.y); g.stroke();
    }
    g.restore();
  }

  drawElectric(plan) {
    const g = this.g, circuits = plan.circuits || [];
    const col = (id) => circuits.find((c) => c.id === id)?.color || PAL.dim;
    g.save();
    for (const s of plan.items.filter((i) => i.kind === 'lightSwitch')) {
      const a = this.toView(itemPoint(s, plan));
      for (const lid of s.controls || []) {
        const l = plan.items.find((x) => x.id === lid); if (!l) continue;
        const b = this.toView(itemPoint(l, plan));
        const m = { x: (a.x + b.x) / 2 - (b.y - a.y) * 0.15, y: (a.y + b.y) / 2 + (b.x - a.x) * 0.15 };
        g.beginPath(); g.moveTo(a.x, a.y); g.quadraticCurveTo(m.x, m.y, b.x, b.y);
        g.setLineDash([5, 3]); g.lineWidth = 1.5; g.strokeStyle = col(l.circuit || s.circuit); g.globalAlpha = 0.85; g.stroke(); g.globalAlpha = 1;
      }
    }
    for (const i of plan.items.filter(Elec.isElectric)) {
      if (this._filt && !elecMatch(i, plan, this._filt.f, this._filt.rooms)) continue;
      const v = this.toView(itemPoint(i, plan));
      g.beginPath(); g.arc(v.x, v.y, 11, 0, Math.PI * 2);
      g.setLineDash(i.circuit ? [] : [3, 3]); g.lineWidth = 2.5; g.strokeStyle = col(i.circuit); g.stroke();
    }
    g.setLineDash([]);
    if (circuits.length) {
      g.font = '500 11px ui-sans-serif, -apple-system, sans-serif'; g.textBaseline = 'top'; g.textAlign = 'left';
      const lines = circuits.map((c) => [c, `${c.name} · ${c.amps} A · ${Elec.countOf(c, plan)}/${Elec.maxPoints(c)}`]);
      const w = Math.max(...lines.map((l) => g.measureText(l[1]).width), 110) + 36, hgt = lines.length * 18 + 32;
      const x0 = 12, y0 = 44;
      g.fillStyle = rgba(PAL.sheet, .94); g.strokeStyle = 'rgba(0,0,0,.12)'; g.lineWidth = 1;
      g.beginPath(); g.roundRect(x0, y0, w, hgt, 8); g.fill(); g.stroke();
      g.fillStyle = PAL.ink; g.font = '700 11px ui-sans-serif, -apple-system, sans-serif'; g.fillText('Tableau électrique', x0 + 10, y0 + 8);
      g.font = '500 11px ui-sans-serif, -apple-system, sans-serif';
      lines.forEach(([c, t], k) => {
        const y = y0 + 27 + k * 18;
        g.fillStyle = c.color; g.beginPath(); g.arc(x0 + 15, y + 6, 5, 0, Math.PI * 2); g.fill();
        g.fillStyle = Elec.countOf(c, plan) > Elec.maxPoints(c) ? '#C62828' : (PAL.ink); g.fillText(t, x0 + 26, y);
      });
    }
    g.restore();
  }
  drawHighlights(plan) {
    const g = this.g, spots = [];
    for (const f of plan.furniture) if (this.highlight.has(f.id)) spots.push([f.pos, Math.max(f.width, f.depth) / 2 + 15]);
    for (const i of plan.items) if (this.highlight.has(i.id)) {
      const w = i.wallID && plan.walls.find((x) => x.id === i.wallID);
      spots.push(w ? [wallPoint(w, i.t), Math.max(i.width / 2, 20) + 10] : [i.pos, 30]);
    }
    for (const w of plan.walls) if (this.highlight.has(w.id)) spots.push([mul(add(w.a, w.b), 0.5), wallLength(w) / 2 + 10]);
    g.save();
    for (const [p, r] of spots) {
      const v = this.toView(p), rr = r * this.scale;
      g.beginPath(); g.arc(v.x, v.y, rr, 0, Math.PI * 2);
      g.fillStyle = rgba(PAL.accent, .12); g.fill();
      g.setLineDash([6, 4]); g.lineWidth = 2.5; g.strokeStyle = PAL.accent; g.stroke();
    }
    g.restore();
  }
  draw() {
    if (this._raf) return;
    this._raf = requestAnimationFrame(() => { this._raf = null; this.render(); });
  }

  render() {
    if (this.printing || !isDark()) return this.renderSheet();
    const light = { ...PAL }; Object.assign(PAL, DARK);
    try { this.renderSheet(); } finally { Object.assign(PAL, light); }
  }

  renderSheet() {
    const g = this.g, plan = this.planOverride || editor.plan, pr = this.printing;
    if (!plan || !this.w) return;
    g.setTransform(this.dpr, 0, 0, this.dpr, 0, 0);
    g.fillStyle = PAL.sheet; g.fillRect(0, 0, this.w, this.h);
    if (!pr || pr.grid) this.drawGrid();
    const L = pr || editor.layers || {};
    if (!pr && L.underlay !== false && plan.underlay?.length) this.drawUnderlay(plan.underlay);
    if (L.terrain !== false && (plan.level == null || plan.level === 0)) this.drawTerrain(plan, Ter.terrainOf(plan, editor.project));
    if (!pr && L.guides !== false) this.drawGuides(plan);

    const rooms = findRooms(plan);
    for (const r of rooms) {
      const fl = Cat.floor(roomFloorId(plan, r.pts));   // sol de chaque pièce (v1.32)
      g.beginPath(); r.pts.forEach((p, k) => { const v = this.toView(p); k ? g.lineTo(v.x, v.y) : g.moveTo(v.x, v.y); }); g.closePath();
      if (!pr || pr.floorColor) { g.fillStyle = rgba(fl.hex, 0.22); g.fill(); }
    }
    const ghost = !pr && editor.compareVersion ? planForVersion(plan, editor.compareVersion) : null;
    if (ghost) this.drawGhost(ghost, plan);
    const showFurn = pr ? pr.furniture : L.furniture !== false;
    // poteaux et poutres : structure, toujours dessinés (même sans le calque Meubles)
    for (const f of [...plan.furniture].sort((a, b) => (b.shape === 'rug') - (a.shape === 'rug'))) if (showFurn || isStructure(f)) this.drawFurniture(f);
    for (const w of plan.walls) this.drawWall(w, false, L.hatch, L.couches !== false);
    if (!pr || pr.openings) for (const w of plan.walls) this.drawOpenings(w, plan);
    const showItem = (i) => (pr ? (i.kind === 'outlet' ? pr.outlets : i.kind === 'lightSwitch' ? pr.switches : i.kind === 'lamp' ? pr.lamps : true) : L.items !== false || editor.showElectric);
    this._filt = !pr && editor.elecFilter ? { f: editor.elecFilter, rooms } : null;   // filtre de l'électricité (v1.33)
    for (const i of plan.items) if (showItem(i)) this.drawItem(i, plan);

    // cotes
    if (pr ? pr.dims : editor.showDims) {
      const b = bounds(plan); const c0 = b ? P((b.min.x + b.max.x) / 2, (b.min.y + b.max.y) / 2) : P(0, 0);
      const roomOf = new Map();
      for (const r of rooms) { const rc = centroid(r.pts); for (const w of r.walls) if (!roomOf.has(w.id)) roomOf.set(w.id, rc); }
      for (const w of plan.walls) {
        if (w.hideDim) continue;
        const c = roomOf.get(w.id) || c0;
        const n = wallNormal(w), mid = mul(add(w.a, w.b), 0.5);
        const side = (mid.x - c.x) * n.x + (mid.y - c.y) * n.y >= 0 ? 1 : -1;
        const sel = editor.sel?.id === w.id;
        // cote estimée par l'IA (v1.40) : en ambre, en pointillés, « ≈ », tant qu'on ne l'a pas vérifiée
        this.drawDimension(w.a, w.b, side, w.thickness / 2, sel ? PAL.accent : w.estimated ? PAL.warn : PAL.dim, !!w.estimated);
        // cotes en chaîne : bouts du mur et bords des portes / fenêtres, sur une 2e ligne
        if (L.chain) {
          const len = wallLength(w), ts = [0, len];
          for (const i of plan.items) if (i.wallID === w.id && ITEM_KINDS[i.kind].opening) ts.push(Math.max(i.t - i.width / 2, 0), Math.min(i.t + i.width / 2, len));
          const u = [...new Set(ts.map((t) => Math.round(t * 10) / 10))].sort((a, c) => a - c);
          if (u.length > 2) for (let k = 0; k + 1 < u.length; k++) this.drawDimension(wallPoint(w, u[k]), wallPoint(w, u[k + 1]), side, w.thickness / 2 + this.cm(24), PAL.dim);
        }
      }
    }
    // surfaces
    if (pr ? pr.areas : editor.showAreas) {
      for (const r of rooms) {
        const c = this.toView(centroid(r.pts));
        if (r.axisArea * this.scale * this.scale < 4000) continue;
        if (plan.items.some((i) => i.kind === 'lamp' && dist(this.toView(i.pos), c) < 30)) c.y += 34;
        g.font = '600 13px ui-sans-serif, -apple-system, "Segoe UI", sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle';
        const us = usageOf(r, plan, rooms.length);
        if (!(us.guessed && us.u === 'autre')) {
          g.font = '600 12px ui-sans-serif, -apple-system, "Segoe UI", sans-serif'; g.fillStyle = PAL.ink;
          haloText(g, USAGES[us.u].label, c.x, c.y + 25);
          g.font = '600 13px ui-sans-serif, -apple-system, "Segoe UI", sans-serif';
        }
        g.fillStyle = PAL.text; haloText(g, fmtArea(r.area), c.x, c.y - 7);
        g.font = '11px ui-sans-serif, -apple-system, "Segoe UI", sans-serif'; g.fillStyle = PAL.dim;
        haloText(g, 'périmètre ' + (r.perimeter / 100).toFixed(2).replace('.', ',') + ' m', c.x, c.y + 9);
      }
    }

    if (pr) { if (pr.electric) this.drawElectric(plan); this.drawScaleBar(); return; }
    if (editor.project) { const lb = Bld.below(plan, editor.project); if (lb) this.drawLevelBelow(lb); }
    this.drawRoof(plan);
    // côté du mur choisi pour la couleur (v1.32) : un trait bleu de ce côté
    const sm = this.sideMark, smw = sm && editor.sel?.id === sm.wall && plan.walls.find((x) => x.id === sm.wall);
    if (smw) {
      const n = wallNormal(smw), off = sm.side * (smw.thickness / 2 + this.cm(6));
      const a = this.toView(add(smw.a, mul(n, off))), b = this.toView(add(smw.b, mul(n, off)));
      g.save(); g.strokeStyle = '#F08C00'; g.lineWidth = 4; g.lineCap = 'round'; g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); g.stroke(); g.restore();
    }
    if (editor.showElectric) this.drawElectric(plan);
    else { const s = editor.selected?.(); if (s?.kind === 'lightSwitch' || editor.linking) this.drawLinks(plan, plan.items.find((x) => x.id === (editor.linking || s.id))); }
    if (this.highlight?.size) this.drawHighlights(plan);
    if (this.measure && editor.tool === 'measure') this.drawMeasure();
    if (ghost) {
      const t = `Comparaison avec « ${ghost.versionName} » : en rouge ce qui n'est plus là, en vert ce qui est nouveau`;
      g.font = '500 12px ui-sans-serif, -apple-system, sans-serif'; g.textAlign = 'left'; g.textBaseline = 'top';
      const tw = g.measureText(t).width;
      g.fillStyle = rgba(PAL.sheet, .92); g.fillRect(12, 10, tw + 16, 22);
      g.fillStyle = '#D93025'; g.fillText(t, 20, 15);
    }

    // alertes de la norme NF C 15-100
    this.normMarks = [];
    if (editor.showNorms !== false) {
      const placed = [];
      for (const n of checkNorms(plan)) {
        if (n.level < 1 || !n.at) continue;
        const v = this.toView(n.at); v.x += 24; v.y -= 30;
        while (placed.some((q) => dist(q, v) < 16)) v.x += 18;
        placed.push({ ...v });
        g.beginPath(); g.moveTo(v.x, v.y - 8); g.lineTo(v.x + 8, v.y + 6); g.lineTo(v.x - 8, v.y + 6); g.closePath();
        g.fillStyle = n.level === 2 ? '#E5484D' : '#F59E0B'; g.fill();
        g.fillStyle = '#fff'; g.font = '900 10px ui-sans-serif, sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle';
        g.fillText('!', v.x, v.y + 1);
        this.normMarks.push({ v, text: n.text });
      }
    }

    // aperçus d'outils
    if (!pr) this.drawPrecise(plan);
    const d = this.drag;
    if (d?.type === 'room') {
      const a = this.toView(d.a), b = this.toView(d.b);
      g.fillStyle = rgba(PAL.accent, 0.08); g.strokeStyle = PAL.accent; g.lineWidth = 2; g.setLineDash([6, 4]);
      g.fillRect(a.x, a.y, b.x - a.x, b.y - a.y); g.strokeRect(a.x, a.y, b.x - a.x, b.y - a.y); g.setLineDash([]);
      this.drawDimension(P(Math.min(d.a.x, d.b.x), Math.min(d.a.y, d.b.y)), P(Math.max(d.a.x, d.b.x), Math.min(d.a.y, d.b.y)), 1, 0, PAL.accent);
      this.drawDimension(P(Math.max(d.a.x, d.b.x), Math.min(d.a.y, d.b.y)), P(Math.max(d.a.x, d.b.x), Math.max(d.a.y, d.b.y)), 1, 0, PAL.accent);
    }
    if (editor.tool === 'wall' && this.hover) {
      const h = this.snap(this.hover, { from: this.chain?.last });
      const hv = this.toView(h);
      g.fillStyle = PAL.accent; g.beginPath(); g.arc(hv.x, hv.y, 4, 0, Math.PI * 2); g.fill();
      if (this.chain) {
        const end = Pre.parseEntry(this.typed, this.chain.last, h) || h;
        const t = PLAN_THICK(plan);
        this.drawWall({ a: this.chain.last, b: end, thickness: t, id: '_' }, true);
        this.drawDimension(this.chain.last, end, 1, t / 2, PAL.accent);
      }
    }
    if (['door', 'window', 'outlet', 'lightSwitch'].includes(editor.tool) && this.hover) {
      const w = this.hitWall(this.hover, 30);
      if (w) { g.strokeStyle = rgba(PAL.accent, 0.6); g.lineWidth = 3; const a = this.toView(w.a), b = this.toView(w.b); g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); g.stroke(); }
    }
    if (editor.tool === 'furniture' && editor.placing && this.hover) {
      const m = editor.placing; const f = { ...m, pos: this.snap(this.hover), rotation: 0 };
      g.globalAlpha = 0.5; this.drawFurniture(f); g.globalAlpha = 1;
    }

    this.drawScaleBar();
    if (this.flashMsg && performance.now() - this.flashMsg.t < 1500) {
      g.font = '600 13px ui-sans-serif, -apple-system, "Segoe UI", sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle';
      const tw = g.measureText(this.flashMsg.msg).width + 24;
      g.fillStyle = 'rgba(31,36,43,0.85)'; roundRect(g, this.w / 2 - tw / 2, 16, tw, 30, 15); g.fill();
      g.fillStyle = '#fff'; g.fillText(this.flashMsg.msg, this.w / 2, 31);
    }
    if (!plan.walls.length && !plan.furniture.length) {
      g.font = '15px ui-sans-serif, -apple-system, "Segoe UI", sans-serif'; g.textAlign = 'center'; g.fillStyle = PAL.dim;
      g.fillText('Choisis « Pièce » pour tracer un rectangle, ou le crayon pour dessiner mur par mur.', this.w / 2, this.h / 2);
    }
  }

  drawGrid() {
    const g = this.g;
    const lo = this.toPlan(P(0, 0)), hi = this.toPlan(P(this.w, this.h));
    const lines = (step, color) => {
      if (step * this.scale < 6) return;
      g.beginPath();
      for (let x = Math.floor(lo.x / step) * step; x <= hi.x; x += step) { const v = Math.round(this.toView(P(x, 0)).x) + 0.5; g.moveTo(v, 0); g.lineTo(v, this.h); }
      for (let y = Math.floor(lo.y / step) * step; y <= hi.y; y += step) { const v = Math.round(this.toView(P(0, y)).y) + 0.5; g.moveTo(0, v); g.lineTo(this.w, v); }
      g.strokeStyle = color; g.lineWidth = 1; g.stroke();
    };
    lines(10, rgba(PAL.accent, 0.05));
    lines(100, rgba(PAL.accent, 0.16));
  }

  wallPoly(w, t0, t1, extend) {
    const L = wallLength(w), e = extend ? w.thickness / 2 : 0, dir = wallDir(w);
    const s = sub(wallPoint(w, t0), mul(dir, t0 <= 0 ? e : 0));
    const f = add(wallPoint(w, t1), mul(dir, t1 >= L ? e : 0));
    const n = mul(wallNormal(w), w.thickness / 2);
    return [add(s, n), add(f, n), sub(f, n), sub(s, n)].map((p) => this.toView(p));
  }
  path(pts) { const g = this.g; g.beginPath(); pts.forEach((v, k) => (k ? g.lineTo(v.x, v.y) : g.moveTo(v.x, v.y))); g.closePath(); }

  drawWall(w, preview = false, hatch = false, couches = false) {
    const g = this.g, sel = editor.sel?.id === w.id;
    this.path(this.wallPoly(w, 0, wallLength(w), true));
    if (couches && w.layers?.length && !preview && !sel) {
      // mur en couches (v1.23) : une bande de couleur par matière, de l'extérieur vers l'intérieur
      const pts = this.wallPoly(w, 0, wallLength(w), true);
      g.fillStyle = PAL.sheet; g.fill();
      g.save(); g.clip();
      const d = wallDir(w), n = wallNormal(w), ext = w.thickness * 2, k = w.thickness / (layerTotal(w.layers) || w.thickness);
      const a = sub(w.a, mul(d, ext)), b = add(w.b, mul(d, ext));
      let o = w.thickness / 2;
      for (const l of w.layers) {
        const o2 = o - l.thickness * k;
        this.path([add(a, mul(n, o)), add(b, mul(n, o)), add(b, mul(n, o2)), add(a, mul(n, o2))].map((p) => this.toView(p)));
        g.fillStyle = layerColor(l); g.fill(); g.strokeStyle = rgba(PAL.ink, 0.45); g.lineWidth = 0.6; g.stroke();
        o = o2;
      }
      g.restore();
      this.path(pts); g.strokeStyle = PAL.ink; g.lineWidth = 1.2; g.stroke();
      return;
    }
    if (hatch && !preview && !sel) {
      // murs hachurés (convention des plans de pro) : fond blanc, traits à 45°, contour
      g.fillStyle = PAL.sheet; g.fill();
      g.save(); g.clip();
      const pts = this.wallPoly(w, 0, wallLength(w), true), xs = pts.map((q) => q.x), ys = pts.map((q) => q.y);
      const x0 = Math.min(...xs), x1 = Math.max(...xs), y0 = Math.min(...ys), y1 = Math.max(...ys);
      g.beginPath(); for (let c = x0 - (y1 - y0); c < x1; c += 5) { g.moveTo(c, y1); g.lineTo(c + (y1 - y0), y0); }
      g.strokeStyle = PAL.ink; g.lineWidth = 0.7; g.stroke(); g.restore();
      this.path(pts); g.strokeStyle = PAL.ink; g.lineWidth = 1.2; g.stroke();
      return;
    }
    g.fillStyle = preview ? rgba(PAL.accent, 0.5) : sel ? PAL.accent : PAL.ink; g.fill();
    if (sel) {
      g.strokeStyle = PAL.accentLight; g.lineWidth = 2; g.stroke();
      for (const e of [w.a, w.b]) { const v = this.toView(e); g.fillStyle = PAL.sheet; g.beginPath(); g.arc(v.x, v.y, 6, 0, Math.PI * 2); g.fill(); g.strokeStyle = PAL.accent; g.lineWidth = 2; g.stroke(); }
    }
  }

  drawOpenings(w, plan) {
    const g = this.g;
    for (const i of plan.items) {
      if (i.wallID !== w.id || !ITEM_KINDS[i.kind].opening) continue;
      const L = wallLength(w), t0 = Math.max(i.t - i.width / 2, 0), t1 = Math.min(i.t + i.width / 2, L);
      this.path(this.wallPoly(w, t0, t1, false)); g.fillStyle = PAL.sheet; g.fill();
      const sel = editor.sel?.id === i.id;
      g.strokeStyle = sel ? PAL.accent : PAL.ink;
      const n = mul(wallNormal(w), w.thickness / 2), V = (p) => this.toView(p);
      if (i.kind === 'window') {
        // fenêtre : symbole selon son type (battante, oscillo, soufflet, coulissante, fixe, porte-fenêtre, baie), v1.58
        for (const part of windowSymbol(w, i)) {
          const st = part.style;
          g.lineWidth = st === 'frame' ? 1.5 : 1;
          g.setLineDash(st === 'arc' ? [4, 3] : st === 'hidden' ? [3, 3] : []);
          g.beginPath(); part.pts.forEach((q, k) => { const p = V(q); k ? g.lineTo(p.x, p.y) : g.moveTo(p.x, p.y); }); g.stroke();
        }
        g.setLineDash([]);
      } else {
        // porte : symbole selon son type (battant, double, coulissante, galandage, pliante, garage), v1.46
        for (const part of doorSymbol(w, i)) {
          const st = part.style;
          if (st === 'cut') { this.path(part.pts.map(V)); g.fillStyle = PAL.sheet; g.fill(); continue; }
          g.lineWidth = st === 'leaf' ? 2 : 1;
          g.setLineDash(st === 'arc' ? [4, 3] : st === 'hidden' ? [6, 4] : []);
          g.beginPath(); part.pts.forEach((q, k) => { const p = V(q); k ? g.lineTo(p.x, p.y) : g.moveTo(p.x, p.y); }); g.stroke();
        }
        g.setLineDash([]);
      }
      if (sel) this.drawDimension(wallPoint(w, t0), wallPoint(w, t1), -1, w.thickness / 2, PAL.electric);
    }
  }

  drawGhost(other, cur) {
    const g = this.g;
    const same = (a, b) => (dist(a.a, b.a) < 1 && dist(a.b, b.b) < 1) || (dist(a.a, b.b) < 1 && dist(a.b, b.a) < 1);
    const band = (w, extra) => { const n = mul(wallNormal(w), w.thickness / 2 + extra); return [add(w.a, n), add(w.b, n), sub(w.b, n), sub(w.a, n)].map((p) => this.toView(p)); };
    for (const w of other.walls) {
      if (cur.walls.some((x) => same(x, w))) continue;
      this.path(band(w, 0)); g.fillStyle = 'rgba(217,48,37,.08)'; g.fill();
      g.setLineDash([6, 4]); g.strokeStyle = 'rgba(217,48,37,.8)'; g.lineWidth = 1.5; g.stroke(); g.setLineDash([]);
    }
    for (const f of other.furniture) {
      if (cur.furniture.some((x) => x.model === f.model && dist(x.pos, f.pos) < 1)) continue;
      this.path(furnCorners(f).map((p) => this.toView(p))); g.setLineDash([4, 3]); g.strokeStyle = 'rgba(217,48,37,.6)'; g.lineWidth = 1; g.stroke(); g.setLineDash([]);
    }
    for (const w of cur.walls) {
      if (other.walls.some((x) => same(x, w))) continue;
      this.path(band(w, this.cm(3))); g.fillStyle = 'rgba(52,168,83,.25)'; g.fill();
    }
  }

  drawMeasure() {
    const g = this.g, { a, b } = this.measure; const L = dist(a, b); if (L < 0.5) return;
    const va = this.toView(a), vb = this.toView(b);
    g.strokeStyle = PAL.accent; g.lineWidth = 2; g.beginPath(); g.moveTo(va.x, va.y); g.lineTo(vb.x, vb.y); g.stroke();
    for (const v of [va, vb]) { g.beginPath(); g.arc(v.x, v.y, 4, 0, Math.PI * 2); g.fillStyle = PAL.sheet; g.fill(); g.stroke(); }
    let t = fmtCm(L);
    const ang = Math.atan2(b.y - a.y, b.x - a.x) * 180 / Math.PI, r90 = Math.round(ang / 90) * 90;
    if (Math.abs(ang - r90) > 0.3) t += ' · ' + Math.abs(ang).toFixed(1).replace('.', ',') + '°';
    const dx = Math.abs(b.x - a.x), dy = Math.abs(b.y - a.y);
    if (dx > 1 && dy > 1) t += `  (↔ ${fmtCm(dx)} · ↕ ${fmtCm(dy)})`;
    g.font = '700 12px ui-sans-serif, -apple-system, sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle';
    const tw = g.measureText(t).width, mx = (va.x + vb.x) / 2, my = (va.y + vb.y) / 2 - 16;
    g.fillStyle = PAL.accent; g.beginPath(); g.roundRect(mx - tw / 2 - 8, my - 11, tw + 16, 22, 11); g.fill();
    g.fillStyle = '#fff'; g.fillText(t, mx, my + 1);
  }

  drawItem(i, plan) {
    if (ITEM_KINDS[i.kind].opening) return;
    if (this._filt && !elecMatch(i, plan, this._filt.f, this._filt.rooms)) { this.g.save(); this.g.globalAlpha = 0.13; this.drawItem2(i, plan); this.g.restore(); return; }
    this.drawItem2(i, plan);
  }
  drawItem2(i, plan) {
    const g = this.g, sel = editor.sel?.id === i.id, col = sel ? PAL.accent : PAL.electric;
    // symboles électriques normalisés (NF EN 60617), v1.30
    const sym = symbolOf(i); if (!sym) return;
    if (i.kind === 'lamp') {
      // type de lampe (v1.57) : réglette et ruban à leur longueur, applique et hublot tournés vers leur mur
      const sh = Lights.planShape(plan, i);
      if (sh?.line) {
        const [a, b] = sh.line.map((q) => this.toView(q));
        g.save(); g.lineCap = 'round';
        g.strokeStyle = rgba(PAL.electric, 0.18); g.lineWidth = 9; g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); g.stroke();
        g.strokeStyle = col; g.lineWidth = sel ? 2.5 : 2; if (sh.dashed) g.setLineDash([5, 4]);
        g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); g.stroke(); g.restore();
      }
      if (sh?.n) {
        const v = this.toView(sh.at), k = 0.8;
        drawOps(g, sym.ops, v.x + sh.n.x * 12 * k, v.y + sh.n.y * 12 * k, k, Math.atan2(sh.n.x, -sh.n.y), col, sel ? 2 : 1.6);
        return;
      }
      const v = this.toView(i.pos), k = isSpot(i) && sym.id === 'spot' ? 0.75 : 0.95;
      g.beginPath(); g.arc(v.x, v.y, (sym.id === 'spot' ? 6 : 9) * k, 0, Math.PI * 2); g.fillStyle = rgba(PAL.electric, sh?.line ? 0 : 0.16); g.fill();
      drawOps(g, sym.ops, v.x, v.y, k, 0, col, sel ? 2 : 1.6);
      return;
    }
    const w = plan.walls.find((x) => x.id === i.wallID); if (!w) return;
    const n = wallNormal(w);
    const base = add(wallPoint(w, i.t), mul(n, i.side * w.thickness / 2));
    const v = this.toView(base);
    const nx = n.x * i.side, ny = n.y * i.side, k = 0.8;
    // le raccordement du symbole (en bas, y = 12) touche la face du mur
    drawOps(g, sym.ops, v.x + nx * 12 * k, v.y + ny * 12 * k, k, Math.atan2(nx, -ny), col, sel ? 2 : 1.6);
  }

  drawFurniture(f) {
    const g = this.g, sel = editor.sel?.id === f.id;
    const pts = furnCorners(f).map((p) => this.toView(p));
    this.path(pts);
    if (f.shape === 'column') {
      // poteau : plein, comme un mur coupé
      g.fillStyle = sel ? PAL.accent : rgba(PAL.ink, 0.88); g.fill();
      g.strokeStyle = sel ? PAL.accentLight : PAL.ink; g.lineWidth = sel ? 2 : 1; g.stroke();
      if (sel) { const cs = furnCorners(f); this.drawDimension(cs[0], cs[1], 1, 0, PAL.electric); this.drawDimension(cs[1], cs[2], 1, 0, PAL.electric); }
      return;
    }
    if (f.shape === 'beam') {
      // poutre : au-dessus du plan de coupe → contour en tirets
      g.fillStyle = rgba(Cat.color(f.color), 0.12); g.fill();
      g.setLineDash([7, 4]); g.strokeStyle = sel ? PAL.accent : PAL.ink; g.lineWidth = sel ? 2 : 1.2; g.stroke(); g.setLineDash([]);
      if (sel) { const cs = furnCorners(f); this.drawDimension(cs[0], cs[1], 1, 0, PAL.electric); this.drawDimension(cs[1], cs[2], 1, 0, PAL.electric); }
      return;
    }
    g.fillStyle = rgba(Cat.color(f.color), (f.shape === 'rug' ? 0.35 : 0.55) * (PAL.sheet === DARK.sheet ? 0.6 : 1)); g.fill();
    g.strokeStyle = sel ? PAL.accent : rgba(PAL.ink, 0.7); g.lineWidth = sel ? 2 : 1; g.stroke();
    // petit détail selon la forme (oreiller, dossier…)
    const W = (lx, ly) => this.toView(furnWorldLocal(f, lx, ly));
    g.lineWidth = 1; g.strokeStyle = rgba(PAL.ink, 0.45);
    const hw = f.width / 2, hd = f.depth / 2;
    const rect = (x0, y0, x1, y1) => { this.path([W(x0, y0), W(x1, y0), W(x1, y1), W(x0, y1)]); g.stroke(); };
    switch (f.shape) {
      case 'bed': rect(-hw + 6, -hd + 6, hw - 6, -hd + 30); g.beginPath(); { const a = W(-hw, -hd + 45), b = W(hw, -hd + 45); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); g.stroke(); } break;
      case 'sofa': case 'armchair': rect(-hw, -hd, hw, -hd + Math.min(20, f.depth * 0.25)); rect(-hw, -hd, -hw + 15, hd); rect(hw - 15, -hd, hw, hd); break;
      case 'sink': case 'bathtub': rect(-hw + 8, -hd + 8, hw - 8, hd - 8); break;
      case 'stairs': {
        const n = Math.max(2, Math.round(f.height / 18));
        g.beginPath();
        for (let k = 1; k < n; k++) { const y = hd - f.depth * k / n, a = W(-hw, y), b = W(hw, y); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); }
        const s0 = W(0, hd - 10), s1 = W(0, -hd + 12), l = W(-10, -hd + 26), r = W(10, -hd + 26);
        g.moveTo(s0.x, s0.y); g.lineTo(s1.x, s1.y); g.moveTo(l.x, l.y); g.lineTo(s1.x, s1.y); g.lineTo(r.x, r.y); g.stroke();
        break;
      }
      case 'shower': { const a = W(-hw, -hd), b = W(hw, hd), c = W(hw, -hd), d2 = W(-hw, hd); g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); g.moveTo(c.x, c.y); g.lineTo(d2.x, d2.y); g.stroke(); } break;
      case 'cabinet': case 'fridge': { const a = W(-hw, hd - 4), b = W(hw, hd - 4); g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(b.x, b.y); g.stroke(); } break;
      case 'tree': { const c = this.toView(f.pos); g.beginPath(); g.arc(c.x, c.y, Math.min(f.width, f.depth) / 2 * this.scale, 0, Math.PI * 2); g.fillStyle = rgba('#4F7A45', 0.35); g.fill(); g.stroke(); } break;
    }
    if (f.width * this.scale > 60 && f.depth * this.scale > 22) {
      const c = this.toView(f.pos);
      g.font = '11px ui-sans-serif, -apple-system, "Segoe UI", sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillStyle = PAL.sheet === DARK.sheet ? PAL.ink : PAL.text;
      const name = fitText(g, (f.name || '').replace(/ \d+ × \d+$/, ''), (() => { const xs = furnCorners(f).map((q) => q.x); return (Math.max(...xs) - Math.min(...xs)) * this.scale - 8; })());
      if (name) g.fillText(name, c.x, c.y);
    }
    if (sel) {
      const cs = furnCorners(f);
      this.drawDimension(cs[0], cs[1], 1, 0, PAL.electric);
      this.drawDimension(cs[1], cs[2], 1, 0, PAL.electric);
    }
  }

  drawDimension(a, b, side, gap, color, estimated = false) {
    const g = this.g, L = dist(a, b);
    if (L < 1) return;
    const dir = mul(sub(b, a), 1 / L), n = mul(P(dir.y, -dir.x), side);
    const off = gap + this.cm(16);
    const p1 = this.toView(add(a, mul(n, off))), p2 = this.toView(add(b, mul(n, off)));
    g.beginPath(); g.moveTo(p1.x, p1.y); g.lineTo(p2.x, p2.y);
    for (const [p, q] of [[a, p1], [b, p2]]) { const s = this.toView(add(p, mul(n, gap + this.cm(4)))); g.moveTo(s.x, s.y); g.lineTo(q.x + (q.x - s.x) * 0.3, q.y + (q.y - s.y) * 0.3); }
    g.strokeStyle = rgba(color.length === 7 ? color : PAL.dim, 0.7); g.lineWidth = estimated ? 1.5 : 1;
    if (estimated) g.setLineDash([4, 3]);
    g.stroke(); g.setLineDash([]);
    if (L * this.scale < 30) return;
    const text = (estimated ? '≈ ' : '') + fmtCm(L) + (estimated ? ' ?' : '');
    g.font = '600 11px ui-sans-serif, -apple-system, "Segoe UI", sans-serif';
    const tw = g.measureText(text).width;
    const mid = P((p1.x + p2.x) / 2 + n.x * 10, (p1.y + p2.y) / 2 + n.y * 10);
    g.fillStyle = rgba(PAL.sheet, 0.88); roundRect(g, mid.x - tw / 2 - 3, mid.y - 8, tw + 6, 16, 3); g.fill();
    g.fillStyle = color; g.textAlign = 'center'; g.textBaseline = 'middle'; g.fillText(text, mid.x, mid.y + 0.5);
  }

  drawScaleBar() {
    const g = this.g; let step = 100;
    while (step * this.scale < 60) step *= 2;
    while (step * this.scale > 160 && step > 10) step /= 2;
    const x0 = 16, y0 = this.h - 18, L = step * this.scale;
    g.strokeStyle = PAL.dim; g.lineWidth = 1; g.beginPath();
    g.moveTo(x0, y0 - 4); g.lineTo(x0, y0); g.lineTo(x0 + L, y0); g.lineTo(x0 + L, y0 - 4); g.stroke();
    g.font = '10px ui-sans-serif, -apple-system, "Segoe UI", sans-serif'; g.fillStyle = PAL.dim; g.textAlign = 'left'; g.textBaseline = 'middle';
    g.fillText(step >= 100 ? (step / 100).toString().replace('.', ',') + ' m' : step + ' cm', x0 + L + 6, y0 - 2);
  }
}

const PLAN_THICK = (plan) => ({ piece: 10, maison: 20, exterieur: 15 }[plan.type] || 10);

function furnWorldLocal(f, lx, ly) {
  const r = (f.rotation || 0) * Math.PI / 180;
  return P(f.pos.x + Math.cos(r) * lx - Math.sin(r) * ly, f.pos.y + Math.sin(r) * lx + Math.cos(r) * ly);
}

function roundRect(g, x, y, w, h, r) {
  g.beginPath(); g.moveTo(x + r, y); g.arcTo(x + w, y, x + w, y + h, r); g.arcTo(x + w, y + h, x, y + h, r);
  g.arcTo(x, y + h, x, y, r); g.arcTo(x, y, x + w, y, r); g.closePath();
}

/** Mini aperçu d'un plan (cartes de l'accueil). */
export function drawThumb(canvas, plan) {
  const dpr = window.devicePixelRatio || 1;
  const W = canvas.clientWidth || 200, H = canvas.clientHeight || 150;
  canvas.width = W * dpr; canvas.height = H * dpr;
  const g = canvas.getContext('2d'); g.setTransform(dpr, 0, 0, dpr, 0, 0);
  g.fillStyle = '#fff'; g.fillRect(0, 0, W, H);
  const b = plan && bounds(plan);
  if (!b) return;
  const s = Math.min((W - 30) / Math.max(b.max.x - b.min.x, 50), (H - 30) / Math.max(b.max.y - b.min.y, 50));
  const ox = W / 2 - (b.min.x + b.max.x) / 2 * s, oy = H / 2 - (b.min.y + b.max.y) / 2 * s;
  const V = (p) => P(ox + p.x * s, oy + p.y * s);
  for (const r of findRooms(plan)) {
    const fl = Cat.floor(roomFloorId(plan, r.pts));
    g.beginPath(); r.pts.forEach((p, k) => { const v = V(p); k ? g.lineTo(v.x, v.y) : g.moveTo(v.x, v.y); }); g.closePath();
    g.fillStyle = rgba(fl.hex, 0.3); g.fill();
  }
  for (const f of plan.furniture) {
    g.beginPath(); furnCorners(f).forEach((p, k) => { const v = V(p); k ? g.lineTo(v.x, v.y) : g.moveTo(v.x, v.y); }); g.closePath();
    g.fillStyle = rgba(Cat.color(f.color), 0.6); g.fill();
  }
  g.strokeStyle = PAL.ink; g.lineCap = 'square';
  for (const w of plan.walls) { g.lineWidth = Math.max(w.thickness * s, 1.5); const a = V(w.a), c = V(w.b); g.beginPath(); g.moveTo(a.x, a.y); g.lineTo(c.x, c.y); g.stroke(); }
}

export { deleteWall, splitWall };

/**
 * Dessine un plan pour l'impression (PDF) dans un canvas hors écran de wPt × hPt points, à `ptPerCm` points pour 1 cm
 * (0 = ajusté à la place). Rend le canvas. `opts` : dims, areas, furniture, openings, outlets, switches, lamps, grid, floorColor, electric.
 */
export function renderPrint(plan, wPt, hPt, ptPerCm, opts, res = 4) {
  const cv = document.createElement('canvas');
  cv.width = Math.round(wPt * res); cv.height = Math.round(hPt * res);
  const pc = Object.create(PlanCanvas.prototype);
  Object.assign(pc, { cv, g: cv.getContext('2d'), w: wPt, h: hPt, dpr: res, planOverride: plan, printing: opts, pointers: new Map() });
  const b = bounds(plan) || { min: P(0, 0), max: P(400, 300) };
  const cx = (b.min.x + b.max.x) / 2, cy = (b.min.y + b.max.y) / 2;
  pc.scale = ptPerCm || Math.min((wPt - 48) / Math.max(b.max.x - b.min.x + 120, 100), (hPt - 48) / Math.max(b.max.y - b.min.y + 120, 100));
  pc.off = P(wPt / 2 - cx * pc.scale, hPt / 2 - cy * pc.scale);
  const sel = editor.sel; editor.sel = null;
  try { pc.render(); } finally { editor.sel = sel; }
  return cv;
}

