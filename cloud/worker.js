// Volum Cloud — le « gardien » des comptes, des entreprises et des projets en ligne (Cloudflare Worker, gratuit).
//
// Il est le seul à connaître le jeton GitHub du dépôt privé de stockage (GH_REPO, par ex. 9rdpyn246y-collab/volum-projets).
// Le site et l'app Mac lui parlent ; lui range tout dans le dépôt :
//   entreprises/<entreprise>/entreprise.json   nom, adresse, SIREN          (v1.55)
//   entreprises/<entreprise>/logo.png          le logo (carré, 512 px)
//   comptes/<identifiant>.json                 la personne (nom, e-mail, rôle, entreprise, mot de passe haché)
//   emails/<e-mail>.json                       pour se connecter avec son e-mail
//   projets/<entreprise>/<identifiant>/<Nom>.volum       chaque projet, au format .volum
//   projets/<entreprise>/<identifiant>/<Nom>.fiche.json  sa fiche : chef de projet, partage, client, échéance, statut
//   partages/<identifiant>.json                les projets partagés avec cette personne
// Chaque enregistrement est un commit : l'historique de git garde toutes les anciennes versions.
//
// Rôles : admin (Marc : tout), gérant (son entreprise : ajoute des membres, modifie l'entreprise, voit et gère les projets
// de son équipe), membre. Plus d'inscription libre : un compte est créé par l'admin ou un gérant, avec un mot de passe
// provisoire inventé ici (valable 7 jours), à changer à la première connexion.
// Chef de projet : le créateur au départ ; le gérant peut en nommer un autre. Il gère la fiche, le partage, le nom.
//
// Variables (posées par .github/workflows/cloud.yml) : GH_TOKEN, GH_REPO, VOLUM_SECRET, GH_BRANCH (facultatif, main).
// Le plan gratuit de Cloudflare donne 10 ms de calcul et 50 appels sortants par demande : les projets arrivent déjà en
// base64 (le client les encode) et repartent tels quels ; les listes se lisent en un seul appel (arbre git, GraphQL).

const ID_RE = /^[a-z0-9][a-z0-9._-]{2,29}$/;
const ENT_RE = /^[a-z0-9][a-z0-9-]{1,39}$/;
const EMAIL_RE = /^[^\s@\/\\"]+@[^\s@\/\\"]+\.[^\s@\/\\"]+$/;
const MAX_B64 = 60 * 1024 * 1024;        // ~45 Mo de projet (photos comprises)
const MAX_LOGO = 1.5 * 1024 * 1024;
const SESSION_DAYS = 90;
const TEMP_DAYS = 7;
const PBKDF2_ITER = 10000;               // + « poivre » secret (VOLUM_SECRET) : le dépôt seul ne suffit pas à deviner un mot de passe
const DEFAULT_ENT = 'volum';
const STATUTS = ['esquisse', 'en-cours', 'en-attente', 'livre', 'archive'];

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type',
  'Access-Control-Expose-Headers': 'X-Volum-Droit',
  'Access-Control-Max-Age': '86400',
};
const json = (data, status = 200) => new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'application/json; charset=utf-8', ...CORS } });
const fail = (status, code, message) => json({ erreur: code, message }, status);
class Fail extends Error { constructor(status, code, message) { super(message); this.status = status; this.code = code; } }
const now = () => new Date().toISOString();

// ---------- petits outils ----------
const enc = new TextEncoder();
const b64url = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const fromB64url = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
const b64utf8 = (s) => { const b = enc.encode(s); let out = ''; for (let i = 0; i < b.length; i += 0x8000) out += String.fromCharCode(...b.subarray(i, i + 0x8000)); return btoa(out); };
const equal = (a, b) => { if (a.length !== b.length) return false; let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i); return d === 0; };
const normEmail = (s) => String(s || '').trim().toLowerCase();
const slug = (s, max = 30) => String(s || '').normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, max);

async function hmac(secret, text) {
  const key = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return b64url(await crypto.subtle.sign('HMAC', key, enc.encode(text)));
}
async function hashPassword(env, password, salt) {
  const peppered = await hmac(env.VOLUM_SECRET, password);
  const key = await crypto.subtle.importKey('raw', enc.encode(peppered), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt: fromB64url(salt), iterations: PBKDF2_ITER }, key, 256);
  return b64url(bits);
}
async function setPassword(env, acc, pw) {
  acc.sel = b64url(crypto.getRandomValues(new Uint8Array(16)));
  acc.hash = await hashPassword(env, pw, acc.sel);
}
/** Mot de passe provisoire facile à dicter : trois syllabes et deux chiffres (ex. « bamoti42 »). */
function tempPassword() {
  const C = 'bcdfgjklmnprstvz', V = 'aeiou';
  const r = crypto.getRandomValues(new Uint8Array(8));
  let s = '';
  for (let i = 0; i < 3; i++) s += C[r[i * 2] % C.length] + V[r[i * 2 + 1] % V.length];
  return s + String(10 + (r[6] * 256 + r[7]) % 90);
}
async function makeToken(env, id) {
  const body = b64url(enc.encode(JSON.stringify({ u: id, exp: Date.now() + SESSION_DAYS * 86400e3 })));
  return body + '.' + await hmac(env.VOLUM_SECRET, body);
}
async function readToken(env, req) {
  const m = /^Bearer\s+([\w-]+)\.([\w-]+)$/.exec(req.headers.get('Authorization') || '');
  if (!m) return null;
  if (!equal(await hmac(env.VOLUM_SECRET, m[1]), m[2])) return null;
  try {
    const t = JSON.parse(new TextDecoder().decode(fromB64url(m[1])));
    return t.exp > Date.now() && ID_RE.test(t.u) ? t.u : null;
  } catch { return null; }
}
/** SIREN : 9 chiffres et la clé de Luhn (La Poste, 356 000 000, fait exception). Même règle dans web/js/admin.js. */
function sirenOK(s) {
  const d = String(s || '').replace(/\s/g, '');
  if (!/^\d{9}$/.test(d)) return false;
  if (d === '356000000') return true;
  let sum = 0;
  for (let i = 0; i < 9; i++) { let n = +d[8 - i]; if (i % 2) { n *= 2; if (n > 9) n -= 9; } sum += n; }
  return sum % 10 === 0;
}

/** Nom de projet → nom de fichier sûr (pas de / ni de caractères cachés), sans l'extension. */
function cleanName(s) {
  const n = String(s || '').normalize('NFC').replace(/[\/\\:*?"<>|\u0000-\u001f\u007f]/g, '-').replace(/\s+/g, ' ').trim().replace(/^\.+/, '').slice(0, 80).trim();
  return n || 'Projet';
}

// ---------- GitHub (dépôt de stockage) ----------
function gh(env, path, init = {}) {
  const api = env.GH_API || 'https://api.github.com';
  return fetch(path.startsWith('/') ? api + path : `${api}/repos/${env.GH_REPO}/${path}`, {
    ...init,
    headers: {
      Authorization: `Bearer ${env.GH_TOKEN}`,
      'User-Agent': 'volum-cloud',
      'X-GitHub-Api-Version': '2022-11-28',
      Accept: 'application/vnd.github+json',
      ...(init.body ? { 'Content-Type': 'application/json' } : {}),
      ...(init.headers || {}),
    },
  });
}
const branch = (env) => env.GH_BRANCH || 'main';
const cp = (path) => 'contents/' + path.split('/').map(encodeURIComponent).join('/');
async function check(r, what = 'Le stockage') {
  if (!r.ok) throw new Fail(502, 'github', `${what} ne répond pas (${r.status}).`);
  return r;
}

/** Tout l'arbre du dépôt en un appel : chemins, empreintes, tailles (gardé pour la demande en cours). */
async function tree(env, ctx, fresh = false) {
  if (ctx.tree && !fresh) return ctx.tree;
  const r = await gh(env, `git/trees/${branch(env)}?recursive=1`);
  if (r.status === 404 || r.status === 409) return (ctx.tree = []);
  await check(r);
  return (ctx.tree = ((await r.json()).tree || []).filter((x) => x.type === 'blob'));
}
const entry = (t, path) => t.find((x) => x.path === path);

/** Lit plusieurs petits fichiers texte en un seul appel (GraphQL). */
async function texts(env, paths) {
  const out = {};
  if (!paths.length) return out;
  const [owner, name] = env.GH_REPO.split('/');
  for (let i = 0; i < paths.length; i += 80) {
    const part = paths.slice(i, i + 80);
    const q = `query{repository(owner:${JSON.stringify(owner)},name:${JSON.stringify(name)}){${part.map((p, k) => `f${k}:object(expression:${JSON.stringify(branch(env) + ':' + p)}){...on Blob{text}}`).join(' ')}}}`;
    const r = await check(await gh(env, '/graphql', { method: 'POST', body: JSON.stringify({ query: q }) }));
    const d = (await r.json()).data?.repository || {};
    part.forEach((p, k) => { out[p] = d['f' + k]?.text ?? null; });
  }
  return out;
}
async function readJSON(env, path) {
  const r = await gh(env, cp(path), { headers: { Accept: 'application/vnd.github.raw+json' } });
  if (r.status === 404) return null;
  await check(r);
  return r.json();
}
async function shaOf(env, path) {
  const dir = path.split('/').slice(0, -1).join('/'), file = path.split('/').pop();
  const r = await gh(env, cp(dir));
  if (r.status === 404) return null;
  await check(r);
  const list = await r.json();
  return Array.isArray(list) ? list.find((x) => x.name === file)?.sha || null : null;
}
/** Écrit un fichier (contenu déjà en base64). Relit l'empreinte et réessaie si un autre appareil a écrit entre-temps. */
async function putB64(env, path, b64, message, sha) {
  let r;
  for (let attempt = 0; attempt < 2; attempt++) {
    if (sha === undefined || attempt) sha = await shaOf(env, path);
    const body = '{"message":' + JSON.stringify(message) + (sha ? ',"sha":' + JSON.stringify(sha) : '') + ',"content":"' + b64 + '"}';
    r = await gh(env, cp(path), { method: 'PUT', body });
    if (r.status !== 409 && r.status !== 422) break;
  }
  await check(r, 'Le stockage (enregistrement)');
  return (await r.json()).content?.sha || null;
}
const putJSON = (env, path, data, message, sha) => putB64(env, path, b64utf8(JSON.stringify(data, null, 2) + '\n'), message, sha);
async function del(env, path, message, sha) {
  sha = sha || await shaOf(env, path);
  if (!sha) return;
  await check(await gh(env, cp(path), { method: 'DELETE', body: JSON.stringify({ message, sha }) }), 'Le stockage (suppression)');
}
/** Déplace un fichier (projet renommé, personne changée d'entreprise) : l'historique garde l'ancien chemin. */
async function move(env, from, to, sha, message) {
  const r = await check(await gh(env, `git/blobs/${sha}`));
  const b64 = String((await r.json()).content || '').replace(/\s/g, '');
  await putB64(env, to, b64, message);
  await del(env, from, message, sha);
}

// ---------- comptes ----------
function normAccount(a) {
  if (!a) return null;
  a.role = a.role || (a.admin ? 'admin' : 'membre');
  a.entreprise = a.entreprise || DEFAULT_ENT;
  return a;
}
const getAccount = async (env, id) => (ID_RE.test(id || '') ? normAccount(await readJSON(env, `comptes/${id}.json`)) : null);
const saveAccount = (env, acc, message) => { delete acc.admin; return putJSON(env, `comptes/${acc.identifiant}.json`, acc, message); };
const publicAccount = (a) => ({
  identifiant: a.identifiant, nom: a.nom, email: a.email || '', statut: a.statut, role: a.role, admin: a.role === 'admin',
  entreprise: a.entreprise, cree: a.cree, valide: a.valide || null, doitChanger: !!a.doitChanger,
  provisoireExpire: a.doitChanger ? a.provisoireExpire || null : null, creePar: a.creePar || null,
});
async function allAccounts(env, ctx) {
  if (ctx.accounts) return ctx.accounts;
  const t = await tree(env, ctx);
  const paths = t.filter((x) => /^comptes\/[^/]+\.json$/.test(x.path)).map((x) => x.path);
  const txt = await texts(env, paths);
  return (ctx.accounts = paths.map((p) => { try { return normAccount(JSON.parse(txt[p])); } catch { return null; } }).filter(Boolean));
}
const teamOf = async (env, ctx, ent) => (await allAccounts(env, ctx)).filter((a) => a.entreprise === ent && a.statut === 'valide')
  .map((a) => ({ identifiant: a.identifiant, nom: a.nom, role: a.role }));

async function findByLogin(env, login) {
  const l = String(login || '').trim().toLowerCase();
  if (l.includes('@')) {
    const ptr = await readJSON(env, `emails/${normEmail(l)}.json`);
    if (ptr) return getAccount(env, ptr.identifiant);
    // comptes d'avant la v1.55 : l'e-mail est dans le compte mais pas encore dans emails/
    const old = (await allAccounts(env, {})).find((a) => normEmail(a.email) === normEmail(l));
    if (old) await putJSON(env, `emails/${normEmail(l)}.json`, { identifiant: old.identifiant }, `Volum : e-mail de ${old.identifiant}`).catch(() => {});
    return old || null;
  }
  return getAccount(env, l);
}
async function setEmail(env, acc, email, by) {
  const e = normEmail(email);
  if (!EMAIL_RE.test(e)) throw new Fail(400, 'email', 'Cette adresse e-mail n\'a pas l\'air valide.');
  if (e === normEmail(acc.email)) return;
  const ptr = await readJSON(env, `emails/${e}.json`);
  if (ptr && ptr.identifiant !== acc.identifiant) throw new Fail(409, 'email', 'Cette adresse e-mail a déjà un compte Volum.');
  await putJSON(env, `emails/${e}.json`, { identifiant: acc.identifiant }, `Volum : e-mail de ${acc.identifiant} (${by})`);
  if (acc.email && normEmail(acc.email) !== e) await del(env, `emails/${normEmail(acc.email)}.json`, `Volum : ancien e-mail de ${acc.identifiant}`).catch(() => {});
  acc.email = e;
}
async function freeIdentifiant(env, ctx, email, nom) {
  let base = slug(String(email).split('@')[0], 24).replace(/-/g, '.') || slug(nom, 24);
  if (base.length < 3) base = (base + 'vol').slice(0, 3);
  const t = await tree(env, ctx);
  const taken = new Set(t.filter((x) => x.path.startsWith('comptes/')).map((x) => x.path.slice(8, -5)));
  let id = base, k = 2;
  while (taken.has(id) || !ID_RE.test(id)) id = `${base}${k++}`;
  return id;
}

/** Le compte de la personne connectée (relu à chaque fois : un compte refusé est coupé tout de suite). */
async function who(env, req) {
  const id = await readToken(env, req);
  if (!id) return null;
  const acc = await getAccount(env, id);
  return acc && acc.statut === 'valide' ? acc : null;
}
const isAdmin = (a) => a.role === 'admin';
const isManagerOf = (a, ent) => isAdmin(a) || (a.role === 'gerant' && a.entreprise === ent);

// ---------- entreprises ----------
async function getEnt(env, id) { return ENT_RE.test(id || '') ? readJSON(env, `entreprises/${id}/entreprise.json`) : null; }
async function ensureDefaultEnt(env, ctx) {
  const t = await tree(env, ctx);
  if (entry(t, `entreprises/${DEFAULT_ENT}/entreprise.json`)) return;
  await putJSON(env, `entreprises/${DEFAULT_ENT}/entreprise.json`, { id: DEFAULT_ENT, nom: 'Volum', adresse: '', siren: '', logo: null, cree: now() }, 'Volum : entreprise Volum (par défaut)', null);
  ctx.tree = null;
}
async function allEnts(env, ctx) {
  await ensureDefaultEnt(env, ctx);
  const t = await tree(env, ctx);
  const paths = t.filter((x) => /^entreprises\/[^/]+\/entreprise\.json$/.test(x.path)).map((x) => x.path);
  const txt = await texts(env, paths);
  return paths.map((p) => { try { return JSON.parse(txt[p]); } catch { return null; } }).filter(Boolean);
}
const publicEnt = (e) => e && ({ id: e.id, nom: e.nom, adresse: e.adresse || '', siren: e.siren || '', logo: e.logo || null, cree: e.cree, modifie: e.modifie || null });
function entFields(e, b) {
  if (b.nom !== undefined) { const n = String(b.nom).trim().slice(0, 80); if (!n) throw new Fail(400, 'nom', 'Écris le nom de l\'entreprise.'); e.nom = n; }
  if (b.adresse !== undefined) e.adresse = String(b.adresse).trim().slice(0, 200);
  if (b.siren !== undefined) {
    const s = String(b.siren).replace(/\s/g, '');
    if (s && !sirenOK(s)) throw new Fail(400, 'siren', 'Ce SIREN n\'est pas valide (9 chiffres : vérifie-le sur ton Kbis).');
    e.siren = s;
  }
}

// ---------- projets et fiches ----------
const projDir = (acc) => `projets/${acc.entreprise}/${acc.identifiant}`;
const ficheDefaults = (owner) => ({ chef: owner, partage: [], client: '', adresse: '', echeance: '', statut: 'en-cours' });
function parseFiche(txt, owner) { try { return { ...ficheDefaults(owner), ...(JSON.parse(txt) || {}) }; } catch { return ficheDefaults(owner); } }

/** Les anciens projets (projets/<identifiant>/…, avant la v1.55) passent dans le dossier de l'entreprise. */
async function migrateLegacy(env, ctx, acc) {
  const t = await tree(env, ctx);
  const old = t.filter((x) => x.path.startsWith(`projets/${acc.identifiant}/`) && x.path.split('/').length === 3);
  for (const f of old) await move(env, f.path, `${projDir(acc)}/${f.path.split('/')[2]}`, f.sha, `Volum : projets de ${acc.identifiant} rangés dans ${acc.entreprise}`);
  if (old.length) ctx.tree = null;
}

/** Ce que `me` peut faire sur le projet `nom` de `owner` : lire, écrire, gérer (fiche, partage, nom, suppression). */
async function rights(env, me, owner, nom) {
  const raw = await readJSON(env, `${projDir(owner)}/${nom}.fiche.json`);
  const fiche = parseFiche(JSON.stringify(raw || {}), owner.identifiant);
  const mine = me.identifiant === owner.identifiant;
  const boss = isManagerOf(me, owner.entreprise);
  const chef = fiche.chef === me.identifiant;
  const share = fiche.partage.find((p) => p.identifiant === me.identifiant);
  return { fiche, lire: mine || boss || chef || !!share, ecrire: mine || boss || chef || share?.droit === 'modifier', gerer: boss || chef };
}
async function ownerOf(env, me, url) {
  const p = url.searchParams.get('proprio');
  if (!p || p === me.identifiant) return me;
  const o = await getAccount(env, p);
  if (!o) throw new Fail(404, 'absent', 'Ce projet n\'est pas dans le cloud.');
  return o;
}

async function setShareIndex(env, id, proprio, nom, droit, newNom) {
  const path = `partages/${id}.json`;
  const cur = (await readJSON(env, path)) || { recus: [] };
  const recus = cur.recus.filter((r) => !(r.proprio === proprio && r.nom === nom));
  if (droit) recus.push({ proprio, nom: newNom || nom, droit });
  await putJSON(env, path, { recus }, `Volum : partages de ${id}`);
}

async function listProjects(env, ctx, me) {
  await migrateLegacy(env, ctx, me);
  const t = await tree(env, ctx);
  const dir = projDir(me) + '/';
  const mine = t.filter((x) => x.path.startsWith(dir) && x.path.endsWith('.volum') && !x.path.slice(dir.length).includes('/'));
  const fichePath = (x) => x.path.replace(/\.volum$/, '.fiche.json');
  const shares = (await readJSON(env, `partages/${me.identifiant}.json`)) || { recus: [] };
  const people = shares.recus.length ? Object.fromEntries((await allAccounts(env, ctx)).map((a) => [a.identifiant, a])) : {};
  const shared = shares.recus.map((r) => {
    const o = people[r.proprio];
    const p = o && entry(t, `${projDir(o)}/${r.nom}.volum`);
    return p ? { proprio: r.proprio, nomProprio: o.nom, nom: r.nom, droit: r.droit, taille: p.size, sha: p.sha, path: p.path } : null;
  }).filter(Boolean);
  const txt = await texts(env, [...mine, ...shared].map(fichePath).filter((p) => entry(t, p)));
  return json({
    projets: mine.map((x) => ({ nom: x.path.slice(dir.length, -6), taille: x.size, sha: x.sha, fiche: parseFiche(txt[fichePath(x)], me.identifiant) })),
    partages: shared.map(({ path, ...s }) => ({ ...s, fiche: parseFiche(txt[path.replace(/\.volum$/, '.fiche.json')], s.proprio) })),
  });
}

async function getProject(env, me, url, nom) {
  const owner = await ownerOf(env, me, url);
  const r0 = await rights(env, me, owner, nom);
  if (!r0.lire) throw new Fail(404, 'absent', 'Ce projet n\'est pas dans le cloud.');
  const r = await gh(env, cp(`${projDir(owner)}/${nom}.volum`), { headers: { Accept: 'application/vnd.github.raw+json' } });
  if (r.status === 404) throw new Fail(404, 'absent', 'Ce projet n\'est pas dans le cloud.');
  await check(r);
  return new Response(r.body, { headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', 'X-Volum-Droit': r0.ecrire ? 'modifier' : 'voir', ...CORS } });
}

async function putProject(env, me, url, nom, req) {
  const owner = await ownerOf(env, me, url);
  const b64 = (await req.text()).trim();
  if (!b64) throw new Fail(400, 'vide', 'Projet vide.');
  if (b64.length > MAX_B64) throw new Fail(413, 'trop-gros', 'Projet trop gros pour le cloud (plus de 45 Mo).');
  if (b64.includes('"') || b64.includes('\\')) throw new Fail(400, 'format', 'Le projet doit être envoyé en base64.');
  if (owner !== me) {
    const r = await rights(env, me, owner, nom);
    if (!r.ecrire) throw new Fail(403, 'voir', 'Tu peux voir ce projet, mais pas le modifier.');
  }
  const sha = await putB64(env, `${projDir(owner)}/${nom}.volum`, b64, `Volum : ${me.identifiant} enregistre « ${nom} »${owner !== me ? ` (de ${owner.identifiant})` : ''}`);
  return json({ ok: true, nom, sha });
}

async function deleteProject(env, me, url, nom) {
  const owner = await ownerOf(env, me, url);
  const r = await rights(env, me, owner, nom);
  if (!r.gerer) throw new Fail(403, 'chef', 'Seul le chef de projet ou le gérant peut supprimer ce projet.');
  const base = `${projDir(owner)}/${nom}`;
  for (const p of r.fiche.partage) await setShareIndex(env, p.identifiant, owner.identifiant, nom, null).catch(() => {});
  await del(env, base + '.fiche.json', `Volum : fiche de « ${nom} » supprimée`).catch(() => {});
  await del(env, base + '.volum', `Volum : ${me.identifiant} supprime « ${nom} »`);
  return json({ ok: true });
}

async function getFiche(env, ctx, me, url, nom) {
  const owner = await ownerOf(env, me, url);
  const r = await rights(env, me, owner, nom);
  if (!r.lire) throw new Fail(404, 'absent', 'Ce projet n\'est pas dans le cloud.');
  return json({ fiche: r.fiche, proprio: owner.identifiant, peutGerer: r.gerer, peutModifier: r.ecrire, peutNommerChef: isManagerOf(me, owner.entreprise), equipe: await teamOf(env, ctx, owner.entreprise) });
}

/** Fiche du projet : chef, partage, client, adresse, échéance, statut ; « nom » renomme le projet. */
async function setFiche(env, ctx, me, url, nom, req) {
  const owner = await ownerOf(env, me, url);
  const r = await rights(env, me, owner, nom);
  if (!r.gerer) throw new Fail(403, 'chef', 'Seul le chef de projet ou le gérant peut changer la fiche du projet.');
  const b = await req.json().catch(() => ({}));
  const f = r.fiche;
  const before = f.partage.map((p) => ({ ...p }));
  const team = new Map((await teamOf(env, ctx, owner.entreprise)).map((a) => [a.identifiant, a]));
  if (b.chef !== undefined && b.chef !== f.chef) {
    if (!isManagerOf(me, owner.entreprise)) throw new Fail(403, 'gerant', 'Seul le gérant peut nommer un autre chef de projet.');
    if (!team.has(b.chef)) throw new Fail(400, 'chef', 'Le chef de projet doit faire partie de l\'entreprise.');
    f.chef = b.chef;
  }
  for (const k of ['client', 'adresse']) if (b[k] !== undefined) f[k] = String(b[k]).trim().slice(0, 200);
  if (b.echeance !== undefined) f.echeance = /^\d{4}-\d{2}-\d{2}$/.test(b.echeance) ? b.echeance : '';
  if (b.statut !== undefined && STATUTS.includes(b.statut)) f.statut = b.statut;
  if (Array.isArray(b.partage)) {
    f.partage = b.partage.filter((p) => p && team.has(p.identifiant) && p.identifiant !== owner.identifiant)
      .map((p) => ({ identifiant: p.identifiant, droit: p.droit === 'modifier' ? 'modifier' : 'voir' }))
      .filter((p, i, a) => a.findIndex((q) => q.identifiant === p.identifiant) === i);
  }
  let newNom = nom;
  const base = projDir(owner);
  if (b.nom !== undefined && cleanName(b.nom) !== nom) {
    newNom = cleanName(b.nom);
    const t = await tree(env, ctx, true);
    if (entry(t, `${base}/${newNom}.volum`)) throw new Fail(409, 'nom', 'Un projet porte déjà ce nom.');
    const cur = entry(t, `${base}/${nom}.volum`);
    if (cur) await move(env, cur.path, `${base}/${newNom}.volum`, cur.sha, `Volum : « ${nom} » renommé en « ${newNom} » par ${me.identifiant}`);
    const fc = entry(t, `${base}/${nom}.fiche.json`);
    if (fc) await del(env, fc.path, 'Volum : ancienne fiche', fc.sha);
  }
  f.modifie = now();
  await putJSON(env, `${base}/${newNom}.fiche.json`, f, `Volum : fiche de « ${newNom} » (${me.identifiant})`);
  // index « partagés avec moi » des personnes concernées
  const ids = new Set([...before.map((p) => p.identifiant), ...f.partage.map((p) => p.identifiant)]);
  for (const id of ids) {
    const after = f.partage.find((p) => p.identifiant === id);
    const was = before.find((p) => p.identifiant === id);
    if (newNom !== nom || after?.droit !== was?.droit) await setShareIndex(env, id, owner.identifiant, nom, after?.droit || null, newNom);
  }
  return json({ ok: true, nom: newNom, fiche: f });
}

// ---------- entreprise, équipe ----------
async function teamView(env, ctx, me, entId) {
  if (!isManagerOf(me, entId)) throw new Fail(403, 'gerant', 'Réservé au gérant de l\'entreprise.');
  if (entId === DEFAULT_ENT) await ensureDefaultEnt(env, ctx);
  const ent = await getEnt(env, entId);
  if (!ent) throw new Fail(404, 'absent', 'Entreprise introuvable.');
  const people = (await allAccounts(env, ctx)).filter((a) => a.entreprise === entId);
  const t = await tree(env, ctx);
  const pre = `projets/${entId}/`;
  const vol = t.filter((x) => x.path.startsWith(pre) && x.path.endsWith('.volum') && x.path.split('/').length === 4);
  const fp = (x) => x.path.replace(/\.volum$/, '.fiche.json');
  const fiches = await texts(env, vol.map(fp).filter((p) => entry(t, p)));
  const names = Object.fromEntries(people.map((a) => [a.identifiant, a.nom]));
  return json({
    entreprise: publicEnt(ent),
    personnes: people.map(publicAccount).sort((a, b) => (a.role === 'gerant' ? 0 : 1) - (b.role === 'gerant' ? 0 : 1) || a.nom.localeCompare(b.nom)),
    projets: vol.map((x) => {
      const owner = x.path.split('/')[2];
      return { proprio: owner, nomProprio: names[owner] || owner, nom: x.path.split('/')[3].slice(0, -6), taille: x.size, sha: x.sha, fiche: parseFiche(fiches[fp(x)], owner) };
    }),
  });
}

async function addPerson(env, ctx, me, b) {
  const entId = isAdmin(me) && b.entreprise ? b.entreprise : me.entreprise;
  if (!isManagerOf(me, entId)) throw new Fail(403, 'gerant', 'Seuls l\'administrateur et les gérants ajoutent des personnes.');
  if (entId === DEFAULT_ENT) await ensureDefaultEnt(env, ctx);
  if (!(await getEnt(env, entId))) throw new Fail(404, 'absent', 'Entreprise introuvable.');
  const role = isAdmin(me) && ['gerant', 'membre', 'admin'].includes(b.role) ? b.role : 'membre';
  const nom = String(b.nom || '').trim().slice(0, 80);
  const email = normEmail(b.email);
  if (!nom) throw new Fail(400, 'nom', 'Écris le nom de la personne.');
  if (!EMAIL_RE.test(email)) throw new Fail(400, 'email', 'L\'e-mail est obligatoire : il sert à se connecter.');
  if (await readJSON(env, `emails/${email}.json`)) throw new Fail(409, 'email', 'Cette adresse e-mail a déjà un compte Volum.');
  const id = await freeIdentifiant(env, ctx, email, nom);
  const pw = tempPassword();
  const acc = { identifiant: id, nom, email: '', statut: 'valide', role, entreprise: entId, cree: now(), valide: now(), creePar: me.identifiant, doitChanger: true, provisoireExpire: new Date(Date.now() + TEMP_DAYS * 86400e3).toISOString() };
  await setPassword(env, acc, pw);
  await setEmail(env, acc, email, me.identifiant);
  await saveAccount(env, acc, `Volum : ${me.identifiant} ajoute ${nom} (${id}, ${role}) dans ${entId}`);
  return json({ compte: publicAccount(acc), motDePasse: pw });
}

async function editPerson(env, ctx, me, id, b) {
  const acc = await getAccount(env, id);
  if (!acc) throw new Fail(404, 'absent', 'Compte introuvable.');
  if (!isManagerOf(me, acc.entreprise)) throw new Fail(403, 'gerant', 'Réservé au gérant de cette entreprise.');
  if (acc.identifiant === me.identifiant && (b.statut || b.role || b.entreprise)) throw new Fail(400, 'soi', 'Tu ne peux pas changer ton propre rôle ou ton accès.');
  if (!isAdmin(me) && (acc.role !== 'membre' || b.role || b.entreprise)) throw new Fail(403, 'admin', 'Seul l\'administrateur peut changer un gérant, un rôle ou une entreprise.');
  const what = [];
  if (b.nom !== undefined) { const n = String(b.nom).trim().slice(0, 80); if (n) { acc.nom = n; what.push('nom'); } }
  if (b.email !== undefined && normEmail(b.email) !== normEmail(acc.email)) { await setEmail(env, acc, b.email, me.identifiant); what.push('e-mail'); }
  if (b.statut && ['valide', 'refuse'].includes(b.statut)) { acc.statut = b.statut; if (b.statut === 'valide') acc.valide = now(); what.push(b.statut === 'valide' ? 'accès rendu' : 'accès retiré'); }
  if (b.role && ['gerant', 'membre', 'admin'].includes(b.role) && b.role !== acc.role) {
    if (b.role !== 'membre' && !acc.email) throw new Fail(400, 'email', 'Un gérant doit avoir une adresse e-mail.');
    acc.role = b.role; what.push('rôle ' + b.role);
  }
  if (b.entreprise && b.entreprise !== acc.entreprise) {
    if (!(await getEnt(env, b.entreprise))) throw new Fail(404, 'absent', 'Entreprise introuvable.');
    const t = await tree(env, ctx);
    const from = projDir(acc) + '/';
    acc.entreprise = b.entreprise;
    for (const f of t.filter((x) => x.path.startsWith(from))) await move(env, f.path, projDir(acc) + '/' + f.path.slice(from.length), f.sha, `Volum : projets de ${acc.identifiant} déplacés dans ${acc.entreprise}`);
    what.push('entreprise ' + b.entreprise);
  }
  await saveAccount(env, acc, `Volum : ${me.identifiant} change ${acc.identifiant} (${what.join(', ') || 'rien'})`);
  return json({ ok: true, compte: publicAccount(acc) });
}

async function resetTemp(env, me, id) {
  const acc = await getAccount(env, id);
  if (!acc) throw new Fail(404, 'absent', 'Compte introuvable.');
  if (!isManagerOf(me, acc.entreprise) || (!isAdmin(me) && acc.role !== 'membre')) throw new Fail(403, 'gerant', 'Réservé au gérant de cette entreprise.');
  if (acc.identifiant === me.identifiant) throw new Fail(400, 'soi', 'Change ton propre mot de passe depuis ton profil.');
  const pw = tempPassword();
  await setPassword(env, acc, pw);
  acc.doitChanger = true;
  acc.provisoireExpire = new Date(Date.now() + TEMP_DAYS * 86400e3).toISOString();
  await saveAccount(env, acc, `Volum : nouveau mot de passe provisoire pour ${acc.identifiant} (${me.identifiant})`);
  return json({ ok: true, motDePasse: pw, compte: publicAccount(acc) });
}

async function editEnt(env, me, id, b) {
  if (!isManagerOf(me, id)) throw new Fail(403, 'gerant', 'Réservé au gérant de l\'entreprise.');
  const e = await getEnt(env, id);
  if (!e) throw new Fail(404, 'absent', 'Entreprise introuvable.');
  entFields(e, b);
  e.modifie = now();
  await putJSON(env, `entreprises/${id}/entreprise.json`, e, `Volum : ${me.identifiant} modifie l'entreprise ${id}`);
  return json({ ok: true, entreprise: publicEnt(e) });
}

async function putLogo(env, me, id, req) {
  if (!isManagerOf(me, id)) throw new Fail(403, 'gerant', 'Réservé au gérant de l\'entreprise.');
  const e = await getEnt(env, id);
  if (!e) throw new Fail(404, 'absent', 'Entreprise introuvable.');
  const b64 = (await req.text()).trim().replace(/^data:image\/png;base64,/, '');
  if (!b64) {   // logo vide = retirer le logo
    await del(env, `entreprises/${id}/logo.png`, `Volum : logo de ${id} retiré (${me.identifiant})`).catch(() => {});
    e.logo = null;
  } else {
    if (b64.length > MAX_LOGO * 4 / 3) throw new Fail(413, 'logo', 'Logo trop gros (1,5 Mo au plus).');
    if (!b64.startsWith('iVBOR') || b64.includes('"') || b64.includes('\\')) throw new Fail(400, 'logo', 'Le logo doit être une image PNG.');
    const sha = await putB64(env, `entreprises/${id}/logo.png`, b64, `Volum : logo de ${id} (${me.identifiant})`);
    e.logo = sha ? sha.slice(0, 10) : String(Date.now());
  }
  e.modifie = now();
  await putJSON(env, `entreprises/${id}/entreprise.json`, e, `Volum : logo de ${id}`);
  return json({ ok: true, entreprise: publicEnt(e) });
}

async function getLogo(env, id) {
  if (!ENT_RE.test(id || '')) return fail(404, 'absent', 'Pas de logo.');
  const r = await gh(env, cp(`entreprises/${id}/logo.png`), { headers: { Accept: 'application/vnd.github.raw+json' } });
  if (!r.ok) return fail(404, 'absent', 'Pas de logo.');
  return new Response(r.body, { headers: { 'Content-Type': 'image/png', 'Cache-Control': 'public, max-age=86400', ...CORS } });
}

// ---------- administration (Marc) ----------
async function adminEnts(env, ctx) {
  const ents = await allEnts(env, ctx);
  const people = await allAccounts(env, ctx);
  const t = await tree(env, ctx);
  return json({
    entreprises: ents.map((e) => ({
      ...publicEnt(e),
      personnes: people.filter((a) => a.entreprise === e.id).length,
      gerants: people.filter((a) => a.entreprise === e.id && a.role === 'gerant').map((a) => a.nom),
      projets: t.filter((x) => x.path.startsWith(`projets/${e.id}/`) && x.path.endsWith('.volum')).length,
    })).sort((a, b) => (a.id === DEFAULT_ENT ? -1 : b.id === DEFAULT_ENT ? 1 : a.nom.localeCompare(b.nom))),
  });
}
async function adminNewEnt(env, ctx, me, b) {
  const e = { id: '', nom: '', adresse: '', siren: '', logo: null, cree: now() };
  entFields(e, { nom: b.nom ?? '', adresse: b.adresse ?? '', siren: b.siren ?? '' });
  await ensureDefaultEnt(env, ctx);
  const t = await tree(env, ctx);
  let base = slug(e.nom, 36) || 'entreprise';
  if (base.length < 2) base += '-e';
  let id = base, k = 2;
  while (entry(t, `entreprises/${id}/entreprise.json`)) id = `${base}-${k++}`;
  e.id = id;
  await putJSON(env, `entreprises/${id}/entreprise.json`, e, `Volum : nouvelle entreprise ${e.nom} (${me.identifiant})`, null);
  return json({ ok: true, entreprise: publicEnt(e) });
}
async function adminDelEnt(env, ctx, me, id) {
  if (id === DEFAULT_ENT) throw new Fail(400, 'volum', 'L\'entreprise Volum ne peut pas être supprimée.');
  if ((await allAccounts(env, ctx)).some((a) => a.entreprise === id)) throw new Fail(400, 'occupee', 'Déplace ou retire d\'abord les personnes de cette entreprise.');
  const t = await tree(env, ctx);
  for (const f of t.filter((x) => x.path.startsWith(`entreprises/${id}/`))) await del(env, f.path, `Volum : entreprise ${id} supprimée (${me.identifiant})`, f.sha);
  return json({ ok: true });
}
async function adminActivity(env) {
  const r = await check(await gh(env, 'commits?per_page=60'));
  return json({ activite: (await r.json()).map((c) => ({ date: c.commit?.author?.date || c.commit?.committer?.date, message: String(c.commit?.message || '').split('\n')[0].replace(/^Volum : /, '') })) });
}

// ---------- connexion ----------
async function inscription(env, ctx, req) {
  // Plus d'inscription libre (v1.55) : seulement le tout premier compte, qui devient l'admin.
  const t = await tree(env, ctx);
  if (t.some((x) => x.path.startsWith('comptes/'))) throw new Fail(403, 'ferme', 'Les comptes Volum sont créés par ton gérant. Demande-lui de t\'ajouter.');
  const b = await req.json().catch(() => ({}));
  const email = normEmail(b.email);
  const nom = String(b.nom || '').trim().slice(0, 80);
  if (!nom || !EMAIL_RE.test(email) || String(b.motDePasse || '').length < 8) throw new Fail(400, 'champs', 'Nom, e-mail et mot de passe (8 caractères) obligatoires.');
  await ensureDefaultEnt(env, ctx);
  const id = await freeIdentifiant(env, ctx, email, nom);
  const acc = { identifiant: id, nom, email: '', statut: 'valide', role: 'admin', entreprise: DEFAULT_ENT, cree: now(), valide: now() };
  await setPassword(env, acc, String(b.motDePasse));
  await setEmail(env, acc, email, id);
  await saveAccount(env, acc, `Volum : premier compte ${id} (admin)`);
  return json({ statut: 'valide', admin: true, jeton: await makeToken(env, id), compte: publicAccount(acc) });
}

async function connexion(env, req) {
  const b = await req.json().catch(() => ({}));
  const acc = await findByLogin(env, b.identifiant || b.email);
  if (!acc || !equal(await hashPassword(env, String(b.motDePasse || ''), acc.sel), acc.hash)) throw new Fail(401, 'motDePasse', 'E-mail ou mot de passe incorrect.');
  if (acc.statut === 'attente') throw new Fail(403, 'attente', 'Ton compte attend encore la validation de l\'administrateur.');
  if (acc.statut !== 'valide') throw new Fail(403, 'refuse', 'Ce compte n\'a plus accès à Volum. Parle-en à ton gérant.');
  if (acc.doitChanger && acc.provisoireExpire && Date.parse(acc.provisoireExpire) < Date.now()) throw new Fail(401, 'expire', 'Ce mot de passe provisoire a expiré. Demande-en un nouveau à ton gérant.');
  if (acc.entreprise === DEFAULT_ENT) await ensureDefaultEnt(env, {});   // comptes d'avant la v1.55 : l'entreprise Volum existe toujours
  return json({ jeton: await makeToken(env, acc.identifiant), compte: publicAccount(acc), entreprise: publicEnt(await getEnt(env, acc.entreprise)) });
}

async function changePassword(env, acc, req) {
  const b = await req.json().catch(() => ({}));
  if (!equal(await hashPassword(env, String(b.ancien || ''), acc.sel), acc.hash)) throw new Fail(401, 'motDePasse', 'L\'ancien mot de passe ne va pas.');
  const n = String(b.nouveau || '');
  if (n.length < 8) throw new Fail(400, 'motDePasse', 'Le mot de passe doit faire au moins 8 caractères.');
  if (n === String(b.ancien)) throw new Fail(400, 'motDePasse', 'Choisis un mot de passe différent de l\'ancien.');
  await setPassword(env, acc, n);
  delete acc.doitChanger; delete acc.provisoireExpire;
  await saveAccount(env, acc, `Volum : ${acc.identifiant} change son mot de passe`);
  return json({ ok: true, compte: publicAccount(acc) });
}

async function editSelf(env, me, b) {
  if (b.nom !== undefined) { const n = String(b.nom).trim().slice(0, 80); if (n) me.nom = n; }
  if (b.email !== undefined && normEmail(b.email) !== normEmail(me.email)) await setEmail(env, me, b.email, me.identifiant);
  await saveAccount(env, me, `Volum : ${me.identifiant} modifie son profil`);
  return json({ ok: true, compte: publicAccount(me) });
}

// ---------- les routes ----------
async function route(req, env) {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
  if (!env.GH_TOKEN || !env.GH_REPO || !env.VOLUM_SECRET) return fail(503, 'config', 'Le cloud de Volum n\'est pas encore configuré.');
  const url = new URL(req.url);
  const parts = url.pathname.split('/').filter(Boolean).map(decodeURIComponent);
  const [a, b, c, d] = parts;
  const M = req.method;
  const ctx = {};
  const body = async () => req.json().catch(() => ({}));

  if (!a) return json({ volum: 'cloud', ok: true, version: 2 });
  if (a === 'inscription' && M === 'POST') return inscription(env, ctx, req);
  if (a === 'connexion' && M === 'POST') return connexion(env, req);
  if (a === 'entreprises' && c === 'logo' && M === 'GET') return getLogo(env, b);

  const me = await who(env, req);
  if (!me) return fail(401, 'session', 'Reconnecte-toi à ton compte Volum.');
  if (a === 'compte' && M === 'GET') { if (me.entreprise === DEFAULT_ENT) await ensureDefaultEnt(env, ctx); return json({ compte: publicAccount(me), entreprise: publicEnt(await getEnt(env, me.entreprise)) }); }
  if (a === 'motdepasse' && M === 'POST') return changePassword(env, me, req);
  if (me.doitChanger) return fail(403, 'changer', 'Choisis d\'abord ton mot de passe.');
  if (a === 'compte' && M === 'PATCH') return editSelf(env, me, await body());
  if (a === 'collegues' && M === 'GET') return json({ collegues: (await teamOf(env, ctx, me.entreprise)).filter((x) => x.identifiant !== me.identifiant) });

  if (a === 'projets' && !b && M === 'GET') return listProjects(env, ctx, me);
  if (a === 'projets' && b) {
    const nom = cleanName(b);
    if (parts.length === 2) {
      if (M === 'GET') return getProject(env, me, url, nom);
      if (M === 'PUT') return putProject(env, me, url, nom, req);
      if (M === 'DELETE') return deleteProject(env, me, url, nom);
    }
    if (c === 'fiche' && M === 'GET') return getFiche(env, ctx, me, url, nom);
    if (c === 'fiche' && M === 'PATCH') return setFiche(env, ctx, me, url, nom, req);
  }

  if (a === 'equipe') {
    const ent = url.searchParams.get('entreprise') || me.entreprise;
    if (!b && M === 'GET') return teamView(env, ctx, me, ent);
    if (b === 'personnes' && !c && M === 'POST') return addPerson(env, ctx, me, await body());
    if (b === 'personnes' && c && !d && M === 'PATCH') return editPerson(env, ctx, me, c.toLowerCase(), await body());
    if (b === 'personnes' && c && d === 'provisoire' && M === 'POST') return resetTemp(env, me, c.toLowerCase());
  }
  if (a === 'entreprises' && b && !c && M === 'PATCH') return editEnt(env, me, b, await body());
  if (a === 'entreprises' && b && c === 'logo' && M === 'PUT') return putLogo(env, me, b, req);

  if (a === 'admin') {
    if (!isAdmin(me)) return fail(403, 'admin', 'Réservé à l\'administrateur.');
    if (b === 'entreprises' && !c && M === 'GET') return adminEnts(env, ctx);
    if (b === 'entreprises' && !c && M === 'POST') return adminNewEnt(env, ctx, me, await body());
    if (b === 'entreprises' && c && M === 'DELETE') return adminDelEnt(env, ctx, me, c);
    if ((b === 'personnes' || b === 'comptes') && !c && M === 'GET') return json({ comptes: (await allAccounts(env, ctx)).map(publicAccount).sort((x, y) => x.nom.localeCompare(y.nom)) });
    if (b === 'comptes' && c && M === 'POST') return editPerson(env, ctx, me, c.toLowerCase(), await body());   // fenêtre de la v1.53
    if (b === 'activite' && M === 'GET') return adminActivity(env);
  }
  return fail(404, 'route', 'Adresse inconnue.');
}

export default {
  async fetch(req, env) {
    try { return await route(req, env); }
    catch (e) {
      if (e instanceof Fail) return fail(e.status, e.code, e.message);
      return fail(500, 'interne', 'Erreur du cloud : ' + (e.message || e));
    }
  },
};
