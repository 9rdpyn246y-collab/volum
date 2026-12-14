// journal.js — ce qui a changé entre deux états d'un plan, en français simple (même texte que l'app Mac : PlanDiff.swift).
import { ITEM_KINDS } from './model.js';
import { lampName } from './lights.js';
import * as Cat from './catalog.js';

const cm = (v) => String(Math.round(v));
const dist = (a, b) => Math.hypot(a.x - b.x, a.y - b.y);
const len = (w) => dist(w.a, w.b);
const isHex = (s) => typeof s === 'string' && /^#[0-9a-f]{6}$/i.test(s);
const colorName = (id) => (isHex(id) ? id.toUpperCase() : ((Cat.COLORS.find((c) => c.id === id) || Cat.COLORS[0]).name.toLowerCase()));
const wallColorName = (id) => (id == null ? 'couleur du plan' : isHex(id) ? id.toUpperCase() : ((Cat.WALL_COLORS.find((c) => c.id === id) || Cat.WALL_COLORS[0]).name.toLowerCase()));
const itemLabel = (i) => (i.kind === 'lamp' ? lampName(i) : ITEM_KINDS[i.kind]?.label || 'Élément');

/** Rend { lines, changed } : lignes lisibles et ids des éléments ajoutés ou modifiés. */
export function describe(a, b) {
  const lines = [], changed = new Set();
  const wallName = (w) => `mur ${b.walls.findIndex((x) => x.id === w.id) + 1} (${cm(len(w))} cm)`;
  for (const f of b.furniture) {
    const o = a.furniture.find((x) => x.id === f.id);
    if (!o) { lines.push(`Ajouté : ${f.name}` + (f.name.includes('×') ? '' : ` ${cm(f.width)}×${cm(f.depth)} cm`)); changed.add(f.id); continue; }
    const parts = [];
    if (dist(o.pos, f.pos) > 0.5) parts.push(`déplacé de ${cm(dist(o.pos, f.pos))} cm`);
    if (Math.abs((o.rotation || 0) - (f.rotation || 0)) > 0.5) parts.push(`tourné à ${cm(f.rotation || 0)}°`);
    if (Math.abs(o.width - f.width) > 0.5 || Math.abs(o.depth - f.depth) > 0.5 || Math.abs(o.height - f.height) > 0.5) parts.push(`taille ${cm(f.width)}×${cm(f.depth)}×${cm(f.height)} cm`);
    if (o.color !== f.color) parts.push(`couleur → ${colorName(f.color)}`);
    if (o.name !== f.name) parts.push(`renommé « ${f.name} »`);
    if (parts.length) { lines.push(`${f.name} : ${parts.join(', ')}`); changed.add(f.id); }
  }
  for (const f of a.furniture) if (!b.furniture.some((x) => x.id === f.id)) lines.push(`Enlevé : ${f.name}`);
  for (const i of b.items) {
    const w = i.wallID && b.walls.find((x) => x.id === i.wallID);
    const where = w ? ` sur le ${wallName(w)}, à ${cm(i.t)} cm du début` : '';
    const o = a.items.find((x) => x.id === i.id);
    if (!o) { lines.push(`Ajouté : ${itemLabel(i).toLowerCase()}${where}`); changed.add(i.id); continue; }
    if (JSON.stringify(o) !== JSON.stringify(i)) { lines.push(`Modifié : ${itemLabel(i).toLowerCase()}${where}`); changed.add(i.id); }
  }
  for (const i of a.items) if (!b.items.some((x) => x.id === i.id)) lines.push(`Enlevé : ${itemLabel(i).toLowerCase()}`);
  for (const w of b.walls) {
    const o = a.walls.find((x) => x.id === w.id);
    if (!o) { lines.push(`Ajouté : ${wallName(w)}`); changed.add(w.id); continue; }
    const parts = [];
    if ((o.color ?? null) !== (w.color ?? null)) parts.push(`couleur → ${wallColorName(w.color)}`);
    if (Math.abs(len(o) - len(w)) > 0.5) parts.push(`longueur ${cm(len(o))} → ${cm(len(w))} cm`);
    if (Math.abs(o.height - w.height) > 0.5) parts.push(`hauteur → ${cm(w.height)} cm`);
    if (Math.abs(o.thickness - w.thickness) > 0.5) parts.push(`épaisseur → ${cm(w.thickness)} cm`);
    if (parts.length) { lines.push(`Mur ${b.walls.findIndex((x) => x.id === w.id) + 1} : ${parts.join(', ')}`); changed.add(w.id); }
  }
  const removed = a.walls.filter((w) => !b.walls.some((x) => x.id === w.id)).length;
  if (removed) lines.push(`Enlevé : ${removed} mur${removed > 1 ? 's' : ''}`);
  if (a.floor !== b.floor) lines.push(`Sol → ${(Cat.floor(b.floor)?.name || b.floor).toLowerCase()}`);
  if (a.wallColor !== b.wallColor) lines.push(`Couleur des murs → ${wallColorName(b.wallColor)}`);
  if (a.name !== b.name) lines.push(`Plan renommé « ${b.name} »`);
  if (JSON.stringify(a.circuits || []) !== JSON.stringify(b.circuits || [])) lines.push((b.circuits || []).length ? 'Circuits électriques : ' + b.circuits.map((c) => `${c.name} (${c.amps} A)`).join(', ') : 'Circuits électriques enlevés');
  return { lines, changed };
}

export const USER = 'Utilisateur', VOLUM = 'Volum';
export const aiAuthor = (name) => `Assistant IA (${name})`;
