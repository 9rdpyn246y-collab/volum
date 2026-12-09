// terrain.js — v1.26 : la parcelle (dessinée ou trouvée au cadastre), son implantation, la pente du terrain.
// Même logique que l'app Mac (Sources/Terrain.swift).
// plan.terrain = { parcel: [[x, y]…] (cm, centré, nord en haut), x, y (cm, position du centre), rot (°),
//                  slope (%), slopeDir (° : 0 = le terrain descend vers le nord, 90 = vers l'est), ref, area (m² du cadastre) }
import { bounds, findRooms, P } from './model.js';

/** Le terrain qui s'applique à ce plan : le sien, sinon celui d'un autre niveau du même bâtiment. */
export function terrainOf(plan, project) {
  if (plan?.terrain) return plan.terrain;
  if (plan?.level == null || !project) return null;
  return project.plans.find((p) => p.terrain && p.level != null)?.terrain || null;
}

/** Contour de la parcelle sur le plan (cm). */
export function parcelPoints(t) {
  if (!t?.parcel?.length) return [];
  const a = (t.rot || 0) * Math.PI / 180, c = Math.cos(a), s = Math.sin(a);
  return t.parcel.map(([x, y]) => P((t.x || 0) + x * c - y * s, (t.y || 0) + x * s + y * c));
}

export function polyArea(pts) { let a = 0; pts.forEach((q, i) => { const r = pts[(i + 1) % pts.length]; a += q.x * r.y - r.x * q.y; }); return Math.abs(a / 2); }

/** Centre du bâtiment (référence 0 du terrain). */
export function houseCenter(plan) { const b = bounds(plan); return b ? P((b.min.x + b.max.x) / 2, (b.min.y + b.max.y) / 2) : P(0, 0); }

/** Hauteur du terrain en un point (cm) : 0 au centre de la maison, la pente descend vers slopeDir. */
export function heightAt(t, center, p) {
  if (!t?.slope) return 0;
  const a = (t.slopeDir || 0) * Math.PI / 180, d = P(Math.sin(a), -Math.cos(a));
  return -(t.slope / 100) * ((p.x - center.x) * d.x + (p.y - center.y) * d.y);
}

export const DIRS = [[0, 'le nord'], [45, 'le nord-est'], [90, 'l\'est'], [135, 'le sud-est'], [180, 'le sud'], [225, 'le sud-ouest'], [270, 'l\'ouest'], [315, 'le nord-ouest']];

/** Parcelle rectangulaire autour de la maison : largeur, profondeur, recul à gauche (ouest) et devant (sud). */
export function rectParcel(plan, w, d, left, front) {
  const cs = outerCorners(plan);
  const b = cs.length ? { min: P(Math.min(...cs.map((q) => q.x)), Math.min(...cs.map((q) => q.y))), max: P(Math.max(...cs.map((q) => q.x)), Math.max(...cs.map((q) => q.y))) } : { min: P(0, 0), max: P(0, 0) };
  const x0 = b.min.x - left, y1 = b.max.y + front;
  return { parcel: [[-w / 2, -d / 2], [w / 2, -d / 2], [w / 2, d / 2], [-w / 2, d / 2]], x: x0 + w / 2, y: y1 - d / 2, rot: 0 };
}

/** Distance d'un point à un segment. */
function segDist(p, a, b) {
  const dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy || 1;
  const t = Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l2));
  const q = P(a.x + dx * t, a.y + dy * t);
  return { d: Math.hypot(p.x - q.x, p.y - q.y), q };
}

/** Coins extérieurs des murs (pour les reculs). */
export function outerCorners(plan) {
  return plan.walls.flatMap((w) => {
    const L = Math.hypot(w.b.x - w.a.x, w.b.y - w.a.y) || 1, nx = (w.b.y - w.a.y) / L * w.thickness / 2, ny = -(w.b.x - w.a.x) / L * w.thickness / 2;
    return [P(w.a.x + nx, w.a.y + ny), P(w.a.x - nx, w.a.y - ny), P(w.b.x + nx, w.b.y + ny), P(w.b.x - nx, w.b.y - ny)];
  });
}

/** Pour chaque côté de la parcelle : le recul (plus petite distance de la maison à ce côté), et les deux points de la cote. */
export function setbacks(plan, t) {
  const pts = parcelPoints(t), cs = outerCorners(plan);
  if (pts.length < 3 || !cs.length) return [];
  return pts.map((a, i) => {
    const b = pts[(i + 1) % pts.length];
    let best = null;
    for (const c of cs) { const r = segDist(c, a, b); if (!best || r.d < best.d) best = { d: r.d, from: c, to: r.q }; }
    return best;
  });
}

/** Emprise au sol (m² ; murs compris) du niveau qui touche le sol. */
export function footprint(plan) {
  const rooms = findRooms(plan);
  return (rooms.reduce((s, r) => s + r.area, 0) + plan.walls.reduce((s, w) => s + Math.hypot(w.b.x - w.a.x, w.b.y - w.a.y) * w.thickness, 0)) / 1e4;
}

// ---------- cadastre (France) : adresse → parcelle ----------
/** Cherche l'adresse (Géoplateforme IGN), puis la parcelle cadastrale qui la contient (API Carto IGN). */
export async function fromCadastre(address) {
  const g = await fetch('https://data.geopf.fr/geocodage/search?limit=1&q=' + encodeURIComponent(address)).then((r) => { if (!r.ok) throw new Error('adresse introuvable'); return r.json(); });
  const f = g.features?.[0]; if (!f) throw new Error('adresse introuvable');
  const [lon, lat] = f.geometry.coordinates;
  const geom = JSON.stringify({ type: 'Point', coordinates: [lon, lat] });
  const c = await fetch('https://apicarto.ign.fr/api/cadastre/parcelle?geom=' + encodeURIComponent(geom)).then((r) => { if (!r.ok) throw new Error('cadastre indisponible'); return r.json(); });
  const pf = c.features?.[0]; if (!pf) throw new Error('aucune parcelle à cette adresse');
  return { ...parcelFromGeoJSON(pf.geometry), ref: parcelRef(pf.properties || {}), area: +pf.properties?.contenance || null, label: f.properties?.label || address };
}
export function parcelRef(pr) {
  const sec = pr.section ? 'section ' + pr.section : '', num = pr.numero ? 'n° ' + String(pr.numero).replace(/^0+/, '') : '';
  return ['Parcelle', sec, num, pr.nom_com ? '— ' + pr.nom_com : ''].filter(Boolean).join(' ');
}
/** Contour GeoJSON (lon, lat) → points en cm, centrés, nord en haut (y vers le sud). */
export function parcelFromGeoJSON(geom) {
  let ring = geom.type === 'MultiPolygon' ? geom.coordinates.reduce((a, p) => (p[0].length > a.length ? p[0] : a), []) : geom.coordinates[0];
  if (ring.length > 1 && ring[0][0] === ring[ring.length - 1][0] && ring[0][1] === ring[ring.length - 1][1]) ring = ring.slice(0, -1);
  const lon0 = ring.reduce((s, q) => s + q[0], 0) / ring.length, lat0 = ring.reduce((s, q) => s + q[1], 0) / ring.length;
  const kx = Math.cos(lat0 * Math.PI / 180) * 111320 * 100, ky = 110540 * 100;
  const pts = ring.map(([lo, la]) => [(lo - lon0) * kx, -(la - lat0) * ky]);
  const cx = pts.reduce((s, q) => s + q[0], 0) / pts.length, cy = pts.reduce((s, q) => s + q[1], 0) / pts.length;
  return { parcel: pts.map(([x, y]) => [Math.round((x - cx) * 10) / 10, Math.round((y - cy) * 10) / 10]) };
}
