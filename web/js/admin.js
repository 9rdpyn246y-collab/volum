// Admin — les pages « Mon compte » de Volum (v1.55) : profil, projets, Mon entreprise (gérant), Administration (Marc),
// fiche de projet et partage. Le même code tourne sur le site (dans une feuille plein écran) et dans l'app Mac
// (fenêtre AdminWindow, WKWebView) : ce fichier n'importe rien et apporte son propre style (clair et sombre).
// Il parle au gardien (cloud/worker.js) avec le jeton de la personne connectée.

const ROLE = { admin: 'Administrateur', gerant: 'Gérant', membre: 'Membre' };
const STATUT = { esquisse: 'Esquisse', 'en-cours': 'En cours', 'en-attente': 'En attente', livre: 'Livré', archive: 'Archivé' };
const STATUTS = Object.keys(STATUT);

// ---------- l'API du gardien ----------
export function makeApi(base, token, onSessionLost) {
  base = String(base || '').replace(/\/+$/, '');
  const q = (proprio) => (proprio ? '?proprio=' + encodeURIComponent(proprio) : '');
  const P = (nom) => '/projets/' + encodeURIComponent(nom);
  async function call(method, path, body, raw = false) {
    let r;
    try {
      r = await fetch(base + path, {
        method,
        headers: { Authorization: 'Bearer ' + token(), ...(body != null ? { 'Content-Type': raw ? 'text/plain' : 'application/json' } : {}) },
        body: body == null ? undefined : raw ? body : JSON.stringify(body),
      });
    } catch { throw Object.assign(new Error('Pas de connexion à internet (ou le cloud ne répond pas).'), { code: 'reseau' }); }
    if (r.status === 401) onSessionLost?.();
    const d = await r.json().catch(() => ({}));
    if (!r.ok) throw Object.assign(new Error(d.message || 'Erreur du cloud (' + r.status + ').'), { code: d.erreur, status: r.status });
    return d;
  }
  return {
    base,
    logo: (ent) => (ent?.logo ? `${base}/entreprises/${encodeURIComponent(ent.id)}/logo?v=${ent.logo}` : ''),
    compte: () => call('GET', '/compte'),
    saveProfile: (b) => call('PATCH', '/compte', b),
    password: (ancien, nouveau) => call('POST', '/motdepasse', { ancien, nouveau }),
    projets: () => call('GET', '/projets'),
    fiche: (proprio, nom) => call('GET', P(nom) + '/fiche' + q(proprio)),
    setFiche: (proprio, nom, b) => call('PATCH', P(nom) + '/fiche' + q(proprio), b),
    delProject: (proprio, nom) => call('DELETE', P(nom) + q(proprio)),
    equipe: (ent) => call('GET', '/equipe' + (ent ? '?entreprise=' + encodeURIComponent(ent) : '')),
    addPerson: (b) => call('POST', '/equipe/personnes', b),
    editPerson: (id, b) => call('PATCH', '/equipe/personnes/' + encodeURIComponent(id), b),
    provisoire: (id) => call('POST', '/equipe/personnes/' + encodeURIComponent(id) + '/provisoire', {}),
    editEnt: (id, b) => call('PATCH', '/entreprises/' + encodeURIComponent(id), b),
    putLogo: (id, b64) => call('PUT', '/entreprises/' + encodeURIComponent(id) + '/logo', b64, true),
    ents: () => call('GET', '/admin/entreprises'),
    newEnt: (b) => call('POST', '/admin/entreprises', b),
    delEnt: (id) => call('DELETE', '/admin/entreprises/' + encodeURIComponent(id)),
    personnes: () => call('GET', '/admin/personnes'),
    activite: () => call('GET', '/admin/activite'),
  };
}

// ---------- petits outils ----------
function el(tag, attrs = {}, ...kids) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v == null || v === false) continue;
    if (k.startsWith('on') && typeof v === 'function') e.addEventListener(k.slice(2), v);
    else if (k === 'class') e.className = v;
    else if (k === 'html') e.innerHTML = v;
    else if (k === 'style' && typeof v === 'object') Object.assign(e.style, v);
    else if (k in e && typeof v !== 'string') e[k] = v;
    else e.setAttribute(k, v === true ? '' : v);
  }
  for (const k of kids.flat(9)) if (k != null && k !== false) e.append(k.nodeType ? k : String(k));
  return e;
}
const ICON = {
  profil: '<circle cx="12" cy="8" r="4"/><path d="M4 21a8 8 0 0 1 16 0"/>',
  projets: '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z"/>',
  entreprise: '<path d="M4 21V5a1 1 0 0 1 1-1h9a1 1 0 0 1 1 1v16M15 9h4a1 1 0 0 1 1 1v11M3 21h18M8 8h3M8 12h3M8 16h3"/>',
  entreprises: '<rect x="3" y="3" width="7" height="7" rx="1.5"/><rect x="14" y="3" width="7" height="7" rx="1.5"/><rect x="3" y="14" width="7" height="7" rx="1.5"/><rect x="14" y="14" width="7" height="7" rx="1.5"/>',
  personnes: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20a6.5 6.5 0 0 1 13 0M16 4.5a3.5 3.5 0 0 1 0 7M18 14a6.5 6.5 0 0 1 3.5 6"/>',
  activite: '<path d="M3 12h4l3-8 4 16 3-8h4"/>',
  close: '<path d="M6 6l12 12M18 6 6 18"/>',
  back: '<path d="M15 5l-7 7 7 7"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  more: '<circle cx="5" cy="12" r="1.3"/><circle cx="12" cy="12" r="1.3"/><circle cx="19" cy="12" r="1.3"/>',
  key: '<circle cx="8" cy="15" r="4"/><path d="m11 12 9-9M17 6l3 3M15 8l2 2"/>',
  copy: '<rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"/>',
  search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-3.5-3.5"/>',
  camera: '<path d="M4 8a2 2 0 0 1 2-2h2l1.5-2h5L16 6h2a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2Z"/><circle cx="12" cy="13" r="3.5"/>',
  cloud: '<path d="M7 18h10a4 4 0 0 0 .6-7.95A6 6 0 0 0 6.1 9.1 4.5 4.5 0 0 0 7 18Z"/>',
  share: '<circle cx="18" cy="5" r="2.5"/><circle cx="6" cy="12" r="2.5"/><circle cx="18" cy="19" r="2.5"/><path d="m8.2 10.8 7.6-4.4M8.2 13.2l7.6 4.4"/>',
  open: '<path d="M14 4h6v6M20 4l-9 9M19 14v4a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h4"/>',
  check: '<path d="m5 12 5 5 9-10"/>',
};
const icon = (name) => el('span', { class: 'va-ico', 'aria-hidden': 'true', html: `<svg viewBox="0 0 24 24">${ICON[name] || ''}</svg>` });
const initials = (s) => String(s || '?').trim().split(/\s+/).map((w) => w[0]).join('').slice(0, 2).toUpperCase();
function hue(s) { let h = 0; for (const c of String(s || '')) h = (h * 31 + c.charCodeAt(0)) % 360; return h; }
const gradient = (s) => { const h = hue(s); return `linear-gradient(135deg, hsl(${h} 62% 52%), hsl(${(h + 48) % 360} 58% 40%))`; };
const fmtSiren = (s) => String(s || '').replace(/\D/g, '').replace(/(\d{3})(?=\d)/g, '$1 ');
const fmtDate = (d, withTime = false) => (d ? new Date(d).toLocaleDateString('fr-FR', withTime ? { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' } : { day: 'numeric', month: 'long', year: 'numeric' }) : '');
const fmtSize = (n) => (n > 1e6 ? (n / 1e6).toFixed(1).replace('.', ',') + ' Mo' : Math.max(1, Math.round((n || 0) / 1e3)) + ' ko');
const dayKey = (d) => new Date(d).toLocaleDateString('fr-FR', { weekday: 'long', day: 'numeric', month: 'long' });

function avatar(person, size = 32) {
  return el('span', { class: 'va-avatar', 'aria-hidden': 'true', style: { width: size + 'px', height: size + 'px', fontSize: Math.round(size * 0.38) + 'px', background: gradient(person?.identifiant || person?.nom) } }, initials(person?.nom || person?.identifiant));
}
/** Logo de l'entreprise (ou ses initiales sur un dégradé quand il n'y en a pas). */
function logoTile(api, ent, size = 56) {
  const box = el('span', { class: 'va-logo', style: { width: size + 'px', height: size + 'px', borderRadius: Math.round(size * 0.24) + 'px' } });
  const url = api.logo(ent);
  if (url) box.append(el('img', { src: url, alt: 'Logo ' + (ent.nom || ''), loading: 'lazy' }));
  else { box.classList.add('va-logo-empty'); box.style.background = gradient(ent?.id || ent?.nom); box.style.fontSize = Math.round(size * 0.36) + 'px'; box.append(initials(ent?.nom || 'V')); }
  return box;
}
const badge = (text, kind = '') => el('span', { class: 'va-badge ' + kind }, text);
const roleBadge = (role) => badge(ROLE[role] || role, 'role-' + role);
const statutPill = (s) => el('span', { class: 'va-pill st-' + (s || 'en-cours') }, STATUT[s] || STATUT['en-cours']);
function btn(label, onClick, kind = '', attrs = {}) {
  return el('button', { type: 'button', class: 'va-btn ' + kind, onclick: onClick, ...attrs }, label);
}
function iconBtn(name, label, onClick) {
  return el('button', { type: 'button', class: 'va-icon-btn', 'aria-label': label, title: label, onclick: onClick }, icon(name));
}

/** Image choisie → PNG carré de 512 px (logo entier, centré, fond transparent), en base64. */
async function logoToPNG(file) {
  if (!file || !/^image\//.test(file.type)) throw new Error('Choisis une image (PNG, JPEG, SVG…).');
  const url = URL.createObjectURL(file);
  try {
    const img = await new Promise((ok, ko) => { const i = new Image(); i.onload = () => ok(i); i.onerror = () => ko(new Error('Cette image ne s\'ouvre pas.')); i.src = url; });
    const S = 512, c = document.createElement('canvas'); c.width = c.height = S;
    const w = img.naturalWidth || S, hgt = img.naturalHeight || S, k = Math.min(S / w, S / hgt) * 0.9;
    c.getContext('2d').drawImage(img, (S - w * k) / 2, (S - hgt * k) / 2, w * k, hgt * k);
    return c.toDataURL('image/png').split(',')[1];
  } finally { URL.revokeObjectURL(url); }
}

// ---------- le style (injecté une seule fois) ----------
const CSS = `
.va{--a:#0071E3;--at:#0066CC;--as:#E8F1FE;--ink:#1D1D1F;--tx:#333B45;--dim:#6E6E73;--line:#E3E6EB;--bg:#F5F5F7;--side:#ECECEF;--sf:#fff;--fill:rgba(120,120,128,.12);--ok:#1E7B45;--okbg:#E7F5EC;--warn:#9A6700;--warnbg:#FFF4DB;--bad:#C62828;--badbg:#FDECEC;--sh:rgba(31,36,43,.12);
  position:relative;display:grid;grid-template-columns:240px minmax(0,1fr);height:100%;background:var(--bg);color:var(--tx);
  font:14px/1.45 ui-sans-serif,-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,"Helvetica Neue",Arial,sans-serif;-webkit-font-smoothing:antialiased;text-align:left}
@media (prefers-color-scheme:dark){.va{--a:#0A84FF;--at:#409CFF;--as:rgba(10,132,255,.2);--ink:#F5F5F7;--tx:#D1D1D6;--dim:#98989D;--line:#38383A;--bg:#1C1C1E;--side:#242426;--sf:#2C2C2E;--fill:rgba(120,120,128,.24);--ok:#30D158;--okbg:rgba(48,209,88,.16);--warn:#FFB340;--warnbg:rgba(255,179,64,.16);--bad:#FF6961;--badbg:rgba(255,105,97,.16);--sh:rgba(0,0,0,.45)}}
@media (prefers-contrast:more){.va{--dim:#4A4A4F;--line:#B8BCC4}}
.va *{box-sizing:border-box}
.va button,.va input,.va select{font:inherit;color:inherit}
.va svg{width:18px;height:18px;fill:none;stroke:currentColor;stroke-width:1.7;stroke-linecap:round;stroke-linejoin:round;display:block}
.va :focus-visible{outline:3px solid color-mix(in srgb,var(--a) 55%,transparent);outline-offset:2px}
.va-ico{display:inline-grid;place-items:center;flex:none}
.va-side{background:var(--side);border-right:1px solid var(--line);padding:14px 10px;overflow:auto;display:flex;flex-direction:column;gap:2px}
.va-me{display:flex;gap:10px;align-items:center;padding:8px 10px 14px;margin-bottom:6px;border-bottom:1px solid var(--line)}
.va-me .n{font-weight:600;color:var(--ink);font-size:14px;line-height:1.2}
.va-me .r{color:var(--dim);font-size:12px}
.va-group{font-size:12px;font-weight:600;color:var(--dim);padding:14px 10px 4px}
.va-nav{display:flex;align-items:center;gap:10px;width:100%;border:0;background:none;padding:7px 10px;border-radius:8px;cursor:pointer;color:var(--ink);text-align:left;font-size:14px}
.va-nav:hover{background:var(--fill)}
.va-nav[aria-current="page"]{background:var(--a);color:#fff}
.va-nav .va-ico{width:24px;height:24px;border-radius:6px;background:var(--sf);color:var(--at);box-shadow:0 0 0 1px var(--line)}
.va-nav[aria-current="page"] .va-ico{background:rgba(255,255,255,.2);color:#fff;box-shadow:none}
.va-side .grow{flex:1}
.va-main{overflow:auto;min-width:0;position:relative}
.va-top{position:sticky;top:0;z-index:5;display:flex;align-items:center;gap:8px;padding:10px 20px;min-height:52px;background:color-mix(in srgb,var(--bg) 82%,transparent);-webkit-backdrop-filter:saturate(1.6) blur(18px);backdrop-filter:saturate(1.6) blur(18px);border-bottom:1px solid transparent}
.va-top.scrolled{border-bottom-color:var(--line)}
.va-top h1{font-size:17px;font-weight:600;color:var(--ink);margin:0;flex:1;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.va-content{max-width:920px;margin:0 auto;padding:8px 28px 56px}
.va h2{font-size:13px;font-weight:600;color:var(--dim);margin:26px 4px 8px;display:flex;align-items:center;gap:8px}
.va h2 .grow{flex:1}
.va-card{background:var(--sf);border-radius:12px;box-shadow:0 0 0 1px var(--line);overflow:hidden}
.va-row{display:flex;align-items:center;gap:12px;padding:11px 16px;min-height:48px}
.va-row+.va-row{border-top:1px solid var(--line)}
.va-row .lbl{flex:0 0 170px;color:var(--ink)}
.va-row .val{flex:1;min-width:0;color:var(--tx)}
.va-row .grow{flex:1;min-width:0}
.va-row .t{color:var(--ink);font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.va-row .s{color:var(--dim);font-size:12.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.va-row.click{cursor:pointer}.va-row.click:hover{background:var(--fill)}
.va-input,.va-select{width:100%;border:1px solid var(--line);background:var(--sf);border-radius:8px;padding:7px 10px;min-height:34px;color:var(--ink)}
.va-input:focus,.va-select:focus{border-color:var(--a);outline:3px solid color-mix(in srgb,var(--a) 30%,transparent);outline-offset:0}
.va-row .va-input,.va-row .va-select{border-color:transparent;background:var(--fill)}
.va-btn{border:0;border-radius:8px;padding:7px 14px;min-height:32px;background:var(--fill);color:var(--ink);cursor:pointer;font-weight:500;white-space:nowrap;display:inline-flex;align-items:center;gap:6px}
.va-btn:hover{filter:brightness(.96)}
.va-btn.primary{background:var(--a);color:#fff}
.va-btn.danger{background:none;color:var(--bad)}
.va-btn.danger:hover{background:var(--badbg)}
.va-btn.plain{background:none;color:var(--at)}
.va-btn.primary.va-danger-bg{background:#D32F2F;color:#fff}
.va-btn.plain:hover{background:var(--as)}
.va-btn:disabled{opacity:.5;cursor:default}
.va-icon-btn{border:0;background:none;border-radius:8px;width:32px;height:32px;display:grid;place-items:center;cursor:pointer;color:var(--dim)}
.va-icon-btn:hover{background:var(--fill);color:var(--ink)}
.va-actions{display:flex;gap:8px;justify-content:flex-end;flex-wrap:wrap;margin-top:14px}
.va-avatar{display:inline-grid;place-items:center;border-radius:50%;color:#fff;font-weight:600;flex:none;letter-spacing:.02em}
.va-logo{display:inline-grid;place-items:center;flex:none;overflow:hidden;background:#fff;box-shadow:0 0 0 1px rgba(0,0,0,.08)}
.va-logo img{width:100%;height:100%;object-fit:contain}
.va-logo-empty{color:#fff;font-weight:700;box-shadow:none}
.va-badge{display:inline-flex;align-items:center;border-radius:20px;padding:2px 9px;font-size:12px;font-weight:600;background:var(--fill);color:var(--ink);white-space:nowrap}
.va-badge.role-admin{background:var(--ink);color:var(--bg)}
.va-badge.role-gerant{background:var(--as);color:var(--at)}
.va-badge.warn{background:var(--warnbg);color:var(--warn)}
.va-badge.bad{background:var(--badbg);color:var(--bad)}
.va-badge.ok{background:var(--okbg);color:var(--ok)}
.va-pill{display:inline-flex;align-items:center;gap:6px;font-size:12.5px;font-weight:500;color:var(--ink);white-space:nowrap}
.va-pill::before{content:"";width:8px;height:8px;border-radius:50%;background:var(--dim)}
.va-pill.st-en-cours::before{background:var(--a)}.va-pill.st-en-attente::before{background:#E0A100}.va-pill.st-livre::before{background:#30B35C}.va-pill.st-archive::before{background:transparent;box-shadow:inset 0 0 0 1.5px var(--dim)}
.va-hero{position:relative;border-radius:16px;overflow:hidden;margin-top:12px;box-shadow:0 0 0 1px var(--line);background:var(--sf)}
.va-hero-bg{position:absolute;inset:-40px;background-size:cover;background-position:center;filter:blur(36px) saturate(1.7);transform:scale(1.2);opacity:.9}
.va-hero-band{position:relative;height:128px}
.va-hero-band::after{content:"";position:absolute;inset:0;background:linear-gradient(180deg,transparent 30%,color-mix(in srgb,var(--sf) 55%,transparent))}
.va-hero-body{position:relative;background:var(--sf);padding:0 24px 20px;display:flex;gap:18px;align-items:flex-end;flex-wrap:wrap}
.va-hero-body .pic{margin-top:-46px;position:relative}
.va-hero-body .pic .va-avatar,.va-hero-body .pic .va-logo{box-shadow:0 0 0 4px var(--sf),0 8px 24px var(--sh)}
.va-hero-body .pic .mini{position:absolute;right:-6px;bottom:-4px}
.va-hero-body .pic .mini .va-logo{box-shadow:0 0 0 3px var(--sf)}
.va-hero-body .who{flex:1;min-width:200px;padding-top:12px}
.va-hero-body .who .n{font-size:24px;font-weight:700;color:var(--ink);line-height:1.15;letter-spacing:-.01em}
.va-hero-body .who .m{color:var(--dim);margin-top:2px}
.va-hero-body .who .b{display:flex;gap:6px;flex-wrap:wrap;margin-top:8px}
.va-drop{cursor:pointer;border:0;padding:0;background:none;border-radius:22px}
.va-drop .cam{position:absolute;inset:0;display:grid;place-items:center;background:rgba(0,0,0,.45);color:#fff;opacity:0;transition:opacity .15s;border-radius:inherit}
.va-drop:hover .cam,.va-drop:focus-visible .cam,.va-drop.over .cam{opacity:1}
.va-drop .cam svg{width:26px;height:26px}
.va-seg{display:inline-flex;background:var(--fill);border-radius:9px;padding:2px;gap:2px;flex-wrap:wrap}
.va-seg button{border:0;background:none;padding:5px 12px;border-radius:7px;cursor:pointer;color:var(--ink);font-size:13px;font-weight:500;white-space:nowrap}
.va-seg button[aria-pressed="true"]{background:var(--sf);box-shadow:0 1px 3px rgba(0,0,0,.14),0 0 0 .5px rgba(0,0,0,.06)}
.va-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(230px,1fr));gap:14px}
.va-ent{position:relative;border:0;text-align:left;cursor:pointer;background:var(--sf);border-radius:14px;box-shadow:0 0 0 1px var(--line);overflow:hidden;padding:0;color:inherit;transition:transform .15s,box-shadow .15s}
.va-ent:hover{transform:translateY(-2px);box-shadow:0 0 0 1px var(--line),0 10px 28px var(--sh)}
.va-ent .band{height:64px;position:relative;overflow:hidden}
.va-ent .band i{position:absolute;inset:-30px;background-size:cover;background-position:center;filter:blur(24px) saturate(1.7);transform:scale(1.3)}
.va-ent .va-logo{position:absolute;left:16px;top:34px;box-shadow:0 0 0 3px var(--sf),0 4px 14px var(--sh)}
.va-ent .bd{padding:38px 16px 14px}
.va-ent .n{font-weight:650;color:var(--ink);font-size:15px}
.va-ent .s{color:var(--dim);font-size:12.5px;margin-top:2px;min-height:1.4em}
.va-ent .k{display:flex;gap:14px;margin-top:10px;color:var(--dim);font-size:12.5px}
.va-ent .k b{color:var(--ink);font-weight:600}
.va-ent.add{display:grid;place-items:center;min-height:176px;color:var(--at);background:none;box-shadow:inset 0 0 0 1.5px var(--line);border-style:dashed}
.va-ent.add .va-ico svg{width:28px;height:28px}
.va-table{width:100%;border-collapse:collapse}
.va-table th{font-size:12px;font-weight:600;color:var(--dim);text-align:left;padding:9px 16px;border-bottom:1px solid var(--line);white-space:nowrap}
.va-table td{padding:10px 16px;border-top:1px solid var(--line);vertical-align:middle}
.va-table tr:first-child td{border-top:0}
.va-table tbody tr:hover{background:var(--fill)}
.va-table .t{color:var(--ink);font-weight:500}
.va-table .s{color:var(--dim);font-size:12.5px}
.va-table .r{text-align:right;white-space:nowrap}
.va-person{display:flex;gap:10px;align-items:center;min-width:0}
.va-empty{padding:28px 16px;text-align:center;color:var(--dim)}
.va-search{position:relative;flex:1;max-width:320px}
.va-search .va-ico{position:absolute;left:9px;top:8px;color:var(--dim)}
.va-search input{padding-left:32px}
.va-msg{min-height:1.4em;color:var(--bad);font-size:13px;margin:8px 4px 0}
.va-msg.ok{color:var(--ok)}
.va-msg:empty{min-height:0;margin:0}
.va-secret{display:flex;align-items:center;gap:12px;justify-content:center;margin:14px 0 6px;padding:16px;border-radius:12px;background:var(--fill)}
.va-secret code{font:600 26px/1 ui-monospace,SFMono-Regular,Menlo,monospace;letter-spacing:.08em;color:var(--ink)}
.va-modal-back{position:absolute;inset:0;background:rgba(0,0,0,.3);display:grid;place-items:center;padding:20px;z-index:20;animation:va-fade .15s}
.va-modal{background:var(--sf);border-radius:14px;box-shadow:0 24px 70px var(--sh),0 0 0 1px var(--line);width:min(460px,100%);max-height:90%;overflow:auto;padding:22px}
.va-modal h3{margin:0 0 6px;font-size:17px;color:var(--ink)}
.va-modal p{margin:0 0 10px;color:var(--dim)}
.va-modal label{display:block;font-size:13px;font-weight:500;color:var(--ink);margin:12px 0 5px}
.va-toast{position:fixed;left:50%;bottom:24px;transform:translateX(-50%);background:var(--ink);color:var(--bg);padding:9px 16px;border-radius:20px;font-size:13px;font-weight:500;z-index:30;box-shadow:0 8px 24px var(--sh);animation:va-fade .2s;max-width:90%}
.va-timeline{position:relative}
.va-timeline .day{font-size:12px;font-weight:600;color:var(--dim);padding:10px 16px 4px;text-transform:capitalize}
.va-timeline .ev{display:flex;gap:12px;padding:7px 16px;align-items:baseline}
.va-timeline .ev .h{color:var(--dim);font-size:12px;font-variant-numeric:tabular-nums;width:42px;flex:none}
.va-timeline .ev .x{color:var(--ink)}
.va-spin{display:grid;place-items:center;padding:60px 0;color:var(--dim)}
.va-spin::before{content:"";width:22px;height:22px;border-radius:50%;border:2.5px solid var(--fill);border-top-color:var(--dim);animation:va-rot .8s linear infinite}
.va-note{color:var(--dim);font-size:12.5px;margin:8px 4px 0}
@keyframes va-rot{to{transform:rotate(360deg)}}
@keyframes va-fade{from{opacity:0}}
@media (prefers-reduced-motion:reduce){.va *{animation:none!important;transition:none!important}}
@media (max-width:760px){
  .va{grid-template-columns:1fr;grid-template-rows:auto 1fr}
  .va-side{flex-direction:row;overflow-x:auto;border-right:0;border-bottom:1px solid var(--line);padding:8px;gap:4px}
  .va-me,.va-group,.va-side .grow{display:none}
  .va-nav{width:auto;white-space:nowrap}
  .va-content{padding:4px 14px 40px}
  .va-row{flex-wrap:wrap}.va-row .lbl{flex-basis:100%}
  .va-table .hide-sm{display:none}
}`;
function injectCSS() {
  if (document.getElementById('va-style')) return;
  document.head.append(el('style', { id: 'va-style' }, CSS));
}

// ---------- la page ----------
/**
 * Monte les pages du compte dans `root`.
 * opts : { api, me, entreprise, page, fiche: { proprio, nom }, onOpenProject(proprio, nom), onClose, onLogout,
 *          onSync() → texte, onAccount(compte, entreprise), cloudText() → texte, closeLabel }
 */
export function mountAccountPage(root, opts) {
  injectCSS();
  const api = opts.api;
  const S = { me: opts.me, ent: opts.entreprise || null, page: opts.page || 'profil', param: opts.fiche || null, history: [] };
  const isAdmin = () => S.me?.role === 'admin';
  const isBoss = () => S.me?.role === 'admin' || S.me?.role === 'gerant';

  const side = el('nav', { class: 'va-side', 'aria-label': 'Mon compte' });
  const title = el('h1', {});
  const backBtn = iconBtn('back', 'Retour', () => back());
  const top = el('header', { class: 'va-top' }, backBtn, title,
    opts.onClose ? btn(opts.closeLabel || 'Fermer', () => opts.onClose(), 'plain') : null);
  const content = el('div', { class: 'va-content' });
  const main = el('main', { class: 'va-main' }, top, content);
  main.addEventListener('scroll', () => top.classList.toggle('scrolled', main.scrollTop > 4));
  const shell = el('div', { class: 'va' }, side, main);
  root.replaceChildren(shell);

  // ----- utilitaires d'interface -----
  function toast(text) {
    shell.querySelector('.va-toast')?.remove();
    const t = el('div', { class: 'va-toast', role: 'status' }, text);
    shell.append(t);
    setTimeout(() => t.remove(), 2600);
  }
  /** Petite fenêtre dans la page (confirmations, formulaires). `build(box, close)` la remplit. */
  function modal(build) {
    return new Promise((resolve) => {
      const prev = document.activeElement;
      const box = el('div', { class: 'va-modal', role: 'dialog', 'aria-modal': 'true' });
      const back = el('div', { class: 'va-modal-back' }, box);
      const close = (v) => { back.remove(); removeEventListener('keydown', onKey, true); prev?.focus?.(); resolve(v); };
      const onKey = (e) => { if (e.key === 'Escape') { e.stopPropagation(); e.preventDefault(); close(null); } };
      addEventListener('keydown', onKey, true);
      back.addEventListener('mousedown', (e) => { if (e.target === back) close(null); });
      build(box, close);
      shell.append(back);
      requestAnimationFrame(() => (box.querySelector('input,select,.va-btn.primary') || box).focus());
    });
  }
  const confirmBox = (titre, texte, ok, danger = true) => modal((box, close) => box.append(
    el('h3', {}, titre), el('p', {}, texte),
    el('div', { class: 'va-actions' }, btn('Annuler', () => close(false)), btn(ok, () => close(true), danger ? 'primary va-danger-bg' : 'primary'))));
  /** Formulaire en fenêtre : fields = [{ id, label, type, value, options, placeholder, required }] → valeurs ou null. */
  const formBox = (titre, texte, fields, ok, submit) => modal((box, close) => {
    const msg = el('p', { class: 'va-msg', role: 'alert' });
    const inputs = {};
    const form = el('form', {});
    for (const f of fields) {
      const id = 'va-f-' + f.id;
      if (f.action) {   // une ligne-bouton (ex. « Choisir une image… » pour le logo)
        form.append(el('label', {}, f.label), btn(f.action, () => { close(null); f.onClick(); }), ...(f.note ? [el('div', { class: 'va-note' }, f.note)] : []));
        continue;
      }
      const input = f.options
        ? el('select', { class: 'va-select', id }, f.options.map(([v, t]) => el('option', { value: v, selected: v === f.value }, t)))
        : el('input', { class: 'va-input', id, type: f.type || 'text', value: f.value || '', placeholder: f.placeholder || '', required: f.required, autocomplete: f.autocomplete || 'off', minLength: f.minlength });
      inputs[f.id] = input;
      form.append(el('label', { for: id }, f.label), input, ...(f.note ? [el('div', { class: 'va-note' }, f.note)] : []));
    }
    const okBtn = el('button', { type: 'submit', class: 'va-btn primary' }, ok);
    form.append(msg, el('div', { class: 'va-actions' }, btn('Annuler', () => close(null)), okBtn));
    form.onsubmit = async (e) => {
      e.preventDefault();
      const v = Object.fromEntries(Object.entries(inputs).map(([k, i]) => [k, i.value.trim()]));
      if (!submit) { close(v); return; }
      okBtn.disabled = true; msg.textContent = '';
      try { close(await submit(v)); } catch (err) { msg.textContent = err.message; okBtn.disabled = false; }
    };
    box.append(el('h3', {}, titre), ...(texte ? [el('p', {}, texte)] : []), form);
  });
  /** Le mot de passe provisoire, en grand, à donner à la personne. */
  const showSecret = (person, pw) => modal((box, close) => {
    const copy = btn([icon('copy'), 'Copier'], async () => {
      try { await navigator.clipboard.writeText(pw); copy.replaceChildren(icon('check'), 'Copié'); } catch { /* */ }
    });
    box.append(el('h3', {}, 'Compte prêt pour ' + person.nom),
      el('p', {}, `Donne-lui ce mot de passe provisoire. ${person.nom.split(' ')[0]} se connecte avec son e-mail (${person.email}) et ce mot de passe, puis choisit le sien.`),
      el('div', { class: 'va-secret' }, el('code', {}, pw), copy),
      el('p', { class: 'va-note', style: { textAlign: 'center' } }, 'Valable 7 jours. Tu pourras en refaire un depuis la liste de l\'équipe.'),
      el('div', { class: 'va-actions' }, btn('Terminé', () => close(true), 'primary')));
  });
  const spinner = () => el('div', { class: 'va-spin', role: 'status', 'aria-label': 'Chargement' });
  const errorBox = (e, retry) => el('div', { class: 'va-card' }, el('div', { class: 'va-empty' }, e.message, el('div', { style: { marginTop: '10px' } }, btn('Réessayer', retry))));

  // ----- navigation -----
  function navItem(page, label, ic, param = null) {
    const b = el('button', { type: 'button', class: 'va-nav', onclick: () => go(page, param, true) }, icon(ic), label);
    b.dataset.page = page;
    return b;
  }
  function drawSide() {
    const me = S.me;
    side.replaceChildren(...[
      el('div', { class: 'va-me' }, avatar(me, 36), el('div', { style: { minWidth: 0 } }, el('div', { class: 'n' }, me.nom), el('div', { class: 'r' }, (ROLE[me.role] || '') + (S.ent ? ' · ' + S.ent.nom : '')))),
      navItem('profil', 'Mon profil', 'profil'),
      navItem('projets', 'Mes projets', 'projets'),
      isBoss() ? navItem('entreprise', 'Mon entreprise', 'entreprise', me.entreprise) : null,
      isAdmin() ? el('div', { class: 'va-group' }, 'Administration') : null,
      isAdmin() ? navItem('entreprises', 'Entreprises', 'entreprises') : null,
      isAdmin() ? navItem('personnes', 'Personnes', 'personnes') : null,
      isAdmin() ? navItem('activite', 'Activité', 'activite') : null,
      el('div', { class: 'grow' }),
      opts.onLogout ? el('button', { type: 'button', class: 'va-nav', onclick: async () => { if (await confirmBox('Se déconnecter ?', 'Tes projets restent sur cet appareil. Ils repartent dans le cloud à ta prochaine connexion.', 'Se déconnecter', false)) opts.onLogout(); } }, icon('open'), 'Se déconnecter') : null].filter(Boolean));
    markSide();
  }
  function markSide() {
    const owner = { fiche: 'projets', personne: 'personnes' }[S.page] || S.page;
    const myEnt = S.page === 'entreprise' && S.param === S.me.entreprise;
    for (const b of side.querySelectorAll('.va-nav[data-page]')) {
      const on = b.dataset.page === owner && (owner !== 'entreprise' || myEnt) || (S.page === 'entreprise' && !myEnt && b.dataset.page === 'entreprises');
      if (on) b.setAttribute('aria-current', 'page'); else b.removeAttribute('aria-current');
    }
  }
  function go(page, param = null, fromSide = false) {
    if (fromSide) S.history = []; else S.history.push([S.page, S.param]);
    S.page = page; S.param = param;
    render();
  }
  function back() { const p = S.history.pop(); if (!p) return; [S.page, S.param] = p; render(); }
  function setTitle(t) { title.textContent = t; backBtn.hidden = !S.history.length; }

  async function render() {
    markSide();
    content.replaceChildren(spinner());
    main.scrollTop = 0;
    const page = { profil: pageProfil, projets: pageProjets, entreprise: pageEntreprise, entreprises: pageEntreprises, personnes: pagePersonnes, activite: pageActivite, fiche: pageFiche }[S.page] || pageProfil;
    const token = (S.renderToken = {});
    try {
      const nodes = await page(S.param);
      if (token === S.renderToken) content.replaceChildren(...[nodes].flat(9).filter(Boolean));
    } catch (e) {
      if (token === S.renderToken) content.replaceChildren(errorBox(e, render));
    }
  }
  function updateMe(compte, entreprise) {
    if (compte) S.me = compte;
    if (entreprise !== undefined) S.ent = entreprise;
    opts.onAccount?.(S.me, S.ent);
    drawSide();
  }

  // ----- Mon profil -----
  async function pageProfil() {
    setTitle('Mon profil');
    const me = S.me, ent = S.ent;
    const bg = el('div', { class: 'va-hero-bg' });
    const url = api.logo(ent);
    bg.style.backgroundImage = url ? `url("${url}")` : '';
    if (!url) bg.style.background = gradient(ent?.id || me.identifiant);
    const hero = el('section', { class: 'va-hero', 'aria-label': 'Ma carte' },
      el('div', { class: 'va-hero-band' }, bg),
      el('div', { class: 'va-hero-body' },
        el('div', { class: 'pic' }, avatar(me, 92), ent ? el('span', { class: 'mini' }, logoTile(api, ent, 34)) : null),
        el('div', { class: 'who' },
          el('div', { class: 'n' }, me.nom),
          el('div', { class: 'm' }, me.email || me.identifiant),
          el('div', { class: 'b' }, roleBadge(me.role), ent ? badge(ent.nom) : null))));

    const nom = el('input', { class: 'va-input', value: me.nom, autocomplete: 'name', 'aria-label': 'Nom' });
    const mail = el('input', { class: 'va-input', type: 'email', value: me.email || '', autocomplete: 'email', placeholder: 'prenom@entreprise.fr', 'aria-label': 'E-mail' });
    const msg = el('p', { class: 'va-msg', role: 'status' });
    const save = btn('Enregistrer', async () => {
      save.disabled = true; msg.textContent = '';
      try {
        const d = await api.saveProfile({ nom: nom.value.trim(), email: mail.value.trim() });
        updateMe(d.compte); toast('Profil enregistré');
        render();
      } catch (e) { msg.className = 'va-msg'; msg.textContent = e.message; save.disabled = false; }
    }, 'primary');
    const infos = [
      el('h2', {}, 'Informations'),
      el('div', { class: 'va-card' },
        el('div', { class: 'va-row' }, el('label', { class: 'lbl' }, 'Nom'), el('div', { class: 'val' }, nom)),
        el('div', { class: 'va-row' }, el('label', { class: 'lbl' }, 'E-mail'), el('div', { class: 'val' }, mail)),
        el('div', { class: 'va-row' }, el('div', { class: 'lbl' }, 'Identifiant'), el('div', { class: 'val' }, me.identifiant)),
        el('div', { class: 'va-row' }, el('div', { class: 'lbl' }, 'Entreprise'), el('div', { class: 'val' }, ent?.nom || '—')),
        el('div', { class: 'va-row' }, el('div', { class: 'lbl' }, 'Membre depuis'), el('div', { class: 'val' }, fmtDate(me.cree)))),
      msg, el('div', { class: 'va-actions' }, save),
      el('p', { class: 'va-note' }, 'Tu te connectes avec ton e-mail' + (me.email ? '' : ' (ajoute-le ci-dessus)') + ' ou ton identifiant.'),
    ];
    const pwd = [
      el('h2', {}, 'Sécurité'),
      el('div', { class: 'va-card' }, el('div', { class: 'va-row' }, icon('key'), el('div', { class: 'grow' }, el('div', { class: 't' }, 'Mot de passe'), el('div', { class: 's' }, 'Au moins 8 caractères.')),
        btn('Changer…', async () => {
          const ok = await formBox('Changer le mot de passe', '', [
            { id: 'a', label: 'Mot de passe actuel', type: 'password', autocomplete: 'current-password', required: true },
            { id: 'n', label: 'Nouveau mot de passe', type: 'password', autocomplete: 'new-password', required: true, minlength: 8 },
            { id: 'c', label: 'Encore une fois', type: 'password', autocomplete: 'new-password', required: true }], 'Changer',
          async (v) => { if (v.n !== v.c) throw new Error('Les deux nouveaux mots de passe ne sont pas pareils.'); return api.password(v.a, v.n); });
          if (ok) toast('Mot de passe changé');
        }))),
    ];
    const cloud = opts.cloudText ? [
      el('h2', {}, 'Cloud'),
      el('div', { class: 'va-card' }, el('div', { class: 'va-row' }, icon('cloud'), el('div', { class: 'grow' }, el('div', { class: 't' }, opts.cloudText()), el('div', { class: 's' }, 'Chaque projet reste sur cet appareil et une copie part dans ton cloud après chaque modification.')),
        opts.onSync ? btn('Tout envoyer', async (e) => { const b = e.currentTarget; b.disabled = true; const t = await opts.onSync(); toast(t || 'Tout est dans le cloud'); b.disabled = false; render(); }) : null)),
    ] : [];
    return [hero, ...infos, ...pwd, ...cloud];
  }

  // ----- Mes projets -----
  function projectTable(rows, { showOwner = false, empty = 'Aucun projet.' } = {}) {
    if (!rows.length) return el('div', { class: 'va-card' }, el('div', { class: 'va-empty' }, empty));
    return el('div', { class: 'va-card' }, el('table', { class: 'va-table' },
      el('thead', {}, el('tr', {}, el('th', {}, 'Projet'), showOwner ? el('th', { class: 'hide-sm' }, 'De') : null, el('th', {}, 'Statut'), el('th', { class: 'hide-sm' }, 'Chef de projet'), el('th', { class: 'hide-sm' }, 'Échéance'), el('th', { 'aria-label': 'Actions' }))),
      el('tbody', {}, rows.map((p) => el('tr', {},
        el('td', {}, el('div', { class: 't' }, p.nom), el('div', { class: 's' }, [p.fiche?.client, fmtSize(p.taille), p.droit === 'voir' ? 'lecture seule' : ''].filter(Boolean).join(' · '))),
        showOwner ? el('td', { class: 'hide-sm' }, p.nomProprio || p.proprio) : null,
        el('td', {}, statutPill(p.fiche?.statut)),
        el('td', { class: 'hide-sm' }, p.chefNom || p.fiche?.chef || ''),
        el('td', { class: 'hide-sm' }, p.fiche?.echeance ? fmtDate(p.fiche.echeance) : el('span', { class: 's' }, '—')),
        el('td', { class: 'r' },
          btn('Fiche', () => go('fiche', { proprio: p.proprio || S.me.identifiant, nom: p.nom }), 'plain'),
          opts.onOpenProject ? btn('Ouvrir', () => opts.onOpenProject(p.proprio || S.me.identifiant, p.nom, p.droit || 'modifier'), 'plain') : null))))));
  }
  async function pageProjets() {
    setTitle('Mes projets');
    const d = await api.projets();
    const chefNames = new Map([[S.me.identifiant, S.me.nom]]);
    for (const s of d.partages || []) chefNames.set(s.proprio, s.nomProprio);
    const withChef = (p) => ({ ...p, chefNom: chefNames.get(p.fiche?.chef) || p.fiche?.chef });
    return [
      el('h2', {}, 'Mes projets'),
      projectTable((d.projets || []).map(withChef), { empty: 'Pas encore de projet dans le cloud. Ils arrivent ici tout seuls quand tu enregistres.' }),
      el('h2', {}, 'Partagés avec moi'),
      projectTable((d.partages || []).map(withChef), { showOwner: true, empty: 'Personne n\'a encore partagé de projet avec toi.' }),
    ];
  }

  // ----- fiche d'un projet -----
  async function pageFiche({ proprio, nom }) {
    setTitle(nom);
    const d = await api.fiche(proprio, nom);
    const f = d.fiche, can = d.peutGerer;
    const names = new Map(d.equipe.map((p) => [p.identifiant, p.nom]));
    const ownerName = names.get(d.proprio) || d.proprio;
    const val = { ...f, nom };
    const dis = !can;
    const nameIn = el('input', { class: 'va-input', value: nom, disabled: dis, 'aria-label': 'Nom du projet' });
    const statut = el('div', { class: 'va-seg', role: 'group', 'aria-label': 'Statut' }, STATUTS.map((s) => {
      const b = el('button', { type: 'button', 'aria-pressed': String(f.statut === s), disabled: dis, onclick: () => { val.statut = s; for (const x of statut.children) x.setAttribute('aria-pressed', String(x === b)); } }, STATUT[s]);
      return b;
    }));
    const chef = d.peutNommerChef
      ? el('select', { class: 'va-select', 'aria-label': 'Chef de projet' }, d.equipe.map((p) => el('option', { value: p.identifiant, selected: p.identifiant === f.chef }, p.nom + (p.role === 'gerant' ? ' (gérant)' : ''))))
      : el('span', {}, names.get(f.chef) || f.chef);
    const client = el('input', { class: 'va-input', value: f.client || '', disabled: dis, placeholder: 'Nom du client', 'aria-label': 'Client' });
    const adr = el('input', { class: 'va-input', value: f.adresse || '', disabled: dis, placeholder: 'Adresse du chantier', 'aria-label': 'Adresse' });
    const ech = el('input', { class: 'va-input', type: 'date', value: f.echeance || '', disabled: dis, 'aria-label': 'Échéance', style: { maxWidth: '200px' } });
    const share = new Map(f.partage.map((p) => [p.identifiant, p.droit]));
    const others = d.equipe.filter((p) => p.identifiant !== d.proprio);
    const shareRows = others.map((p) => el('div', { class: 'va-row' },
      avatar(p, 30), el('div', { class: 'grow' }, el('div', { class: 't' }, p.nom), el('div', { class: 's' }, (ROLE[p.role] || '') + (p.identifiant === f.chef ? ' · chef de projet' : ''))),
      el('select', { class: 'va-select', style: { width: 'auto' }, disabled: dis, 'aria-label': 'Accès de ' + p.nom, onchange: (e) => { if (e.target.value) share.set(p.identifiant, e.target.value); else share.delete(p.identifiant); } },
        [['', 'Pas d\'accès'], ['voir', 'Peut voir'], ['modifier', 'Peut modifier']].map(([v, t]) => el('option', { value: v, selected: (share.get(p.identifiant) || '') === v }, t)))));
    const msg = el('p', { class: 'va-msg', role: 'status' });
    const save = btn('Enregistrer', async () => {
      save.disabled = true; msg.textContent = '';
      const patch = { statut: val.statut, client: client.value, adresse: adr.value, echeance: ech.value, partage: [...share].map(([identifiant, droit]) => ({ identifiant, droit })) };
      if (d.peutNommerChef) patch.chef = chef.value;
      if (nameIn.value.trim() && nameIn.value.trim() !== nom) patch.nom = nameIn.value.trim();
      try {
        const r = await api.setFiche(proprio, nom, patch);
        toast('Fiche enregistrée');
        if (r.nom !== nom) { opts.onRenamed?.(proprio, nom, r.nom); S.param = { proprio, nom: r.nom }; }
        render();
      } catch (e) { msg.textContent = e.message; save.disabled = false; }
    }, 'primary');
    return [
      el('div', { class: 'va-card', style: { marginTop: '12px' } },
        el('div', { class: 'va-row' }, el('label', { class: 'lbl' }, 'Nom du projet'), el('div', { class: 'val' }, nameIn)),
        el('div', { class: 'va-row' }, el('div', { class: 'lbl' }, 'Créé par'), el('div', { class: 'val' }, ownerName)),
        el('div', { class: 'va-row' }, el('div', { class: 'lbl' }, 'Chef de projet'), el('div', { class: 'val' }, chef)),
        el('div', { class: 'va-row' }, el('div', { class: 'lbl' }, 'Statut'), el('div', { class: 'val' }, statut))),
      el('h2', {}, 'Informations'),
      el('div', { class: 'va-card' },
        el('div', { class: 'va-row' }, el('label', { class: 'lbl' }, 'Client'), el('div', { class: 'val' }, client)),
        el('div', { class: 'va-row' }, el('label', { class: 'lbl' }, 'Adresse'), el('div', { class: 'val' }, adr)),
        el('div', { class: 'va-row' }, el('label', { class: 'lbl' }, 'Échéance'), el('div', { class: 'val' }, ech))),
      el('h2', {}, icon('share'), 'Partage'),
      el('div', { class: 'va-card' }, shareRows.length ? shareRows : el('div', { class: 'va-empty' }, 'Personne d\'autre dans l\'entreprise pour l\'instant.')),
      el('p', { class: 'va-note' }, can ? 'Les personnes choisies retrouvent ce projet dans « Partagés avec moi ». « Peut voir » : elles l\'ouvrent sans pouvoir l\'enregistrer.' : 'Seul le chef de projet ou le gérant peut changer cette fiche.'),
      msg,
      el('div', { class: 'va-actions' },
        can ? btn('Supprimer le projet…', async () => {
          if (!(await confirmBox('Supprimer « ' + nom + ' » du cloud ?', 'Le projet disparaît du cloud pour tout le monde. Les copies déjà sur les ordinateurs restent, et l\'historique garde une sauvegarde.', 'Supprimer'))) return;
          try { await api.delProject(proprio, nom); toast('Projet supprimé'); S.history.length ? back() : go('projets', null, true); } catch (e) { msg.textContent = e.message; }
        }, 'danger') : null,
        el('span', { style: { flex: 1 } }),
        opts.onOpenProject ? btn('Ouvrir le projet', () => opts.onOpenProject(proprio, nom, d.peutModifier ? 'modifier' : 'voir')) : null,
        can ? save : null),
    ];
  }

  // ----- Mon entreprise / une entreprise -----
  function personActions(p, ent, refresh) {
    const mine = p.identifiant === S.me.identifiant;
    const canTouch = !mine && (isAdmin() || p.role === 'membre');
    if (!canTouch) return null;
    return iconBtn('more', 'Actions pour ' + p.nom, async () => {
      const choices = [
        ['provisoire', 'Nouveau mot de passe provisoire'],
        [p.statut === 'valide' ? 'retirer' : 'rendre', p.statut === 'valide' ? 'Retirer l\'accès' : 'Rendre l\'accès'],
        ...(isAdmin() ? [['role', 'Changer le rôle…'], ['entreprise', 'Changer d\'entreprise…']] : []),
        ['infos', 'Modifier le nom ou l\'e-mail…'],
      ];
      const pick = await modal((box, close) => box.append(
        el('div', { style: { display: 'flex', gap: '12px', alignItems: 'center', marginBottom: '12px' } }, avatar(p, 40), el('div', {}, el('h3', { style: { margin: 0 } }, p.nom), el('div', { class: 'va-note', style: { margin: 0 } }, p.email || p.identifiant))),
        el('div', { class: 'va-card' }, choices.map(([k, t]) => el('div', { class: 'va-row click', role: 'button', tabindex: 0, onclick: () => close(k), onkeydown: (e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); close(k); } } }, el('div', { class: 'grow', style: { color: k === 'retirer' ? 'var(--bad)' : '' } }, t)))),
        el('div', { class: 'va-actions' }, btn('Fermer', () => close(null)))));
      try {
        if (pick === 'provisoire') {
          if (!(await confirmBox('Nouveau mot de passe provisoire ?', `L'ancien mot de passe de ${p.nom} ne marchera plus. Tu lui donneras le nouveau.`, 'Créer', false))) return;
          const r = await api.provisoire(p.identifiant); await showSecret(r.compte, r.motDePasse);
        } else if (pick === 'retirer') {
          if (!(await confirmBox(`Retirer l'accès de ${p.nom} ?`, 'Ce compte ne pourra plus se connecter. Ses projets restent dans le cloud. Tu pourras lui rendre l\'accès.', 'Retirer l\'accès'))) return;
          await api.editPerson(p.identifiant, { statut: 'refuse' }); toast('Accès retiré');
        } else if (pick === 'rendre') {
          await api.editPerson(p.identifiant, { statut: 'valide' }); toast('Accès rendu');
        } else if (pick === 'role') {
          const v = await formBox('Rôle de ' + p.nom, 'Un gérant ajoute des personnes, modifie l\'entreprise et voit les projets de son équipe.', [{ id: 'role', label: 'Rôle', value: p.role, options: [['membre', 'Membre'], ['gerant', 'Gérant'], ['admin', 'Administrateur (tout Volum)']] }], 'Changer',
            (x) => api.editPerson(p.identifiant, { role: x.role }));
          if (v) toast('Rôle changé');
        } else if (pick === 'entreprise') {
          const ents = (await api.ents()).entreprises;
          const v = await formBox(p.nom + ' change d\'entreprise', 'Ses projets la suivent dans la nouvelle entreprise.', [{ id: 'ent', label: 'Entreprise', value: p.entreprise, options: ents.map((e) => [e.id, e.nom]) }], 'Déplacer',
            (x) => api.editPerson(p.identifiant, { entreprise: x.ent }));
          if (v) toast('Personne déplacée');
        } else if (pick === 'infos') {
          const v = await formBox('Modifier ' + p.nom, '', [{ id: 'nom', label: 'Nom', value: p.nom, required: true }, { id: 'email', label: 'E-mail (pour se connecter)', type: 'email', value: p.email, required: p.role !== 'membre' }], 'Enregistrer',
            (x) => api.editPerson(p.identifiant, { nom: x.nom, ...(x.email ? { email: x.email } : {}) }));
          if (v) toast('Enregistré');
        } else return;
      } catch (e) { await modal((box, close) => box.append(el('h3', {}, 'Pas possible'), el('p', {}, e.message), el('div', { class: 'va-actions' }, btn('OK', () => close(), 'primary')))); }
      refresh();
    });
  }
  function personState(p) {
    if (p.statut === 'refuse') return badge('Accès retiré', 'bad');
    if (p.statut === 'attente') return badge('À valider', 'warn');
    if (p.doitChanger) return badge(p.provisoireExpire && Date.parse(p.provisoireExpire) < Date.now() ? 'Provisoire expiré' : 'Mot de passe provisoire', 'warn');
    return null;
  }
  function peopleTable(people, refresh, { showEnt = null } = {}) {
    if (!people.length) return el('div', { class: 'va-card' }, el('div', { class: 'va-empty' }, 'Personne pour l\'instant.'));
    return el('div', { class: 'va-card' }, el('table', { class: 'va-table' },
      el('thead', {}, el('tr', {}, el('th', {}, 'Nom'), showEnt ? el('th', { class: 'hide-sm' }, 'Entreprise') : null, el('th', {}, 'Rôle'), el('th', { class: 'hide-sm' }, 'État'), el('th', { 'aria-label': 'Actions' }))),
      el('tbody', {}, people.map((p) => el('tr', {},
        el('td', {}, el('div', { class: 'va-person' }, avatar(p, 32), el('div', { style: { minWidth: 0 } }, el('div', { class: 't' }, p.nom + (p.identifiant === S.me.identifiant ? ' (toi)' : '')), el('div', { class: 's' }, p.email || p.identifiant)))),
        showEnt ? el('td', { class: 'hide-sm' }, showEnt.get(p.entreprise)?.nom || p.entreprise) : null,
        el('td', {}, roleBadge(p.role)),
        el('td', { class: 'hide-sm' }, personState(p) || el('span', { class: 's' }, 'Depuis le ' + fmtDate(p.valide || p.cree))),
        el('td', { class: 'r' }, personActions(p, p.entreprise, refresh)))))));
  }
  async function addPersonFlow(entId, refresh) {
    const fields = [
      { id: 'nom', label: 'Nom et prénom', required: true, placeholder: 'Léa Martin', autocomplete: 'off' },
      { id: 'email', label: 'E-mail', type: 'email', required: true, placeholder: 'lea@entreprise.fr', note: 'Elle s\'en servira pour se connecter.' },
    ];
    if (isAdmin()) fields.push({ id: 'role', label: 'Rôle', value: 'membre', options: [['membre', 'Membre'], ['gerant', 'Gérant de l\'entreprise']] });
    const r = await formBox('Ajouter une personne', 'Volum crée un mot de passe provisoire que tu lui donneras.', fields, 'Ajouter',
      (v) => api.addPerson({ nom: v.nom, email: v.email, ...(isAdmin() ? { role: v.role, entreprise: entId } : {}) }));
    if (!r) return;
    await showSecret(r.compte, r.motDePasse);
    refresh();
  }
  /** Logo cliquable (ou glisser-déposer) pour le changer. */
  function logoEditor(ent, onDone) {
    const input = el('input', { type: 'file', accept: 'image/*', hidden: true });
    const wrap = el('button', { type: 'button', class: 'va-drop', 'aria-label': 'Changer le logo', title: 'Changer le logo (ou glisse une image ici)', onclick: () => input.click() }, logoTile(api, ent, 96), el('span', { class: 'cam' }, icon('camera')));
    wrap.style.position = 'relative'; wrap.style.borderRadius = '23px';
    const send = async (file) => {
      try { const b64 = await logoToPNG(file); toast('Envoi du logo…'); const d = await api.putLogo(ent.id, b64); toast('Logo enregistré'); onDone(d.entreprise); }
      catch (e) { toast(e.message); }
    };
    input.onchange = () => input.files[0] && send(input.files[0]);
    wrap.addEventListener('dragover', (e) => { e.preventDefault(); wrap.classList.add('over'); });
    wrap.addEventListener('dragleave', () => wrap.classList.remove('over'));
    wrap.addEventListener('drop', (e) => { e.preventDefault(); wrap.classList.remove('over'); const f = e.dataTransfer.files[0]; if (f) send(f); });
    return [wrap, input];
  }
  async function pageEntreprise(entId) {
    entId = entId || S.me.entreprise;
    const d = await api.equipe(entId);
    const ent = d.entreprise;
    setTitle(entId === S.me.entreprise ? 'Mon entreprise' : ent.nom);
    const refresh = () => render();
    const afterEnt = (e) => { if (e.id === S.me.entreprise) updateMe(null, e); render(); };
    const bg = el('div', { class: 'va-hero-bg' });
    const url = api.logo(ent);
    if (url) bg.style.backgroundImage = `url("${url}")`; else bg.style.background = gradient(ent.id);
    const gerants = d.personnes.filter((p) => p.role === 'gerant');
    const [logoBtn, logoInput] = logoEditor(ent, afterEnt);
    const hero = el('section', { class: 'va-hero', 'aria-label': 'Entreprise' },
      el('div', { class: 'va-hero-band' }, bg),
      el('div', { class: 'va-hero-body' },
        el('div', { class: 'pic' }, logoBtn, logoInput),
        el('div', { class: 'who' },
          el('div', { class: 'n' }, ent.nom),
          el('div', { class: 'm' }, [ent.siren ? 'SIREN ' + fmtSiren(ent.siren) : 'SIREN à renseigner', ent.adresse].filter(Boolean).join(' · ')),
          el('div', { class: 'b' }, badge(d.personnes.length + (d.personnes.length > 1 ? ' personnes' : ' personne')), badge(d.projets.length + (d.projets.length > 1 ? ' projets' : ' projet')),
            gerants.length ? badge('Gérant : ' + gerants.map((g) => g.nom).join(', '), 'role-gerant') : badge('Pas encore de gérant', 'warn'))),
        el('div', { style: { display: 'flex', gap: '8px', paddingBottom: '4px' } },
          btn('Modifier…', async () => {
            const r = await formBox('Modifier l\'entreprise', '', [
              { id: 'nom', label: 'Nom', value: ent.nom, required: true },
              { id: 'adresse', label: 'Adresse', value: ent.adresse, placeholder: '12 rue de la Paix, 75002 Paris' },
              { id: 'siren', label: 'SIREN', value: fmtSiren(ent.siren), placeholder: '9 chiffres, sur le Kbis', note: 'Vérifié automatiquement.' },
              { id: 'logo', label: 'Logo', action: ent.logo ? 'Changer le logo…' : 'Choisir une image…', onClick: () => logoInput.click(), note: 'PNG, JPEG ou SVG. Tu peux aussi glisser une image sur le logo.' }], 'Enregistrer',
            (v) => api.editEnt(ent.id, v));
            if (r) { toast('Entreprise enregistrée'); afterEnt(r.entreprise); }
          }),
          ent.logo ? btn('Retirer le logo', async () => { if (await confirmBox('Retirer le logo ?', 'Les initiales de l\'entreprise le remplaceront.', 'Retirer')) { const r = await api.putLogo(ent.id, ''); afterEnt(r.entreprise); } }, 'plain') : null)));

    const tab = S.entTab || 'equipe';
    const body = el('div', {});
    const seg = el('div', { class: 'va-seg', role: 'group', 'aria-label': 'Afficher' });
    const show = (t) => {
      S.entTab = t;
      for (const b of seg.children) b.setAttribute('aria-pressed', String(b.dataset.t === t));
      const team = new Map(d.personnes.map((p) => [p.identifiant, p.nom]));
      body.replaceChildren(...(t === 'equipe'
        ? [peopleTable(d.personnes, refresh), el('p', { class: 'va-note' }, isAdmin() ? 'Tu peux ajouter des membres et des gérants. Un gérant ajoute les membres de son entreprise.' : 'Les personnes que tu ajoutes se connectent avec leur e-mail et le mot de passe provisoire que tu leur donnes.')]
        : [projectTable(d.projets.map((p) => ({ ...p, chefNom: team.get(p.fiche?.chef) || p.fiche?.chef })), { showOwner: true, empty: 'Pas encore de projet dans cette entreprise.' })]));
    };
    for (const [t, label] of [['equipe', 'Équipe'], ['projets', 'Projets']]) { const b = el('button', { type: 'button', onclick: () => show(t) }, label); b.dataset.t = t; seg.append(b); }
    show(tab);
    return [hero,
      el('h2', {}, seg, el('span', { class: 'grow' }), btn([icon('plus'), 'Ajouter une personne'], () => addPersonFlow(ent.id, refresh), 'primary')),
      body,
      isAdmin() && ent.id !== 'volum' && !d.personnes.length ? el('div', { class: 'va-actions' }, btn('Supprimer l\'entreprise…', async () => {
        if (!(await confirmBox('Supprimer ' + ent.nom + ' ?', 'L\'entreprise et son logo sont retirés de Volum.', 'Supprimer'))) return;
        try { await api.delEnt(ent.id); toast('Entreprise supprimée'); go('entreprises', null, true); } catch (e) { toast(e.message); }
      }, 'danger')) : null];
  }

  // ----- Administration : entreprises -----
  async function pageEntreprises() {
    setTitle('Entreprises');
    const d = await api.ents();
    const card = (e) => {
      const band = el('div', { class: 'band' }, el('i', {}));
      const url = api.logo(e);
      if (url) band.firstChild.style.backgroundImage = `url("${url}")`; else band.style.background = gradient(e.id);
      return el('button', { type: 'button', class: 'va-ent', onclick: () => go('entreprise', e.id), 'aria-label': e.nom },
        band, logoTile(api, e, 52),
        el('div', { class: 'bd' },
          el('div', { class: 'n' }, e.nom),
          el('div', { class: 's' }, e.siren ? 'SIREN ' + fmtSiren(e.siren) : (e.adresse || 'Pas encore de SIREN')),
          el('div', { class: 'k' }, el('span', {}, el('b', {}, e.personnes), e.personnes > 1 ? ' personnes' : ' personne'), el('span', {}, el('b', {}, e.projets), e.projets > 1 ? ' projets' : ' projet')),
          el('div', { class: 's', style: { marginTop: '6px' } }, e.gerants.length ? 'Gérant : ' + e.gerants.join(', ') : 'Pas encore de gérant')));
    };
    const add = el('button', { type: 'button', class: 'va-ent add', onclick: async () => {
      const r = await formBox('Nouvelle entreprise', 'Tu pourras ajouter son logo et son gérant juste après.', [
        { id: 'nom', label: 'Nom', required: true, placeholder: 'Atelier Martin' },
        { id: 'adresse', label: 'Adresse', placeholder: '12 rue de la Paix, 75002 Paris' },
        { id: 'siren', label: 'SIREN', placeholder: '9 chiffres (facultatif)' }], 'Créer', (v) => api.newEnt(v));
      if (r) { toast('Entreprise créée'); go('entreprise', r.entreprise.id); }
    } }, el('div', { style: { display: 'grid', justifyItems: 'center', gap: '6px' } }, icon('plus'), 'Nouvelle entreprise'));
    return [el('h2', {}, d.entreprises.length + (d.entreprises.length > 1 ? ' entreprises' : ' entreprise')), el('div', { class: 'va-grid' }, d.entreprises.map(card), add)];
  }

  // ----- Administration : personnes -----
  async function pagePersonnes() {
    setTitle('Personnes');
    const [p, e] = await Promise.all([api.personnes(), api.ents()]);
    const ents = new Map(e.entreprises.map((x) => [x.id, x]));
    const all = p.comptes;
    const box = el('div', {});
    const search = el('input', { class: 'va-input', type: 'search', placeholder: 'Rechercher un nom, un e-mail, une entreprise', 'aria-label': 'Rechercher' });
    const filt = { v: 'tous' };
    const seg = el('div', { class: 'va-seg', role: 'group', 'aria-label': 'Filtrer' });
    const draw = () => {
      const q = search.value.trim().toLowerCase();
      const list = all.filter((x) => (filt.v === 'tous' || (filt.v === 'gerants' ? x.role !== 'membre' : x.statut !== 'valide' || x.doitChanger))
        && (!q || [x.nom, x.email, x.identifiant, ents.get(x.entreprise)?.nom].join(' ').toLowerCase().includes(q)));
      box.replaceChildren(peopleTable(list, render, { showEnt: ents }));
    };
    for (const [v, t] of [['tous', 'Tout le monde'], ['gerants', 'Gérants'], ['attention', 'À suivre']]) {
      const b = el('button', { type: 'button', 'aria-pressed': String(v === filt.v), onclick: () => { filt.v = v; for (const x of seg.children) x.setAttribute('aria-pressed', String(x === b)); draw(); } }, t);
      seg.append(b);
    }
    search.oninput = draw;
    draw();
    const addBtn = btn([icon('plus'), 'Ajouter une personne'], async () => {
      const v = await formBox('Ajouter une personne', 'Volum crée un mot de passe provisoire que tu lui donneras.', [
        { id: 'nom', label: 'Nom et prénom', required: true, placeholder: 'Léa Martin' },
        { id: 'email', label: 'E-mail', type: 'email', required: true, placeholder: 'lea@entreprise.fr', note: 'Obligatoire : elle s\'en sert pour se connecter.' },
        { id: 'entreprise', label: 'Entreprise', value: S.me.entreprise, options: e.entreprises.map((x) => [x.id, x.nom]) },
        { id: 'role', label: 'Rôle', value: 'membre', options: [['membre', 'Membre'], ['gerant', 'Gérant de l\'entreprise']] }], 'Ajouter', (x) => api.addPerson(x));
      if (v) { await showSecret(v.compte, v.motDePasse); render(); }
    }, 'primary');
    return [el('h2', {}, el('span', { class: 'va-search' }, icon('search'), search), el('span', { class: 'grow' }), addBtn),
      el('div', { style: { margin: '0 0 10px' } }, seg), box];
  }

  // ----- Administration : activité -----
  async function pageActivite() {
    setTitle('Activité');
    const d = await api.activite();
    const out = el('div', { class: 'va-card va-timeline' });
    let last = '';
    for (const a of d.activite) {
      const k = a.date ? dayKey(a.date) : '';
      if (k !== last) { out.append(el('div', { class: 'day' }, k)); last = k; }
      out.append(el('div', { class: 'ev' }, el('span', { class: 'h' }, a.date ? new Date(a.date).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) : ''), el('span', { class: 'x' }, a.message)));
    }
    if (!d.activite.length) out.append(el('div', { class: 'va-empty' }, 'Rien pour l\'instant.'));
    return [el('h2', {}, 'Les 60 derniers changements dans le cloud'), out];
  }

  drawSide();
  render();
  return {
    go: (page, param) => go(page, param, true),
    refresh: render,
    setAccount: (compte, entreprise) => updateMe(compte, entreprise),
  };
}
