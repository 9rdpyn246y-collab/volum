// structure.js — v1.23 : murs en couches, planchers (dalles), poteaux et poutres. Même logique que l'app Mac (Sources/Structure.swift).

/** Matières des couches : nom, couleur sur le plan. */
export const MATERIALS = {
  enduit: { name: 'Enduit', hex: '#E6DCC6' },
  brique: { name: 'Brique', hex: '#C4704F' },
  parpaing: { name: 'Parpaing', hex: '#A7A8A2' },
  beton: { name: 'Béton', hex: '#9AA1A8' },
  isolant: { name: 'Isolant', hex: '#F1D45E' },
  placo: { name: 'Plaque de plâtre', hex: '#F3F1EC' },
  bois: { name: 'Ossature bois', hex: '#C99A66' },
  bardage: { name: 'Bardage bois', hex: '#A8774A' },
  air: { name: "Lame d'air", hex: '#FFFFFF' },
  pierre: { name: 'Pierre', hex: '#BDB3A1' },
};

const L = (kind, thickness) => ({ kind, name: MATERIALS[kind].name, thickness });
/** Compositions toutes faites, de l'extérieur (côté gauche du mur, en allant de a vers b) vers l'intérieur. */
export const COMPOSITIONS = [
  { id: 'brique-isolee', name: 'Brique isolée (33 cm)', layers: [L('enduit', 1.5), L('brique', 20), L('isolant', 10), L('placo', 1.5)] },
  { id: 'parpaing-isole', name: 'Parpaing isolé (33 cm)', layers: [L('enduit', 1.5), L('parpaing', 20), L('isolant', 10), L('placo', 1.5)] },
  { id: 'beton-isole', name: 'Béton isolé (33,5 cm)', layers: [L('beton', 20), L('isolant', 12), L('placo', 1.5)] },
  { id: 'ossature-bois', name: 'Ossature bois (22 cm)', layers: [L('bardage', 2), L('air', 2), L('bois', 16.5), L('placo', 1.5)] },
  { id: 'pierre', name: 'Pierre ancienne (50 cm)', layers: [L('enduit', 2), L('pierre', 45), L('enduit', 3)] },
  { id: 'cloison-placo', name: 'Cloison placo 72/48 (7 cm)', layers: [L('placo', 1.25), L('isolant', 4.5), L('placo', 1.25)] },
  { id: 'cloison-brique', name: 'Cloison brique (7 cm)', layers: [L('enduit', 1), L('brique', 5), L('enduit', 1)] },
  { id: 'beton', name: 'Voile béton (20 cm)', layers: [L('beton', 20)] },
];

export const layerTotal = (layers) => Math.round(layers.reduce((s, l) => s + l.thickness, 0) * 100) / 100;
export const layerColor = (l) => (MATERIALS[l.kind] || MATERIALS.beton).hex;

/** Donne une composition à un mur (null = mur simple). L'épaisseur du mur devient la somme des couches. */
export function setComposition(w, id) {
  const c = COMPOSITIONS.find((x) => x.id === id);
  if (!c) { delete w.layers; delete w.composition; return; }
  w.composition = c.id;
  w.layers = c.layers.map((l) => ({ ...l }));
  w.thickness = layerTotal(w.layers);
}
/** Retourne les couches (l'extérieur passe de l'autre côté). */
export function flipLayers(w) { if (w.layers) w.layers.reverse(); }

// ---------- planchers ----------
export const SLAB_DEFAULT = 20;
/** Épaisseur du plancher sous ce niveau (cm). */
export const slabOf = (p) => (p && p.slab != null ? p.slab : SLAB_DEFAULT);

// ---------- poteaux et poutres ----------
export const isStructure = (f) => f.shape === 'column' || f.shape === 'beam';
/** Hauteur du bas d'un meuble (cm) : une poutre est posée sous le plafond. */
export function baseOf(f, plan) {
  if (f.elevation != null) return f.elevation;
  if (f.shape === 'beam') {
    const top = plan && plan.walls.length ? Math.max(...plan.walls.map((w) => w.height)) : 250;
    return Math.max(top - f.height, 0);
  }
  return 0;
}
