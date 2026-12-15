// Scene3D — transforme un plan en scène 3D (three.js) : sol, murs percés de portes et fenêtres,
// prises, interrupteurs, lampes, meubles. Plan en cm (x, y) → scène en mètres (x, hauteur, z = y).
import * as THREE from 'three';
import { OrbitControls } from '../vendor/OrbitControls.js';
import { wallLength, wallDir, wallNormal, wallPoint, bounds, findRooms, ITEM_KINDS, P, roomFloorId } from './model.js';
import * as Cat from './catalog.js';
import * as Bld from './building.js';
import { slabOf, baseOf } from './structure.js';
import * as Ter from './terrain.js';
import { doorParts } from './doors.js';
import * as Lights from './lights.js';
import { windowParts } from './windows.js';
import { fittingParts } from './fittings.js';

const m = (cm) => cm / 100;
const WALK_EYE = 160, WALK_RADIUS = 22;

function pointIn(p, poly) {
  let inside = false;
  for (let i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    const a = poly[i], b = poly[j];
    if ((a.y > p.y) !== (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x) inside = !inside;
  }
  return inside;
}

/** Départ de la visite : derrière la première porte, sinon au centre de la plus grande pièce. */
export function walkStart(plan) {
  const rooms = findRooms(plan).sort((a, b) => b.area - a.area);
  const door = plan.items.find((i) => i.kind === 'door');
  const w = door && plan.walls.find((x) => x.id === door.wallID);
  if (w) {
    for (const side of [1, -1]) {
      const n = wallNormal(w), c = wallPoint(w, door.t);
      const p = { x: c.x + n.x * side * (w.thickness / 2 + 60), y: c.y + n.y * side * (w.thickness / 2 + 60) };
      if (rooms.some((r) => pointIn(p, r.pts))) return { pos: p, yaw: Math.atan2(-n.x * side, -n.y * side) };
    }
  }
  if (rooms.length) {
    const pts = rooms[0].pts; const c = pts.reduce((s, p) => ({ x: s.x + p.x / pts.length, y: s.y + p.y / pts.length }), { x: 0, y: 0 });
    return { pos: c, yaw: 0 };
  }
  const b = bounds(plan) || { min: { x: 0, y: 0 }, max: { x: 0, y: 0 } };
  return { pos: { x: (b.min.x + b.max.x) / 2, y: (b.min.y + b.max.y) / 2 }, yaw: 0 };
}

function cross(p1, p2, q1, q2) {
  const o = (a, b, c) => (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
  return (o(q1, q2, p1) > 0) !== (o(q1, q2, p2) > 0) && (o(p1, p2, q1) > 0) !== (o(p1, p2, q2) > 0);
}
function proj(w, p) {
  const L = Math.max(wallLength(w), 1e-4), d = { x: (w.b.x - w.a.x) / L, y: (w.b.y - w.a.y) / L };
  const t = Math.min(Math.max((p.x - w.a.x) * d.x + (p.y - w.a.y) * d.y, 0), L);
  return { t, dist: Math.hypot(w.a.x + d.x * t - p.x, w.a.y + d.y * t - p.y) };
}
/** On ne traverse pas les murs, sauf par une porte (même règle que l'app Mac). */
export function canWalk(plan, a, b) {
  for (const w of plan.walls) {
    if (wallLength(w) <= 1) continue;
    const pr = proj(w, b), limit = w.thickness / 2 + WALK_RADIUS, crosses = cross(a, b, w.a, w.b);
    if (!(pr.dist < limit || crosses)) continue;
    if (plan.items.some((i) => i.kind === 'door' && i.wallID === w.id && Math.abs(pr.t - i.t) < i.width / 2 - 8)) continue;
    const pa = proj(w, a).dist;
    if (!crosses && pa < limit && pr.dist > pa) continue;
    return false;
  }
  return true;
}

const matCache = new Map();
function mat(hex, { rough = 0.8, opacity = 1, emissive = null, metal = 0 } = {}) {
  const key = [hex, rough, opacity, emissive, metal].join('|');
  if (matCache.has(key)) return matCache.get(key);
  const mm = new THREE.MeshStandardMaterial({ color: new THREE.Color(hex), roughness: rough, metalness: metal });
  if (opacity < 1) { mm.transparent = true; mm.opacity = opacity; mm.depthWrite = false; mm.side = THREE.DoubleSide; }
  if (emissive) { mm.emissive = new THREE.Color(emissive); mm.emissiveIntensity = 1; }
  matCache.set(key, mm);
  return mm;
}

const texCache = new Map();
let texRedraw = () => {};
/** Matière depuis une photo (v1.28) : l'image couvre `size` cm, et se répète. */
function photoTexture(ph) {
  const key = ph.id + ':' + ph.img.length;
  if (texCache.has(key)) return texCache.get(key);
  const img = new Image();
  const tex = new THREE.Texture(img);
  img.onload = () => { tex.needsUpdate = true; texRedraw(); };
  img.src = ph.img;
  tex.wrapS = tex.wrapT = THREE.RepeatWrapping; tex.colorSpace = THREE.SRGBColorSpace; tex.anisotropy = 4;
  tex.repeat.set(100 / ph.size, 100 / ph.size);
  texCache.set(key, tex);
  return tex;
}
/** Une teinte un peu plus claire (ou plus foncée pour le blanc) : la touche d'un interrupteur sur sa plaque. */
const shadeHex = (hex) => { const c = new THREE.Color(hex); const l = c.getHSL({}).l; c.offsetHSL(0, 0, l > 0.8 ? -0.07 : 0.1); return '#' + c.getHexString(); };
/** Matière photo d'un morceau de mur de w × h cm (la photo garde sa taille réelle). */
function photoWallMat(ph, w, h) {
  const t = photoTexture(ph).clone(); t.needsUpdate = true;
  t.repeat.set(Math.max(w, 1) / ph.size, Math.max(h, 1) / ph.size);
  const img = t.image; if (img && !img.complete) img.addEventListener('load', () => { t.needsUpdate = true; texRedraw(); });
  return new THREE.MeshStandardMaterial({ map: t, roughness: 0.85, metalness: 0 });
}
/** Texture de sol : 1 m × 1 m qui se répète. */
function floorTexture(f) {
  if (f.pattern === 'photo') return photoTexture(f);
  if (texCache.has(f.id + f.hex)) return texCache.get(f.id + f.hex);
  const s = 256, c = document.createElement('canvas'); c.width = c.height = s;
  const g = c.getContext('2d');
  const base = new THREE.Color(f.hex);
  const shade = (k) => { const col = base.clone(); col.lerp(new THREE.Color(k > 0 ? '#fff' : '#000'), Math.abs(k)); return '#' + col.getHexString(); };
  g.fillStyle = f.hex; g.fillRect(0, 0, s, s);
  let seed = 7; const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
  if (f.pattern === 'planks') {
    const pl = s / 8;
    for (let row = 0; row < 8; row++) {
      let x = row % 2 ? -s / 3 : 0;
      while (x < s) {
        const L = s / 2 + rnd() * s / 3;
        g.fillStyle = shade(rnd() * 0.22 - 0.12); g.fillRect(x, row * pl, L, pl);
        g.strokeStyle = 'rgba(0,0,0,0.25)'; g.strokeRect(x + 0.5, row * pl + 0.5, L - 1, pl - 1);
        x += L;
      }
    }
  } else if (f.pattern === 'tiles') {
    const t = s / 3;
    for (let i = 0; i < 3; i++) for (let j = 0; j < 3; j++) { g.fillStyle = shade(rnd() * 0.06 - 0.03); g.fillRect(i * t, j * t, t, t); }
    g.strokeStyle = shade(-0.25); g.lineWidth = 3;
    for (let i = 0; i <= 3; i++) { g.beginPath(); g.moveTo(i * t, 0); g.lineTo(i * t, s); g.moveTo(0, i * t); g.lineTo(s, i * t); g.stroke(); }
  } else if (f.pattern === 'grass' || f.pattern === 'carpet') {
    for (let k = 0; k < 2500; k++) { g.fillStyle = shade(rnd() * 0.3 - 0.15); g.fillRect(rnd() * s, rnd() * s, 2, f.pattern === 'grass' ? 4 : 2); }
  } else {
    for (let k = 0; k < 600; k++) { g.fillStyle = shade(rnd() * 0.1 - 0.05); g.fillRect(rnd() * s, rnd() * s, 6, 6); }
  }
  const tex = new THREE.CanvasTexture(c);
  tex.wrapS = tex.wrapT = THREE.RepeatWrapping; tex.colorSpace = THREE.SRGBColorSpace; tex.anisotropy = 4;
  texCache.set(f.id + f.hex, tex);
  return tex;
}

export class Scene3D {
  constructor(container) {
    this.el = container;
    texRedraw = () => this.render();
    this.renderer = new THREE.WebGLRenderer({ antialias: true, preserveDrawingBuffer: true });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    this.renderer.outputColorSpace = THREE.SRGBColorSpace;
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.05;
    container.appendChild(this.renderer.domElement);

    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(this.darkUI() ? '#2C3340' : '#EDF2FA');
    // v1.35 : ciel plus sombre en mode sombre (l'écran n'éblouit pas) ; les rendus image / vidéo gardent ce ciel
    matchMedia?.('(prefers-color-scheme: dark)').addEventListener?.('change', () => { this.applyHour?.(); this.render?.(); });
    this.camera = new THREE.PerspectiveCamera(45, 1, 0.05, 500);
    this.controls = new OrbitControls(this.camera, this.renderer.domElement);
    // v1.36 : « Réduire les animations » → la vue s'arrête net (pas d'inertie après avoir tourné)
    const calm = typeof matchMedia === 'function' ? matchMedia('(prefers-reduced-motion: reduce)') : null;
    this.controls.enableDamping = !calm?.matches;
    calm?.addEventListener?.('change', () => { this.controls.enableDamping = !calm.matches; });
    this.controls.maxPolarAngle = Math.PI * 0.495;
    this.controls.addEventListener('change', () => { if (this.cutaway) this.applyCutaway(); this.render(); });

    this.hemi = new THREE.HemisphereLight('#ffffff', '#b9a98f', 1.3);
    this.scene.add(this.hemi);
    this.hour = 15;   // heure par défaut : chaque passage en 3D repart de là
    this.walking = false;
    this.keys = new Set();
    this.lampLights = [];
    this.lampOff = new Set();   // lampes éteintes (v1.34) : gardé quand la scène est refaite
    this.lampParts = new Map();
    this.sun = new THREE.DirectionalLight('#fff6e8', 1.9);
    this.sun.castShadow = true;
    this.sun.shadow.mapSize.set(2048, 2048);
    this.sun.shadow.bias = -0.0005;
    this.sun.shadow.normalBias = 0.02;
    this.scene.add(this.sun, this.sun.target);
    this.root = new THREE.Group();
    this.scene.add(this.root);
    this.framed = false;

    new ResizeObserver(() => this.resize()).observe(container);
    const loop = () => {
      this._raf = requestAnimationFrame(loop);
      if (!this.visible) return;
      if (this.walking) { if (this.tick()) this.render(); } else if (this.controls.update()) this.render();
    };
    loop();
    this.bindWalk();
  }

  resize() {
    const r = this.el.getBoundingClientRect();
    if (!r.width || !r.height) return;
    this.renderer.setSize(r.width, r.height, false);
    this.renderer.domElement.style.width = r.width + 'px';
    this.renderer.domElement.style.height = r.height + 'px';
    this.camera.aspect = r.width / r.height; this.camera.updateProjectionMatrix();
    this.render();
  }

  render() { if (this.visible) this.renderer.render(this.scene, this.camera); }

  setVisible(v) { this.visible = v; if (v) { this.resize(); this.render(); } }

  /** Remet la caméra en vue d'ensemble (3/4 en hauteur). */
  frame() {
    const b = this.b; if (!b) return;
    const cx = m((b.min.x + b.max.x) / 2), cz = m((b.min.y + b.max.y) / 2);
    const k = 1.1 * Math.max(1, 1.25 / (this.camera.aspect || 1));
    const size = Math.max(m(b.max.x - b.min.x), m(b.max.y - b.min.y), 2) * k;
    this.controls.target.set(cx, 0.4, cz);
    this.camera.position.set(cx + size * 0.7, size * 1.35 + 1.5, cz + size * 1.25);
    this.controls.update(); this.render();
  }

  /** Construit la scène du plan, avec les autres niveaux du bâtiment (`project`) et le toit. */
  build(plan, project = null) {
    project = project || this.lastProject; this.lastProject = project;
    this.buildOne(plan, false);
    const main = this.root, keep = { plan: this.plan, b: this.b, lamps: this.lampLights, parts: this.lampParts };
    if (plan.level != null && project) {
      const base = Bld.elevation(plan, project);
      for (const other of Bld.levels(project)) {
        if (other.id === plan.id) continue;
        const g = new THREE.Group();
        this.root = g;
        this.buildOne(other, true);
        g.position.y = (Bld.elevation(other, project) - base) / 100;
        // plancher sous ce niveau (épaisseur réglable, v1.23)
        const bb = bounds(other);
        if (bb && other.level !== 0) {
          const t = slabOf(other) / 100, sw = (bb.max.x - bb.min.x) / 100, sd = (bb.max.y - bb.min.y) / 100;
          const slab = new THREE.Mesh(new THREE.BoxGeometry(sw, t, sd), mat('#D1D1D1', { rough: 0.9 }));
          slab.position.set((bb.min.x / 100) + sw / 2, -t / 2 - 0.012, (bb.min.y / 100) + sd / 2); slab.receiveShadow = true;
          g.add(slab);
        }
        const lights = []; g.traverse((o) => { if (o.isLight) lights.push(o); }); lights.forEach((l) => l.parent.remove(l));
        g.traverse((o) => { o.userData.pick = undefined; });
        if (other.level > plan.level) g.traverse((o) => { if (o.material) { o.material = o.material.clone(); o.material.transparent = true; o.material.opacity = 0.22; o.castShadow = false; } });
        main.add(g);
      }
    }
    this.root = main; this.plan = keep.plan; this.b = keep.b; this.lampLights = keep.lamps; this.lampParts = keep.parts;
    this.applyLamps();
    this.applyCutaway();
    this.setSelection(this.selection);   // v1.57 : le cadre de l'objet choisi suit la scène refaite
    this.render();
  }

  addRoof(plan, R) {
    const r = Bld.roofShape(plan); if (!r) return;
    if (r.flat) {
      const { x0, x1, z0, z1, y0 } = r.flat;
      const mesh = new THREE.Mesh(new THREE.BoxGeometry(x1 - x0, 0.25, z1 - z0), new THREE.MeshStandardMaterial({ color: '#8C8C8C', roughness: 0.9 }));
      mesh.position.set((x0 + x1) / 2, y0 + 0.125, (z0 + z1) / 2); mesh.castShadow = true; R.add(mesh); return;
    }
    const mesh = (polys, color) => {
      const pos = [];
      for (const p of polys) for (let k = 1; k < p.length - 1; k++) pos.push(...p[0], ...p[k], ...p[k + 1]);
      const geo = new THREE.BufferGeometry(); geo.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); geo.computeVertexNormals();
      const m = new THREE.Mesh(geo, new THREE.MeshStandardMaterial({ color, roughness: 0.85, side: THREE.DoubleSide }));
      m.castShadow = true; m.receiveShadow = true; R.add(m);
    };
    mesh(r.slopes, '#9C4A33');
    mesh(r.ends, r.hip ? '#9C4A33' : Cat.wallColor(plan.wallColor));
  }

  buildOne(plan, other) {
    // vide l'ancienne scène
    this.root.traverse((o) => { if (o.geometry) o.geometry.dispose(); });
    this.root.clear();
    const R = this.root;
    this.plan = plan;
    this.lampLights = [];
    this.lampParts = new Map();
    const part = (id) => { if (!this.lampParts.has(id)) this.lampParts.set(id, { lights: [], glow: [] }); return this.lampParts.get(id); };
    const outdoor = plan.type === 'exterieur';
    const b = bounds(plan) || { min: { x: 0, y: 0 }, max: { x: 400, y: 400 } };
    this.b = b;
    let tag = null; // ce que représente le volume (pour le clic droit en 3D)
    const box = (w, h, d, material, x, y, z, rotY = 0, parent = R, shadow = true) => {
      const mesh = new THREE.Mesh(new THREE.BoxGeometry(Math.max(w, 0.001), Math.max(h, 0.001), Math.max(d, 0.001)), material);
      mesh.position.set(x, y, z); mesh.rotation.y = rotY;
      mesh.castShadow = shadow; mesh.receiveShadow = true;
      if (tag) mesh.userData.pick = tag;
      parent.add(mesh); return mesh;
    };

    // ---- sol ----
    const fl = Cat.floor(plan.floor);
    const rooms = findRooms(plan);
    const floorMat = (f, rough) => new THREE.MeshStandardMaterial({ map: floorTexture(f), roughness: rough, metalness: 0, side: THREE.DoubleSide });
    const ter = (plan.level == null || plan.level === 0) ? Ter.terrainOf(plan, this.lastProject) : null;
    if (ter) {
      // la parcelle, en pente (v1.26) : un maillage fin qui suit la hauteur du terrain
      const pts = Ter.parcelPoints(ter), c = Ter.houseCenter(plan);
      const shape = new THREE.Shape(pts.map((q) => new THREE.Vector2(m(q.x), -m(q.y))));
      // la maison fait un trou dans le terrain, posée sur un soubassement (béton) qui va jusqu'au point le plus bas
      const cs = Ter.outerCorners(plan);
      if (cs.length) {
        const x0 = Math.min(...cs.map((q) => q.x)), x1 = Math.max(...cs.map((q) => q.x)), y0 = Math.min(...cs.map((q) => q.y)), y1 = Math.max(...cs.map((q) => q.y));
        const hole = [P(x0, y0), P(x0, y1), P(x1, y1), P(x1, y0)];
        shape.holes.push(new THREE.Path(hole.map((q) => new THREE.Vector2(m(q.x), -m(q.y)))));
        const lo = Math.min(0, ...hole.map((q) => Ter.heightAt(ter, c, q))) - 15;
        const base = new THREE.Mesh(new THREE.BoxGeometry(m(x1 - x0), m(-lo), m(y1 - y0)), mat('#B9B6AE', { rough: 0.95 }));
        base.position.set(m((x0 + x1) / 2), m(lo) / 2 - 0.012, m((y0 + y1) / 2)); base.receiveShadow = true; base.castShadow = true; R.add(base);
      }
      const geo = new THREE.ShapeGeometry(shape); geo.rotateX(-Math.PI / 2);
      const pos = geo.attributes.position;
      for (let k = 0; k < pos.count; k++) pos.setY(k, m(Ter.heightAt(ter, c, P(pos.getX(k) * 100, pos.getZ(k) * 100))) - 0.008);
      geo.computeVertexNormals();
      const grass = Cat.floor('pelouse'), material = floorMat(grass, 0.95);
      const xs = pts.map((q) => q.x), ys = pts.map((q) => q.y);
      material.map = material.map.clone(); material.map.needsUpdate = true;
      const uv = geo.attributes.uv; for (let k = 0; k < uv.count; k++) uv.setXY(k, pos.getX(k), pos.getZ(k));
      const g = new THREE.Mesh(geo, material);
      g.receiveShadow = true; g.userData.pick = { floor: true }; R.add(g);
      // un grand sol neutre autour, pour ne pas flotter dans le vide
      const big = Math.max(Math.max(...xs) - Math.min(...xs), Math.max(...ys) - Math.min(...ys)) * 3;
      const around = new THREE.Mesh(new THREE.PlaneGeometry(m(big), m(big)), new THREE.MeshStandardMaterial({ color: '#E3E8F0', roughness: 1 }));
      around.rotation.x = -Math.PI / 2; around.position.set(m(c.x), m(Math.min(...pts.map((q) => Ter.heightAt(ter, c, q)))) - 0.05, m(c.y)); around.receiveShadow = true; R.add(around);
    } else if (plan.level == null || plan.level === 0) {   // le terrain : seulement au rez-de-chaussée
      const margin = outdoor ? 300 : 120;
      const fw = Math.max(b.max.x - b.min.x, 100) + margin * 2, fd = Math.max(b.max.y - b.min.y, 100) + margin * 2;
      const ground = outdoor || !rooms.length ? Cat.floor(outdoor ? 'pelouse' : plan.floor) : null;
      const geo = new THREE.PlaneGeometry(m(fw), m(fd));
      const material = ground ? floorMat(ground, 0.9) : new THREE.MeshStandardMaterial({ color: '#E3E8F0', roughness: 1 });
      if (ground) {
        const k = ground.pattern === 'photo' ? 100 / ground.size : 1;
        material.map = material.map.clone(); material.map.needsUpdate = true; material.map.repeat.set(m(fw) * k, m(fd) * k);
      }
      const g = new THREE.Mesh(geo, material);
      g.rotation.x = -Math.PI / 2;
      g.position.set(m((b.min.x + b.max.x) / 2), -0.006, m((b.min.y + b.max.y) / 2));
      g.receiveShadow = true; g.userData.pick = { floor: true }; R.add(g);
    }
    if (!(outdoor && fl.id === 'pelouse')) {
      for (const r of rooms) {
        const shape = new THREE.Shape(r.pts.map((p) => new THREE.Vector2(m(p.x), -m(p.y))));
        const geo = new THREE.ShapeGeometry(shape);
        geo.rotateX(-Math.PI / 2);
        const rf = Cat.floor(roomFloorId(plan, r.pts));   // sol de cette pièce (v1.32)
        const mesh = new THREE.Mesh(geo, floorMat(rf, rf.pattern === 'tiles' ? 0.35 : 0.75));
        mesh.receiveShadow = true; mesh.position.y = 0.001; mesh.userData.pick = { floor: true }; R.add(mesh);
      }
    }

    // ---- murs ----
    const doorMat = mat('#8C6140', { rough: 0.6 });
    const doorMats = { door: doorMat, garage: mat('#E3E5E8', { rough: 0.45 }), groove: mat('#A9AEB5', { rough: 0.5 }), metal: mat('#C9CCD1', { rough: 0.25 }) };
    const glassMat = mat('#9ECCFF', { rough: 0.05, opacity: 0.35 });
    doorMats.glass = glassMat;   // porte vitrée (v1.60)
    const frameMat = mat('#F7F7F7', { rough: 0.4 });
    const plastic = mat('#FAFAFA', { rough: 0.3 });
    for (const w of plan.walls) {
      const L = wallLength(w); if (L < 1) continue;
      tag = { wall: w.id };
      const H = w.height, T = w.thickness;
      const dir = wallDir(w), rot = -Math.atan2(dir.y, dir.x);
      const wph = Cat.photo(w.color || plan.wallColor);
      const wm = mat(Cat.wallColor(w.color || plan.wallColor), { rough: 0.9 });
      // chaque côté du mur peut avoir sa couleur (v1.32) : côté 1 = face -z de la boîte, côté -1 = face +z
      const sided = !!(w.colorA || w.colorB);
      const faceMat = (id, ww, hh) => { const ph = Cat.photo(id); return ph ? photoWallMat(ph, ww, hh) : mat(Cat.wallColor(id), { rough: 0.9 }); };
      const at = (t, h, off = 0) => { const p = wallPoint(w, t), n = wallNormal(w); return [m(p.x + n.x * off), m(h), m(p.y + n.y * off)]; };
      const openings = plan.items.filter((i) => i.wallID === w.id && ITEM_KINDS[i.kind].opening)
        .map((i) => ({ i, t0: Math.max(i.t - i.width / 2, 0), t1: Math.min(i.t + i.width / 2, L) }))
        .sort((a, c) => a.t0 - c.t0);
      // morceaux pleins entre les ouvertures (les bouts dépassent de T/2 pour fermer les coins)
      let cur = -T / 2;
      const solid = (t0, t1, y0, y1) => {
        if (t1 - t0 < 0.5 || y1 - y0 < 0.5) return;
        const [x, y, z] = at((t0 + t1) / 2, (y0 + y1) / 2);
        const base = wph ? photoWallMat(wph, t1 - t0, y1 - y0) : wm;
        const material = sided ? [base, base, base, base, faceMat(w.colorB || w.color || plan.wallColor, t1 - t0, y1 - y0), faceMat(w.colorA || w.color || plan.wallColor, t1 - t0, y1 - y0)] : base;
        box(m(t1 - t0), m(y1 - y0), m(T), material, x, y, z, rot);
      };
      for (const o of openings) {
        solid(cur, o.t0, 0, H);
        const y0 = Math.max(o.i.elevation, 0), y1 = Math.min(o.i.elevation + o.i.height, H);
        solid(o.t0, o.t1, 0, y0);
        solid(o.t0, o.t1, y1, H);
        const ow = m(o.t1 - o.t0), oh = m(y1 - y0);
        if (o.i.kind === 'door' && this.walking) {
          // en visite, les portes sont ouvertes
        } else if (o.i.kind === 'door') {
          // vantaux, rail, poignées selon le type de porte (v1.46)
          for (const q of doorParts(w, o.i, o.t0, o.t1, y0, y1)) {
            const [x, y, z] = at(q.t, q.y, q.off);
            box(m(q.dt), m(q.dy), m(q.dz), doorMats[q.mat] || doorMat, x, y, z, rot, R, q.mat === 'door' || q.mat === 'garage');
          }
        } else {
          // menuiserie, vitres et poignées selon le type de fenêtre (v1.59)
          for (const q of windowParts(w, o.i, o.t0, o.t1, y0, y1)) {
            const [x, y, z] = at(q.t, q.y, q.off);
            box(m(q.dt), m(q.dy), m(q.dz), q.mat === 'glass' ? glassMat : q.mat === 'metal' ? doorMats.metal : frameMat, x, y, z, rot, R, q.mat !== 'glass');
          }
        }
        cur = o.t1;
      }
      solid(cur, L + T / 2, 0, H);
    }

    // ---- prises, interrupteurs, lampes ----
    let lights = 0;
    tag = null;
    for (const i of plan.items) {
      if (ITEM_KINDS[i.kind].opening) continue;
      tag = i.kind === 'lightSwitch' ? { wall: i.wallID, sw: i.id, at: i.id } : ITEM_KINDS[i.kind].onWall ? { wall: i.wallID, at: i.id } : { item: i.id };
      if (i.kind === 'lamp') {
        // types de lampes (v1.59, web/js/lights.js) : suspension, ampoule, plafonnier, spot, applique, réglette, ruban LED, hublot
        const { parts, lights: ls } = Lights.lampParts(plan, i), tint = Lights.tintHex(i);
        const P3 = (q) => [m(q.x), m(q.z), m(q.y)];
        for (const q of parts) {
          let geo, rotY = 0, axis = null;
          if (q.s === 'box') { geo = new THREE.BoxGeometry(m(q.l), m(q.h), m(q.d)); rotY = -q.ang; }
          else if (q.s === 'cyl') geo = new THREE.CylinderGeometry(m(q.r), m(q.r), m(q.h), 24);
          else if (q.s === 'disc') { geo = new THREE.CylinderGeometry(m(q.r), m(q.r), m(q.h), 32); axis = q.axis; }
          else if (q.s === 'sphere') geo = new THREE.SphereGeometry(m(q.r), 20, 14);
          else if (q.s === 'dome') { geo = new THREE.SphereGeometry(m(q.r), 32, 12, 0, Math.PI * 2, Math.PI / 2, Math.PI / 2); geo.scale(1, q.h / q.r, 1); }
          else geo = new THREE.ConeGeometry(m(q.r), m(q.h), 24, 1, true);
          const glow = q.mat === 'glow';
          const material = glow ? new THREE.MeshStandardMaterial({ color: '#FFFDF6', emissive: tint, roughness: 0.4 })
            : q.mat === 'shade' ? mat('#F2EEE6', { rough: 0.7 }) : q.mat === 'dark' ? mat('#2B2F38') : q.mat === 'metal' ? mat('#C0C2C5', { rough: 0.35, metal: 0.6 }) : mat('#EDEDED', { rough: 0.5 });
          const mesh = new THREE.Mesh(geo, material);
          if (q.s === 'cone') { material.side = THREE.DoubleSide; }
          const [x, y, z] = P3(q.at);
          mesh.position.set(x, q.s === 'dome' ? y : y, z); mesh.rotation.y = rotY;
          if (axis) { mesh.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), new THREE.Vector3(axis.x, 0, axis.y)); }
          mesh.castShadow = !glow; mesh.userData.pick = tag; R.add(mesh);
          if (glow) { mesh.userData.onColor = '#FFFDF6'; part(i.id).glow.push(mesh); }
        }
        for (const L of ls) {
          const [x, y, z] = P3(L.at);
          if (L.type === 'spot') {
            if (lights++ >= 12) continue;
            const l = new THREE.SpotLight(tint, 2.2 * L.power, 6, Math.PI / 3, 0.6, 1.6);
            l.position.set(x, y, z); l.target.position.set(x, 0, z); l.castShadow = lights <= 4; l.shadow.mapSize.set(512, 512); l.shadow.bias = -0.001;
            l.userData.base = l.intensity; l.userData.lamp = i.id; part(i.id).lights.push(l); this.lampLights.push(l); R.add(l); R.add(l.target);
          } else {
            if (lights++ >= 10) continue;
            const l = new THREE.PointLight(tint, 1.6 * L.power, 6, 1.6); l.position.set(x, y, z);
            l.userData.base = l.intensity; l.userData.lamp = i.id; part(i.id).lights.push(l); this.lampLights.push(l); R.add(l);
          }
        }
        continue;
      }
      const w = plan.walls.find((x) => x.id === i.wallID); if (!w) continue;
      const p = wallPoint(w, i.t), n = wallNormal(w), dir = wallDir(w);
      // prise ou interrupteur selon son type (v1.59, web/js/fittings.js) : prise double, USB, étanche, variateur, détecteur…
      const sd = i.side || 1, rot = -Math.atan2(dir.y, dir.x), face = (u, o) => [m(p.x + dir.x * u + n.x * sd * (w.thickness / 2 + o)), m(p.y + dir.y * u + n.y * sd * (w.thickness / 2 + o))];
      const metal = i.color && /^#(B9BCC0|C0C2C5|B89B5E)$/i.test(i.color);
      const fmat = { plate: i.color ? mat(i.color, { rough: 0.3, metal: metal ? 0.6 : 0 }) : plastic, key: mat(i.color ? shadeHex(i.color) : '#EDEDED', { rough: 0.3 }),
        insert: mat('#E3E3E3'), dark: mat('#2B2F38'), grey: mat('#B9BCC0', { rough: 0.5 }), metal: mat('#C9CCD1', { rough: 0.25, metal: 0.6 }), led: mat('#FFB347', { emissive: '#FF9A1F' }) };
      for (const q of fittingParts(i)) {
        const [x, z] = face(q.u, q.out), y = m(i.elevation + q.v);
        if (q.shape === 'box') box(m(q.w), m(q.h), m(q.d), fmat[q.mat], x, y, z, rot, R, false);
        else {
          const c = new THREE.Mesh(new THREE.CylinderGeometry(m(q.w) / 2, m(q.w) / 2, m(q.d), 24), fmat[q.mat]);
          c.quaternion.setFromUnitVectors(new THREE.Vector3(0, 1, 0), new THREE.Vector3(n.x, 0, n.y));
          c.position.set(x, y, z); if (tag) c.userData.pick = tag; R.add(c);
        }
      }
    }

    // ---- meubles ----
    for (const f of plan.furniture) { tag = null; const fg = furnitureMesh(f, box, plan); fg.userData.pick = { furn: f.id }; R.add(fg); }
    tag = null;

    // ---- soleil et ombres sur toute la scène ----
    // ---- plafond (en visite) ----
    if (this.walking && !outdoor) {
      for (const r of rooms) {
        const shape = new THREE.Shape(r.pts.map((p) => new THREE.Vector2(m(p.x), -m(p.y))));
        const geo = new THREE.ShapeGeometry(shape); geo.rotateX(-Math.PI / 2);
        const hh = Math.max(...r.walls.map((w) => w.height));
        const mesh = new THREE.Mesh(geo, new THREE.MeshStandardMaterial({ color: '#F6F6F4', roughness: 0.95, side: THREE.DoubleSide }));
        mesh.position.y = m(hh) + 0.002; mesh.castShadow = true; mesh.receiveShadow = true; mesh.userData.pick = { ceiling: true }; R.add(mesh);
      }
    }

    if (!this.walking) this.addRoof(plan, R);
    if (other) return;
    this.applyHour();
    if (this.walking) this.placeCam();
    else if (!this.framed) { this.framed = true; this.resize(); this.frame(); }
  }

  // ---------- lumière selon l'heure (même calcul que l'app Mac : View3D.sun) ----------
  setHour(h) { this.hour = h; this.applyHour(); this.render(); }

  darkUI() { return !this.forceLight && typeof matchMedia === 'function' && matchMedia('(prefers-color-scheme: dark)').matches; }

  applyHour() {
    const b = this.b || { min: { x: 0, y: 0 }, max: { x: 400, y: 400 } };
    const cx = m((b.min.x + b.max.x) / 2), cz = m((b.min.y + b.max.y) / 2);
    const size = Math.max(m(b.max.x - b.min.x), m(b.max.y - b.min.y), 3) + 2;
    const t = (this.hour - 7) / 13;
    const day = new THREE.Color(this.darkUI() ? '#2C3340' : '#EDF2FA'), dusk = new THREE.Color('#FACC9E'), night = new THREE.Color('#1A2138');
    let boost = 1;
    if (t <= 0 || t >= 1) {
      this.sun.visible = false;
      this.hemi.intensity = 0.25; this.hemi.color.set('#8C9ED9');
      this.scene.background = night; boost = 2;
    } else {
      const s = Math.sin(Math.PI * t), low = 1 - Math.min(s * 2.2, 1);
      const elev = Math.max(s * 58 * Math.PI / 180, 0.08), az = Math.PI / 2 - Math.PI * t;
      // direction d'où vient la lumière : est (+x) le matin, sud (+z) à midi, ouest (−x) le soir
      const dx = Math.sin(az) * Math.cos(elev), dz = Math.cos(az) * Math.cos(elev), dy = Math.sin(elev);
      const d = size * 2.5;
      this.sun.visible = true;
      this.sun.position.set(cx + dx * d, dy * d, cz + dz * d);
      this.sun.target.position.set(cx, 0, cz);
      this.sun.intensity = 0.6 + 2.0 * s;
      this.sun.color.copy(new THREE.Color('#FFF8EB').lerp(new THREE.Color('#FFB87A'), low));
      this.hemi.intensity = 0.5 + 0.9 * s; this.hemi.color.set('#ffffff');
      this.scene.background = low > 0.6 ? day.clone().lerp(dusk, (low - 0.6) / 0.4) : day;
      if (low > 0.7) boost = 1.3;
      const sc = this.sun.shadow.camera; sc.left = -size; sc.right = size; sc.top = size; sc.bottom = -size; sc.near = 0.1; sc.far = size * 6; sc.updateProjectionMatrix();
    }
    // Lampes : plafonnées au total (avec beaucoup de spots, tout devenait blanc), presque éteintes en plein jour.
    const total = this.lampLights.reduce((a, l) => a + (l.userData.base || 1), 0);
    const isDay = this.sun.visible && boost <= 1;
    const k = Math.min(1, (isDay ? 3 : 8) / Math.max(total, 0.01)) * (isDay ? 0.6 : boost);
    for (const l of this.lampLights) l.intensity = (l.userData.base || 1) * k * (this.lampOff.has(l.userData.lamp) ? 0 : 1);
  }

  // ---------- allumer / éteindre les lampes (v1.34) ----------
  isLampOn(id) { return !this.lampOff.has(id); }
  /** Allume (on = true) ou éteint des lampes, puis redessine. */
  setLamps(ids, on) {
    for (const id of ids) { if (on) this.lampOff.delete(id); else this.lampOff.add(id); }
    this.applyLamps(); this.render();
  }
  applyLamps() {
    for (const [id, pr] of this.lampParts || []) {
      const off = this.lampOff.has(id);
      for (const g of pr.glow) { g.material.emissiveIntensity = off ? 0 : 1; g.material.color.set(off ? '#E8E6E0' : (g.userData.onColor || (g.geometry.type === 'SphereGeometry' ? '#FFF3B0' : '#FFF6DA'))); }
    }
    this.applyHour();
  }

  // ---------- ce qu'il y a sous le pointeur (clic droit, personnage lâché) ----------
  /** Rend { kind: 'wall'|'item'|'furn'|'floor'|'ceiling', ... } en cm du plan, comme Pick3D sur le Mac. */
  pick(clientX, clientY) {
    const plan = this.plan; if (!plan) return null;
    const r = this.renderer.domElement.getBoundingClientRect();
    const ndc = new THREE.Vector2(((clientX - r.left) / r.width) * 2 - 1, -((clientY - r.top) / r.height) * 2 + 1);
    const ray = new THREE.Raycaster(); ray.setFromCamera(ndc, this.camera);
    const hole = this.openingUnder(ray);   // v1.57 : une fenêtre se vise aussi par son trou (on voit à travers)
    for (const hit of ray.intersectObjects(this.root.children, true)) {
      if (hit.object.userData.ghost) continue;   // mur « transparent » en mode Éditer : on vise à travers
      if (hole && hole.dist < hit.distance) return { kind: 'item', id: hole.id };
      let o = hit.object; while (o && !o.userData.pick) o = o.parent;
      if (!o) continue;
      const t = o.userData.pick, p = { x: hit.point.x * 100, y: hit.point.z * 100 }, y = hit.point.y * 100;
      if (t.floor) return { kind: 'floor', p };
      if (t.ceiling) return { kind: 'ceiling', p };
      if (t.item) return { kind: 'item', id: t.item, y };
      if (t.sw) return { kind: 'item', id: t.sw };
      if (t.furn) return { kind: 'furn', id: t.furn, y };
      const w = plan.walls.find((x) => x.id === t.wall); if (!w) continue;
      const tt = proj(w, p).t;
      for (const i of plan.items.filter((x) => x.wallID === w.id)) {
        if (ITEM_KINDS[i.kind].opening && Math.abs(tt - i.t) <= i.width / 2 && y >= i.elevation - 1 && y <= i.elevation + i.height + 1) return { kind: 'item', id: i.id };
        if (!ITEM_KINDS[i.kind].opening && Math.abs(tt - i.t) < 9 && Math.abs(y - i.elevation) < 9) return { kind: 'item', id: i.id };
      }
      const n = wallNormal(w), q = wallPoint(w, tt), c = this.camera.position;
      const side = (c.x * 100 - q.x) * n.x + (c.z * 100 - q.y) * n.y >= 0 ? 1 : -1;
      return { kind: 'wall', id: w.id, t: tt, y, side, p };
    }
    return hole ? { kind: 'item', id: hole.id } : null;
  }
  /** La porte ou la fenêtre la plus proche dont le rayon traverse l'ouverture : { id, dist } (m) ou null. */
  openingUnder(ray) {
    const plan = this.plan; let best = null;
    for (const i of plan.items) {
      if (!ITEM_KINDS[i.kind]?.opening) continue;
      const w = plan.walls.find((x) => x.id === i.wallID); if (!w) continue;
      const n = wallNormal(w), d = wallDir(w);
      const pl = new THREE.Plane().setFromNormalAndCoplanarPoint(new THREE.Vector3(n.x, 0, n.y), new THREE.Vector3(m(w.a.x), 0, m(w.a.y)));
      const q = ray.ray.intersectPlane(pl, new THREE.Vector3()); if (!q) continue;
      const t = (q.x * 100 - w.a.x) * d.x + (q.z * 100 - w.a.y) * d.y, y = q.y * 100;
      if (Math.abs(t - i.t) > i.width / 2 || y < i.elevation || y > i.elevation + i.height) continue;
      const dist = ray.ray.origin.distanceTo(q);
      if (!best || dist < best.dist) best = { id: i.id, dist };
    }
    return best;
  }

  // ---------- mode « Éditer » (v1.57) : attraper et déplacer les objets ----------
  /** Rayon sous le pointeur. */
  ray(clientX, clientY) {
    const r = this.renderer.domElement.getBoundingClientRect();
    const ndc = new THREE.Vector2(((clientX - r.left) / r.width) * 2 - 1, -((clientY - r.top) / r.height) * 2 + 1);
    const ray = new THREE.Raycaster(); ray.setFromCamera(ndc, this.camera); return ray;
  }
  /** Point du plan (cm) sous le pointeur, sur un plan horizontal à `h` cm du sol (null si on vise le ciel). */
  floorAt(clientX, clientY, h = 0) {
    const q = this.ray(clientX, clientY).ray.intersectPlane(new THREE.Plane(new THREE.Vector3(0, 1, 0), -m(h)), new THREE.Vector3());
    return q ? { x: q.x * 100, y: q.z * 100 } : null;
  }
  /** Le mur sous le pointeur, sans tenir compte de ce qui y est posé : { wall, t, y, side } (cm). */
  wallUnder(clientX, clientY) {
    const plan = this.plan; if (!plan) return null;
    for (const hit of this.ray(clientX, clientY).intersectObjects(this.root.children, true)) {
      if (hit.object.userData.ghost) continue;
      let o = hit.object; while (o && !o.userData.pick) o = o.parent;
      if (!o) continue;
      const t = o.userData.pick;
      if (t.floor || t.ceiling) return null;
      if (!t.wall) continue;
      const w = plan.walls.find((x) => x.id === t.wall); if (!w) continue;
      const p = { x: hit.point.x * 100, y: hit.point.z * 100 }, n = wallNormal(w), tt = proj(w, p).t, q = wallPoint(w, tt), c = this.camera.position;
      const side = (c.x * 100 - q.x) * n.x + (c.z * 100 - q.y) * n.y >= 0 ? 1 : -1;
      return { wall: w.id, t: tt, y: hit.point.y * 100, side, dist: hit.distance };
    }
    return null;
  }
  /** Le long d'un mur donné (plan vertical du mur), même si on vise le trou d'une porte : { wall, t, y }. */
  alongWall(clientX, clientY, w) {
    const n = wallNormal(w);
    const pl = new THREE.Plane().setFromNormalAndCoplanarPoint(new THREE.Vector3(n.x, 0, n.y), new THREE.Vector3(m(w.a.x), 0, m(w.a.y)));
    const r = this.ray(clientX, clientY).ray, q = r.intersectPlane(pl, new THREE.Vector3()); if (!q) return null;
    const d = wallDir(w), raw = (q.x * 100 - w.a.x) * d.x + (q.z * 100 - w.a.y) * d.y, y = q.y * 100;
    // inside : le pointeur est bien sur ce mur (pas à côté, ni au-dessus)
    return { wall: w.id, t: Math.min(Math.max(raw, 0), wallLength(w)), y, inside: raw >= 0 && raw <= wallLength(w) && y >= 0 && y <= w.height, dist: r.origin.distanceTo(q) };
  }
  /** Mode Éditer : les murs entre la caméra et la pièce deviennent transparents (on voit et on attrape ce qu'il y a dedans). */
  setCutaway(on) { this.cutaway = !!on; this.applyCutaway(); this.render(); }
  applyCutaway() {
    const plan = this.plan; if (!plan || !this.root) return;
    const b = this.b || { min: { x: 0, y: 0 }, max: { x: 0, y: 0 } }, c = { x: (b.min.x + b.max.x) / 2, y: (b.min.y + b.max.y) / 2 };
    const cam = { x: this.camera.position.x * 100, y: this.camera.position.z * 100 };
    const front = new Set();
    if (this.cutaway && !this.walking) {
      for (const w of plan.walls) {
        const n = wallNormal(w), sc = (cam.x - w.a.x) * n.x + (cam.y - w.a.y) * n.y, sm = (c.x - w.a.x) * n.x + (c.y - w.a.y) * n.y;
        if (Math.sign(sc) !== Math.sign(sm) && Math.abs(sc) > w.thickness) front.add(w.id);
      }
    }
    for (const o of this.root.children) {
      const t = o.userData.pick; if (!t || !t.wall || t.at) continue;   // les prises restent visibles
      const ghost = front.has(t.wall);
      o.traverse((x) => {
        if (!x.isMesh || !!x.userData.ghost === ghost) return;
        if (ghost) {
          x.userData.solid = x.material;
          x.material = (Array.isArray(x.material) ? x.material : [x.material]).map((mm) => { const k = mm.clone(); k.transparent = true; k.opacity = 0.12; k.depthWrite = false; return k; });
          if (x.material.length === 1) x.material = x.material[0];
          x.userData.shadow = x.castShadow; x.castShadow = false;
        } else if (x.userData.solid) { const g = x.material; (Array.isArray(g) ? g : [g]).forEach((mm) => mm.dispose()); x.material = x.userData.solid; delete x.userData.solid; x.castShadow = !!x.userData.shadow; }
        x.userData.ghost = ghost;
      });
    }
  }
  /** Entoure l'objet choisi d'un cadre bleu (sel = { kind: 'item'|'furniture', id } ou null). */
  setSelection(sel) {
    this.selection = sel || null;
    if (this.selBox) { this.selBox.geometry.dispose(); this.selBox.parent?.remove(this.selBox); this.selBox = null; }
    const plan = this.plan; if (!plan || !sel || this.walking) { this.render(); return; }
    let box = null;   // [cx, cy, cz, w, h, d, rotY] en m
    if (sel.kind === 'furniture') {
      const f = plan.furniture.find((x) => x.id === sel.id);
      if (f) box = [m(f.pos.x), m(baseOf(f, plan) + f.height / 2), m(f.pos.y), m(f.width) + 0.04, m(f.height) + 0.04, m(f.depth) + 0.04, -(f.rotation || 0) * Math.PI / 180];
    } else if (sel.kind === 'item') {
      const i = plan.items.find((x) => x.id === sel.id);
      if (i?.kind === 'lamp') {
        const top = plan.walls.length ? Math.max(...plan.walls.map((w) => w.height)) : 250, spot = i.style === 'spot';
        const y = spot ? top - 2 : Math.min(i.elevation, top - 5), s = Math.max(i.width, 10) + 6;
        box = [m(i.pos.x), m(y), m(i.pos.y), m(s), m(spot ? 6 : i.height + 6), m(s), 0];
      } else if (i) {
        const w = plan.walls.find((x) => x.id === i.wallID);
        if (w) {
          const p = wallPoint(w, i.t), d = wallDir(w), op = ITEM_KINDS[i.kind].opening, n = wallNormal(w);
          const off = op ? 0 : (w.thickness / 2 + 1) * i.side;
          const ww = op ? i.width + 4 : 14, hh = op ? i.height + 4 : 14, dd = op ? w.thickness + 6 : 4;
          box = [m(p.x + n.x * off), m(op ? i.elevation + i.height / 2 : i.elevation), m(p.y + n.y * off), m(ww), m(hh), m(dd), -Math.atan2(d.y, d.x)];
        }
      }
    }
    if (box) {
      const [cx, cy, cz, bw, bh, bd, rot] = box;
      const g = new THREE.EdgesGeometry(new THREE.BoxGeometry(bw, bh, bd));
      const ln = new THREE.LineSegments(g, new THREE.LineBasicMaterial({ color: '#0A84FF', depthTest: false, transparent: true, opacity: 0.95 }));
      ln.position.set(cx, cy, cz); ln.rotation.y = rot; ln.renderOrder = 10;
      this.selBox = ln; this.scene.add(ln);
    }
    this.render();
  }

  // ---------- visite à hauteur d'yeux ----------
  startWalk(at = null, facing = null) {
    if (!this.plan) return;
    this.walking = true;
    this.controls.enabled = false;
    const st = walkStart(this.plan);
    this.pos = st.pos; this.yaw = st.yaw; this.pitch = -0.05;
    if (at) { this.pos = { ...at }; if (facing != null) this.yaw = facing; }
    this.camera.fov = 68; this.camera.near = 0.03; this.camera.updateProjectionMatrix();
    this.build(this.plan);
    this.el.focus?.();
  }

  stopWalk() {
    this.walking = false; this.keys.clear();
    this.controls.enabled = true;
    this.camera.fov = 45; this.camera.near = 0.05; this.camera.updateProjectionMatrix();
    if (this.plan) this.build(this.plan);
    this.frame();
  }

  placeCam() {
    this.camera.position.set(m(this.pos.x), m(WALK_EYE), m(this.pos.y));
    this.camera.rotation.order = 'YXZ';
    this.camera.rotation.set(this.pitch, this.yaw, 0);
  }

  /** Une image de marche. Rend vrai si la caméra a bougé. */
  tick() {
    if (!this.keys.size || !this.plan) return false;
    const k = this.keys, step = 2.2 * (k.has('shift') ? 2 : 1);
    let f = 0, sd = 0;
    if (k.has('arrowup') || k.has('z') || k.has('w')) f += 1;
    if (k.has('arrowdown') || k.has('s')) f -= 1;
    if (k.has('q') || k.has('a')) sd -= 1;
    if (k.has('d')) sd += 1;
    if (k.has('arrowleft')) this.yaw += 0.035;
    if (k.has('arrowright')) this.yaw -= 0.035;
    this.move(f * step, sd * step);
    this.placeCam();
    return true;
  }

  move(fw, side) {
    const fx = -Math.sin(this.yaw), fy = -Math.cos(this.yaw), rx = Math.cos(this.yaw), ry = -Math.sin(this.yaw);
    const mv = { x: fx * fw + rx * side, y: fy * fw + ry * side };
    if (!mv.x && !mv.y) return;
    const p = this.pos;
    for (const t of [{ x: p.x + mv.x, y: p.y + mv.y }, { x: p.x + mv.x, y: p.y }, { x: p.x, y: p.y + mv.y }]) {
      if (canWalk(this.plan, p, t)) { this.pos = t; return; }
    }
  }

  bindWalk() {
    const name = (e) => (e.key.length === 1 ? e.key.toLowerCase() : e.key.toLowerCase());
    window.addEventListener('keydown', (e) => {
      if (!this.walking || e.target.closest?.('input,select,textarea')) return;
      if (e.key === 'Escape') { this.onExit?.(); return; }
      this.keys.add(name(e)); if (e.shiftKey) this.keys.add('shift');
      if (e.key.startsWith('Arrow') || 'zqsdwa'.includes(name(e))) e.preventDefault();
    });
    window.addEventListener('keyup', (e) => { this.keys.delete(name(e)); if (!e.shiftKey) this.keys.delete('shift'); });
    window.addEventListener('blur', () => this.keys.clear());
    const cv = this.renderer.domElement;
    let last = null;
    cv.addEventListener('pointerdown', (e) => { if (!this.walking) return; last = { x: e.clientX, y: e.clientY, touch: e.pointerType === 'touch' }; cv.setPointerCapture(e.pointerId); });
    cv.addEventListener('pointermove', (e) => {
      if (!this.walking || !last) return;
      const dx = e.clientX - last.x, dy = e.clientY - last.y; last.x = e.clientX; last.y = e.clientY;
      this.yaw -= dx * 0.005;
      if (last.touch) this.move(dy * 1.2, 0);              // au doigt : glisser vers le bas = avancer
      else this.pitch = Math.min(Math.max(this.pitch - dy * 0.004, -1.2), 1.2);
      this.placeCam(); this.render();
    });
    const up = () => { last = null; };
    cv.addEventListener('pointerup', up); cv.addEventListener('pointercancel', up);
    cv.addEventListener('wheel', (e) => {
      if (!this.walking) return;
      e.preventDefault();
      this.move(-e.deltaY * 0.6, e.deltaX * 0.6); this.placeCam(); this.render();
    }, { passive: false });
  }

  dispose() { cancelAnimationFrame(this._raf); this.renderer.dispose(); }
}

/** Un meuble en volumes simples, à ses vraies dimensions. */
function furnitureMesh(f, box, plan) {
  const G = new THREE.Group();
  const W = m(f.width), D = m(f.depth), H = m(f.height);
  const main = mat(Cat.color(f.color), { rough: 0.7 });
  const fabric = mat('#' + new THREE.Color(Cat.color(f.color)).lerp(new THREE.Color('#fff'), 0.15).getHexString(), { rough: 0.95 });
  const white = mat('#F4F4F2', { rough: 0.5 }), dark = mat('#2E3138', { rough: 0.6 }), wood = mat('#B88B5E', { rough: 0.7 });
  const b = (w, h, d, mm, x, y, z) => box(w, h, d, mm, x, y, z, 0, G);
  switch (f.shape) {
    case 'bed': {
      b(W, H * 0.45, D, wood, 0, H * 0.225, 0);
      b(W - 0.04, H * 0.45, D - 0.04, white, 0, H * 0.45 + H * 0.225, 0.01);
      b(W, Math.max(H * 1.6, 0.5), 0.06, main, 0, Math.max(H * 1.6, 0.5) / 2, -D / 2 + 0.03);
      const pw = W > 1.2 ? (W - 0.2) / 2 : W - 0.2;
      for (const x of W > 1.2 ? [-W / 4, W / 4] : [0]) b(pw - 0.05, 0.1, 0.35, white, x, H + 0.05, -D / 2 + 0.3);
      b(W - 0.02, 0.05, D * 0.6, fabric, 0, H + 0.02, D * 0.18);
      break;
    }
    case 'cabinet': case 'fridge': {
      b(W, H, D, main, 0, H / 2, 0);
      const n = f.shape === 'fridge' ? 1 : Math.max(1, Math.round(W / 0.5));
      for (let k = 1; k < n; k++) b(0.006, H * 0.96, 0.004, dark, -W / 2 + (W / n) * k, H / 2, D / 2 + 0.002);
      for (let k = 0; k < n; k++) b(0.015, Math.min(0.25, H * 0.2), 0.02, mat('#C9CCD1', { rough: 0.25 }), -W / 2 + (W / n) * (k + 0.5) + (W / n) * 0.35 * (k % 2 ? -1 : 1), H * (f.shape === 'fridge' ? 0.7 : 0.55), D / 2 + 0.012);
      break;
    }
    case 'nightstand': b(W, H, D, main, 0, H / 2, 0); b(W * 0.9, 0.004, 0.004, dark, 0, H * 0.6, D / 2 + 0.002); break;
    case 'shelf': {
      for (const x of [-W / 2 + 0.01, W / 2 - 0.01]) b(0.02, H, D, main, x, H / 2, 0);
      b(W, H, 0.01, main, 0, H / 2, -D / 2 + 0.005);
      const n = Math.max(2, Math.round(H / 0.38));
      for (let k = 0; k <= n; k++) b(W, 0.02, D, main, 0, 0.01 + (H - 0.02) * k / n, 0);
      break;
    }
    case 'table': case 'desk': {
      b(W, 0.04, D, main, 0, H - 0.02, 0);
      for (const sx of [-1, 1]) for (const sz of [-1, 1]) b(0.05, H - 0.04, 0.05, f.shape === 'desk' ? dark : main, sx * (W / 2 - 0.05), (H - 0.04) / 2, sz * (D / 2 - 0.05));
      break;
    }
    case 'chair': {
      const seat = Math.min(0.46, H * 0.5);
      b(W, 0.04, D, main, 0, seat, 0);
      b(W, H - seat, 0.03, main, 0, seat + (H - seat) / 2, -D / 2 + 0.015);
      for (const sx of [-1, 1]) for (const sz of [-1, 1]) b(0.03, seat, 0.03, main, sx * (W / 2 - 0.03), seat / 2, sz * (D / 2 - 0.03));
      break;
    }
    case 'sofa': case 'armchair': {
      const seat = Math.min(0.45, H * 0.5), arm = Math.min(0.16, W * 0.12);
      b(W, seat, D, main, 0, seat / 2, 0);
      b(W - 2 * arm, 0.1, D - 0.22, fabric, 0, seat + 0.05, 0.08);
      b(W, H - seat, 0.2, main, 0, seat + (H - seat) / 2, -D / 2 + 0.1);
      for (const s of [-1, 1]) b(arm, seat + 0.18, D, main, s * (W / 2 - arm / 2), (seat + 0.18) / 2, 0);
      break;
    }
    case 'rug': b(W, 0.01, D, fabric, 0, 0.005, 0); break;
    case 'column': b(W, H, D, main, 0, H / 2, 0); break;
    case 'beam': b(W, H, D, main, 0, H / 2, 0); break;
    case 'stairs': {
      const n = Math.max(2, Math.round(f.height / 18)), rise = H / n, run = D / n;
      for (let k = 0; k < n; k++) b(W, rise, run + 0.005, main, 0, rise * k + rise / 2, D / 2 - run * (k + 0.5));
      b(0.03, 0.04, D, dark, -W / 2 - 0.015, 0.02, 0);
      for (let k = 0; k < n; k += Math.max(1, Math.floor(n / 5))) b(0.02, 0.9, 0.02, dark, W / 2 - 0.02, rise * (k + 1) + 0.45, D / 2 - run * (k + 0.5));
      break;
    }
    case 'shower': {
      b(W, 0.05, D, white, 0, 0.025, 0);
      const glass = mat('#BFE0FF', { rough: 0.05, opacity: 0.3 });
      b(W, H, 0.01, glass, 0, H / 2, D / 2); b(0.01, H, D, glass, W / 2, H / 2, 0);
      b(0.02, 0.02, 0.25, mat('#C9CCD1', { rough: 0.2 }), -W / 2 + 0.15, H - 0.1, -D / 2 + 0.15);
      break;
    }
    case 'bathtub': {
      b(W, H, D, white, 0, H / 2, 0);
      b(W - 0.12, 0.02, D - 0.12, mat('#CFE6F5', { rough: 0.1 }), 0, H - 0.08, 0);
      break;
    }
    case 'sink': {
      b(W, H - 0.05, D, main, 0, (H - 0.05) / 2, 0);
      b(W, 0.05, D, white, 0, H - 0.025, 0);
      b(W * 0.5, 0.01, D * 0.5, mat('#DCE3EA', { rough: 0.2 }), 0, H + 0.001, 0.02);
      b(0.03, 0.15, 0.03, mat('#C9CCD1', { rough: 0.2 }), 0, H + 0.075, -D / 2 + 0.06);
      break;
    }
    case 'toilet': {
      b(W, 0.4, D * 0.65, white, 0, 0.2, D * 0.17);
      b(W, H - 0.4 + 0.4, 0.18, white, 0, H / 2, -D / 2 + 0.09);
      break;
    }
    case 'tree': {
      const trunk = new THREE.Mesh(new THREE.CylinderGeometry(0.1, 0.14, H * 0.45, 12), mat('#6B4A33'));
      trunk.position.y = H * 0.225; trunk.castShadow = true; G.add(trunk);
      const crown = new THREE.Mesh(new THREE.SphereGeometry(Math.min(W, D) / 2, 20, 16), mat(Cat.color(f.color), { rough: 0.95 }));
      crown.position.y = H * 0.45 + Math.min(W, D) / 2 * 0.8; crown.scale.y = Math.max(0.8, (H * 0.55) / Math.min(W, D)); crown.castShadow = true; G.add(crown);
      break;
    }
    default: b(W, H, D, main, 0, H / 2, 0);
  }
  G.position.set(m(f.pos.x), m(baseOf(f, plan)), m(f.pos.y));
  G.rotation.y = -(f.rotation || 0) * Math.PI / 180;
  return G;
}
