// Volum Cloud — le « gardien » des comptes et des projets en ligne (Cloudflare Worker, gratuit).
//
// Il est le seul à connaître le jeton GitHub du dépôt privé de stockage (GH_REPO, par ex. 9rdpyn246y-collab/volum-projets).
// Le site et l'app Mac lui parlent ; lui range tout dans le dépôt :
//   comptes/<identifiant>.json            le compte (nom, e-mail, mot de passe haché, statut)
//   projets/<identifiant>/<Nom>.volum     chaque projet, au format .volum (le même que « Enregistrer en .volum »)
// Chaque sauvegarde est un commit : l'historique de git garde toutes les anciennes versions.
//
// Un compte reste « en attente » jusqu'à ce que l'admin le valide (Volum → Mon compte → Comptes à valider).
// Le tout premier compte créé est l'admin (validé tout de suite), ou celui nommé par ADMIN_USER.
//
// Variables (secrets posés par .github/workflows/cloud.yml) : GH_TOKEN, GH_REPO, VOLUM_SECRET, ADMIN_USER (facultatif).
// Le plan gratuit de Cloudflare donne 10 ms de calcul par demande : les projets arrivent déjà en base64
// (le client les encode) et repartent tels quels (flux), pour que le gardien ne fasse que transmettre.

const ID_RE = /^[a-z0-9][a-z0-9._-]{2,29}$/;
const MAX_B64 = 60 * 1024 * 1024;        // ~45 Mo de projet (photos comprises)
const SESSION_DAYS = 90;
const PBKDF2_ITER = 10000;               // + « poivre » secret (VOLUM_SECRET) : le dépôt seul ne suffit pas à deviner un mot de passe

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type',
  'Access-Control-Max-Age': '86400',
};
const json = (data, status = 200) => new Response(JSON.stringify(data), { status, headers: { 'Content-Type': 'application/json; charset=utf-8', ...CORS } });
const fail = (status, code, message) => json({ erreur: code, message }, status);

// ---------- petits outils ----------
const enc = new TextEncoder();
const b64url = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const fromB64url = (s) => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0));
const b64utf8 = (s) => { const b = enc.encode(s); let out = ''; for (let i = 0; i < b.length; i += 0x8000) out += String.fromCharCode(...b.subarray(i, i + 0x8000)); return btoa(out); };
const equal = (a, b) => { if (a.length !== b.length) return false; let d = 0; for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i); return d === 0; };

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

/** Nom de projet → nom de fichier sûr (pas de / ni de caractères cachés), sans l'extension. */
function cleanName(s) {
  const n = String(s || '').normalize('NFC').replace(/[\/\\:*?"<>|\u0000-\u001f\u007f]/g, '-').replace(/\s+/g, ' ').trim().replace(/^\.+/, '').slice(0, 80).trim();
  return n || 'Projet';
}

// ---------- GitHub (dépôt de stockage) ----------
function gh(env, path, init = {}) {
  const api = env.GH_API || 'https://api.github.com';
  return fetch(`${api}/repos/${env.GH_REPO}/${path}`, {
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
const contentPath = (...parts) => 'contents/' + parts.map(encodeURIComponent).join('/');

async function readJSONFile(env, path) {
  const r = await gh(env, path, { headers: { Accept: 'application/vnd.github.raw+json' } });
  if (r.status === 404) return null;
  if (!r.ok) throw new Error('GitHub ' + r.status);
  return r.json();
}
async function shaOf(env, dirParts, file) {
  const r = await gh(env, contentPath(...dirParts));
  if (r.status === 404) return null;
  if (!r.ok) throw new Error('GitHub ' + r.status);
  const list = await r.json();
  return Array.isArray(list) ? list.find((x) => x.name === file)?.sha || null : null;
}
/** Écrit un fichier (contenu déjà en base64). `sha` = version remplacée, null pour un nouveau fichier. */
async function putFile(env, path, b64, message, sha) {
  const body = '{"message":' + JSON.stringify(message) + (sha ? ',"sha":' + JSON.stringify(sha) : '') + ',"content":"' + b64 + '"}';
  return gh(env, path, { method: 'PUT', body });
}

async function getAccount(env, id) {
  if (!ID_RE.test(id)) return null;
  return readJSONFile(env, contentPath('comptes', id + '.json'));
}
async function saveAccount(env, acc, message) {
  const sha = await shaOf(env, ['comptes'], acc.identifiant + '.json');
  const r = await putFile(env, contentPath('comptes', acc.identifiant + '.json'), b64utf8(JSON.stringify(acc, null, 2) + '\n'), message, sha);
  if (!r.ok) throw new Error('GitHub ' + r.status);
}
const publicAccount = (a) => ({ identifiant: a.identifiant, nom: a.nom, email: a.email || '', statut: a.statut, admin: !!a.admin, cree: a.cree, valide: a.valide || null });

/** Le compte de la personne connectée (relu à chaque fois : un compte refusé est coupé tout de suite). */
async function who(env, req) {
  const id = await readToken(env, req);
  if (!id) return null;
  const acc = await getAccount(env, id);
  return acc && acc.statut === 'valide' ? acc : null;
}

// ---------- les routes ----------
async function inscription(env, req) {
  const b = await req.json().catch(() => ({}));
  const id = String(b.identifiant || '').trim().toLowerCase();
  const nom = String(b.nom || '').trim().slice(0, 80);
  const email = String(b.email || '').trim().slice(0, 120);
  const mdp = String(b.motDePasse || '');
  if (!ID_RE.test(id)) return fail(400, 'identifiant', 'Identifiant : 3 à 30 lettres minuscules, chiffres, point, tiret ou trait bas.');
  if (!nom) return fail(400, 'nom', 'Écris ton nom.');
  if (mdp.length < 8) return fail(400, 'motDePasse', 'Le mot de passe doit faire au moins 8 caractères.');
  if (await getAccount(env, id)) return fail(409, 'pris', 'Cet identifiant est déjà pris.');
  const listing = await gh(env, contentPath('comptes'));
  const first = listing.status === 404 || (listing.ok && !(await listing.json()).some((x) => x.name.endsWith('.json')));
  const admin = env.ADMIN_USER ? id === env.ADMIN_USER.toLowerCase() : first;
  const salt = b64url(crypto.getRandomValues(new Uint8Array(16)));
  const acc = { identifiant: id, nom, email, sel: salt, hash: await hashPassword(env, mdp, salt), statut: admin ? 'valide' : 'attente', admin, cree: new Date().toISOString(), ...(admin ? { valide: new Date().toISOString() } : {}) };
  await saveAccount(env, acc, `Volum : nouveau compte ${id}${admin ? ' (admin)' : ' (en attente)'}`);
  if (!admin) {
    // l'admin reçoit une notification GitHub (e-mail) : « Nouveau compte à valider »
    await gh(env, 'issues', { method: 'POST', body: JSON.stringify({
      title: `Nouveau compte à valider : ${nom} (${id})`,
      body: `**${nom}** a créé le compte \`${id}\`${email ? ` (${email})` : ''}.\n\nPour le valider : ouvre Volum (site ou Mac) → Mon compte → Comptes à valider.\nCe ticket se ferme tout seul quand le compte est validé ou refusé.`,
    }) }).catch(() => {});
  }
  return json({ statut: acc.statut, admin, ...(admin ? { jeton: await makeToken(env, id), compte: publicAccount(acc) } : {}) });
}

async function connexion(env, req) {
  const b = await req.json().catch(() => ({}));
  const id = String(b.identifiant || '').trim().toLowerCase();
  const acc = await getAccount(env, id);
  if (!acc || !equal(await hashPassword(env, String(b.motDePasse || ''), acc.sel), acc.hash)) return fail(401, 'motDePasse', 'Identifiant ou mot de passe incorrect.');
  if (acc.statut === 'attente') return fail(403, 'attente', 'Ton compte attend encore la validation de l\'administrateur.');
  if (acc.statut !== 'valide') return fail(403, 'refuse', 'Ce compte n\'a pas été accepté.');
  return json({ jeton: await makeToken(env, id), compte: publicAccount(acc) });
}

async function listProjects(env, acc) {
  const r = await gh(env, contentPath('projets', acc.identifiant));
  if (r.status === 404) return json({ projets: [] });
  if (!r.ok) return fail(502, 'github', 'Le stockage ne répond pas (' + r.status + ').');
  const list = (await r.json()).filter((x) => x.type === 'file' && x.name.endsWith('.volum'));
  return json({ projets: list.map((x) => ({ nom: x.name.slice(0, -6), taille: x.size, sha: x.sha })) });
}

async function getProject(env, acc, name) {
  const r = await gh(env, contentPath('projets', acc.identifiant, cleanName(name) + '.volum'), { headers: { Accept: 'application/vnd.github.raw+json' } });
  if (r.status === 404) return fail(404, 'absent', 'Ce projet n\'est pas dans le cloud.');
  if (!r.ok) return fail(502, 'github', 'Le stockage ne répond pas (' + r.status + ').');
  return new Response(r.body, { headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', ...CORS } });
}

async function putProject(env, acc, name, req) {
  const b64 = (await req.text()).trim();
  if (!b64) return fail(400, 'vide', 'Projet vide.');
  if (b64.length > MAX_B64) return fail(413, 'trop-gros', 'Projet trop gros pour le cloud (plus de 45 Mo).');
  if (b64.includes('"') || b64.includes('\\')) return fail(400, 'format', 'Le projet doit être envoyé en base64.');
  const file = cleanName(name) + '.volum';
  const path = contentPath('projets', acc.identifiant, file);
  const msg = `Volum : ${acc.identifiant} enregistre « ${cleanName(name)} »`;
  let r;
  for (let attempt = 0; attempt < 2; attempt++) {   // deux appareils en même temps : on relit la version et on réessaie
    const sha = await shaOf(env, ['projets', acc.identifiant], file);
    r = await putFile(env, path, b64, msg, sha);
    if (r.status !== 409 && r.status !== 422) break;
  }
  if (!r.ok) return fail(502, 'github', 'Le stockage a refusé l\'enregistrement (' + r.status + ').');
  const out = await r.json();
  return json({ ok: true, nom: cleanName(name), sha: out.content?.sha || null });
}

async function deleteProject(env, acc, name) {
  const file = cleanName(name) + '.volum';
  const sha = await shaOf(env, ['projets', acc.identifiant], file);
  if (!sha) return json({ ok: true });
  const r = await gh(env, contentPath('projets', acc.identifiant, file), { method: 'DELETE', body: JSON.stringify({ message: `Volum : ${acc.identifiant} supprime « ${cleanName(name)} »`, sha }) });
  return r.ok ? json({ ok: true }) : fail(502, 'github', 'Le stockage a refusé la suppression (' + r.status + ').');
}

async function adminList(env) {
  const r = await gh(env, contentPath('comptes'));
  if (r.status === 404) return json({ comptes: [] });
  const files = (await r.json()).filter((x) => x.name.endsWith('.json'));
  const accounts = await Promise.all(files.map((f) => getAccount(env, f.name.slice(0, -5)).catch(() => null)));
  return json({ comptes: accounts.filter(Boolean).map(publicAccount).sort((a, b) => (a.statut === 'attente' ? 0 : 1) - (b.statut === 'attente' ? 0 : 1) || String(b.cree).localeCompare(String(a.cree))) });
}

async function adminSet(env, me, id, req) {
  const b = await req.json().catch(() => ({}));
  const statut = b.statut;
  if (!['valide', 'refuse', 'attente'].includes(statut)) return fail(400, 'statut', 'Statut inconnu.');
  const acc = await getAccount(env, id);
  if (!acc) return fail(404, 'absent', 'Compte introuvable.');
  if (acc.identifiant === me.identifiant) return fail(400, 'soi', 'Tu ne peux pas changer ton propre compte.');
  acc.statut = statut;
  if (statut === 'valide') acc.valide = new Date().toISOString();
  if (typeof b.admin === 'boolean') acc.admin = b.admin;
  await saveAccount(env, acc, `Volum : compte ${id} ${statut === 'valide' ? 'validé' : statut === 'refuse' ? 'refusé' : 'remis en attente'} par ${me.identifiant}`);
  // ferme le ticket « Nouveau compte à valider »
  if (statut !== 'attente') {
    const q = await gh(env, 'issues?state=open&per_page=100').catch(() => null);
    const issues = q && q.ok ? await q.json() : [];
    for (const i of issues) if (i.title?.endsWith(`(${id})`) && i.title.startsWith('Nouveau compte à valider')) {
      await gh(env, `issues/${i.number}`, { method: 'PATCH', body: JSON.stringify({ state: 'closed' }) }).catch(() => {});
    }
  }
  return json({ ok: true, compte: publicAccount(acc) });
}

async function changePassword(env, acc, req) {
  const b = await req.json().catch(() => ({}));
  if (!equal(await hashPassword(env, String(b.ancien || ''), acc.sel), acc.hash)) return fail(401, 'motDePasse', 'L\'ancien mot de passe ne va pas.');
  if (String(b.nouveau || '').length < 8) return fail(400, 'motDePasse', 'Le mot de passe doit faire au moins 8 caractères.');
  acc.sel = b64url(crypto.getRandomValues(new Uint8Array(16)));
  acc.hash = await hashPassword(env, String(b.nouveau), acc.sel);
  await saveAccount(env, acc, `Volum : ${acc.identifiant} change son mot de passe`);
  return json({ ok: true });
}

async function route(req, env) {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
  if (!env.GH_TOKEN || !env.GH_REPO || !env.VOLUM_SECRET) return fail(503, 'config', 'Le cloud de Volum n\'est pas encore configuré.');
  const url = new URL(req.url);
  const parts = url.pathname.split('/').filter(Boolean).map(decodeURIComponent);
  const [a, b] = parts;
  const M = req.method;

  if (!a) return json({ volum: 'cloud', ok: true });
  if (a === 'inscription' && M === 'POST') return inscription(env, req);
  if (a === 'connexion' && M === 'POST') return connexion(env, req);

  const me = await who(env, req);
  if (!me) return fail(401, 'session', 'Reconnecte-toi à ton compte Volum.');
  if (a === 'compte' && M === 'GET') return json({ compte: publicAccount(me) });
  if (a === 'motdepasse' && M === 'POST') return changePassword(env, me, req);
  if (a === 'projets' && !b && M === 'GET') return listProjects(env, me);
  if (a === 'projets' && b && parts.length === 2) {
    if (M === 'GET') return getProject(env, me, b);
    if (M === 'PUT') return putProject(env, me, b, req);
    if (M === 'DELETE') return deleteProject(env, me, b);
  }
  if (a === 'admin') {
    if (!me.admin) return fail(403, 'admin', 'Réservé à l\'administrateur.');
    if (b === 'comptes' && parts.length === 2 && M === 'GET') return adminList(env);
    if (b === 'comptes' && parts.length === 3 && M === 'POST') return adminSet(env, me, parts[2].toLowerCase(), req);
  }
  return fail(404, 'route', 'Adresse inconnue.');
}

export default {
  async fetch(req, env) {
    try { return await route(req, env); }
    catch (e) { return fail(500, 'interne', 'Erreur du cloud : ' + (e.message || e)); }
  },
};
