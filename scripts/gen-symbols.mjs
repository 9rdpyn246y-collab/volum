// Copie les symboles électriques du site (web/js/symbols.js) pour l'app Mac : écrit Sources/SymbolsData.swift.
// Usage : node scripts/gen-symbols.mjs   (à relancer après chaque modification de symbols.js)
import { writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { SYMBOLS } from '../web/js/symbols.js';

const root = fileURLToPath(new URL('..', import.meta.url));
const n = (v) => String(Math.round(v * 1000) / 1000);
const lines = SYMBOLS.map((s) => {
  const ops = s.ops.map((o) => [o[0], ...o.slice(1).map((v) => (typeof v === 'number' ? n(v) : v))].join(' ')).join(';');
  const f = [s.id, s.name, s.group, s.kind, s.amps || 0, s.typeA ? 1 : 0, s.weak ? 1 : 0, ops];
  if (f.some((x) => String(x).includes('|') || String(x).includes('"'))) throw new Error('caractère interdit : ' + s.id);
  return `        "${f.join('|')}",`;
});
writeFileSync(root + 'Sources/SymbolsData.swift', `// Fichier écrit par scripts/gen-symbols.mjs depuis web/js/symbols.js : ne pas modifier à la main.
// Une ligne par symbole : id|nom|groupe|genre|ampères|type A|courant faible|dessin (opérations séparées par « ; »).
enum SymbolsData {
    static let lines: [String] = [
${lines.join('\n')}
    ]
}
`);
console.log(SYMBOLS.length + ' symboles écrits dans Sources/SymbolsData.swift');
