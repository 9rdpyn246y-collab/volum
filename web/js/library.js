// « Mes objets » sur le site : objets perso (.volumobjet, même format que l'app Mac), gardés dans le navigateur (localStorage).
// Les images sont réduites (256 px) pour tenir dans la place du navigateur.
import { CUSTOM } from './catalog.js';

const KEY = 'volum.objets';
export const CATEGORY = 'Mes objets';

function load() { try { return JSON.parse(localStorage.getItem(KEY) || '[]'); } catch { return []; } }
function save(list) {
  try { localStorage.setItem(KEY, JSON.stringify(list)); return true; }
  catch { return false; }   // navigateur plein
}

/** Remet la liste des objets dans le catalogue (au démarrage et après un import). */
export function refresh() {
  CUSTOM.length = 0;
  for (const f of load()) {
    const o = f.object;
    CUSTOM.push({ id: o.id, name: o.name, category: CATEGORY, shape: o.shape || 'box', width: +o.width || 50, depth: +o.depth || 50, height: +o.height || 50, color: o.color || 'blanc', image: f.image || null, url: o.url || null });
  }
  return CUSTOM.length;
}

export const objects = () => load();
export const imageOf = (id) => load().find((f) => f.object.id === id)?.image || null;

function shrink(b64) {
  return new Promise((resolve) => {
    if (!b64) { resolve(null); return; }
    const img = new Image();
    img.onload = () => {
      const k = Math.min(1, 256 / Math.max(img.width, img.height));
      const c = document.createElement('canvas'); c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
      c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
      resolve(c.toDataURL('image/png').split(',')[1]);
    };
    img.onerror = () => resolve(null);
    img.src = 'data:image/png;base64,' + b64;
  });
}

/** Installe des objets (format .volumobjet : { format: 'volum-objet', object, image }). Rend leurs noms. */
export async function install(files) {
  const list = load(); const names = [];
  for (const f of files) {
    if (!f || f.format !== 'volum-objet' || !f.object?.id) continue;
    const image = await shrink(f.image);
    const k = list.findIndex((x) => x.object.id === f.object.id);
    const entry = { format: 'volum-objet', version: 1, object: f.object, image };
    if (k >= 0) list[k] = entry; else list.push(entry);
    names.push(f.object.name);
  }
  if (names.length && !save(list)) throw new Error('Le navigateur n\'a plus de place pour ces objets.');
  refresh();
  return names;
}

/** Lit des fichiers choisis (un par un ou tout un dossier) : .volumobjet, et les objets embarqués d'un .volum. */
export async function importFiles(fileList) {
  const found = [];
  for (const file of fileList) {
    if (!/\.(volumobjet|volum|json)$/i.test(file.name)) continue;
    try {
      const j = JSON.parse(await file.text());
      if (j.format === 'volum-objet') found.push(j);
      else if (Array.isArray(j.objects)) found.push(...j.objects);
    } catch { /* fichier illisible : ignoré */ }
  }
  return install(found);
}

/** Les objets à embarquer dans un .volum (ceux utilisés dans le projet). */
export function embedded(project) {
  const used = new Set(project.plans.flatMap((p) => p.furniture.map((f) => f.model)));
  return load().filter((f) => used.has(f.object.id));
}
