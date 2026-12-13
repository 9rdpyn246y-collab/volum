// Editor — l'état de l'app : projet ouvert, plan courant, outil, sélection, annuler/rétablir, sauvegarde.
import { makePlan, normalizePlan, addRectangle, uid } from './model.js';
import { embedded, install } from './library.js';
import { describe, USER } from './journal.js';

const KEY_INDEX = 'volum.projects';
const keyOf = (id) => 'volum.project.' + id;

export const Store = {
  list() {
    try { return JSON.parse(localStorage.getItem(KEY_INDEX) || '[]'); } catch { return []; }
  },
  load(id) {
    try {
      const p = JSON.parse(localStorage.getItem(keyOf(id)));
      if (!p) return null;
      p.plans = (p.plans || []).map(normalizePlan);
      return p;
    } catch { return null; }
  },
  save(project) {
    project.updated = Date.now();
    try { localStorage.setItem(keyOf(project.id), JSON.stringify(project)); }
    catch { dispatchEvent(new CustomEvent('volum-plein')); return; }   // mémoire du navigateur pleine (photos)
    const list = Store.list().filter((x) => x.id !== project.id);
    list.unshift({ id: project.id, name: project.name, updated: project.updated, ...(project.cloudName ? { cloudName: project.cloudName } : {}), ...(project.cloudOwner ? { cloudOwner: project.cloudOwner, cloudRight: project.cloudRight } : {}) });
    localStorage.setItem(KEY_INDEX, JSON.stringify(list));
    dispatchEvent(new CustomEvent('volum-enregistre', { detail: project }));   // v1.53 : copie dans le cloud (cloud.js)
  },
  /** v1.53 : nom du fichier de ce projet dans le cloud (gardé sans toucher à la date de modification).
   *  v1.55 : `extra` = { cloudOwner, cloudRight } pour un projet partagé par quelqu'un d'autre. */
  setCloudName(id, name, extra = {}) {
    try {
      const p = JSON.parse(localStorage.getItem(keyOf(id)));
      if (p) { Object.assign(p, { cloudName: name }, extra); localStorage.setItem(keyOf(id), JSON.stringify(p)); }
      localStorage.setItem(KEY_INDEX, JSON.stringify(Store.list().map((x) => (x.id === id ? { ...x, cloudName: name, ...extra } : x))));
    } catch { /* mémoire pleine : on retentera au prochain envoi */ }
  },
  remove(id) {
    localStorage.removeItem(keyOf(id));
    localStorage.setItem(KEY_INDEX, JSON.stringify(Store.list().filter((x) => x.id !== id)));
  },
};

export function newProject(name, type, rect) {
  const plan = makePlan(type === 'maison' ? 'Rez-de-chaussée' : type === 'exterieur' ? 'Jardin' : 'Ma pièce', type);
  if (rect) addRectangle(plan, rect.w, rect.d);
  return { id: uid(), name, plans: [plan], updated: Date.now() };
}

/** Projet .volum / projet.json de l'app Mac → projet web. */
/** Ouvre un fichier .volum (format de l'app Mac), un projet.json de l'app Mac, ou un plan seul. */
export function importProject(json, fallbackName) {
  if (Array.isArray(json.objects) && json.objects.length) install(json.objects).catch(() => {});
  const src = json.format === 'volum-projet' ? json.project || {} : json;
  if (!src.plans && !src.walls && json.format !== 'volum-projet') throw new Error('Aucun plan dans ce fichier.');
  // Un projet Volum sans plan s'ouvre quand même : on proposera d'y créer le premier plan.
  const plans = (src.plans || (src.walls ? [src] : [])).map(normalizePlan);
  return { id: uid(), name: json.name || fallbackName || 'Projet importé', plans, journal: Array.isArray(src.journal) ? src.journal : [], ...(src.info && typeof src.info === 'object' ? { info: src.info } : {}), ...(Array.isArray(src.textures) && src.textures.length ? { textures: src.textures.filter((t) => t && t.id && t.data) } : {}), updated: Date.now() };
}

/** Fichier .volum, le même format que l'app Mac (Fichier → Ouvrir sur le Mac). */
export function exportProject(p) {
  return JSON.stringify({ format: 'volum-projet', version: 1, name: p.name, project: { plans: p.plans, journal: p.journal || [], ...(p.info ? { info: p.info } : {}), ...(p.textures?.length ? { textures: p.textures } : {}) }, photos: {}, objects: embedded(p) });
}

class EditorState {
  constructor() {
    this.project = null;
    this.planIndex = 0;
    this.tool = 'select';
    this.sel = null; // { kind: 'wall'|'item'|'furniture', id }
    this.placing = null; // modèle de meuble à poser
    this.undoStack = [];
    this.redoStack = [];
    this.listeners = new Set();
    this.showDims = true;
    this.showAreas = true;
    this.showNorms = localStorage.getItem('volum.normes') !== 'off';
    // calques du plan : meubles, électricité, fond DXF, murs hachurés, cotes des ouvertures (en chaîne)
    this.layers = { furniture: true, items: true, underlay: true, hatch: false, chain: false, couches: true, terrain: true, guides: true, ...JSON.parse(localStorage.getItem('volum.calques') || '{}') };
    this.showElectric = localStorage.getItem('volum.electrique') === 'on';
    this._saveTimer = null;
    this.unsaved = false;
    this._journalBase = null;   // état du plan au dernier passage dans le journal (texte JSON)
    this._journalTimer = null;
  }
  // ---------- journal : qui a changé quoi (Utilisateur / Volum / Assistant IA) ----------
  /** Note ce qui a changé depuis le dernier passage, au nom de `author`. */
  flushJournal(author = USER) {
    clearTimeout(this._journalTimer);
    const base = this._journalBase ? JSON.parse(this._journalBase) : null;
    const cur = this.plan;
    this._journalBase = cur ? JSON.stringify(cur) : null;
    if (!base || !cur || base.id !== cur.id) return;
    const { lines } = describe(base, cur);
    if (!lines.length) return;
    const j = this.project.journal || (this.project.journal = []);
    j.push({ date: new Date().toISOString(), author, plan: cur.name, changes: lines });
    if (j.length > 500) j.splice(0, j.length - 500);
    if (this.autoSave) Store.save(this.project); else this.unsaved = true;
  }
  /** Fait `fn` au nom de Volum ou de l'IA : ce qui précède est noté pour l'utilisateur. */
  acting(author, fn) { this.flushJournal(); const r = fn(); this.flushJournal(author); return r; }
  /** Sauvegarde auto (par défaut) : chaque changement est enregistré. Sinon : Ctrl/⌘ S. */
  get autoSave() { return localStorage.getItem('volum.sauvegardeAuto') !== 'off'; }
  set autoSave(v) {
    localStorage.setItem('volum.sauvegardeAuto', v ? 'on' : 'off');
    if (v && this.unsaved) this.saveNow(); else this.emit('saved');
  }
  saveNow() {
    clearTimeout(this._saveTimer);
    if (!this.project) return;
    this.flushJournal();
    Store.save(this.project);
    this.unsaved = false;
    this.emit('saved');
  }
  /** Le projet a changé (hors plan) : enregistré tout de suite en mode auto, sinon marqué « non enregistré ». */
  persist() {
    if (this.autoSave) this.saveNow();
    else { this.unsaved = true; this.emit('saved'); }
  }
  /** Oublie les changements non enregistrés. */
  revert() {
    const p = this.project && Store.load(this.project.id);
    this.unsaved = false;
    if (p) { this.project = p; this._journalBase = null; this.planIndex = Math.min(this.planIndex, p.plans.length - 1); this.undoStack = []; this.redoStack = []; this.emit('plan'); }
    this.emit('saved');
  }
  get plan() { return this.project?.plans[this.planIndex]; }
  on(fn) { this.listeners.add(fn); return () => this.listeners.delete(fn); }
  emit(what = 'change') { for (const fn of this.listeners) fn(what); }

  open(project) {
    this.project = project;
    this.planIndex = 0;
    this.sel = null;
    this.undoStack = []; this.redoStack = [];
    Store.save(project);
    this.unsaved = false;
    this._journalBase = this.plan ? JSON.stringify(this.plan) : null;
    this.emit('open');
  }
  setPlan(i) { this.flushJournal(); this.planIndex = i; this._journalBase = this.plan ? JSON.stringify(this.plan) : null; this.sel = null; this.undoStack = []; this.redoStack = []; this.emit('plan'); }
  setTool(t) { this.tool = t; if (t !== 'furniture') this.placing = null; if (this.placingSymbol?.kind !== t) this.placingSymbol = null; this.linking = null; this.emit('tool'); }
  /** Relier un interrupteur à des lampes sur le plan (v1.31) : id de l'interrupteur, ou null. */
  setLinking(id) { this.linking = id || null; if (id) this.sel = { kind: 'item', id }; this.emit('tool'); this.emit('select'); }
  select(sel) { this.sel = sel; this.emit('select'); }

  /** À appeler avant toute modification du plan (pour annuler). */
  snapshot() {
    this.undoStack.push(JSON.stringify(this.plan));
    if (this.undoStack.length > 100) this.undoStack.shift();
    this.redoStack = [];
  }
  /** Modifie le plan : snapshot + fonction + sauvegarde + rafraîchit. */
  change(fn, { snap = true } = {}) {
    if (snap) this.snapshot();
    fn(this.plan);
    this.changed();
  }
  changed() {
    this.emit('change');
    clearTimeout(this._journalTimer);
    this._journalTimer = setTimeout(() => this.flushJournal(), 3000);
    const wasUnsaved = this.unsaved;
    this.unsaved = true;
    if (!wasUnsaved) this.emit('saved');
    if (!this.autoSave) return;
    clearTimeout(this._saveTimer);
    this._saveTimer = setTimeout(() => { if (!this.project) return; Store.save(this.project); this.unsaved = false; this.emit('saved'); }, 300);
  }
  undo() {
    if (!this.undoStack.length) return;
    this.redoStack.push(JSON.stringify(this.plan));
    this.project.plans[this.planIndex] = JSON.parse(this.undoStack.pop());
    this.sel = null; this.changed();
  }
  redo() {
    if (!this.redoStack.length) return;
    this.undoStack.push(JSON.stringify(this.plan));
    this.project.plans[this.planIndex] = JSON.parse(this.redoStack.pop());
    this.sel = null; this.changed();
  }
  selected() {
    const s = this.sel, p = this.plan;
    if (!s || !p) return null;
    const list = s.kind === 'wall' ? p.walls : s.kind === 'item' ? p.items : p.furniture;
    return list.find((x) => x.id === s.id) || null;
  }
}

export const editor = new EditorState();
