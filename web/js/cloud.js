// Cloud — comptes Volum et projets en ligne (v1.53). Même logique que Sources/Cloud.swift sur Mac.
//
// Le site parle au « gardien » (cloud/worker.js, sur Cloudflare) ; lui range les projets dans le dépôt GitHub privé
// volum-projets : projets/<identifiant>/<Nom du projet>.volum. Les projets restent aussi dans ce navigateur :
// le cloud est une copie de plus, envoyée toute seule quelques secondes après chaque enregistrement.
// v1.55 : les comptes sont créés par l'administrateur (Marc) ou par le gérant d'une entreprise, avec un mot de passe
// provisoire ; on se connecte avec son e-mail. Un projet peut être partagé : `cloudOwner` = la personne à qui il est,
// `cloudRight` = voir | modifier. Un projet « voir » n'est jamais renvoyé dans le cloud.

const KEY_SESSION = 'volum.compte';
const KEY_URL = 'volum.cloud.url';
const DELAY = 8000;   // on attend un peu après une modification, pour ne pas envoyer à chaque trait

let baseURL = '';
const listeners = new Set();
export const state = { status: 'off', last: null, error: '', cloudList: null, sharedList: [] };   // off | ok | envoi | attente | erreur

/** Adresse du gardien : version.json (« cloud », écrit par build-web.sh depuis Info.plist), ou ?cloud=… pour tester. */
export function configure(url) {
  const qs = new URLSearchParams(location.search).get('cloud');
  if (qs) localStorage.setItem(KEY_URL, qs);
  baseURL = (localStorage.getItem(KEY_URL) || url || '').replace(/\/+$/, '');
  emit();
}
export const available = () => !!baseURL;
export function session() { try { return JSON.parse(localStorage.getItem(KEY_SESSION)) || null; } catch { return null; } }
export const account = () => session()?.compte || null;
export const company = () => session()?.entreprise || null;
export const token = () => session()?.jeton || '';
export const base = () => baseURL;
/** Garde le compte (et son entreprise) à jour dans la session, sans toucher au jeton. */
export function storeAccount(compte, entreprise) {
  const s = session(); if (!s) return;
  if (compte) s.compte = compte;
  if (entreprise !== undefined) s.entreprise = entreprise;
  localStorage.setItem(KEY_SESSION, JSON.stringify(s)); emit();
}
/** Compte connecté mais qui doit d'abord choisir son mot de passe (mot de passe provisoire). */
export const mustChange = () => connected() && !!account()?.doitChanger;
/** Le projet est-il à quelqu'un d'autre (partagé avec moi) ? */
export const isShared = (p) => !!p?.cloudOwner && p.cloudOwner !== account()?.identifiant;
export const connected = () => available() && !!session()?.jeton;
export function on(fn) { listeners.add(fn); return () => listeners.delete(fn); }
function emit() { for (const fn of listeners) try { fn(state); } catch { /* */ } }
function setStatus(s, error = '') { state.status = s; state.error = error; if (s === 'ok') state.last = new Date(); emit(); }

/** Même règle que le gardien : pas de / ni de caractères cachés, 80 caractères au plus. */
export function cleanName(s) {
  const n = String(s || '').normalize('NFC').replace(/[\/\\:*?"<>|\u0000-\u001f\u007f]/g, '-').replace(/\s+/g, ' ').trim().replace(/^\.+/, '').slice(0, 80).trim();
  return n || 'Projet';
}
/** Texte → base64 (le gardien ne fait que transmettre : c'est nous qui encodons). */
export function toBase64(text) {
  const b = new TextEncoder().encode(text);
  let s = '';
  for (let i = 0; i < b.length; i += 0x8000) s += String.fromCharCode(...b.subarray(i, i + 0x8000));
  return btoa(s);
}

/** Empreinte git d'un fichier (la même que celle que donne le dépôt) : rien n'est renvoyé si le cloud a déjà ce contenu. */
export async function gitSha(text) {
  const body = new TextEncoder().encode(text);
  const head = new TextEncoder().encode('blob ' + body.length + '\0');
  const all = new Uint8Array(head.length + body.length); all.set(head); all.set(body, head.length);
  return [...new Uint8Array(await crypto.subtle.digest('SHA-1', all))].map((b) => b.toString(16).padStart(2, '0')).join('');
}

class CloudError extends Error { constructor(code, message, status) { super(message); this.code = code; this.status = status; } }

async function call(method, path, body, raw = false) {
  if (!baseURL) throw new CloudError('config', 'Les comptes Volum ne sont pas encore ouverts.');
  const s = session();
  let r;
  try {
    r = await fetch(baseURL + path, {
      method,
      headers: { ...(s?.jeton ? { Authorization: 'Bearer ' + s.jeton } : {}), ...(body != null ? { 'Content-Type': raw ? 'text/plain' : 'application/json' } : {}) },
      body: body == null ? undefined : raw ? body : JSON.stringify(body),
    });
  } catch { throw new CloudError('reseau', 'Pas de connexion à internet (ou le cloud ne répond pas).'); }
  if (r.status === 401 && path !== '/connexion') { localStorage.removeItem(KEY_SESSION); emit(); }
  if (!r.ok) {
    const e = await r.json().catch(() => ({}));
    throw new CloudError(e.erreur || 'http', e.message || 'Erreur du cloud (' + r.status + ').', r.status);
  }
  return r;
}
const callJSON = async (...a) => (await call(...a)).json();

// ---------- compte ----------
export async function signUp({ identifiant, nom, email, motDePasse }) {
  const d = await callJSON('POST', '/inscription', { identifiant, nom, email, motDePasse });
  if (d.jeton) { localStorage.setItem(KEY_SESSION, JSON.stringify({ jeton: d.jeton, compte: d.compte })); emit(); syncAll(); }
  return d;   // { statut: 'attente' | 'valide', admin }
}
/** Connexion avec l'e-mail (ou l'identifiant des premiers comptes). */
export async function logIn(identifiant, motDePasse) {
  const d = await callJSON('POST', '/connexion', { identifiant, motDePasse });
  localStorage.setItem(KEY_SESSION, JSON.stringify({ jeton: d.jeton, compte: d.compte, entreprise: d.entreprise || null }));
  emit();
  if (!d.compte.doitChanger) syncAll();
  return d.compte;
}
export function logOut() { localStorage.removeItem(KEY_SESSION); state.cloudList = null; state.sharedList = []; setStatus('off'); }
export async function refreshAccount() {
  const d = await callJSON('GET', '/compte');
  storeAccount(d.compte, d.entreprise || null);
  return d.compte;
}
export async function changePassword(ancien, nouveau) {
  const d = await callJSON('POST', '/motdepasse', { ancien, nouveau });
  const was = account()?.doitChanger;
  if (d.compte) storeAccount(d.compte);
  if (was) syncAll();
  return d;
}
export const adminAccounts = async () => (await callJSON('GET', '/admin/comptes')).comptes;
export const adminSet = (id, statut) => callJSON('POST', '/admin/comptes/' + encodeURIComponent(id), { statut });

// ---------- projets ----------
const q = (proprio) => (proprio && proprio !== account()?.identifiant ? '?proprio=' + encodeURIComponent(proprio) : '');
export async function listProjects() {
  const d = await callJSON('GET', '/projets');
  state.cloudList = d.projets;
  state.sharedList = d.partages || [];
  return d.projets;   // [{ nom, taille, sha, fiche }] ; les projets partagés avec moi sont dans state.sharedList
}
/** → { json, droit } : droit = modifier | voir (projet partagé en lecture seule). */
export async function downloadProject(nom, proprio) {
  const r = await call('GET', '/projets/' + encodeURIComponent(nom) + q(proprio));
  return { json: await r.json(), droit: r.headers.get('X-Volum-Droit') || 'modifier' };
}
export const deleteProject = (nom, proprio) => callJSON('DELETE', '/projets/' + encodeURIComponent(nom) + q(proprio));

// ---------- envoi automatique après chaque enregistrement ----------
let hooks = { exportProject: null, store: null };
/** `exportProject(p)` → texte .volum ; `store` : la liste des projets du navigateur (pour les noms uniques). */
export function setup({ exportProject, store }) { hooks = { exportProject, store }; }

const pending = new Map();   // id → projet à envoyer
const gen = new Map();       // id → nombre de changements (pour savoir s'il a encore changé pendant l'envoi)
let timer = null;
let busy = null;

export function queue(project) {
  if (!connected() || mustChange() || !project || !hooks.exportProject) return;
  if (isShared(project) && project.cloudRight !== 'modifier') return;   // lecture seule : reste sur cet appareil
  pending.set(project.id, project);
  gen.set(project.id, (gen.get(project.id) || 0) + 1);
  if (state.status !== 'envoi') setStatus('attente');
  clearTimeout(timer);
  timer = setTimeout(flush, DELAY);
}

/** Nom du fichier dans le cloud : le nom du projet, rendu unique parmi les autres projets de ce navigateur. */
function cloudNameFor(p) {
  const base = cleanName(p.name);
  const others = new Set();
  for (const it of hooks.store?.list() || []) {
    if (it.id === p.id || isShared(it)) continue;
    others.add(it.cloudName || cleanName(it.name));
  }
  // un projet d'un autre appareil qui porte déjà ce nom et que ce projet n'est pas : on ne l'écrase pas
  if (!p.cloudName) for (const c of state.cloudList || []) if (c.nom === base && !(hooks.store?.list() || []).some((it) => it.cloudName === c.nom)) others.add(c.nom);
  if (p.cloudName === base) return base;
  let name = base, k = 2;
  while (others.has(name)) name = cleanName(`${base} ${k++}`);
  return name;
}

export async function flush() {
  clearTimeout(timer);
  if (busy) { await busy; if (!pending.size) return; }
  if (!connected() || !pending.size) return;
  busy = (async () => {
    setStatus('envoi');
    try {
      if (state.cloudList == null) await listProjects().catch(() => {});
      for (const [id, p] of [...pending]) {
        const g = gen.get(id);
        if (isShared(p)) {   // projet de quelqu'un d'autre : renvoyé chez lui seulement si on peut le modifier
          if (p.cloudRight === 'modifier') {
            try {
              const text = hooks.exportProject(p);
              const c = state.sharedList.find((x) => x.proprio === p.cloudOwner && x.nom === p.cloudName);
              const sha = await gitSha(text);
              if (c?.sha !== sha) { const d = await (await call('PUT', '/projets/' + encodeURIComponent(p.cloudName) + q(p.cloudOwner), toBase64(text), true)).json(); if (c) c.sha = d.sha || sha; }
            } catch (e) {
              if (e.status !== 403 && e.status !== 404) throw e;
              p.cloudRight = 'voir'; hooks.store?.setCloudName?.(p.id, p.cloudName, { cloudOwner: p.cloudOwner, cloudRight: 'voir' });   // partage retiré
            }
          }
          if (gen.get(id) === g) pending.delete(id);
          continue;
        }
        const name = cloudNameFor(p);
        const old = p.cloudName;
        const text = hooks.exportProject(p);
        const sha = await gitSha(text);
        const known = state.cloudList || (state.cloudList = []);
        const same = known.find((c) => c.nom === name)?.sha === sha && old === name;
        if (!same) {
          const d = await (await call('PUT', '/projets/' + encodeURIComponent(name), toBase64(text), true)).json();
          const k = known.find((c) => c.nom === name);
          if (k) k.sha = d.sha || sha; else known.push({ nom: name, sha: d.sha || sha });
        }
        if (gen.get(id) === g) pending.delete(id);   // (s'il a encore changé pendant l'envoi, il repartira)
        if (old && old !== name) await deleteProject(old).catch(() => {});   // le projet a été renommé
        if (p.cloudName !== name) { p.cloudName = name; hooks.store?.setCloudName?.(p.id, name); }
        if (old && old !== name) state.cloudList = known.filter((c) => c.nom !== old);
      }
      setStatus('ok');
      if (pending.size) timer = setTimeout(flush, DELAY);
    } catch (e) {
      if (e.code === 'session') { setStatus('off', e.message); return; }
      setStatus('erreur', e.message);
      // on réessaie dans une minute (pas de connexion, cloud occupé…) : ce qui n'est pas parti reste dans la file
      timer = setTimeout(flush, 60000);
    }
  })();
  try { await busy; } finally { busy = null; }
}

/** À la connexion : envoie tous les projets du navigateur qui ne sont pas encore dans le cloud. */
export async function syncAll() {
  if (!connected() || mustChange() || !hooks.store) return;
  try { await listProjects(); } catch { return; }
  for (const it of hooks.store.list()) {
    if (isShared(it)) continue;   // les projets partagés ne repartent que quand on les modifie
    const p = hooks.store.load(it.id); if (!p) continue;
    const c = it.cloudName && state.cloudList.find((x) => x.nom === it.cloudName);
    if (c && c.sha === await gitSha(hooks.exportProject(p))) continue;   // déjà à jour dans le cloud
    pending.set(p.id, p);
  }
  if (pending.size) flush();
}

// quand on quitte la page ou qu'on change d'onglet, on envoie ce qui attend
document.addEventListener('visibilitychange', () => { if (document.hidden && pending.size) flush(); });
addEventListener('online', () => { if (pending.size) flush(); });

/** Petit texte d'état, pour la bulle du bouton cloud. */
export function statusText() {
  if (!available()) return 'Comptes Volum : bientôt';
  if (!connected()) return 'Se connecter pour garder tes projets dans le cloud';
  const t = state.last ? state.last.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) : '';
  return {
    ok: 'Enregistré dans le cloud' + (t ? ' à ' + t : ''),
    envoi: 'Envoi vers le cloud…',
    attente: 'Sera envoyé dans le cloud dans quelques secondes',
    erreur: 'Pas envoyé dans le cloud : ' + state.error + ' Nouvel essai dans une minute.',
    off: 'Connecté au cloud',
  }[state.status] || 'Connecté au cloud';
}
