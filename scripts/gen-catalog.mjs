// Copie le catalogue des meubles du site (web/js/catalog.js) pour l'app Mac (v1.60) : réécrit la liste
// entre « // catalogue:début » et « // catalogue:fin » dans Sources/Furniture.swift.
// Usage : node scripts/gen-catalog.mjs   (à relancer après chaque modification de MODELS ou CATEGORIES dans catalog.js)
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { CATEGORIES, MODELS } from '../web/js/catalog.js';

const file = fileURLToPath(new URL('../Sources/Furniture.swift', import.meta.url));
const q = (s) => { if (/["\\]/.test(s)) throw new Error('caractère interdit : ' + s); return `"${s}"`; };
const n = (v) => String(Math.round(v * 100) / 100);
let cat = '';
const lines = [];
for (const m of MODELS) {
  if (m.category !== cat) { if (cat) lines.push(''); lines.push(`        // ${m.category}`); cat = m.category; }
  lines.push(`        FurnitureModel(id: ${q(m.id)}, name: ${q(m.name)}, category: ${q(m.category)}, shape: .${m.shape}, width: ${n(m.width)}, depth: ${n(m.depth)}, height: ${n(m.height)}, color: ${q(m.color)}, family: ${q(m.family || '')}),`);
}
const block = `    // catalogue:début — écrit par scripts/gen-catalog.mjs depuis web/js/catalog.js : ne pas modifier à la main.
    static let categories = [${CATEGORIES.map(q).join(', ')}]

    static let models: [FurnitureModel] = [
${lines.join('\n')}
    ]
    // catalogue:fin`;
const src = readFileSync(file, 'utf8');
const a = src.indexOf('    // catalogue:début'), b = src.indexOf('// catalogue:fin');
if (a < 0 || b < 0) throw new Error('repères « catalogue:début / fin » absents de Sources/Furniture.swift');
writeFileSync(file, src.slice(0, a) + block + src.slice(b + '// catalogue:fin'.length));
console.log(`${MODELS.length} meubles (${CATEGORIES.length} catégories) écrits dans Sources/Furniture.swift`);
