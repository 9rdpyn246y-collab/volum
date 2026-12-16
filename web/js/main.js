// Volum web — l'app : intro, accueil, éditeur (outils, réglages, plan 2D, vue 3D), fichiers, mises à jour.
import { editor, Store, newProject, importProject, exportProject } from './editor.js';
import { PlanCanvas, drawThumb } from './plan.js';
import { playIntro } from './intro.js';
import {
  P, add, mul, dist, wallLength, wallDir, wallPoint, ITEM_KINDS, PLAN_TYPES, findRooms, fmtCm, fmtArea, splitWall, deleteWall, makePlan, addRectangle, uid, bounds, roomFloorId, setRoomFloor,
} from './model.js';
import * as Cat from './catalog.js';
import { newVersion, switchVersion, deleteCurrentVersion, straighten, wallNormal, makeWall, makeItem as makeItemFor } from './model.js';
import * as Video from './video.js';
import { buildPrompt, aiLink, AIS, currentAI, setAI, parseActions, applyActions, runAction, SCAN_QUESTION } from './claude.js';
import * as Keys from './aikeys.js';
import { describe as describeChanges, USER, VOLUM, aiAuthor } from './journal.js';
import { mountAbout } from './about.js';
import * as Cloud from './cloud.js';
import * as Admin from './admin.js';
import * as Elec from './electric.js';
import * as Sym from './symbols.js';
import * as Bld from './building.js';
import * as Lib from './library.js';
import * as Struct from './structure.js';
import * as Doors from './doors.js';
import * as Lights from './lights.js';
import * as Win from './windows.js';
import { fittingName } from './fittings.js';
import * as Ter from './terrain.js';
import * as Pre from './precise.js';
import * as Move3D from './move3d.js';
import { checkNorms, completeNorms, usageOf, setUsage, spotGrid, roomCenter, USAGES, isSpot, makeSpot, pointIn as pointInPoly } from './norms.js';

const $ = (s, el = document) => el.querySelector(s);
const h = (tag, attrs = {}, ...kids) => {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (k === 'class') e.className = v;
    else if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
    else if (v === true) e.setAttribute(k, '');
    else if (v !== false && v != null) e.setAttribute(k, v);
  }
  for (const c of kids.flat()) if (c != null && c !== false) e.append(c instanceof Node ? c : document.createTextNode(c));
  // v1.35 : un bouton sans texte a quand même un nom pour VoiceOver (celui de sa bulle d'aide)
  if (!e.hasAttribute('aria-label') && (attrs['data-tip'] || attrs.title) && !e.textContent.trim()) { e.setAttribute('aria-label', attrs['data-tip'] || attrs.title); if (attrs['data-tip']) e.dataset.ariaAuto = '1'; }
  return e;
};
// boutons écrits dans index.html : même règle ; et le nom suit la bulle quand elle change
function labelTips(root = document) {
  for (const el of root.querySelectorAll('[data-tip]')) if (!el.textContent.trim() || el.dataset.ariaAuto) { el.setAttribute('aria-label', el.dataset.tip); el.dataset.ariaAuto = '1'; }
}
labelTips();
new MutationObserver((ms) => { for (const m of ms) if (m.attributeName === 'data-tip' && m.target.dataset.ariaAuto) m.target.setAttribute('aria-label', m.target.dataset.tip); })
  .observe(document.body, { subtree: true, attributes: true, attributeFilter: ['data-tip'] });
const svg = (inner) => { const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'); s.setAttribute('viewBox', '0 0 24 24'); s.innerHTML = inner; return s; };

// ---------- icônes ----------
const ICONS = {
  select: '<path d="M5 3l14 8-6 1.5L10 19z"/>',
  room: '<rect x="4" y="5" width="16" height="14" rx="1"/><path d="M4 9h3M17 19v-3"/>',
  wall: '<path d="M4 20l3.5-1L19 7.5 16.5 5 5 16.5z"/><path d="M14.5 7l2.5 2.5"/>',
  door: '<path d="M5 20h14M7 20V4h7v16"/><path d="M14 4l4 2v14"/><circle cx="12" cy="12.5" r=".6"/>',
  window: '<rect x="4" y="4" width="16" height="16" rx="1"/><path d="M12 4v16M4 12h16"/>',
  outlet: '<rect x="4" y="4" width="16" height="16" rx="4"/><circle cx="9.5" cy="12" r="1"/><circle cx="14.5" cy="12" r="1"/>',
  lightSwitch: '<rect x="6" y="3" width="12" height="18" rx="3"/><rect x="9.5" y="7" width="5" height="10" rx="1.5"/><path d="M9.5 12h5"/>',
  arc: '<path d="M4 19a15 15 0 0 1 15-15"/><circle cx="4" cy="19" r="1.6"/><circle cx="19" cy="4" r="1.6"/>',
  guide: '<path d="M2 20 22 4" stroke-dasharray="4 2 1 2"/><path d="M8 4v16" stroke-dasharray="4 2 1 2"/>',
  measure: '<path d="M3 15.5 15.5 3 21 8.5 8.5 21z"/><path d="M7 12l2 2M10 9l2 2M13 6l2 2"/>',
  lamp: '<path d="M9 18h6M10 21h4M12 3a6 6 0 0 0-3.5 10.9c.6.5 1 1.2 1 2.1h5c0-.9.4-1.6 1-2.1A6 6 0 0 0 12 3z"/>',
  furniture: '<path d="M4 11V8a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v3"/><path d="M3 11h18v5H3zM5 16v3M19 16v3"/>',
  trash: '<path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13"/>',
  piece: '<rect x="4" y="5" width="16" height="14" rx="1"/><path d="M4 12h5M15 19v-4"/>',
  maison: '<path d="M3 11 12 4l9 7"/><path d="M5 10v10h14V10"/><path d="M10 20v-5h4v5"/>',
  exterieur: '<path d="M12 3l5 8h-3l4 6H6l4-6H7z"/><path d="M12 17v4"/>',
  import: '<path d="M12 4v11M7 10l5 5 5-5M5 20h14"/>',
};

Cat.setPhotoSource(() => editor.project?.textures);
let fullWarned = false;
addEventListener('volum-plein', () => {
  if (fullWarned) return; fullWarned = true;
  dialog('Mémoire du navigateur pleine', 'Le projet est trop gros pour être gardé dans le navigateur (photos). Enregistre-le en fichier .volum (menu ⋯ → Enregistrer), ou retire une matière photo.', [], 'OK');
});

const TOOLS = [
  { id: 'select', label: 'Sélection', key: 'V' },
  { id: 'room', label: 'Pièce (rectangle)', key: 'N' },
  { id: 'wall', label: 'Crayon (mur par mur)', key: 'M' },
  { id: 'door', label: 'Porte', key: 'P' },
  { id: 'window', label: 'Fenêtre', key: 'F' },
  { id: 'outlet', label: 'Prise', key: 'E' },
  { id: 'lightSwitch', label: 'Interrupteur', key: 'I' },
  { id: 'lamp', label: 'Lampe', key: 'L' },
  { id: 'arc', label: 'Arc (mur courbe)', key: 'A' },
  { id: 'guide', label: 'Ligne de construction', key: 'C' },
  { id: 'measure', label: 'Mètre (mesurer)', key: 'T' },
  { id: 'furniture', label: 'Meubles', key: 'B' },
];

const HINTS = {
  room: 'Fais glisser pour tracer une pièce rectangulaire.',
  wall: 'Clique chaque coin, double-clic ou Échap pour finir. Tape <b>350</b>, <b>350&lt;30</b> (angle) ou <b>120;-40</b> puis <b>Entrée</b>.',
  arc: 'Arc : clique le départ, puis l\'arrivée, puis un point du milieu de la courbe. Le mur courbe est fait de petits murs droits.',
  guide: 'Ligne de construction : clique deux points. Les murs s\'accrochent aux lignes et à leurs croisements. Elles ne s\'impriment pas.',
  door: 'Clique sur un mur pour poser une porte.',
  window: 'Clique sur un mur pour poser une fenêtre.',
  outlet: 'Clique sur un mur, du côté où tu veux la prise.',
  lightSwitch: 'Clique sur un mur, du côté où tu veux l\'interrupteur.',
  lamp: 'Clique où tu veux la lampe au plafond.',
  measure: 'Mètre : fais glisser d\'un point à un autre. Il s\'accroche aux coins des murs.',
  furniture: 'Clique sur le plan pour poser le meuble.',
};

let VERSION = { version: '', sha: '' };
let plan2d, scene3d, view = localStorage.getItem('volum.view') || 'split';

// ---------- bulles d'aide ----------
const tip = h('div', { class: 'tip', hidden: true });
document.body.append(tip);
document.addEventListener('pointerover', (e) => {
  const t = e.target.closest?.('[data-tip]');
  if (!t || e.pointerType === 'touch') { tip.hidden = true; return; }
  tip.innerHTML = '';
  tip.append(t.dataset.tip);
  if (t.dataset.key) tip.append(h('kbd', {}, t.dataset.key));
  tip.hidden = false;
  const r = t.getBoundingClientRect();
  const tw = tip.offsetWidth;
  tip.style.left = Math.max(6, Math.min(innerWidth - tw - 6, r.left + r.width / 2 - tw / 2)) + 'px';
  tip.style.top = r.bottom + 6 + 'px';
});
document.addEventListener('pointerdown', () => { tip.hidden = true; });
document.addEventListener('focusin', (e) => {
  const t = e.target.closest?.('[data-tip]');
  if (!t || !t.matches(':focus-visible')) { tip.hidden = true; return; }
  tip.innerHTML = ''; tip.append(t.dataset.tip); if (t.dataset.key) tip.append(h('kbd', {}, t.dataset.key)); tip.hidden = false;
  const r = t.getBoundingClientRect(), tw = tip.offsetWidth;
  tip.style.left = Math.max(6, Math.min(innerWidth - tw - 6, r.left + r.width / 2 - tw / 2)) + 'px'; tip.style.top = r.bottom + 6 + 'px';
});
document.addEventListener('focusout', () => { tip.hidden = true; });

// ---------- boîte de dialogue ----------
function dialog(title, text, fields, okLabel = 'OK', extra = []) {
  return new Promise((resolve) => {
    const back = $('#dialog');
    back.innerHTML = '';
    const inputs = {};
    const box = h('form', { class: 'dialog' }, h('h3', {}, title), text ? h('p', {}, text) : null);
    for (const f of fields) {
      let input;
      if (f.type === 'section') { box.append(h('div', { class: 'lbl' }, f.label)); continue; }
      if (f.type === 'checkbox') {
        input = h('input', { type: 'checkbox', checked: !!f.value }); inputs[f.id] = input;
        box.append(h('label', { class: 'check' }, input, ' ', f.label)); continue;
      }
      if (f.type === 'select') input = h('select', {}, f.options.map(([v, l]) => h('option', { value: v, selected: v === f.value }, l)));
      else input = h('input', { type: f.type || 'text', value: f.value ?? '', min: f.min, step: f.step || 'any', ...(f.placeholder ? { placeholder: f.placeholder } : {}) });
      inputs[f.id] = input;
      box.append(h('div', { class: 'field' }, h('label', {}, f.label),
        f.type === 'select' ? input : h('div', { class: 'num' }, input, f.unit ? h('span', { class: 'unit' }, f.unit) : null)));
    }
    const close = (v) => { back.hidden = true; back.innerHTML = ''; resolve(v); };
    box.append(h('div', { class: 'actions' },
      h('button', { type: 'button', class: 'btn', onclick: () => close(null) }, 'Annuler'),
      ...extra.map((l) => h('button', { type: 'button', class: 'btn', onclick: () => close(l) }, l)),
      h('button', { type: 'submit', class: 'btn primary' }, okLabel)));
    box.addEventListener('submit', (e) => {
      e.preventDefault();
      const out = {};
      for (const f of fields) if (f.type !== 'section') out[f.id] = f.type === 'checkbox' ? inputs[f.id].checked : f.type === 'number' ? parseFloat(String(inputs[f.id].value).replace(',', '.')) : inputs[f.id].value;
      close(out);
    });
    back.onclick = (e) => { if (e.target === back) close(null); };
    back.append(box);
    back.hidden = false;
    const first = box.querySelector('input:not([type=checkbox]),select'); if (first) { first.focus(); first.select?.(); }
  });
}
const confirmBox = (title, text, ok) => dialog(title, text, [], ok).then((v) => !!v);

// ---------- accueil ----------
function showHome() {
  $('#app').hidden = true;
  $('#home').hidden = false;
  editor.project = null;
  const nc = $('#new-cards'); nc.innerHTML = '';
  const kinds = [
    ['piece', 'Une pièce', 'Ta chambre, un salon…'],
    ['maison', 'Maison complète', 'Plusieurs pièces, murs épais'],
    ['exterieur', 'Extérieur', 'Jardin, terrasse, clôtures'],
  ];
  for (const [type, name, meta] of kinds) {
    nc.append(h('button', { class: 'card', onclick: () => startNew(type) },
      h('div', { class: 'art' }, svg(ICONS[type])),
      h('div', { class: 'body' }, h('div', { class: 'name' }, name), h('div', { class: 'meta' }, meta))));
  }
  nc.append(h('button', { class: 'card', onclick: () => $('#file-input').click() },
    h('div', { class: 'art' }, svg(ICONS.import)),
    h('div', { class: 'body' }, h('div', { class: 'name' }, 'Ouvrir un fichier'), h('div', { class: 'meta' }, 'Projet .volum de l\'app Mac ou du web'))));

  const rc = $('#recent-cards'); rc.innerHTML = '';
  const list = Store.list();
  if (!list.length) rc.append(h('div', { class: 'empty' }, 'Pas encore de projet. Commence un plan ci-dessus.'));
  for (const it of list) {
    const p = Store.load(it.id); if (!p) continue;
    const cv = h('canvas', { class: 'thumb' });
    const card = h('div', { class: 'card', role: 'button', tabindex: 0, onclick: () => openProject(p) },
      cv,
      h('div', { class: 'body' }, h('div', { class: 'name' }, p.name),
        h('div', { class: 'meta' }, `${p.plans.length ? p.plans.length + ' plan' + (p.plans.length > 1 ? 's' : '') : 'Pas encore de plan'} · ${new Date(p.updated).toLocaleDateString('fr-FR', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' })}`)),
      h('button', { class: 'del', 'data-tip': 'Supprimer', onclick: async (e) => {
        e.stopPropagation();
        if (await confirmBox('Supprimer « ' + p.name + ' » ?', 'Le projet sera effacé de ce navigateur.' + (Cloud.connected() && it.cloudName ? ' Sa copie reste dans ton cloud (tu la retrouves plus bas, dans « Dans le cloud »).' : ''), 'Supprimer')) { Store.remove(p.id); showHome(); }
      } }, svg(ICONS.trash)));
    rc.append(card);
    requestAnimationFrame(() => drawThumb(cv, p.plans[0]));
  }
  refreshHomeCloud();
  $('#home-foot').replaceChildren(Cloud.connected()
    ? 'Tes projets restent dans ce navigateur et une copie part dans ton cloud Volum après chaque modification.  ·  '
    : 'Tes projets restent dans ce navigateur. Pour les retrouver partout et ne jamais les perdre : connecte-toi à ton compte Volum (en haut à droite), ou menu ⋯ → Enregistrer en .volum.  ·  ',
    h('button', { class: 'link-btn', onclick: () => showAbout() }, 'À propos de Volum' + (VERSION.version ? ' v' + VERSION.version : '')));
}

// ---------- compte et cloud (v1.53 ; entreprises, partage et administration en v1.55) ----------
const initials = (c) => (c?.nom || c?.identifiant || '?').split(/\s+/).map((w) => w[0]).join('').slice(0, 2).toUpperCase();
const CLOUD_ICON = '<path d="M7 18h10a4 4 0 0 0 .6-7.95A6 6 0 0 0 6.1 9.1 4.5 4.5 0 0 0 7 18Z"/>';
const SHARE_ICON = '<circle cx="18" cy="5" r="2.5"/><circle cx="6" cy="12" r="2.5"/><circle cx="18" cy="19" r="2.5"/><path d="m8.2 10.8 7.6-4.4M8.2 13.2l7.6 4.4"/>';
const fmtSize = (n) => (n > 1e6 ? (n / 1e6).toFixed(1).replace('.', ',') + ' Mo' : Math.max(1, Math.round(n / 1e3)) + ' ko');
const logoURL = (e) => (e?.logo ? `${Cloud.base()}/entreprises/${encodeURIComponent(e.id)}/logo?v=${e.logo}` : '');

function refreshAccountButtons() {
  const b = $('#home-account');
  b.hidden = !Cloud.available();
  const c = Cloud.connected() ? Cloud.account() : null;
  const logo = c && logoURL(Cloud.company());
  b.replaceChildren(...(c ? [logo ? h('img', { class: 'avatar logo', src: logo, alt: '' }) : h('span', { class: 'avatar', 'aria-hidden': 'true' }, initials(c)), c.nom] : [svg(CLOUD_ICON), 'Se connecter']));
  b.onclick = () => showAccount();
  const cb = $('#btn-cloud');
  cb.hidden = !Cloud.available();
  cb.dataset.etat = Cloud.connected() ? Cloud.state.status : 'off';
  cb.dataset.tip = Cloud.statusText();
}

/** Accueil : les projets du cloud qui ne sont pas dans ce navigateur, et ceux que des collègues partagent avec moi. */
async function refreshHomeCloud() {
  refreshAccountButtons();
  Cloud.flush();   // ce qui attendait part tout de suite quand on revient à l'accueil
  const sec = $('#cloud-section');
  if (!Cloud.connected() || Cloud.mustChange()) { sec.hidden = true; return; }
  let list;
  try { list = await Cloud.listProjects(); } catch (e) { sec.hidden = false; $('#cloud-note').hidden = false; $('#cloud-note').textContent = e.message; $('#cloud-cards').innerHTML = ''; return; }
  if ($('#home').hidden) return;
  const local = Store.list();
  const here = new Set(local.filter((x) => !Cloud.isShared(x)).map((x) => x.cloudName).filter(Boolean));
  const only = list.filter((c) => !here.has(c.nom));
  const shared = Cloud.state.sharedList;
  sec.hidden = !only.length && !shared.length;
  $('#cloud-note').textContent = only.length ? 'Ces projets sont dans ton cloud mais pas dans ce navigateur. Clique pour les ouvrir ici.' : '';
  for (const e of [sec.querySelector(':scope > h2'), $('#cloud-note'), $('#cloud-cards')]) if (e) e.hidden = !only.length;
  const cc = $('#cloud-cards'); cc.innerHTML = '';
  for (const c of only) {
    cc.append(h('div', { class: 'card', role: 'button', tabindex: 0, onclick: () => openFromCloud(c.nom) },
      h('div', { class: 'art cloud-art' }, svg(CLOUD_ICON)),
      h('div', { class: 'body' }, h('div', { class: 'name' }, c.nom), h('div', { class: 'meta' }, 'Dans le cloud · ' + fmtSize(c.taille || 0))),
      h('button', { class: 'del', 'data-tip': 'Supprimer du cloud', onclick: async (e) => {
        e.stopPropagation();
        if (!(await confirmBox('Supprimer « ' + c.nom + ' » du cloud ?', 'Le projet sera retiré de ton cloud Volum (une copie reste dans l\'historique, Marc peut la retrouver).', 'Supprimer'))) return;
        try { await Cloud.deleteProject(c.nom); } catch (err) { await dialog('Suppression impossible', err.message, [], 'OK'); }
        refreshHomeCloud();
      } }, svg(ICONS.trash))));
  }
  // v1.55 : partagés avec moi
  let ss = $('#shared-section');
  if (!ss) { ss = h('div', { id: 'shared-section' }, h('h2', {}, 'Partagés avec moi'), h('div', { class: 'cards', id: 'shared-cards' })); sec.append(ss); }
  ss.hidden = !shared.length;
  const sc = $('#shared-cards'); sc.innerHTML = '';
  for (const c of shared) {
    sc.append(h('div', { class: 'card', role: 'button', tabindex: 0, onclick: () => openFromCloud(c.nom, c.proprio) },
      h('div', { class: 'art cloud-art' }, svg(SHARE_ICON)),
      h('div', { class: 'body' }, h('div', { class: 'name' }, c.nom), h('div', { class: 'meta' }, `${c.nomProprio} · ${c.droit === 'modifier' ? 'Tu peux modifier' : 'Lecture seule'}`))));
  }
}

/** Ouvre un projet du cloud (le mien, ou celui d'un collègue : `proprio`). */
async function openFromCloud(nom, proprio = null) {
  const me = Cloud.account()?.identifiant;
  const owner = proprio && proprio !== me ? proprio : null;
  const local = Store.list().find((x) => x.cloudName === nom && (x.cloudOwner || null) === owner);
  if (local && !owner) { const p = Store.load(local.id); if (p) { openProject(p); return; } }
  try {
    const { json, droit } = await Cloud.downloadProject(nom, owner);
    const p = importProject(json, nom);
    if (local) p.id = local.id;   // même projet : on remplace la copie de ce navigateur par celle du cloud
    p.cloudName = nom;
    if (owner) { p.cloudOwner = owner; p.cloudRight = droit; }
    await openProject(p);
    if (owner && droit !== 'modifier') setTimeout(() => dialog('Projet en lecture seule', 'Ce projet est partagé avec toi pour le voir. Tes changements restent dans ce navigateur et ne partent pas dans le cloud.', [], 'OK'), 300);
  } catch (e) {
    await dialog('Ouverture impossible', e.message || String(e), [], 'OK');
  }
}

/** Le chef de projet a renommé un projet du cloud : la copie de ce navigateur suit. */
function cloudRenamed(proprio, oldName, newName) {
  const me = Cloud.account()?.identifiant;
  const owner = proprio && proprio !== me ? proprio : null;
  for (const it of Store.list()) {
    if (it.cloudName !== oldName || (it.cloudOwner || null) !== owner) continue;
    const p = Store.load(it.id); if (!p) continue;
    p.name = newName; p.cloudName = newName;
    Store.save(p);
    if (editor.project?.id === p.id) { editor.project.name = newName; editor.project.cloudName = newName; }
  }
}

let accountPage = null;   // les pages du compte (web/js/admin.js), en plein écran
let tempPassword = '';    // le mot de passe provisoire tapé à la connexion, pour ne pas le redemander

/** Mon compte : se connecter, choisir son mot de passe, puis profil, projets, entreprise et administration. */
function showAccount(page = 'profil', param = null) {
  if (Cloud.connected() && !Cloud.mustChange()) { openAccountPage(page, param); return; }
  const back = $('#dialog'); back.innerHTML = '';
  const box = h('div', { class: 'dialog acct', role: 'dialog', 'aria-label': 'Mon compte Volum' });
  const close = () => { back.hidden = true; back.innerHTML = ''; removeEventListener('keydown', onKey, true); refreshAccountButtons(); if (!$('#home').hidden) showHome(); };
  const onKey = (e) => { if (e.key === 'Escape') { e.stopPropagation(); close(); } };
  back.onclick = (e) => { if (e.target === back) close(); };
  addEventListener('keydown', onKey, true);
  back.append(box); back.hidden = false;
  const msg = h('p', { class: 'acct-msg', role: 'status' });
  const say = (t, ok = false) => { msg.textContent = t; msg.classList.toggle('ok', ok); };
  const field = (label, attrs) => { const i = h('input', attrs); return [i, h('div', { class: 'field' }, h('label', {}, label), h('div', { class: 'num', style: 'width:100%' }, i))]; };
  const actions = (...btns) => h('div', { class: 'actions' }, ...btns);
  const closeBtn = h('button', { type: 'button', class: 'btn', onclick: close }, 'Fermer');

  if (!Cloud.available()) {
    box.append(h('h3', {}, 'Comptes Volum'), h('p', {}, 'Les comptes et le cloud arrivent bientôt. En attendant, tes projets restent dans ce navigateur : pense à les enregistrer en .volum (menu ⋯).'), actions(closeBtn));
    return;
  }

  // première connexion avec un mot de passe provisoire : on choisit le sien
  if (Cloud.connected() && Cloud.mustChange()) {
    const c = Cloud.account();
    const form = h('form', {});
    const [old, oldF] = field('Mot de passe provisoire', { type: 'password', autocomplete: 'current-password', required: true });
    const [pw, pwF] = field('Ton mot de passe (8 caractères ou plus)', { type: 'password', autocomplete: 'new-password', required: true, minlength: 8 });
    const [pw2, pw2F] = field('Encore une fois', { type: 'password', autocomplete: 'new-password', required: true });
    old.value = tempPassword;
    form.append(...(tempPassword ? [] : [oldF]), pwF, pw2F, msg, actions(h('button', { type: 'button', class: 'btn', onclick: () => { Cloud.logOut(); close(); } }, 'Annuler'), h('button', { type: 'submit', class: 'btn primary' }, 'Continuer')));
    form.onsubmit = async (e) => {
      e.preventDefault();
      if (pw.value !== pw2.value) { say('Les deux mots de passe ne sont pas pareils.'); return; }
      say('Enregistrement…', true);
      try { await Cloud.changePassword(old.value, pw.value); tempPassword = ''; close(); openAccountPage('profil'); }
      catch (err) { say(err.message); }
    };
    box.append(h('h3', {}, 'Bienvenue, ' + (c.nom || '').split(' ')[0]), h('p', {}, 'Choisis ton mot de passe : il remplace le mot de passe provisoire donné par ton gérant.'), form);
    requestAnimationFrame(() => form.querySelector('input')?.focus());
    return;
  }

  box.append(h('h3', {}, 'Mon compte Volum'), h('p', {}, 'Avec un compte, chaque projet est gardé dans ce navigateur et dans ton cloud Volum : tu le retrouves sur un autre ordinateur, sur le Mac, et tu peux le partager avec ton équipe.'));
  const form = h('form', {});
  const [id, idF] = field('E-mail', { type: 'text', inputmode: 'email', autocomplete: 'username', autocapitalize: 'none', spellcheck: 'false', required: true, placeholder: 'prenom@entreprise.fr' });
  const [pw, pwF] = field('Mot de passe', { type: 'password', autocomplete: 'current-password', required: true });
  form.append(idF, pwF, h('p', { class: 'muted small' }, 'Pas encore de compte ? C\'est ton gérant qui le crée : il te donne un mot de passe provisoire.'), msg,
    actions(closeBtn, h('button', { type: 'submit', class: 'btn primary' }, 'Se connecter')));
  form.onsubmit = async (e) => {
    e.preventDefault(); say('Connexion…', true);
    try {
      const c = await Cloud.logIn(id.value.trim(), pw.value);
      if (c.doitChanger) { tempPassword = pw.value; showAccount(); return; }
      close(); openAccountPage('profil');
    } catch (err) { say(err.message); }
  };
  box.append(form);
  requestAnimationFrame(() => id.focus());
}

function openAccountPage(page = 'profil', param = null) {
  let root = $('#account-page');
  if (!root) { root = h('div', { id: 'account-page', class: 'account-page', role: 'dialog', 'aria-modal': 'true', 'aria-label': 'Mon compte Volum' }); document.body.append(root); }
  const close = () => {
    root.hidden = true; root.innerHTML = ''; accountPage = null;
    removeEventListener('keydown', onKey, true);
    refreshAccountButtons(); if (!$('#home').hidden) showHome();
  };
  const onKey = (e) => { if (e.key === 'Escape' && !root.querySelector('.va-modal-back')) { e.stopPropagation(); close(); } };
  addEventListener('keydown', onKey, true);
  root.hidden = false;
  accountPage = Admin.mountAccountPage(root, {
    api: Admin.makeApi(Cloud.base(), Cloud.token, () => { Cloud.logOut(); close(); }),
    me: Cloud.account(), entreprise: Cloud.company(), page, fiche: param,
    closeLabel: 'OK',
    onClose: close,
    onLogout: () => { Cloud.logOut(); close(); },
    onAccount: (compte, entreprise) => Cloud.storeAccount(compte, entreprise),
    cloudText: () => Cloud.statusText(),
    onSync: async () => { await Cloud.syncAll(); await Cloud.flush(); return Cloud.state.status === 'erreur' ? Cloud.state.error : 'Tout est dans le cloud'; },
    onOpenProject: async (proprio, nom) => { close(); if (await leaveProject()) openFromCloud(nom, proprio); },
    onRenamed: cloudRenamed,
  });
  Cloud.refreshAccount().then(() => accountPage?.setAccount(Cloud.account(), Cloud.company())).catch(() => {});
}

/** Menu du projet : sa fiche dans le cloud (chef de projet, client, échéance, statut) et son partage. */
function showProjectFiche() {
  const p = editor.project;
  if (!Cloud.connected()) { showAccount(); return; }
  if (!p?.cloudName) { dialog('Pas encore dans le cloud', 'Ce projet part dans ton cloud quelques secondes après son enregistrement. Enregistre-le (⌘ S), puis réessaie.', [], 'OK'); Cloud.flush(); return; }
  showAccount('fiche', { proprio: p.cloudOwner || Cloud.account().identifiant, nom: p.cloudName });
}

/** Ouvre un projet. S'il n'a aucun plan (fichier .volum vide, projet abîmé…), il est gardé
 *  et on propose tout de suite d'y créer le premier plan, au lieu de refuser de l'ouvrir. */
async function openProject(p) {
  if (p.plans?.length) { editor.open(p); return; }
  p.plans = [];
  Store.save(p);
  const r = await dialog('« ' + p.name + ' » n\'a pas encore de plan',
    'Ajoute un plan pour commencer. Pour reprendre un plan enregistré, ouvre plutôt son fichier .volum (Ouvrir un fichier).', [
      { id: 'name', label: 'Nom', value: p.name },
      { id: 'type', label: 'Type', type: 'select', value: 'piece', options: Object.entries(PLAN_TYPES).map(([k, v]) => [k, v.label]) },
      { id: 'w', label: 'Largeur', type: 'number', value: 350, unit: 'cm', min: 50 },
      { id: 'd', label: 'Longueur', type: 'number', value: 300, unit: 'cm', min: 50 },
    ], 'Créer le plan');
  if (!r) { if (!editor.project) showHome(); return; }   // reste dans la liste des projets
  const pl = makePlan(r.name || 'Ma pièce', r.type);
  if (r.type !== 'maison' && r.w > 0 && r.d > 0) addRectangle(pl, r.w, r.d);
  p.plans.push(pl);
  editor.open(p);
}

async function startNew(type) {
  const fields = [{ id: 'name', label: 'Nom', value: type === 'piece' ? 'Ma chambre' : type === 'maison' ? 'Ma maison' : 'Mon jardin' }];
  if (type !== 'maison') {
    fields.push({ id: 'w', label: 'Largeur', type: 'number', value: type === 'piece' ? 350 : 1000, unit: 'cm', min: 50 });
    fields.push({ id: 'd', label: 'Longueur', type: 'number', value: type === 'piece' ? 300 : 800, unit: 'cm', min: 50 });
  }
  const text = type === 'maison' ? 'Tu dessineras les pièces avec l\'outil Pièce ou le crayon.' : 'Une pièce de ces dimensions est posée pour commencer. Tu pourras tout changer.';
  const r = await dialog('Nouveau plan : ' + PLAN_TYPES[type].label.toLowerCase(), text, fields, 'Créer');
  if (!r) return;
  const rect = type !== 'maison' && r.w > 0 && r.d > 0 ? { w: r.w, d: r.d } : null;
  const p = newProject(r.name || 'Projet', type, rect);
  p.plans[0].name = r.name || p.plans[0].name;
  editor.open(p);
}

// ---------- éditeur ----------
function buildTools() {
  const nav = $('#tools'); nav.innerHTML = '';
  const GROUP_START = new Set(['room', 'outlet', 'arc', 'furniture']); // dessin | électricité | précision | meubles
  for (const t of TOOLS) {
    if (GROUP_START.has(t.id)) nav.append(h('span', { class: 'tool-gap', 'aria-hidden': 'true' }));
    nav.append(h('button', { class: 'icon-btn', 'data-tool': t.id, 'data-tip': t.label, 'data-key': t.key, onclick: (e) => pickTool(t.id, e.currentTarget) }, svg(ICONS[t.id])));
  }
}
function pickTool(id, anchor) {
  if (id === 'furniture') { openFurniture(anchor || $('[data-tool=furniture]')); return; }
  closeFurniture();
  editor.placingSymbol = null;
  if (id !== 'select') editor.select(null);
  if (plan2d) { plan2d.guideA = null; plan2d.arcPts = null; }
  editor.setTool(id);
}

// mots en plus pour la recherche des meubles (v1.60) : « frigo » trouve « Réfrigérateur »…
const FIND_WORDS = { fridge: 'frigo refrigerateur', toilet: 'toilettes', sink: 'evier lavabo vasque', bed: 'lit couchage', sofa: 'canape sofa', shelf: 'etagere rangement',
  cabinet: 'meuble rangement', bathtub: 'bain', shower: 'douche', table: 'table', desk: 'bureau', chair: 'chaise siege', armchair: 'fauteuil siege', rug: 'tapis', tree: 'jardin plante' };
function openFurniture(anchor) {
  const pop = $('#furniture-pop');
  if (!pop.hidden) { closeFurniture(); return; }
  pop.innerHTML = '';
  const cats = Cat.CUSTOM.length ? [Lib.CATEGORY, ...Cat.CATEGORIES] : Cat.CATEGORIES;
  // recherche (v1.60) : le catalogue est grand, on filtre en tapant (« lit », « frigo »…)
  const norm = (t) => t.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  const search = h('input', { type: 'search', class: 'pop-search', placeholder: 'Rechercher un meuble, une prise…', 'aria-label': 'Rechercher',
    oninput: () => { const q = norm(search.value.trim()); for (const b of pop.querySelectorAll('[data-find]')) b.hidden = !!q && !b.dataset.find.includes(q);
      for (const g of pop.querySelectorAll('.cat, .fam')) { let n = g.nextElementSibling, any = false; while (n && !n.matches('.cat' + (g.matches('.fam') ? ', .fam' : ''))) { if (n.matches('[data-find]') && !n.hidden) any = true; n = n.nextElementSibling; } g.hidden = !!q && !any; } } });
  pop.append(search);
  for (const c of cats) {
    pop.append(h('div', { class: 'cat' }, c));
    let fam = null;
    for (const m of (c === Lib.CATEGORY ? Cat.CUSTOM : Cat.MODELS.filter((x) => x.category === c))) {
      if (m.family && m.family !== fam) { fam = m.family; pop.append(h('div', { class: 'fam' }, fam)); }
      pop.append(h('button', { 'data-find': norm(`${m.name} ${c} ${m.family || ''} ${FIND_WORDS[m.shape] || ''}`), onclick: () => { closeFurniture(); editor.placing = m; editor.select(null); editor.setTool('furniture'); editor.placing = m; updateHint(); } },
        m.name, h('span', {}, `${m.width} × ${m.depth} × ${m.height}`)));
    }
  }
  // symboles électriques normalisés (v1.30) : on pose une prise, une lampe ou une commande avec ce symbole
  pop.append(h('div', { class: 'cat' }, 'Symboles électriques'));
  for (const s of Sym.SYMBOLS) {
    const b = h('button', { class: 'sym', title: s.name, 'data-find': norm(`${s.name} ${s.group} symbole electrique`), onclick: () => placeSymbol(s) }, s.name, h('span', {}, s.group));
    b.insertAdjacentHTML('afterbegin', Sym.iconSVG(s.id, 22));
    pop.append(b);
  }
  const r = anchor.getBoundingClientRect();
  pop.hidden = false;
  setTimeout(() => search.focus(), 0);
  pop.style.top = r.bottom + 8 + 'px';
  pop.style.left = Math.max(8, Math.min(innerWidth - pop.offsetWidth - 8, r.left - 20)) + 'px';
}
function closeFurniture() { $('#furniture-pop').hidden = true; }
function placeSymbol(s) {
  closeFurniture(); editor.select(null);
  editor.setTool(s.kind); editor.placingSymbol = s; updateHint();
}
document.addEventListener('pointerdown', (e) => {
  if (!e.target.closest('#furniture-pop') && !e.target.closest('[data-tool=furniture]')) closeFurniture();
  if (!e.target.closest('.menu-wrap')) $('#menu').hidden = true;
});

function refreshToolbar() {
  for (const b of document.querySelectorAll('[data-tool]')) b.classList.toggle('on', b.dataset.tool === editor.tool);
  $('#btn-undo').disabled = !editor.undoStack.length;
  $('#btn-redo').disabled = !editor.redoStack.length;
}
function updateHint(typed) {
  const el = $('#hint');
  let txt = HINTS[editor.tool];
  if (editor.tool === 'furniture' && editor.placing) txt = `Clique sur le plan pour poser : <b>${editor.placing.name}</b>. Échap pour annuler.`;
  if (editor.linking) txt = 'Clique sur les lampes que cet interrupteur allume (re-clique pour enlever). <b>Échap</b> ou clic ailleurs pour finir.';
  if (editor.placingSymbol && editor.placingSymbol.kind === editor.tool) txt = `${editor.tool === 'lamp' ? 'Clique sur le plan' : 'Clique sur un mur'} pour poser : <b>${editor.placingSymbol.name}</b>. Échap pour arrêter.`;
  if (editor.tool === 'wall' && typed) txt = `${Pre.entryLabel(typed).replace('↵', '')} — <b>Entrée</b> pour valider`;
  el.innerHTML = txt || '';
  el.hidden = !txt || view === '3d';
}

function setView(v) {
  if (v === 'plan' && scene3d?.walking) { scene3d.stopWalk(); updateWalkBar(); }
  const was = view;
  view = v; localStorage.setItem('volum.view', v);
  // Les réglages de la 3D (heure du soleil) ne se voient qu'en vue 3D ; en revenant du plan, heure par défaut.
  if (was === 'plan' && v !== 'plan' && scene3d) { scene3d.setHour(15); const sl = document.querySelector('#sun-pop input'); if (sl) { sl.value = 15; sl.dispatchEvent(new Event('input')); } }
  document.body.classList.toggle('view-3d-only', v === '3d');
  $('.workspace').dataset.view = v;
  for (const b of document.querySelectorAll('#view-seg button')) b.classList.toggle('on', b.dataset.view === v);
  updateHint();
  ensure3D();
  scene3d?.setVisible(v !== 'plan');
  if (v !== 'plan') rebuild3D(true);
  requestAnimationFrame(() => { plan2d.resize(); });
}

let s3dPromise = null;
function ensure3D() {
  if (view === 'plan' || s3dPromise) return s3dPromise;
  s3dPromise = import('./scene3d.js').then(({ Scene3D }) => {
    scene3d = new Scene3D($('#view3d'));
    window.__volumScene3d = scene3d;   // pour les tests automatiques
    scene3d.setVisible(view !== 'plan');
    scene3d.onExit = () => toggleWalk();
    build3DBar();
    rebuild3D(true);
  }).catch((e) => { console.error(e); $('#view3d').append(h('p', { class: 'empty', style: 'padding:20px' }, 'La 3D ne peut pas s\'afficher sur ce navigateur (WebGL indisponible).')); });
  return s3dPromise;
}
// commandes de la 3D, discrètes dans le coin : personnage (visite façon Street View), soleil (heure), sortir
function hourText(h) { const hh = Math.floor(h), mm = Math.round((h - hh) * 60); return mm ? `${hh} h ${String(mm).padStart(2, '0')}` : `${hh} h`; }
const PERSON_SVG = '<svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor"><circle cx="12" cy="4.2" r="2.4"/><path d="M9.2 8h5.6c.9 0 1.6.7 1.6 1.6v5.2h-1.8V22h-2.1v-6h-1v6H9.4v-7.2H7.6V9.6C7.6 8.7 8.3 8 9.2 8z"/></svg>';
// v1.35 : icônes au trait comme le reste de l'interface (plus d'emoji), boutons « fab » qui suivent le mode sombre
const ICON3D = {
  sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
  brush: '<path d="M18.4 2.6a2 2 0 0 1 2.9 2.9L12 14.8 9.2 12z"/><path d="M9 12.5c-2.3 0-4 1.7-4 4 0 1.6-1 2.9-2.5 3.5 1 .6 2.4 1 3.9 1 3 0 5.1-2.2 5.1-5"/>',
  light: '<path d="M9 18h6M10 21h4"/><path d="M12 3a6 6 0 0 0-3.8 10.6c.6.5 1 1.3 1 2.1V16h5.6v-.3c0-.8.4-1.6 1-2.1A6 6 0 0 0 12 3z"/>',
  close: '<path d="M6 6l12 12M18 6 6 18"/>',
  move: '<path d="M12 3v18M3 12h18"/><path d="M9 6l3-3 3 3M9 18l3 3 3-3M6 9l-3 3 3 3M18 9l3 3-3 3"/>',
};
const icon3d = (k) => svg(ICON3D[k]);
let hintTimer = null, note3d = null;
function build3DBar() {
  const label = h('b', { style: 'font-variant-numeric:tabular-nums;min-width:44px;display:inline-block' }, hourText(scene3d.hour));
  const slider = h('input', { type: 'range', min: 6, max: 22, step: 0.25, value: scene3d.hour, style: 'width:150px',
    oninput: (e) => { const v = parseFloat(e.target.value); label.textContent = hourText(v); scene3d.setHour(v); } });
  const sunPop = h('div', { id: 'sun-pop', style: 'display:none;top:44px;gap:8px;align-items:center;white-space:nowrap', class: 'float-pop' },
    h('span', { class: 'small muted' }, '6 h'), slider, h('span', { class: 'small muted' }, '22 h'), label);
  const person = h('button', { id: 'btn-person', class: 'fab', style: 'cursor:grab;touch-action:none', 'aria-label': 'Visiter la pièce', title: 'Attrape le personnage et lâche-le dans la pièce pour la visiter' });
  person.innerHTML = PERSON_SVG;
  const sun = h('button', { id: 'btn-sun', class: 'fab', title: 'Heure du jour (lumière du soleil)', onclick: (e) => { e.stopPropagation(); sunPop.style.display = sunPop.style.display === 'flex' ? 'none' : 'flex'; } }, icon3d('sun'));
  const exit = h('button', { id: 'btn-walk-exit', class: 'fab', title: 'Sortir de la visite (Échap)', onclick: () => toggleWalk() }, icon3d('close'));
  const hint = h('div', { id: 'walk-hint', class: 'float-pop', style: 'right:48px;top:0;width:max-content;max-width:260px;border-radius:8px;padding:6px 9px;font-size:12px' });
  // pinceau (v1.32) : on choisit une couleur, puis on clique sur un mur, un sol, une prise, un meuble dans la 3D
  const brushPop = h('div', { id: 'brush-pop', class: 'float-pop', style: 'display:none;top:88px;width:270px;max-height:70vh;overflow:auto' });
  const brushBtn = h('button', { id: 'btn-brush', class: 'fab', title: 'Pinceau : personnaliser les couleurs (murs, sols, prises, meubles)', onclick: (e) => { e.stopPropagation(); if (brush) { setBrush(null); return; } fillBrushPop(); brushPop.style.display = brushPop.style.display === 'block' ? 'none' : 'block'; } }, icon3d('brush'));
  // lumières (v1.34) : allumer / éteindre chaque lampe ; un clic sur un interrupteur en 3D allume ses lampes
  const lightPop = h('div', { id: 'light-pop', class: 'float-pop', style: 'display:none;top:132px;width:250px;max-height:70vh;overflow:auto' });
  const lightBtn = h('button', { id: 'btn-light', class: 'fab', title: 'Lumières : allumer ou éteindre les lampes (ou clique sur un interrupteur dans la 3D)', onclick: (e) => { e.stopPropagation(); fillLightPop(); lightPop.style.display = lightPop.style.display === 'block' ? 'none' : 'block'; } }, icon3d('light'));
  // mode Éditer (v1.57) : attraper les objets et les déplacer directement dans la 3D
  const editBtn = h('button', { id: 'btn-edit3d', class: 'fab', 'aria-pressed': 'false', title: 'Éditer : attrape un meuble, une lampe, une prise, une porte… et déplace-le', onclick: (e) => { e.stopPropagation(); setEdit3D(!edit3D); } }, icon3d('move'));
  const bar = h('div', { id: 'bar3d', style: 'position:absolute;right:14px;top:14px;display:flex;flex-direction:column;gap:8px;z-index:5' }, person, editBtn, sun, brushBtn, lightBtn, exit, sunPop, brushPop, lightPop, hint);
  $('#view3d').append(bar, h('div', { id: 'sel3d', class: 'float-pop', hidden: true }));
  bindEdit3D();
  document.addEventListener('pointerdown', (e) => { if (!e.target.closest('#sun-pop,#btn-sun')) sunPop.style.display = 'none'; });
  document.addEventListener('pointerdown', (e) => { if (!e.target.closest('#brush-pop,#btn-brush')) brushPop.style.display = 'none'; });
  document.addEventListener('pointerdown', (e) => { if (!e.target.closest('#light-pop,#btn-light')) lightPop.style.display = 'none'; });
  // le personnage : clic = visite depuis la porte ; glisser-lâcher = visite à l'endroit lâché
  let ghost = null, start = null;
  person.addEventListener('pointerdown', (e) => { start = { x: e.clientX, y: e.clientY }; person.setPointerCapture(e.pointerId); e.preventDefault(); });
  person.addEventListener('pointermove', (e) => {
    if (!start) return;
    if (!ghost && Math.hypot(e.clientX - start.x, e.clientY - start.y) > 6) {
      ghost = h('div', { style: 'position:fixed;z-index:50;pointer-events:none;color:var(--accent);filter:drop-shadow(0 3px 4px rgba(0,0,0,.35))' });
      ghost.innerHTML = PERSON_SVG.replace('width="20" height="20"', 'width="40" height="40"');
      document.body.append(ghost);
    }
    if (ghost) { ghost.style.left = (e.clientX - 20) + 'px'; ghost.style.top = (e.clientY - 36) + 'px'; }
  });
  person.addEventListener('pointerup', (e) => {
    const wasDrag = !!ghost; ghost?.remove(); ghost = null; start = null;
    if (wasDrag) dropPerson(e.clientX, e.clientY); else toggleWalk();
  });
  // clic droit (ou appui long au doigt) dans la 3D : ajouter / enlever
  const cv = scene3d.renderer.domElement;
  let brushDown = null;
  cv.addEventListener('pointerdown', (e) => { brushDown = { x: e.clientX, y: e.clientY }; });
  cv.addEventListener('click', (e) => {
    if (!brushDown || Math.hypot(e.clientX - brushDown.x, e.clientY - brushDown.y) > 5) return;   // un glisser = tourner la vue
    if (edit3D) { if (!grabbedAt) editor.select(null); grabbedAt = false; return; }   // v1.57 : clic dans le vide = rien de choisi
    if (brush) paintAt(e.clientX, e.clientY); else switchAt(e.clientX, e.clientY);
  });
  cv.addEventListener('contextmenu', (e) => { e.preventDefault(); menu3D(e.clientX, e.clientY); });
  let press = null;
  cv.addEventListener('pointerdown', (e) => {
    if (e.pointerType !== 'touch') return;
    const at = { x: e.clientX, y: e.clientY };
    press = { at, timer: setTimeout(() => { press = null; menu3D(at.x, at.y); }, 600) };
  });
  const cancel = (e) => { if (press && (!e || e.type !== 'pointermove' || Math.hypot(e.clientX - press.at.x, e.clientY - press.at.y) > 10)) { clearTimeout(press.timer); press = null; } };
  cv.addEventListener('pointermove', cancel); cv.addEventListener('pointerup', () => cancel()); cv.addEventListener('pointercancel', () => cancel());
  updateWalkBar();
}
let brush = null;   // { target: 'wall'|'floor'|'item'|'furn', id, name }
const BRUSH_GROUPS = () => [
  ['wall', 'Murs (clique sur un côté de mur)', [...Cat.WALL_COLORS, ...photoSwatches()]],
  ['floor', 'Sols (clique dans une pièce)', [...Cat.FLOORS.filter((f) => f.id !== 'pelouse'), ...photoSwatches()]],
  ['item', 'Prises et interrupteurs', Cat.FINISHES.map((f) => ({ ...f, id: f.id || '#F7F7F5' }))],
  ['furn', 'Meubles', Cat.COLORS],
];
function fillBrushPop() {
  const pop = $('#brush-pop'); pop.innerHTML = '';
  pop.append(h('b', {}, 'Pinceau'), h('p', { class: 'muted small', style: 'margin:2px 0 6px' }, 'Choisis une couleur, puis clique dans la 3D. Échap ou 🖌 pour finir.'));
  for (const [target, title, list] of BRUSH_GROUPS()) {
    pop.append(h('div', { class: 'small', style: 'margin:8px 0 3px;font-weight:600' }, title));
    pop.append(swatches(list, brush?.target === target ? brush.id : null, (id) => setBrush({ target, id, name: list.find((c) => c.id === id)?.name || 'Couleur' }), target === 'floor' ? (hex) => 'beton' + hex : hexFree));
  }
}
function setBrush(b) {
  brush = b;
  if (b && edit3D) setEdit3D(false);
  $('#brush-pop').style.display = 'none';
  const btn = $('#btn-brush'); if (btn) { btn.classList.toggle('on', !!b); btn.setAttribute('aria-pressed', String(!!b)); }
  scene3d.renderer.domElement.style.cursor = b ? 'crosshair' : '';
  if (b) flash3D(`Pinceau « ${b.name} » : clique sur ${b.target === 'wall' ? 'un mur (le côté que tu vois)' : b.target === 'floor' ? 'le sol d\'une pièce' : b.target === 'item' ? 'une prise ou un interrupteur' : 'un meuble'}.`, true);
  else { const el = $('#walk-hint'); if (el) el.hidden = true; }
}
function paintAt(x, y) {
  const hit = scene3d.pick(x, y); if (!hit) return;
  const b = brush, want = { wall: 'wall', floor: 'floor', item: 'item', furn: 'furn' }[hit.kind];
  if (want !== b.target) { flash3D(`Ce pinceau est pour ${b.target === 'wall' ? 'les murs' : b.target === 'floor' ? 'les sols' : b.target === 'item' ? 'les prises et interrupteurs' : 'les meubles'}. Change de couleur avec 🖌.`); return; }
  editor.change((p) => {
    if (hit.kind === 'wall') { const w = p.walls.find((o) => o.id === hit.id); if (w) { if (!w.colorA && !w.colorB && w.color) { w.colorA = w.colorB = w.color; } w[hit.side === 1 ? 'colorA' : 'colorB'] = b.id; } }
    else if (hit.kind === 'floor') setRoomFloor(p, findRooms(p), hit.p, b.id);
    else if (hit.kind === 'item') { const i = p.items.find((o) => o.id === hit.id); if (i && (i.kind === 'outlet' || i.kind === 'lightSwitch')) { if (b.id === '#F7F7F5') delete i.color; else i.color = b.id; } }
    else if (hit.kind === 'furn') { const f = p.furniture.find((o) => o.id === hit.id); if (f) f.color = b.id; }
  });
}
// ---------- mode « Éditer » dans la 3D (v1.57) : attraper un objet et le déplacer ----------
// Meubles : glissés au sol (ils se collent au mur tout proche). Lampes et spots : glissés au plafond.
// Portes, fenêtres, prises, interrupteurs : glissés le long du mur, ou sur un autre mur ; ⌥ (Alt) pour changer la hauteur.
let edit3D = false, grab3D = null, grabbedAt = false, rebuildRaf = 0;
function setEdit3D(on) {
  edit3D = !!on;
  if (edit3D && brush) setBrush(null);
  if (edit3D && scene3d?.walking) { scene3d.stopWalk(); updateWalkBar(); }
  const b = $('#btn-edit3d'); if (b) { b.classList.toggle('on', edit3D); b.setAttribute('aria-pressed', String(edit3D)); }
  const touch = matchMedia('(pointer: coarse)').matches;
  if (edit3D) flash3D(touch ? 'Éditer : touche un objet pour le choisir, fais-le glisser pour le déplacer. Glisse dans le vide pour tourner la vue.'
    : 'Éditer : clique sur un objet pour le choisir, fais-le glisser pour le déplacer (⌥ pour la hauteur d\'une prise, d\'une fenêtre…). R tourne un meuble, Suppr l\'enlève.', true);
  else { const el = $('#walk-hint'); if (el) el.hidden = true; }
  scene3d?.setCutaway(edit3D);
  refreshSel3D();
}
/** Nom lisible de l'objet choisi. */
function selName(sel) {
  const p = editor.plan; if (!p || !sel) return '';
  if (sel.kind === 'furniture') return p.furniture.find((f) => f.id === sel.id)?.name || 'Meuble';
  const it = p.items.find((i) => i.id === sel.id); if (!it) return '';
  return isSpot(it) ? 'Spot encastré' : ITEM_KINDS[it.kind].label;
}
/** Cadre bleu autour de l'objet choisi + petite barre d'actions en bas de la 3D. */
function refreshSel3D() {
  if (!scene3d) return;
  const s = editor.sel, ok = edit3D && s && (s.kind === 'item' || s.kind === 'furniture') && editor.selected();
  scene3d.setSelection(ok ? s : null);
  const bar = $('#sel3d'); if (!bar) return;
  bar.hidden = !ok; bar.innerHTML = '';
  if (!ok) return;
  const obj = editor.selected(), ch = (fn) => editor.change(fn);
  const btn = (label, tip, fn) => h('button', { class: 'btn small', title: tip, onclick: (e) => { e.stopPropagation(); fn(); } }, label);
  bar.append(h('b', { class: 'small' }, selName(s)));
  if (s.kind === 'furniture') {
    bar.append(btn('Tourner', 'Tourner de 90° (R)', () => rotateSel()), btn('Dupliquer', 'Faire une copie à côté', () => duplicateSel()));
  } else if (ITEM_KINDS[obj.kind].onWall && obj.kind !== 'window') {
    bar.append(btn(obj.kind === 'door' ? 'Ouvrir de l\'autre côté' : 'Autre côté du mur', 'Passer de l\'autre côté du mur', () => ch(() => { obj.side = -obj.side; })));
  }
  bar.append(btn('Supprimer', 'Enlever du plan (Suppr)', () => deleteSelection()));
}
function bindEdit3D() {
  const cv = scene3d.renderer.domElement, host = $('#view3d');
  // en capture : on passe avant la caméra (OrbitControls) quand on attrape un objet
  host.addEventListener('pointerdown', (e) => {
    grabbedAt = false;
    if (!edit3D || scene3d.walking || e.button !== 0 || e.target !== cv || !editor.plan) return;
    scene3d.plan = editor.plan;
    const g = Move3D.grabbable(scene3d.pick(e.clientX, e.clientY)); if (!g) return;
    e.stopPropagation(); e.preventDefault();
    grabbedAt = true;
    const plan = editor.plan;
    editor.select({ kind: g.kind, id: g.id });
    const obj = editor.selected(); if (!obj) return;
    let d = { sel: g, moved: false, start: { x: e.clientX, y: e.clientY }, id: e.pointerId };
    if (g.kind === 'furniture') {
      d.h = Math.max(0, Math.min(g.y ?? 0, 300));   // on glisse le meuble à la hauteur où on l'a attrapé : il reste sous le pointeur
      const p = scene3d.floorAt(e.clientX, e.clientY, d.h);
      d.off = p ? { x: obj.pos.x - p.x, y: obj.pos.y - p.y } : { x: 0, y: 0 };
    } else if (obj.kind === 'lamp') {
      d.h = isSpot(obj) ? (plan.walls.length ? Math.max(...plan.walls.map((w) => w.height)) : 250) : obj.elevation;
      const p = scene3d.floorAt(e.clientX, e.clientY, d.h);
      d.off = p ? { x: obj.pos.x - p.x, y: obj.pos.y - p.y } : { x: 0, y: 0 };
    } else {
      const w = plan.walls.find((x) => x.id === obj.wallID), a = w && scene3d.alongWall(e.clientX, e.clientY, w);
      d.dT = a ? obj.t - a.t : 0; d.grabY = a ? a.y - obj.elevation : 0;
    }
    grab3D = d;
    scene3d.controls.enabled = false;
    try { cv.setPointerCapture(e.pointerId); } catch { /* ancien navigateur */ }
  }, true);
  cv.addEventListener('pointermove', (e) => {
    const d = grab3D;
    if (!d) { if (edit3D && !scene3d.walking && e.pointerType === 'mouse' && e.buttons === 0) hoverEdit3D(e.clientX, e.clientY); return; }
    if (!d.moved && Math.hypot(e.clientX - d.start.x, e.clientY - d.start.y) < 4) return;
    if (!d.moved) { d.moved = true; editor.snapshot(); cv.style.cursor = 'grabbing'; }
    moveGrab(d, e.clientX, e.clientY, e.altKey);
  });
  const end = () => {
    const d = grab3D; if (!d) return;
    grab3D = null; scene3d.controls.enabled = true; cv.style.cursor = edit3D ? 'grab' : '';
    if (d.moved) { editor.changed(); grabbedAt = true; flash3D($('#walk-hint')?.textContent || ''); }
  };
  cv.addEventListener('pointerup', end); cv.addEventListener('pointercancel', end);
}
let hoverRaf = 0;
function hoverEdit3D(x, y) {
  cancelAnimationFrame(hoverRaf);
  hoverRaf = requestAnimationFrame(() => {
    if (!edit3D || grab3D || !editor.plan) return;
    scene3d.plan = editor.plan;
    scene3d.renderer.domElement.style.cursor = Move3D.grabbable(scene3d.pick(x, y)) ? 'grab' : '';
  });
}
/** Déplace l'objet attrapé sous le pointeur (le plan 2D et la 3D suivent). */
function moveGrab(d, x, y, alt) {
  const plan = editor.plan; if (!plan) return;
  const list = d.sel.kind === 'furniture' ? plan.furniture : plan.items, obj = list.find((o) => o.id === d.sel.id); if (!obj) return;
  let info = '';
  if (d.sel.kind === 'furniture') {
    const p = scene3d.floorAt(x, y, d.h); if (!p) return;
    const stuck = Move3D.placeFurniture(plan, obj, { x: p.x + d.off.x, y: p.y + d.off.y });
    info = obj.name + (stuck ? ' · collé au mur' : '');
  } else if (obj.kind === 'lamp') {
    const p = scene3d.floorAt(x, y, d.h); if (!p) return;
    Move3D.placeLamp(obj, { x: p.x + d.off.x, y: p.y + d.off.y });
    info = isSpot(obj) ? 'Spot encastré' : 'Lampe';
  } else {
    const cur = plan.walls.find((w) => w.id === obj.wallID);
    const a = cur && scene3d.alongWall(x, y, cur), u = scene3d.wallUnder(x, y);
    let hit = null;
    // un autre mur devant celui-ci (ou le pointeur a quitté ce mur) : l'élément passe dessus
    if (u && u.wall !== obj.wallID && (!a || !a.inside || u.dist < a.dist - 0.05)) hit = u;
    else if (a) hit = { wall: cur.id, t: a.t + d.dT, y: a.y, side: u && u.wall === cur.id ? u.side : obj.side };
    if (!hit) return;
    if (hit !== u) hit = { ...hit };
    else { d.dT = 0; d.grabY = ITEM_KINDS[obj.kind].opening ? obj.height / 2 : 0; }
    Move3D.placeOnWall(plan, obj, hit, { height: alt, grabY: d.grabY });
    const w = plan.walls.find((q) => q.id === obj.wallID);
    const half = ITEM_KINDS[obj.kind].opening ? obj.width / 2 : 0;
    info = `${ITEM_KINDS[obj.kind].label} · à ${Math.round(obj.t - half)} cm du bout du mur${w ? ` (${Math.round(wallLength(w) - obj.t - half)} cm de l'autre)` : ''} · hauteur ${Math.round(obj.elevation)} cm`;
  }
  flash3D(info, true);
  plan2d.draw();
  if (!rebuildRaf) rebuildRaf = requestAnimationFrame(() => { rebuildRaf = 0; if (editor.plan) { scene3d.build(editor.plan, editor.project); renderInspector(); } });
}

// ---------- lumières (v1.34) ----------
/** Les lampes du plan : { id, name } (« Lampe 2 · Chambre », « Spot 1 · Cuisine »). */
function lampList(plan) {
  const rooms = findRooms(plan), n = {};
  return plan.items.filter((i) => i.kind === 'lamp').map((i) => {
    const r = rooms.find((q) => pointInPoly(i.pos, q.pts)), room = r ? USAGES[usageOf(r, plan, rooms.length).u]?.short : '';
    const kind = Lights.lampName(i).replace(/ \(.*\)$/, ''); n[kind] = (n[kind] || 0) + 1;   // « Applique murale 2 », « Spot encastré 1 » (v1.59)
    return { id: i.id, name: `${kind} ${n[kind]}${room ? ' · ' + room : ''}` };
  });
}
/** Les lampes qu'allume un interrupteur : celles reliées (v1.31), sinon celles de sa pièce. */
function lampsOfSwitch(plan, s) {
  const own = (s.controls || []).filter((id) => plan.items.some((i) => i.id === id && i.kind === 'lamp'));
  if (own.length) return { ids: own, linked: true };
  const rooms = findRooms(plan), w = plan.walls.find((x) => x.id === s.wallID);
  if (!w) return { ids: [], linked: false };
  const n = wallNormal(w), q = wallPoint(w, s.t), at = { x: q.x + n.x * (s.side || 1) * (w.thickness / 2 + 5), y: q.y + n.y * (s.side || 1) * (w.thickness / 2 + 5) };
  const r = rooms.find((x) => pointInPoly(at, x.pts));
  return { ids: r ? plan.items.filter((i) => i.kind === 'lamp' && pointInPoly(i.pos, r.pts)).map((i) => i.id) : [], linked: false };
}
function toggleLamps(ids) {
  const on = !ids.some((id) => scene3d.isLampOn(id));
  scene3d.setLamps(ids, on);
  return on;
}
function switchAt(x, y) {
  const hit = scene3d.pick(x, y); if (!hit || hit.kind !== 'item') return;
  const plan = editor.plan, it = plan.items.find((i) => i.id === hit.id); if (!it) return;
  if (it.kind === 'lamp') { const on = toggleLamps([it.id]); flash3D(on ? 'Lampe allumée.' : 'Lampe éteinte.'); }
  else if (it.kind === 'lightSwitch') {
    const { ids, linked } = lampsOfSwitch(plan, it);
    if (!ids.length) { flash3D('Cet interrupteur n\'allume aucune lampe : sur le plan, choisis-le puis « Relier à des lampes sur le plan… ».'); return; }
    const on = toggleLamps(ids);
    flash3D(`${on ? 'Allumé' : 'Éteint'} : ${ids.length} lampe${ids.length > 1 ? 's' : ''}${linked ? '' : ' de la pièce (interrupteur relié à aucune lampe)'}. ${scene3d.hour >= 8 && scene3d.hour <= 19 ? 'Mets la nuit avec ☀︎ pour mieux voir.' : ''}`);
  }
  if ($('#light-pop')?.style.display === 'block') fillLightPop();
}
function fillLightPop() {
  const pop = $('#light-pop'), plan = editor.plan; if (!pop || !plan) return;
  pop.innerHTML = '';
  const list = lampList(plan);
  pop.append(h('b', {}, 'Lumières'), h('p', { class: 'muted small', style: 'margin:2px 0 6px' }, 'Coche pour allumer. Tu peux aussi cliquer sur un interrupteur ou une lampe dans la 3D.'));
  if (!list.length) { pop.append(h('p', { class: 'small' }, 'Aucune lampe dans ce plan.')); return; }
  for (const l of list) pop.append(h('label', { class: 'check', style: 'display:flex;gap:6px;align-items:center;margin:3px 0' }, h('input', { type: 'checkbox', checked: scene3d.isLampOn(l.id), onchange: (e) => scene3d.setLamps([l.id], e.target.checked) }), l.name));
  pop.append(h('div', { class: 'btn-row', style: 'margin-top:8px' },
    h('button', { class: 'btn small', onclick: () => { scene3d.setLamps(list.map((l) => l.id), true); fillLightPop(); } }, 'Tout allumer'),
    h('button', { class: 'btn small', onclick: () => { scene3d.setLamps(list.map((l) => l.id), false); fillLightPop(); } }, 'Tout éteindre'),
    h('button', { class: 'btn small', onclick: () => { scene3d.setHour(21); const s = $('#sun-pop input'); if (s) s.value = 21; const lb = $('#sun-pop b'); if (lb) lb.textContent = hourText(21); fillLightPop(); } }, 'Nuit')));
}
function flash3D(text, keep = false) {
  const el = $('#walk-hint'); if (!el) return;
  el.textContent = text; el.hidden = false; el.style.color = keep ? 'var(--accent-text)' : '';
  clearTimeout(hintTimer);
  if (!keep) hintTimer = setTimeout(() => { el.hidden = true; }, 5000);
}
function updateWalkBar() {
  if (!$('#bar3d')) return;
  const on = !!scene3d?.walking;
  $('#btn-person').style.display = on ? 'none' : 'grid'; $('#btn-walk-exit').style.display = on ? 'grid' : 'none';
  const touch = matchMedia('(pointer: coarse)').matches;
  flash3D(note3d || (on ? (touch ? 'Glisse pour tourner et avancer. Appui long pour ajouter. ✕ pour sortir.' : 'Z Q S D ou flèches pour marcher, glisse pour regarder. Clic droit pour ajouter. Échap pour sortir.')
    : (touch ? 'Lâche le personnage dans la pièce pour la visiter. Appui long pour ajouter un élément.' : 'Lâche le personnage dans la pièce pour la visiter. Clic droit pour ajouter un élément.')), !!note3d);
}
function toggleWalk() {
  if (!scene3d || !editor.plan) return;
  if (scene3d.walking) scene3d.stopWalk();
  else { if (edit3D) setEdit3D(false); if (view === 'plan') setView('3d'); scene3d.plan = editor.plan; scene3d.startWalk(); }
  updateWalkBar();
}
/** Le personnage lâché : la visite commence à cet endroit, en regardant dans le sens de la caméra. */
function dropPerson(x, y) {
  if (!scene3d || scene3d.walking || !editor.plan) return;
  const r = scene3d.renderer.domElement.getBoundingClientRect();
  if (x < r.left || x > r.right || y < r.top || y > r.bottom) return;
  scene3d.plan = editor.plan;
  const pk = scene3d.pick(x, y), plan = editor.plan;
  let p = null;
  if (pk?.kind === 'floor' || pk?.kind === 'ceiling') p = pk.p;
  else if (pk?.kind === 'furn') p = plan.furniture.find((f) => f.id === pk.id)?.pos;
  else if (pk?.kind === 'wall') { const w = plan.walls.find((q) => q.id === pk.id), n = wallNormal(w); p = { x: pk.p.x + n.x * pk.side * (w.thickness / 2 + 40), y: pk.p.y + n.y * pk.side * (w.thickness / 2 + 40) }; }
  if (!p) { flash3D('Lâche le personnage sur le sol de la pièce.'); return; }
  // lâché dehors : on le pose dans la pièce la plus proche
  const rooms = findRooms(plan);
  if (rooms.length && !rooms.some((r) => pointInPoly(p, r.pts))) {
    const best = rooms.map((r) => roomCenter(r)).sort((a, b) => dist(a, p) - dist(b, p))[0];
    p = { ...best };
  }
  if (edit3D) setEdit3D(false);
  const c = scene3d.camera.position, d = { x: p.x - c.x * 100, y: p.y - c.z * 100 };
  scene3d.startWalk(p, Math.hypot(d.x, d.y) > 1 ? Math.atan2(-d.x, -d.y) : null);
  updateWalkBar();
}

// ---------- clic droit dans la 3D : ajouter ou enlever ----------
let wallStart3D = null;
function popMenu(x, y, entries) {
  document.querySelector('#menu3d')?.remove();
  const m = h('div', { id: 'menu3d', class: 'menu', style: `position:fixed;left:${x}px;top:${y}px;right:auto;z-index:60;min-width:220px;max-height:70vh;overflow:auto` });
  const close = () => { m.remove(); document.removeEventListener('pointerdown', out, true); };
  const out = (e) => { if (!m.contains(e.target)) close(); };
  for (const en of entries) {
    if (en === '-') m.append(h('hr'));
    else if (en.label) m.append(h('div', { class: 'lbl' }, en.label));
    else m.append(h('button', { onclick: () => { close(); en[1](); } }, en[0]));
  }
  document.body.append(m);
  const r = m.getBoundingClientRect();
  if (r.right > innerWidth - 8) m.style.left = Math.max(8, innerWidth - r.width - 8) + 'px';
  if (r.bottom > innerHeight - 8) m.style.top = Math.max(8, innerHeight - r.height - 8) + 'px';
  setTimeout(() => document.addEventListener('pointerdown', out, true), 0);
}
const snap5 = (p) => ({ x: Math.round(p.x / 5) * 5, y: Math.round(p.y / 5) * 5 });
function menu3D(x, y) {
  if (!scene3d || !editor.plan) return;
  scene3d.plan = editor.plan;
  const pk = scene3d.pick(x, y); if (!pk) return;
  const plan = editor.plan, ch = (fn) => editor.change(fn);
  const top = () => (plan.walls.length ? Math.max(...plan.walls.map((w) => w.height)) : 250);
  const E = [];
  if (pk.kind === 'wall') {
    const w = plan.walls.find((q) => q.id === pk.id);
    for (const k of ['door', 'window', 'outlet', 'lightSwitch']) {
      E.push(['Ajouter ici : ' + ITEM_KINDS[k].label.toLowerCase(), () => ch((p) => {
        const it = makeItemFor(k); if (k === 'door') Doors.applyLastStyle(it); if (k === 'window') Win.applyLastWindow(it); const half = ITEM_KINDS[k].opening ? it.width / 2 : 4;
        if (wallLength(w) <= 2 * half) return;
        it.wallID = w.id; it.side = pk.side; it.t = Math.min(Math.max(Math.round(pk.t / 5) * 5, half), wallLength(w) - half);
        p.items.push(it); editor.sel = { kind: 'item', id: it.id };
      })]);
    }
    E.push('-', ['Supprimer ce mur', () => ch((p) => deleteWall(p, w.id))]);
  } else if (pk.kind === 'item') {
    const it = plan.items.find((i) => i.id === pk.id); if (!it) return;
    const nm = it.kind === 'lamp' ? Lights.lampName(it).toLowerCase() : ITEM_KINDS[it.kind].label.toLowerCase();
    E.push({ label: it.kind === 'lamp' ? Lights.lampName(it) : ITEM_KINDS[it.kind].label });
    if (ITEM_KINDS[it.kind].onWall && it.kind !== 'window') E.push([it.kind === 'door' ? 'Ouvrir de l\'autre côté' : 'Passer de l\'autre côté du mur', () => ch(() => { it.side = -it.side; })]);
    if (it.kind === 'lamp') E.push([isSpot(it) ? 'Changer en point de centre' : 'Changer en spot encastré', () => ch(() => {
      Lights.setLampType(it, isSpot(it) ? '' : 'spot', top(), false);
    })]);
    E.push(['Régler dans le panneau de droite', () => editor.select({ kind: 'item', id: it.id })]);
    E.push('-', ['Supprimer : ' + nm, () => { ch((p) => { p.items = p.items.filter((i) => i.id !== it.id); }); editor.select(null); }]);
  } else if (pk.kind === 'furn') {
    const f = plan.furniture.find((q) => q.id === pk.id); if (!f) return;
    E.push({ label: f.name });
    E.push(['Tourner de 90°', () => ch(() => { f.rotation = ((f.rotation || 0) + 90) % 360; })]);
    E.push(['Dupliquer', () => ch((p) => { p.furniture.push({ ...f, id: uid(), pos: P(f.pos.x + 30, f.pos.y + 30) }); })]);
    E.push(['Supprimer ce meuble', () => ch((p) => { p.furniture = p.furniture.filter((q) => q.id !== f.id); })]);
  } else {
    const at = snap5(pk.p);
    E.push(['Ajouter une lampe au plafond ici', () => ch((p) => { const l = makeItemFor('lamp'); l.pos = at; l.elevation = Math.max(top() - 20, 10); p.items.push(l); })]);
    E.push(['Ajouter un spot encastré ici', () => ch((p) => { p.items.push(makeSpot(at, top())); })]);
    if (pk.kind === 'floor') {
      E.push(['Ajouter un meuble ici…', async () => {
        const r = await dialog('Ajouter un meuble ici', '', [{ id: 'm', label: 'Meuble', type: 'select', value: Cat.MODELS[0].id, options: Cat.MODELS.map((m) => [m.id, m.category + ' · ' + m.name]) }], 'Ajouter');
        const m = r && Cat.model(r.m); if (!m) return;
        ch((p) => { p.furniture.push({ id: uid(), model: m.id, name: m.name, shape: m.shape, pos: at, rotation: 0, width: m.width, depth: m.depth, height: m.height, color: m.color }); });
      }]);
      E.push('-');
      if (wallStart3D) {
        E.push(['Finir le mur ici', () => {
          if (dist(wallStart3D, at) <= 10) return;
          const a = wallStart3D; wallStart3D = null; note3d = null;
          ch((p) => { const w = makeWall(a, at, p.type); if (p.walls.length) w.height = p.walls[p.walls.length - 1].height; p.walls.push(w); });
          updateWalkBar();
        }]);
        E.push(['Annuler le mur', () => { wallStart3D = null; note3d = null; updateWalkBar(); }]);
      } else {
        E.push(['Commencer un mur ici', () => { wallStart3D = at; note3d = 'Mur commencé : clic droit (ou appui long) sur le sol à l\'autre bout, puis « Finir le mur ici ».'; updateWalkBar(); }]);
      }
    }
  }
  popMenu(x, y, E);
}

let t3d = null;
// ---------- personnalisation (v1.32) ----------
let wallSide = 0;   // côté du mur choisi dans le panneau : 0 = les deux, 1 ou -1
/** Nom d'un côté du mur, d'après la pièce qui est de ce côté : « Côté chambre », « Côté extérieur »… */
function wallSideName(plan, w, s) {
  const rooms = findRooms(plan), n = wallNormal(w), mid = wallPoint(w, wallLength(w) / 2);
  const roomAt = (k) => rooms.find((r) => pointInPoly(add(mid, mul(n, k * (w.thickness / 2 + 15))), r.pts));
  const r = roomAt(s), o = roomAt(-s);
  const name = (x) => (USAGES[usageOf(x, plan, rooms.length).u]?.short || 'Pièce').toLowerCase();
  if (!r) return o ? 'Côté extérieur' : (s === 1 ? 'Côté 1' : 'Côté 2');
  return 'Côté ' + name(r) + (o && name(o) === name(r) ? (s === 1 ? ' 1' : ' 2') : '');
}
function rebuild3D(now = false) {
  if (!scene3d || view === 'plan' || !editor.plan) return;
  clearTimeout(t3d);
  t3d = setTimeout(() => { if (editor.plan) scene3d.build(editor.plan, editor.project); }, now ? 0 : 120);
}

// ---------- inspecteur ----------
function numField(label, value, unit, onchange, { min = 0, step = 1 } = {}) {
  const input = h('input', { type: 'number', value: Math.round(value * 10) / 10, min, step });
  const commit = () => { const v = parseFloat(String(input.value).replace(',', '.')); if (!Number.isNaN(v)) onchange(v); };
  input.addEventListener('change', commit);
  input.addEventListener('keydown', (e) => { if (e.key === 'Enter') { commit(); input.blur(); } e.stopPropagation(); });
  return h('div', { class: 'field' }, h('label', {}, label), h('div', { class: 'num' }, input, h('span', { class: 'unit' }, unit)));
}
function swatches(list, current, onpick, free = null) {
  const row = h('div', { class: 'swatches' }, list.map((c) => h('button', { class: 'swatch' + (c.id === current ? ' on' : ''), style: `background:${c.hex}`, 'data-tip': c.name, onclick: () => onpick(c.id) })));
  // « Autre couleur » : n'importe quelle couleur (v1.32). free(hex) rend l'id à garder.
  if (free) {
    const isFree = typeof current === 'string' && /#[0-9A-Fa-f]{6}$/.test(current) && !list.some((c) => c.id === current);
    const input = h('input', { type: 'color', value: isFree ? '#' + current.split('#').pop() : '#999999', style: 'position:absolute;inset:0;opacity:0;cursor:pointer;width:100%;height:100%' });
    input.addEventListener('change', () => onpick(free(input.value.toUpperCase())));
    row.append(h('label', { class: 'swatch free' + (isFree ? ' on' : ''), 'data-tip': 'Autre couleur…', style: `position:relative;background:${isFree ? '#' + current.split('#').pop() : 'conic-gradient(#e33,#fd3,#3c6,#3ae,#a3e,#e33)'}` }, input));
  }
  return row;
}
const floorFree = (cur) => (hex) => `${String(cur || 'parquet-clair').split('#')[0].replace(/^photo:.*/, 'beton')}${hex}`;
const hexFree = (hex) => hex;
function textField(label, value, onchange) {
  const input = h('input', { type: 'text', value });
  input.addEventListener('change', () => onchange(input.value));
  input.addEventListener('keydown', (e) => { if (e.key === 'Enter') input.blur(); e.stopPropagation(); });
  return h('div', { class: 'field' }, h('label', {}, label), input);
}
function selectField(label, value, options, onchange) {
  const s = h('select', { onchange: (e) => onchange(e.target.value) }, options.map(([v, l]) => h('option', { value: v, selected: v === value }, l)));
  return h('div', { class: 'field' }, h('label', {}, label), s);
}
/** Menu rangé par familles (v1.60) : options [valeur, nom, famille] ; les familles gardent l'ordre de leur 1re apparition. */
function groupField(label, value, options, onchange) {
  const fams = [...new Set(options.map((o) => o[2] || 'Autres'))];
  const s = h('select', { onchange: (e) => onchange(e.target.value) }, fams.map((g) => h('optgroup', { label: g },
    options.filter((o) => (o[2] || 'Autres') === g).map(([v, l]) => h('option', { value: v, selected: v === value }, l)))));
  return h('div', { class: 'field' }, h('label', {}, label), s);
}

/** Change la longueur d'un mur : son bout b bouge, les murs accrochés suivent. */
function setWallLength(w, L) {
  const old = { ...w.b };
  const nb = add(w.a, mul(wallDir(w), Math.max(L, 5)));
  for (const o of editor.plan.walls) for (const k of ['a', 'b']) if (o !== w && dist(o[k], old) < 2) o[k] = { ...nb };
  w.b = nb;
}

// v1.37 : panneau en pages, façon Réglages / Pages d'Apple : une liste de lignes avec chevron qui ouvrent une sous-page
let inspPage = null, inspPageKey = null, wallTab = 'mesures';
const NAV_ICONS = {
  version: '<rect x="4" y="7" width="12" height="13" rx="2"/><path d="M8 4h10a2 2 0 0 1 2 2v10"/>',
  pieces: '<path d="M4 4h16v16H4z"/><path d="M4 12h8v8"/>',
  norme: '<path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/><path d="m9 12 2 2 4-4"/>',
  elec: '<path d="M13 2 4 14h7l-1 8 9-12h-7l1-8Z"/>',
  etages: '<path d="m12 3 9 5-9 5-9-5z"/><path d="m3 13 9 5 9-5"/>',
  terrain: '<path d="M3 18 9 9l4 6 3-4 5 7z"/>',
  guides: '<path d="M3 21 21 3M3 12h18" stroke-dasharray="3 3"/>',
  matieres: '<circle cx="12" cy="12" r="8"/><path d="M12 4a8 8 0 0 0 0 16z" fill="currentColor"/>',
  calques: '<path d="m12 3 9 5-9 5-9-5z"/><path d="m3 12 9 5 9-5M3 16l9 5 9-5"/>',
  facades: '<path d="M4 20V9l8-5 8 5v11z"/><path d="M10 20v-6h4v6"/>',
  metres: '<path d="M3 17 17 3l4 4L7 21z"/><path d="m7 13 2 2M10 10l2 2M13 7l2 2"/>',
  schema: '<path d="M4 6h6v4H4zM14 14h6v4h-6z"/><path d="M7 10v7h7M17 14V7h-7"/>',
  angles: '<path d="M5 19V5M5 19h14"/><path d="M5 13a6 6 0 0 1 6 6"/>',
};
function navRow(icon, label, value, onclick, chevron = true) {
  return h('button', { class: 'nav-row', onclick },
    h('span', { class: 'nav-ic', 'aria-hidden': 'true' }, svg(NAV_ICONS[icon] || '')),
    h('span', { class: 'nav-label' }, label),
    value != null && value !== '' ? h('span', { class: 'nav-value' + (value.warn ? ' warn-text' : '') }, String(value.text ?? value)) : null,
    chevron ? h('span', { class: 'nav-chev', 'aria-hidden': 'true' }, svg('<path d="m9 6 6 6-6 6"/>')) : null);
}
const openPage = (k) => { inspPage = k; renderInspector(); $('#inspector').scrollTop = 0; $('#inspector .nav-back')?.focus(); };

function renderInspector() {
  const el = $('#inspector'); el.innerHTML = '';
  const plan = editor.plan; if (!plan) return;
  const sel = editor.selected();
  el.classList.toggle('empty-sel', !sel);
  const ch = (fn) => editor.change(fn);

  if (!sel) {
    const key = editor.planIndex + '|' + (editor.project?.name || '');
    if (inspPageKey !== key) { inspPage = null; inspPageKey = key; }
    const pg = inspPage;
    const PAGE_TITLES = { version: 'Versions', pieces: 'Pièces et surfaces', norme: 'Norme NF C 15-100', elec: 'Plan électrique', etages: 'Étages et toit',
      terrain: 'Terrain et parcelle', guides: 'Lignes de construction', matieres: 'Murs et sols', calques: 'Affichage et calques' };
    if (!pg) {
      // page d'accueil du panneau : un résumé, puis une liste courte
      const rooms0 = findRooms(plan), area0 = rooms0.reduce((a, r) => a + r.area, 0);
      el.append(h('h3', {}, plan.name), h('div', { class: 'sub' }, PLAN_TYPES[plan.type].label + ' · ' + (rooms0.length ? fmtArea(area0) : 'pièce non fermée')));
      const iss0 = checkNorms(plan).filter((n) => n.level > 0);
      const ng0 = Pre.guidesOf(plan).length, nc = (plan.circuits || []).length;
      const roofTxt = { plat: 'toit plat', 'deux-pans': '2 pans', 'quatre-pans': '4 pans' }[plan.roof] || '';
      // cotes estimées par l'IA (v1.40) : une ligne en ambre tant qu'il en reste à vérifier
      const nEst = plan.walls.filter((w) => w.estimated).length;
      if (nEst) el.append(h('div', { class: 'nav-list' },
        navRow('verifier', 'Cotes à vérifier', { text: String(nEst), warn: true }, () => nextEstimated())));
      el.append(h('div', { class: 'nav-list' },
        navRow('pieces', 'Pièces et surfaces', rooms0.length ? String(rooms0.length) : '', () => openPage('pieces')),
        navRow('matieres', 'Murs et sols', '', () => openPage('matieres')),
        navRow('norme', 'Norme électrique', iss0.length ? { text: iss0.length + ' alerte' + (iss0.length > 1 ? 's' : ''), warn: true } : (plan.walls.length ? 'OK' : ''), () => openPage('norme')),
        navRow('elec', 'Plan électrique', nc ? nc + ' circuit' + (nc > 1 ? 's' : '') : '', () => openPage('elec')),
        navRow('etages', 'Étages et toit', [plan.level == null ? '' : Bld.levelName(plan.level), roofTxt].filter(Boolean).join(' · '), () => openPage('etages')),
        navRow('terrain', 'Terrain et parcelle', plan.terrain ? 'oui' : '', () => openPage('terrain')),
        navRow('version', 'Versions', plan.versions?.length ? String(plan.versions.length + 1) : '', () => openPage('version')),
        ng0 ? navRow('guides', 'Lignes de construction', String(ng0), () => openPage('guides')) : null,
        navRow('calques', 'Affichage et calques', '', () => openPage('calques'))));
      el.append(h('div', { class: 'nav-list' },
        navRow('facades', 'Façades et coupe…', '', showElevations, false),
        navRow('metres', 'Métrés…', '', showQuantities, false),
        navRow('schema', 'Schéma électrique…', '', showSchema, false),
        navRow('angles', 'Redresser les angles (90°)', '', () => doStraighten(), false)));
      el.append(h('p', { class: 'muted small', style: 'margin-top:14px' }, 'Clique sur un mur, une porte, une prise ou un meuble pour régler ses mesures.'));
      return;
    }
    el.append(h('button', { class: 'nav-back', onclick: () => { inspPage = null; renderInspector(); } }, svg('<path d="m15 6-6 6 6 6"/>'), plan.name));
    el.append(h('h3', { class: 'page-title' }, PAGE_TITLES[pg] || ''));
    if (pg === 'version') {
    if (plan.versions?.length) {
      el.append(selectField('Affichée', '', [['', plan.versionName || 'Version 1'], ...plan.versions.map((v) => [v.id, v.name])], (v) => { if (v) doSwitchVersion(v); }));
      el.append(selectField('Comparer avec', editor.compareVersion || '', [['', 'Ne pas comparer'], ...plan.versions.map((v) => [v.id, v.name])], (v) => { editor.compareVersion = v || null; plan2d.draw(); }));
    } else el.append(h('p', { class: 'muted small' }, 'Garde le plan actuel (ex. avant travaux) et dessine une autre version à côté.'));
    el.append(h('div', { class: 'btn-row' },
      h('button', { class: 'btn', onclick: () => askNewVersion() }, 'Nouvelle version…'),
      plan.versions?.length ? h('button', { class: 'btn', onclick: () => askDeleteVersion() }, 'Supprimer celle-ci') : null));
    }
    const rooms = findRooms(plan);
    if (pg === 'pieces') {
    el.append(h('div', { class: 'group-title' }, 'Mesures'));
    if (rooms.length) rooms.forEach((r, k) => el.append(h('div', { class: 'stat' }, h('span', {}, rooms.length > 1 ? 'Pièce ' + (k + 1) : 'Surface au sol'), h('b', {}, fmtArea(r.area)))));
    else el.append(h('div', { class: 'stat' }, h('span', {}, 'Surface'), h('b', {}, 'pièce non fermée')));
    el.append(h('div', { class: 'stat' }, h('span', {}, 'Murs'), h('b', {}, String(plan.walls.length))));
    const count = (k) => plan.items.filter((i) => i.kind === k).length;
    el.append(h('div', { class: 'stat' }, h('span', {}, 'Portes / fenêtres'), h('b', {}, count('door') + ' / ' + count('window'))));
    el.append(h('div', { class: 'stat' }, h('span', {}, 'Prises / interr. / lampes'), h('b', {}, `${count('outlet')} / ${count('lightSwitch')} / ${count('lamp')}`)));
    el.append(h('div', { class: 'stat' }, h('span', {}, 'Meubles'), h('b', {}, String(plan.furniture.length))));
    if (rooms.length) {
      el.append(h('div', { class: 'group-title' }, 'Type de pièce'));
      rooms.forEach((r, k) => {
        const us = usageOf(r, plan, rooms.length);
        const at = roomCenter(r);
        el.append(selectField((rooms.length > 1 ? 'Pièce ' + (k + 1) : 'Pièce') + ' · ' + fmtArea(r.area), us.u,
          Object.entries(USAGES).map(([v, o]) => [v, o.label + (us.guessed && v === us.u ? ' (deviné)' : '')]),
          (v) => ch((p) => setUsage(p, v, at))));
        // sol de cette pièce (v1.32)
        const rfl = roomFloorId(plan, r.pts);
        el.append(h('div', { class: 'small muted', style: 'margin:-2px 0 2px' }, 'Sol de cette pièce'));
        el.append(swatches([...Cat.FLOORS, ...photoSwatches()], rfl.includes('#') ? rfl : rfl.split('#')[0], (id) => ch((p) => { setRoomFloor(p, findRooms(p), at, id); }), floorFree(rfl)));
        el.append(h('button', { class: 'btn small', style: 'margin:-4px 0 8px', onclick: () => ch((p) => { const rr = findRooms(p).find((x) => dist(roomCenter(x), at) < 1) || r; spotGrid(p, rr); }) }, 'Poser des spots dans cette pièce'));
      });
    }
    }
    if (pg === 'norme') {
    const issues = checkNorms(plan).filter((n) => n.level > 0);
    if (!issues.length) el.append(h('p', { class: 'muted small' }, plan.walls.length ? 'Le plan respecte les minimums : prises, points lumineux, interrupteurs, hauteurs.' : 'Dessine une pièce pour vérifier prises, lampes et interrupteurs.'));
    else {
      for (const n of issues.slice(0, 4)) el.append(h('p', { class: 'small ' + (n.level === 2 ? 'danger-text' : 'warn-text'), style: 'margin:4px 0' }, (n.level === 2 ? '⛔ ' : '⚠ ') + n.text));
      if (issues.length > 4) el.append(h('p', { class: 'muted small' }, '… et ' + (issues.length - 4) + ' autre' + (issues.length > 5 ? 's' : '') + '.'));
      el.append(h('button', { class: 'btn', onclick: () => editor.acting(VOLUM, () => ch((p) => { completeNorms(p); })) }, 'Compléter selon la norme'));
    }
    }
    // plan électrique : circuits du tableau
    if (pg === 'elec') {
    el.append(h('label', { class: 'check' }, h('input', { type: 'checkbox', checked: editor.showElectric, onchange: (e) => { setElectric(e.target.checked); } }), 'Voir les circuits sur le plan'));
    // filtre (v1.33) : ne montrer qu'un circuit, une pièce ou un type ; le reste est estompé
    const fch = Elec.filterChoices(plan);
    if (editor.elecFilter && !fch.some((c) => c[0] === editor.elecFilter)) editor.elecFilter = '';
    el.append(selectField('Filtrer le plan', editor.elecFilter || '', fch, (v) => { editor.elecFilter = v; if (v && !editor.showElectric) setElectric(true); else { plan2d.draw(); renderInspector(); } }));
    for (const c of plan.circuits || []) {
      const n = Elec.countOf(c, plan), mx = Elec.maxPoints(c);
      el.append(h('div', { class: 'circuit-row' + (n > mx ? ' over' : '') },
        h('span', { class: 'dot', style: 'background:' + c.color }),
        h('input', { value: c.name, onchange: (e) => ch((p) => { const x = p.circuits.find((y) => y.id === c.id); if (x) x.name = e.target.value.trim() || x.name; }) }),
        h('select', { onchange: (e) => ch((p) => { const x = p.circuits.find((y) => y.id === c.id); if (x) x.amps = +e.target.value; }) }, [10, 16, 20, 32].map((a) => h('option', { value: a, selected: a === c.amps }, a + ' A'))),
        h('span', { class: 'small' }, `${n}/${mx}`),
        h('button', { class: 'icon-x', title: 'Supprimer le circuit', onclick: () => ch((p) => Elec.removeCircuit(p, c.id)) }, '×')));
    }
    for (const t of Elec.check(plan).slice(0, 4)) el.append(h('p', { class: 'small warn-text', style: 'margin:4px 0' }, '⚠ ' + t));
    el.append(h('div', { class: 'btn-row' },
      h('button', { class: 'btn', onclick: () => { editor.acting(VOLUM, () => ch((p) => { Elec.propose(p); })); setElectric(true); } }, (plan.circuits || []).length ? 'Refaire les circuits' : 'Proposer les circuits'),
      h('select', { class: 'btn', onchange: (e) => { const k = e.target.value; e.target.value = ''; if (k) ch((p) => { (p.circuits ||= []).push(Elec.newCircuit(k, p)); }); } },
        h('option', { value: '' }, '+ Circuit'), ['eclairage', 'prises', 'specialise'].map((k) => h('option', { value: k }, Elec.kindLabel(k))))));
    }
    // bâtiment : étages et toit
    if (pg === 'etages') {
    el.append(selectField('Niveau', plan.level == null ? '' : String(plan.level), [['', 'Plan seul (pas d\'étages)'], ...[-2, -1, 0, 1, 2, 3, 4, 5].map((l) => [String(l), Bld.levelName(l)])],
      (v) => ch((p) => { if (v === '') delete p.level; else p.level = +v; })));
    const addLevel = (up) => {
      const i = editor.planIndex;
      if (editor.plan.level == null) editor.plan.level = 0;
      editor.project.plans.push(Bld.newLevel(editor.plan, editor.project, up));
      editor.setPlan(editor.project.plans.length - 1); editor.persist(); refreshTitles(); void i;
    };
    el.append(h('div', { class: 'btn-row' },
      h('button', { class: 'btn', onclick: () => addLevel(true) }, 'Étage au-dessus'),
      h('button', { class: 'btn', onclick: () => addLevel(false) }, 'Sous-sol')));
    el.append(selectField('Toit', plan.roof || '', [['', 'Pas de toit'], ['plat', 'Toit plat'], ['deux-pans', '2 pans'], ['quatre-pans', '4 pans']],
      (v) => ch((p) => { if (v) p.roof = v; else delete p.roof; })));
    if (plan.roof && plan.roof !== 'plat') el.append(numField('Pente', plan.roofPitch ?? 35, '°', (v) => ch((p) => { p.roofPitch = Math.min(Math.max(v, 5), 60); }), { min: 5 }));
    if (plan.level != null) el.append(numField(plan.level === 0 ? 'Dalle du rez-de-chaussée' : 'Épaisseur du plancher', Struct.slabOf(plan), 'cm', (v) => ch((p) => { p.slab = Math.min(Math.max(v, 5), 80); }), { min: 5 }));
    if (plan.level != null) el.append(h('p', { class: 'muted small' }, `Sol à ${Math.round(Bld.elevation(plan, editor.project))} cm. Les autres niveaux s'affichent en 3D ; l'étage du dessous apparaît en gris sur le plan. Pour monter : Meubles → Bâtiment → Escalier.`));
    }
    // terrain et parcelle (v1.26)
    if (pg === 'terrain') {
    if (plan.level != null && plan.level !== 0) el.append(h('p', { class: 'muted small' }, 'Le terrain se règle sur le rez-de-chaussée.'));
    else if (!plan.terrain) {
      el.append(h('p', { class: 'muted small' }, 'Pose la maison sur sa parcelle : reculs par rapport aux limites, pente du terrain, emprise au sol.'));
      el.append(h('div', { class: 'btn-row' }, h('button', { class: 'btn', onclick: () => editParcel() }, 'Dessiner la parcelle…'), h('button', { class: 'btn', onclick: () => findCadastre() }, 'Cadastre…')));
    } else {
      const t = plan.terrain, area = t.area || Ter.polyArea(Ter.parcelPoints(t)) / 1e4;
      el.append(h('p', { class: 'small', style: 'margin:4px 0' }, `${t.ref || 'Parcelle'} · ${Math.round(area)} m²`));
      el.append(numField('Pente', t.slope || 0, '%', (v) => ch((p) => { p.terrain.slope = Math.min(Math.max(v, 0), 100); }), { min: 0, step: 0.5 }));
      el.append(selectField('Descend vers', String(t.slopeDir || 0), Ter.DIRS.map(([a, n]) => [String(a), n]), (v) => ch((p) => { p.terrain.slopeDir = +v; })));
      el.append(numField('Parcelle → est', t.x || 0, 'cm', (v) => ch((p) => { p.terrain.x = v; }), { min: -1e6 }));
      el.append(numField('Parcelle → sud', t.y || 0, 'cm', (v) => ch((p) => { p.terrain.y = v; }), { min: -1e6 }));
      el.append(numField('Rotation', t.rot || 0, '°', (v) => ch((p) => { p.terrain.rot = ((v % 360) + 360) % 360; }), { min: -360 }));
      el.append(h('div', { class: 'btn-row' }, h('button', { class: 'btn', onclick: () => editParcel() }, 'Changer…'), h('button', { class: 'btn', onclick: () => findCadastre() }, 'Cadastre…'),
        h('button', { class: 'btn danger', onclick: () => ch((p) => { delete p.terrain; }) }, 'Retirer')));
    }
    }
    const ng = Pre.guidesOf(plan).length;
    if (pg === 'guides') {
      el.append(h('div', { class: 'btn-row' }, h('span', { class: 'small', style: 'align-self:center' }, `${ng} ligne${ng > 1 ? 's' : ''}`),
        h('button', { class: 'btn', onclick: () => ch((p) => { p.guides = (p.guides || []).slice(0, -1); if (!p.guides.length) delete p.guides; }) }, 'Retirer la dernière'),
        h('button', { class: 'btn danger', onclick: () => ch((p) => { delete p.guides; }) }, 'Tout effacer')));
    }
    const hMax = plan.walls.length ? Math.max(...plan.walls.map((w) => w.height)) : PLAN_TYPES[plan.type].height;
    if (pg === 'matieres') {
    el.append(h('div', { class: 'group-title' }, 'Tous les murs'));
    el.append(numField('Hauteur', hMax, 'cm', (v) => ch((p) => p.walls.forEach((w) => { w.height = Math.max(v, 10); })), { min: 10 }));
    el.append(h('div', { class: 'group-title' }, 'Sol (toutes les pièces)'));
    el.append(swatches([...Cat.FLOORS, ...photoSwatches()], plan.floor.includes('#') ? plan.floor : plan.floor.split('#')[0], (id) => ch((p) => { p.floor = id; delete p.floors; }), floorFree(plan.floor)));
    if (findRooms(plan).length > 1) el.append(h('p', { class: 'muted small' }, 'Un sol différent dans une pièce : « Pièces et surfaces », ou le pinceau dans la 3D.'));
    el.append(h('div', { class: 'btn-row' }, h('button', { class: 'btn', onclick: () => addPhotoTexture((id) => ch((p) => { p.floor = id; })) }, 'Sol depuis une photo…')));
    el.append(h('div', { class: 'group-title' }, 'Couleur des murs'));
    el.append(swatches([...Cat.WALL_COLORS, ...photoSwatches()], plan.wallColor, (id) => ch((p) => { p.wallColor = id; }), hexFree));
    el.append(h('div', { class: 'btn-row' }, h('button', { class: 'btn', onclick: () => addPhotoTexture((id) => ch((p) => { p.wallColor = id; })) }, 'Murs depuis une photo…')));
    const phs = Cat.photos();
    if (phs.length) {
      el.append(h('div', { class: 'group-title' }, 'Matières photo du projet'));
      for (const t of phs) {
        el.append(h('div', { class: 'btn-row', style: 'align-items:center' },
          h('span', { class: 'swatch', style: `background:url(${t.data}) center/cover;flex:none` }),
          h('span', { class: 'small', style: 'flex:1' }, `${t.name} · ${String(t.size).replace('.', ',')} cm`),
          h('button', { class: 'btn danger', 'data-tip': 'Retirer cette matière', onclick: () => removePhotoTexture(t.id) }, '×')));
      }
    }
    }
    if (pg === 'calques') {
    const chk = (label, on, fn) => { const c = h('input', { type: 'checkbox', checked: on, onchange: (e) => { fn(e.target.checked); plan2d.draw(); } }); return h('label', { class: 'check' }, c, label); };
    el.append(chk('Cotes des murs', editor.showDims, (v) => { editor.showDims = v; }));
    el.append(chk('Surfaces des pièces', editor.showAreas, (v) => { editor.showAreas = v; }));
    el.append(chk('Alertes de la norme', editor.showNorms, (v) => { editor.showNorms = v; localStorage.setItem('volum.normes', v ? 'on' : 'off'); }));
    const lay = (label, k) => chk(label, editor.layers[k], (v) => { editor.layers[k] = v; localStorage.setItem('volum.calques', JSON.stringify(editor.layers)); });
    el.append(lay('Meubles', 'furniture'), lay('Prises, interrupteurs, lampes', 'items'), lay('Murs hachurés', 'hatch'), lay('Couches des murs', 'couches'), lay('Terrain et parcelle', 'terrain'), lay('Lignes de construction', 'guides'), lay('Cotes des portes et fenêtres (en chaîne)', 'chain'));
    if (plan.underlay?.length) el.append(lay('Fond de plan DXF', 'underlay'));
    }
    return;
  }

  const del = h('button', { class: 'btn danger', onclick: () => deleteSelection() }, 'Supprimer');
  if (editor.sel.kind === 'wall') {
    const w = sel;
    el.append(h('h3', {}, 'Mur'), h('div', { class: 'sub' }, 'Tire un bout pour l\'allonger : les murs accrochés suivent.'));
    // v1.37 : deux onglets, comme dans Pages (Style / Disposition) : on ne voit que ce qu'on règle
    el.append(h('div', { class: 'seg seg-full', role: 'tablist' }, [['mesures', 'Mesures'], ['couleur', 'Couleur']].map(([k, n]) =>
      h('button', { role: 'tab', 'aria-selected': String(wallTab === k), class: wallTab === k ? 'on' : '', onclick: () => { wallTab = k; renderInspector(); } }, n))));
    if (wallTab === 'mesures') {
    if (w.estimated) {
      // v1.40 : longueur estimée par l'IA (photos, vidéo) : on la confirme ou on tape la vraie mesure
      const left = editor.plan.walls.filter((x) => x.estimated && x.id !== w.id).length;
      el.append(h('div', { class: 'verify-box', role: 'status' },
        h('p', { class: 'small warn-text', style: 'margin:0 0 4px;font-weight:600' }, '≈ Longueur estimée, à vérifier'),
        h('p', { class: 'small muted', style: 'margin:0 0 8px' }, 'L\'IA l\'a estimée sur les photos ou la vidéo. Mesure ce mur au mètre : si c\'est juste, confirme ; sinon tape la vraie longueur juste en dessous.'),
        h('div', { class: 'btn-row' },
          h('button', { class: 'btn primary', onclick: () => { ch(() => { delete w.estimated; }); if (left) nextEstimated(); } }, 'C\'est juste'),
          left ? h('button', { class: 'btn', onclick: () => nextEstimated(w.id) }, `Suivante (${left})`) : null)));
    }
    el.append(numField('Longueur', wallLength(w), 'cm', (v) => ch(() => { setWallLength(w, v); delete w.estimated; }), { min: 5 }));
    el.append(numField('Hauteur', w.height, 'cm', (v) => ch(() => { w.height = Math.max(v, 10); }), { min: 10 }));
    el.append(numField('Épaisseur', w.thickness, 'cm', (v) => ch(() => { w.thickness = Math.min(Math.max(v, 2), 100); delete w.layers; delete w.composition; }), { min: 2 }));
    el.append(selectField('Composition', w.layers?.length ? (w.composition || '?') : '', [['', 'Mur simple'], ...Struct.COMPOSITIONS.map((c) => [c.id, c.name]), ...(w.layers?.length && !Struct.COMPOSITIONS.some((c) => c.id === w.composition) ? [['?', 'Couches importées']] : [])],
      (v) => ch(() => { if (v !== '?') Struct.setComposition(w, v); })));
    if (w.layers?.length) {
      el.append(h('div', { class: 'layers' }, ...w.layers.map((l) => h('div', { class: 'layer' }, h('i', { style: `background:${Struct.layerColor(l)}` }), h('span', {}, l.name), h('b', {}, String(l.thickness).replace('.', ',') + ' cm')))));
      el.append(h('div', { class: 'btn-row' }, h('button', { class: 'btn', onclick: () => ch(() => Struct.flipLayers(w)) }, 'Retourner les couches')));
    }
    el.append(h('label', { class: 'check' }, h('input', { type: 'checkbox', checked: !w.hideDim, onchange: (e) => ch(() => { if (e.target.checked) delete w.hideDim; else w.hideDim = true; }) }), 'Afficher la cote'));
    }
    // couleur : les deux côtés, ou un seul (ex. faïence côté salle de bain, peinture côté chambre) (v1.32)
    if (wallTab === 'couleur') {
    const sides = [[0, 'Les deux côtés'], [1, wallSideName(editor.plan, w, 1)], [-1, wallSideName(editor.plan, w, -1)]];
    if (!sides.some(([s]) => s === wallSide)) wallSide = 0;
    el.append(h('div', { class: 'seg', style: 'display:flex;gap:4px;flex-wrap:wrap;margin:2px 0 6px' }, sides.map(([s, name]) => h('button', { class: 'btn small' + (s === wallSide ? ' primary' : ''), onclick: () => { wallSide = s; renderInspector(); plan2d.sideMark = s ? { wall: w.id, side: s } : null; plan2d.draw(); } }, name))));
    plan2d.sideMark = wallSide ? { wall: w.id, side: wallSide } : null;
    const curC = wallSide === 0 ? (w.color || '') : (wallSide === 1 ? w.colorA : w.colorB) || '';
    const paint = (o, id) => {
      if (wallSide === 0) { if (id) o.color = id; else delete o.color; delete o.colorA; delete o.colorB; }
      else { const k = wallSide === 1 ? 'colorA' : 'colorB'; if (id) o[k] = id; else delete o[k]; }
    };
    el.append(swatches([{ id: '', name: wallSide ? 'Comme le mur' : 'Comme les autres', hex: 'linear-gradient(135deg,#fff 45%,#d33 46%,#d33 54%,#fff 55%)' }, ...Cat.WALL_COLORS, ...photoSwatches()], curC, (id) => ch(() => paint(w, id)), hexFree));
    el.append(h('div', { class: 'btn-row' }, h('button', { class: 'btn', onclick: () => addPhotoTexture((id) => ch((p) => { const o = p.walls.find((x) => x.id === w.id); if (o) paint(o, id); })) }, wallSide ? 'Ce côté depuis une photo…' : 'Ce mur depuis une photo…')));
    el.append(h('p', { class: 'muted small' }, 'Une partie du mur seulement : « Couper en deux » (ou double-clic sur le mur pour un coin), puis colore chaque morceau.'));
    } else plan2d.sideMark = null;
    el.append(h('div', { class: 'btn-row' },
      h('button', { class: 'btn', onclick: () => ch((p) => { splitWall(p, w.id, wallLength(w) / 2); }) }, 'Couper en deux'),
      h('button', { class: 'btn', onclick: () => offsetWall(w) }, 'Décaler…'), del));
  } else if (editor.sel.kind === 'item') {
    const i = sel, k = ITEM_KINDS[i.kind];
    el.append(h('h3', {}, i.kind === 'lamp' ? Lights.lampName(i) : i.kind === 'door' ? Doors.doorLabel(i) : i.kind === 'window' ? Win.windowLabel(i) : i.kind === 'outlet' || i.kind === 'lightSwitch' ? fittingName(i) : k.label));
    const w = editor.plan.walls.find((x) => x.id === i.wallID);
    if (i.kind === 'door' || i.kind === 'window') {
      el.append(h('div', { class: 'sub' }, 'Fais-la glisser le long du mur.'));
      // type de porte, sens d'ouverture et de coulissement (v1.46)
      if (i.kind === 'door') el.append(groupField('Type', Doors.doorType(i).id, Doors.DOOR_TYPES.map((d) => [d.id, d.name, Doors.doorFamily(d)]), (v) => ch(() => Doors.setDoorType(i, v))));
      if (i.kind === 'window') el.append(groupField('Type', Win.windowType(i).id, Win.WINDOW_TYPES.map((d) => [d.id, d.name, Win.windowFamily(d)]), (v) => ch(() => Win.setWindowType(i, v))));   // v1.59
      el.append(numField('Largeur', i.width, 'cm', (v) => ch(() => { i.width = Math.max(v, 20); }), { min: 20 }));
      el.append(numField('Hauteur', i.height, 'cm', (v) => ch(() => { i.height = Math.max(v, 20); }), { min: 20 }));
      if (i.kind === 'door' && w) {
        const t = Doors.doorType(i);
        if (t.leaf) {
          el.append(numField('Vantail principal', Math.round(Doors.mainLeaf(i)), 'cm', (v) => ch(() => { i.leaf = Math.min(Math.max(v, 20), i.width - 20); if (Math.abs(i.leaf - i.width / 2) < 0.5) delete i.leaf; }), { min: 20 }));
          el.append(h('p', { class: 'muted small' }, `Autre vantail : ${Math.round(i.width - Doors.mainLeaf(i))} cm.`));
        }
        if (Doors.hasSide(i)) {
          const lab = t.slide ? 'Rail' : t.garage ? 'Se range' : t.fold ? 'Se replie' : 'S\'ouvre vers';
          el.append(selectField(lab, String(i.side === -1 ? -1 : 1), [1, -1].map((s) => [String(s), wallSideName(editor.plan, w, s).replace('Côté', 'côté')]), (v) => ch(() => { i.side = +v; })));
        }
        if (Doors.hasHand(i)) {
          const opts = t.slide || t.pocket ? [['gauche', 'Vers la gauche'], ['droite', 'Vers la droite']]
            : t.leaf ? [['gauche', 'Grand vantail à gauche'], ['droite', 'Grand vantail à droite']]
            : t.fold || t.both ? [['gauche', 'À gauche'], ['droite', 'À droite']]
            : [['gauche', 'Poussant gauche'], ['droite', 'Poussant droite']];
          el.append(selectField(t.slide || t.pocket ? 'Coulisse' : t.fold ? 'Se replie' : t.both ? 'Gonds' : 'Sens', Doors.handOf(w, i), opts, (v) => ch(() => Doors.setHand(w, i, v))));
          el.append(h('p', { class: 'muted small' }, t.slide ? `Vu depuis le côté du rail (${wallSideName(editor.plan, w, i.side === -1 ? -1 : 1).toLowerCase()}).`
            : t.pocket ? `Vu depuis le ${wallSideName(editor.plan, w, i.side === -1 ? -1 : 1).toLowerCase()}.`
            : t.fold ? 'Vu depuis l\'autre côté.' : 'Vu depuis le côté où l\'on pousse la porte.'));
        }
      }
      if (i.kind === 'window') el.append(numField('Allège (du sol)', i.elevation, 'cm', (v) => ch(() => { i.elevation = Math.max(v, 0); })));
      if (i.kind === 'window' && w) {
        // côté d'ouverture et gonds (v1.59)
        if (Win.hasSide(i)) el.append(selectField('S\'ouvre vers', String(i.side === -1 ? -1 : 1), [1, -1].map((s) => [String(s), wallSideName(editor.plan, w, s).replace('Côté', 'côté')]), (v) => ch(() => { i.side = +v; })));
        if (Win.hasHand(i)) {
          el.append(selectField('Gonds', Doors.handOf(w, i), [['gauche', 'À gauche'], ['droite', 'À droite']], (v) => ch(() => Doors.setHand(w, i, v))));
          el.append(h('p', { class: 'muted small' }, 'Vu depuis le côté où elle s\'ouvre.'));
        }
      }
    } else if (i.kind === 'lamp') {
      // type de lampe et ampoule (v1.59, web/js/lights.js)
      const t = Lights.lampType(i), top = () => (editor.plan.walls.length ? Math.max(...editor.plan.walls.map((x) => x.height)) : 250);
      el.append(h('div', { class: 'sub' }, t.place === 'wall' ? 'Pose-la près d\'un mur : elle s\'y accroche.' : t.place === 'floor' ? 'Posée au sol : fais-la glisser où tu veux.' : t.linear ? 'Fais-la glisser ; règle sa longueur et son sens.' : 'Fais-la glisser au plafond.'));
      el.append(groupField('Type', t.id, Lights.LAMP_TYPES.map((x) => [x.id, x.name, Lights.lampFamily(x)]), (v) => ch(() => Lights.setLampType(i, v, top()))));
      el.append(numField('Hauteur du sol', i.elevation, 'cm', (v) => ch(() => { i.elevation = Math.max(v, 20); })));
      if (t.linear) {
        el.append(numField('Longueur', i.width, 'cm', (v) => ch(() => { i.width = Math.max(v, 10); }), { min: 10 }));
        el.append(selectField('Sens', String(((+i.angle || 0) % 180 + 180) % 180), [['0', 'Horizontal ↔'], ['90', 'Vertical ↕'], ['45', 'En biais ⤢'], ['135', 'En biais ⤡']], (v) => ch(() => { if (+v) i.angle = +v; else delete i.angle; })));
      } else el.append(numField(['spot', 'spot-saillie', 'hublot', 'plafonnier', 'boule', 'lustre', 'lampadaire', 'borne'].includes(t.id) ? 'Diamètre' : 'Largeur', i.width, 'cm', (v) => ch(() => { i.width = Math.max(v, 3); }), { min: 3 }));
      el.append(h('div', { class: 'group-title' }, 'Ampoule'));
      const sockets = Lights.SOCKETS.includes(Lights.socketOf(i)) ? Lights.SOCKETS : [...Lights.SOCKETS, Lights.socketOf(i)];
      el.append(selectField('Culot', Lights.socketOf(i), sockets.map((x) => [x, x]), (v) => ch(() => { if (v === t.socket) delete i.socket; else i.socket = v; })));
      el.append(numField('Puissance (LED)', Lights.wattsOf(i), 'W', (v) => ch(() => { v = Math.min(Math.max(v, 1), 200); if (v === t.watts) delete i.watts; else i.watts = v; }), { min: 1 }));
      el.append(selectField('Teinte', String(Lights.kelvinOf(i)), Lights.TINTS.map((x) => [String(x.k), x.name]), (v) => ch(() => { if (+v === 2700) delete i.kelvin; else i.kelvin = +v; })));
      el.append(h('p', { class: 'muted small' }, `Environ ${Lights.lumensOf(i)} lumens. La teinte et la puissance se voient en 3D quand la lampe est allumée.`));
      el.append(h('button', { class: 'btn small', style: 'margin:0 0 6px', onclick: () => ch((p) => { for (const x of p.items) if (x.kind === 'lamp' && (x.style || '') === (i.style || '')) { for (const f of ['socket', 'watts', 'kelvin']) { if (i[f] != null) x[f] = i[f]; else delete x[f]; } } }) },
        'La même ampoule pour toutes les lampes de ce type'));
    } else {
      el.append(h('div', { class: 'sub' }, 'Fais-la glisser le long du mur, ou de l\'autre côté.'));
      // type de prise / d'interrupteur = son symbole électrique (v1.59) : il change aussi l'aspect en 3D
      el.append(groupField('Type', Sym.symbolOf(i)?.id || '', Sym.SYMBOLS.filter((s) => s.kind === i.kind && !s.board).map((s) => [s.id, s.name, s.group]), (v) => ch(() => { i.symbol = v; })));
      el.append(numField('Hauteur du sol', i.elevation, 'cm', (v) => ch(() => { i.elevation = Math.max(v, 0); })));
    }
    if (i.kind === 'outlet' || i.kind === 'lightSwitch') {
      // finition (couleur) en 3D (v1.32) : blanc, alu, laiton, noir…
      el.append(h('div', { class: 'group-title' }, 'Finition'));
      el.append(swatches(Cat.FINISHES, i.color || '', (id) => ch(() => { if (id) i.color = id; else delete i.color; }), hexFree));
      el.append(h('button', { class: 'btn small', style: 'margin:0 0 6px', onclick: () => ch((p) => { for (const x of p.items) if (x.kind === 'outlet' || x.kind === 'lightSwitch') { if (i.color) x.color = i.color; else delete x.color; } }) },
        'La même pour toutes les prises et interrupteurs'));
    }
    if (Elec.isElectric(i)) {
      const plan = editor.plan;
      el.append(h('div', { class: 'group-title' }, 'Plan électrique'));
      if (i.kind === 'lamp') el.append(selectField('Symbole', Sym.symbolOf(i)?.id || '', Sym.SYMBOLS.filter((s) => s.kind === i.kind).map((s) => [s.id, s.name]), (v) => ch((p) => {
        if (i.kind === 'lamp') {
          // un symbole d'un autre type de lampe change le type (v1.59) ; sinon le symbole est gardé (ex. point d'attente DCL)
          const t = Lights.typeForSymbol(v), top = p.walls.length ? Math.max(...p.walls.map((x) => x.height)) : 250;
          if (t && Lights.lampType(i).sym !== v) Lights.setLampType(i, t.id, top, false);
          if (Lights.lampType(i).sym === v) delete i.symbol; else i.symbol = v;
        } else i.symbol = v;
      })));
      el.append(textField('Repère (sur le schéma)', i.label || '', (v) => ch(() => { if (v.trim()) i.label = v.trim(); else delete i.label; })));
      el.append(selectField('Circuit', i.circuit || '', [['', 'Aucun circuit'], ...(plan.circuits || []).map((c) => [c.id, `${c.name} · ${c.amps} A`]), ['+', 'Nouveau circuit…']], (v) => ch((p) => {
        if (v === '+') { const c = Elec.newCircuit(i.kind === 'outlet' ? 'prises' : 'eclairage', p); (p.circuits ||= []).push(c); i.circuit = c.id; }
        else if (v) i.circuit = v; else delete i.circuit;
      })));
      if (i.kind === 'lightSwitch') {
        const lamps = plan.items.filter((x) => x.kind === 'lamp');
        if (lamps.length) el.append(h('button', { class: 'btn' + (editor.linking === i.id ? ' primary' : ''), style: 'margin:4px 0', onclick: () => { editor.setLinking(editor.linking === i.id ? null : i.id); updateHint(); } },
          editor.linking === i.id ? 'Terminer' : 'Relier à des lampes sur le plan…'));
        if (!lamps.length) el.append(h('p', { class: 'muted small' }, 'Pose une lampe ou un spot : tu pourras dire ici quelles lampes cet interrupteur allume.'));
        else {
          el.append(h('p', { class: 'small', style: 'margin:6px 0 2px' }, 'Allume :'));
          for (const l of lamps) {
            const name = lampList(plan).find((x) => x.id === l.id)?.name || 'Lampe';
            el.append(h('label', { class: 'check' }, h('input', { type: 'checkbox', checked: (i.controls || []).includes(l.id), onchange: (e) => ch(() => {
              const c = new Set(i.controls || []); if (e.target.checked) c.add(l.id); else c.delete(l.id); i.controls = [...c];
            }) }), name));
          }
        }
      }
    }
    if (w) el.append(numField('Depuis le début du mur', i.t, 'cm', (v) => ch(() => { i.t = Math.min(Math.max(v, 0), wallLength(w)); })));
    const row = h('div', { class: 'btn-row' });
    if (k.onWall && i.kind !== 'window' && i.kind !== 'door') row.append(h('button', { class: 'btn', onclick: () => ch(() => { i.side = -i.side; }) }, 'Changer de côté'));
    row.append(del);
    el.append(row);
  } else {
    const f = sel;
    el.append(h('h3', {}, f.name), h('div', { class: 'sub' }, 'Fais-le glisser. R pour pivoter de 90°.'));
    // type de meuble (v1.59) : un autre modèle de la même catégorie, à la même place
    const vars = Cat.variants(f.model);
    if (vars.length > 1) el.append(groupField('Type', f.model, vars.map((m) => [m.id, m.name, m.family]), (v) => ch(() => Cat.setModel(f, v))));
    el.append(numField('Largeur', f.width, 'cm', (v) => ch(() => { f.width = Math.max(v, 1); }), { min: 1 }));
    el.append(numField('Profondeur', f.depth, 'cm', (v) => ch(() => { f.depth = Math.max(v, 1); }), { min: 1 }));
    el.append(numField('Hauteur', f.height, 'cm', (v) => ch(() => { f.height = Math.max(v, 1); }), { min: 1 }));
    el.append(numField('Hauteur du bas', Math.round(Struct.baseOf(f, editor.plan)), 'cm', (v) => ch(() => { f.elevation = Math.max(v, 0); })));
    el.append(numField('Rotation', f.rotation || 0, '°', (v) => ch(() => { f.rotation = ((v % 360) + 360) % 360; }), { min: -360 }));
    el.append(h('div', { class: 'group-title' }, 'Couleur'));
    el.append(swatches(Cat.COLORS, f.color, (id) => ch(() => { f.color = id; }), hexFree));
    el.append(h('div', { class: 'btn-row' },
      h('button', { class: 'btn', onclick: () => rotateSel() }, 'Pivoter 90°'),
      h('button', { class: 'btn', onclick: () => duplicateSel() }, 'Dupliquer'), del));
  }
}

function deleteSelection() {
  const s = editor.sel; if (!s) return;
  editor.change((p) => {
    if (s.kind === 'wall') deleteWall(p, s.id);
    else if (s.kind === 'item') p.items = p.items.filter((i) => i.id !== s.id);
    else p.furniture = p.furniture.filter((f) => f.id !== s.id);
  });
  editor.select(null);
}
function rotateSel() { const f = editor.selected(); if (f && editor.sel.kind === 'furniture') editor.change(() => { f.rotation = ((f.rotation || 0) + 90) % 360; }); }
function duplicateSel() {
  const f = editor.selected(); if (!f || editor.sel.kind !== 'furniture') return;
  editor.change((p) => { const c = { ...f, id: uid(), pos: P(f.pos.x + 30, f.pos.y + 30) }; p.furniture.push(c); editor.sel = { kind: 'furniture', id: c.id }; });
}

// ---------- plans du projet, menu ----------
function refreshTitles() {
  const p = editor.project; if (!p) return;
  $('#project-name').value = p.name;
  const s = $('#plan-select'); s.innerHTML = '';
  p.plans.forEach((pl, k) => s.append(h('option', { value: k, selected: k === editor.planIndex }, pl.name)));
  s.append(h('option', { value: 'new' }, '+ Nouveau plan…'));
  document.title = p.name + ' — Volum';
}

async function addPlan() {
  const r = await dialog('Nouveau plan dans ce projet', 'Pratique pour faire pièce par pièce.', [
    { id: 'name', label: 'Nom', value: 'Pièce ' + (editor.project.plans.length + 1) },
    { id: 'type', label: 'Type', type: 'select', value: 'piece', options: Object.entries(PLAN_TYPES).map(([k, v]) => [k, v.label]) },
    { id: 'w', label: 'Largeur', type: 'number', value: 350, unit: 'cm' },
    { id: 'd', label: 'Longueur', type: 'number', value: 300, unit: 'cm' },
  ], 'Créer');
  if (!r) { refreshTitles(); return; }
  const pl = makePlan(r.name || 'Plan', r.type);
  if (r.w > 0 && r.d > 0 && r.type !== 'maison') addRectangle(pl, r.w, r.d);
  editor.project.plans.push(pl);
  editor.setPlan(editor.project.plans.length - 1);
  editor.persist();
}

function download(name, data, type) {
  const a = h('a', { href: URL.createObjectURL(new Blob([data], { type })), download: name });
  document.body.append(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(a.href), 2000);
}
const safe = (s) => (s || 'Volum').replace(/[\\/:*?"<>|]/g, '-');

function buildMenu() {
  const m = $('#menu'); m.innerHTML = '';
  const item = (label, fn, key) => h('button', { onclick: () => { m.hidden = true; fn(); } }, label, key ? h('span', {}, key) : null);
  m.append(
    h('div', { class: 'lbl' }, 'Projet'),
    item('Accueil', async () => { if (await leaveProject()) showHome(); }),
    item('Enregistrer', () => editor.saveNow(), 'Ctrl/⌘ S'),
    item('Journal des modifications…', showJournal, 'J'),
    item((editor.showElectric ? '✓ ' : '') + 'Plan électrique (circuits)', () => setElectric(!editor.showElectric)),
    item('Schéma électrique (unifilaire)…', showSchema, 'U'),
    item((editor.autoSave ? '✓ ' : '') + 'Sauvegarde automatique', () => { editor.autoSave = !editor.autoSave; buildMenu(); }),
    item('Enregistrer en .volum…', () => download(safe(editor.project.name) + '.volum', exportProject(editor.project), 'application/json'), 'Maj Ctrl/⌘ S'),
    item('Ouvrir un .volum…', () => $('#file-input').click(), 'Ctrl/⌘ O'),
    ...(Cloud.available() ? [item(Cloud.connected() ? 'Mon compte et le cloud…' : 'Se connecter (cloud)…', () => showAccount())] : []),
    ...(Cloud.connected() ? [item('Fiche du projet et partage…', showProjectFiche)] : []),
    item('Exporter le plan en image (PNG)', exportPNG),
    item('Façades et coupe…', showElevations, 'G'),
    item('Métrés et quantités…', showQuantities, 'Q'),
    item('Exporter en PDF (dossier de plans)…', exportPDF, 'Ctrl/⌘ P'),
    item('Exporter le plan en DXF (AutoCAD…)', exportDXF),
    item('Exporter la 3D (OBJ, GLB, USDZ, STL)…', export3D),
    item('Exporter en IFC (BIM : ArchiCAD, Revit…)', exportIFC),
    item('Importer un IFC (ArchiCAD, Revit…)…', importIFCFile),
    item('Importer un DXF comme fond de plan…', importDXF),
    ...(editor.plan?.underlay?.length ? [item('Retirer le fond de plan DXF', () => editor.change((p) => { delete p.underlay; }))] : []),
    h('hr'),
    h('div', { class: 'lbl' }, 'Rendu'),
    item('Image HD (4K) de la vue 3D', () => renderMedia('image')),
    item('Panorama 360°', () => renderMedia('pano')),
    item('Vidéo du tour (10 s)', () => renderMedia('video')),
    item('Réalité virtuelle (casque)…', () => renderMedia('vr')),
    h('hr'),
    h('div', { class: 'lbl' }, 'Plan'),
    item('Nouveau plan…', addPlan),
    item('Renommer ce plan…', async () => {
      const r = await dialog('Renommer le plan', '', [{ id: 'name', label: 'Nom', value: editor.plan.name }]);
      if (r?.name) editor.change((p) => { p.name = r.name; }, { snap: false });
    }),
    item('Supprimer ce plan', async () => {
      if (editor.project.plans.length < 2) { await dialog('Impossible', 'Un projet garde au moins un plan.', [], 'OK'); return; }
      if (await confirmBox('Supprimer « ' + editor.plan.name + ' » ?', 'Ce plan sera effacé.', 'Supprimer')) {
        editor.project.plans.splice(editor.planIndex, 1); editor.setPlan(0); editor.persist();
      }
    }),
    item('Nouvelle version du plan (avant / après)…', askNewVersion),
    item('Redresser les angles (90°)', doStraighten),
    item('Vérifier la norme électrique (NF C 15-100)…', showNorms),
    item('Demander à ' + currentAI().name + '…', askClaude, 'K'),
    item('Choisir mon IA…', () => showWelcome(AI_PAGE)),
    item('Importer des objets ou une bibliothèque…', () => importLibrary(false)),
    item('Revoir la présentation de Volum', () => showWelcome(0)),
    item('Visite 3D à hauteur d\'yeux', async () => { if (view === 'plan') setView('3d'); await ensure3D(); toggleWalk(); }),
    h('hr'),
    item('Raccourcis clavier', showShortcuts),
    item('À propos de Volum', () => showAbout()),
    h('div', { class: 'lbl' }, 'Volum ' + (VERSION.version ? 'v' + VERSION.version : 'web')),
  );
}

// ---------- versions du plan, redresser ----------
async function askNewVersion() {
  const plan = editor.plan; if (!plan) return;
  const fields = [];
  if (!plan.versionName) fields.push({ id: 'keep', label: 'Nom de la version actuelle', value: 'Avant travaux' });
  fields.push({ id: 'name', label: 'Nom de la nouvelle version', value: plan.versions?.length ? 'Version ' + (plan.versions.length + 2) : 'Après travaux' });
  const r = await dialog('Nouvelle version du plan', 'La version actuelle reste gardée telle quelle. Tu continues sur une copie.', fields, 'Créer');
  if (!r?.name) return;
  editor.change((p) => newVersion(p, r.name, r.keep || null));
  editor.compareVersion = editor.plan.versions[0]?.id || null;
  plan2d.draw(); renderInspector();
}
function doSwitchVersion(id) {
  const cur = editor.plan.versionName;
  editor.change((p) => switchVersion(p, id));
  if (editor.compareVersion) editor.compareVersion = editor.plan.versions.find((v) => v.name === cur)?.id || null;
  plan2d.draw(); renderInspector(); rebuild3D(true);
}
async function askDeleteVersion() {
  const plan = editor.plan; if (!plan?.versions?.length) return;
  if (!(await confirmBox('Supprimer la version « ' + (plan.versionName || 'Version 1') + ' » ?', 'Tu passes sur « ' + plan.versions[0].name + ' ». Ctrl/⌘ Z pour annuler.', 'Supprimer'))) return;
  editor.compareVersion = null;
  editor.change((p) => deleteCurrentVersion(p));
  renderInspector();
}
async function doStraighten() {
  let n = 0;
  editor.acting(VOLUM, () => editor.change((p) => { n = straighten(p); }));
  await dialog(n ? `${n} mur${n > 1 ? 's' : ''} redressé${n > 1 ? 's' : ''}` : 'Le plan est déjà à l\'équerre',
    n ? 'Les angles presque droits (à 7° près) sont maintenant de vrais 90°. Les coins restent accrochés. Ctrl/⌘ Z pour annuler.' : 'Les murs presque droits sont déjà bien droits.', [], 'OK');
}

/** Vidéo de la pièce → 2 planches de 4 images à glisser dans la conversation (les IA ne lisent pas les vidéos). */
async function videoToImages(note, ai) {
  const file = await new Promise((resolve) => {
    const inp = h('input', { type: 'file', accept: 'video/*', style: 'display:none' });
    inp.addEventListener('change', () => resolve(inp.files[0] || null)); document.body.append(inp); inp.click(); setTimeout(() => inp.remove(), 60000);
  });
  if (!file) return;
  note.textContent = 'Volum prend 8 images dans la vidéo…';
  try {
    const blobs = await Video.sheets(await Video.frames(file, 8));
    const base = safe((file.name || 'video').replace(/\.[^.]+$/, ''));
    blobs.forEach((b, i) => download(`${base} - images ${i + 1}.jpg`, b, 'image/jpeg'));
    note.textContent = `${blobs.length} planches de 4 images enregistrées dans tes téléchargements. Glisse-les dans ${ai.name} avec ta question, par exemple : « Dessine le plan de cette pièce. Le grand mur fait 380 cm. » ${ai.name} estime les longueurs : elles seront marquées « à vérifier ».`;
  } catch {
    note.textContent = 'Je n\'arrive pas à lire cette vidéo dans le navigateur. Essaie une vidéo .mp4 ou .mov, ou prends des photos.';
  }
}

/** Cotes estimées par l'IA (v1.40) : sélectionne le prochain mur à vérifier (après `after`), onglet Mesures. */
function nextEstimated(after) {
  const ws = (editor.plan?.walls || []).filter((w) => w.estimated);
  if (!ws.length) { renderInspector(); return; }
  const k = ws.findIndex((w) => w.id === after);
  wallTab = 'mesures';
  editor.select({ kind: 'wall', id: ws[(k + 1) % ws.length].id });
}

// ---------- Claude (sans clé API : on passe par claude.ai, avec l'abonnement de chacun) ----------
let claudeText = '';
function askClaude() {
  const plan = editor.plan; if (!plan) return;
  const back = $('#dialog'); back.innerHTML = '';
  const close = () => { back.hidden = true; back.innerHTML = ''; };
  const q = h('textarea', { rows: 3, placeholder: 'Ex. : aménage la chambre avec un lit 140, un bureau et une armoire', style: 'width:100%;box-sizing:border-box;font:inherit;padding:8px;border-radius:8px;border:1px solid var(--line);background:var(--surface)' });
  q.value = claudeText;
  const ai = currentAI();
  const reply = h('textarea', { rows: 4, placeholder: `Colle ici la réponse de ${ai.name} (bouton « Copier » sous sa réponse)`, style: 'width:100%;box-sizing:border-box;font:inherit;padding:8px;border-radius:8px;border:1px solid var(--line);background:var(--surface)' });
  const note = h('p', { class: 'muted small', id: 'claude-note' }, '');
  const changesBox = h('div', { class: 'ai-changes', id: 'ai-changes' });
  const send = async (confirmed = false) => {
    const text = q.value.trim(); if (!text) { q.focus(); return; }
    claudeText = text;
    // v1.42 : d'abord les étapes, à lire tranquillement ; l'IA ne s'ouvre qu'avec « J'ai compris »
    if (!confirmed && !localStorage.getItem('volum.etapesIA')) { showSteps(); return; }
    const prompt = buildPrompt(editor.plan, text);
    let copied = false;
    try { await navigator.clipboard.writeText(prompt); copied = true; } catch { /* navigateur sans presse-papiers */ }
    const ai = currentAI();
    const l = aiLink(ai, prompt);
    window.open(l.url, '_blank', 'noopener');
    note.textContent = (l.prefilled ? `${ai.name} est ouvert avec ta question et le plan : envoie-la là-bas.`
      : copied ? `${ai.name} est ouvert : colle la question (Ctrl/⌘ V, elle est copiée) et envoie.` : 'Je n\'ai pas pu copier la question : réessaie depuis un navigateur récent.')
      + ` Quand ${ai.name} a répondu, copie sa réponse et colle-la ci-dessous.`;
    reply.focus();
  };
  const apply = () => {
    const list = parseActions(reply.value || '');
    if (!list) { note.textContent = `Je ne trouve pas de changements dans ce texte. Copie toute la réponse de ${ai.name} (elle finit par un bloc « volum »). Si elle n'a rien proposé, demande-lui : « donne-moi le bloc volum ».`; return; }
    let r;
    const before = JSON.parse(JSON.stringify(editor.plan));
    editor.acting(aiAuthor(ai.name), () => editor.change((p) => { r = applyActions(p, list); }));
    if (!r.done) editor.undo();
    const nEst = r.done ? editor.plan.walls.filter((w) => w.estimated && !before.walls.some((b) => b.id === w.id)).length : 0;
    note.textContent = (r.done ? `${r.done} changement${r.done > 1 ? 's' : ''} appliqué${r.done > 1 ? 's' : ''} au plan.` : 'Aucun changement n\'a pu être appliqué.')
      + (nEst ? ` ${nEst} longueur${nEst > 1 ? 's' : ''} estimée${nEst > 1 ? 's' : ''} : vérifie-les au mètre (en ambre sur le plan, ligne « Cotes à vérifier »).` : '')
      + (r.errors.length ? ' Pas fait : ' + r.errors.join(' ; ') : '');
    changesBox.innerHTML = '';
    if (r.done) {
      reply.value = ''; rebuild3D(true);
      const d = describeChanges(before, editor.plan);
      plan2d.highlightIds(d.changed);
      changesBox.append(h('b', {}, `Ce que ${ai.name} a changé :`), h('ul', {}, d.lines.slice(0, 25).map((l) => h('li', {}, l))),
        h('button', { type: 'button', class: 'btn', onclick: () => { editor.undo(); changesBox.innerHTML = ''; note.textContent = 'Changements annulés.'; } }, 'Annuler ces changements'));
    }
  };
  // les étapes (v1.42) : prennent la place de la fenêtre jusqu'à « J'ai compris »
  const showSteps = () => {
    const willFill = !!ai.q && aiLink(ai, buildPrompt(editor.plan, q.value.trim())).prefilled;
    const hide = h('input', { type: 'checkbox' });
    const steps = [
      willFill ? `${ai.site} s'ouvre dans un nouvel onglet, avec ta question et tout ton plan déjà écrits.`
        : `${ai.site} s'ouvre dans un nouvel onglet. Ta question et ton plan sont copiés : clique dans la case de message et colle (Ctrl V ou ⌘ V).`,
      `Connecte-toi à ${ai.name} la première fois, puis envoie la question.`,
      'Tu as des photos ou une vidéo de la pièce ? Glisse-les dans la conversation (pour une vidéo : « Images d\'une vidéo… » ici).',
      `Quand ${ai.name} a répondu, clique « Copier » sous sa réponse.`,
      `Reviens sur cet onglet Volum, colle la réponse dans la case du bas et clique « Appliquer la réponse de ${ai.name} ».`,
      'Tout s\'annule en un clic : « Annuler ces changements » ou ⌘ Z.',
    ];
    const panel = h('div', { class: 'dialog', style: 'width:min(520px,92vw)', role: 'dialog', 'aria-labelledby': 'steps-title' },
      h('h3', { id: 'steps-title' }, 'Avant d\'ouvrir ' + ai.name),
      h('p', { class: 'muted small' }, 'Prends le temps de lire : voilà ce qui va se passer.'),
      h('ol', { class: 'steps' }, steps.map((t) => h('li', {}, t))),
      h('label', { class: 'check' }, hide, 'Ne plus afficher ces étapes'),
      h('div', { class: 'actions' },
        h('button', { type: 'button', class: 'btn', onclick: () => { panel.remove(); box.hidden = false; q.focus(); } }, 'Retour'),
        h('button', { type: 'button', class: 'btn primary', onclick: () => {
          if (hide.checked) localStorage.setItem('volum.etapesIA', '1');
          panel.remove(); box.hidden = false; send(true);
        } }, 'J\'ai compris, ouvrir ' + ai.name)));
    box.hidden = true; back.append(panel);
    panel.querySelector('.btn.primary').focus();
  };
  if (Keys.getKey(ai.id)) { askWithKey(ai, back, close); return; }
  const box = h('div', { class: 'dialog', style: 'width:min(520px,92vw)' },
    h('h3', {}, 'Demander à ' + ai.name),
    h('p', { class: 'muted small' }, `Avec ton compte ${ai.name}, sans clé API : Volum ouvre ${ai.site} avec ta question et tout le plan (cotes, murs, portes, prises, meubles). Tu peux y glisser des photos de la pièce pour les couleurs et les matières.`),
    q,
    h('p', { class: 'muted small', style: 'margin:6px 0 0' }, 'Faire le plan avec ton iPhone (scan LiDAR, vidéo ou photos) ? ',
      h('button', { type: 'button', class: 'link', onclick: () => { q.value = SCAN_QUESTION; q.focus(); } }, 'Demande-lui l\'appli et les étapes'), ' · ',
      h('button', { type: 'button', class: 'link', onclick: () => videoToImages(note, ai) }, 'Images d\'une vidéo…')),
    h('div', { class: 'actions', style: 'justify-content:space-between;align-items:center;margin:8px 0 14px' },
      h('button', { type: 'button', class: 'btn primary', onclick: () => send() }, 'Ouvrir dans ' + ai.site),
      h('span', {}, h('button', { type: 'button', class: 'link', onclick: () => editKey(ai) }, 'Clé API…'), ' · ',
        h('button', { type: 'button', class: 'link', onclick: () => { close(); showWelcome(AI_PAGE); } }, 'Changer d\'IA'))),
    reply,
    note,
    changesBox,
    h('div', { class: 'actions' },
      h('button', { type: 'button', class: 'btn', onclick: close }, 'Fermer'),
      h('button', { type: 'button', class: 'btn primary', onclick: apply }, 'Appliquer la réponse de ' + ai.name)));
  back.onclick = (e) => { if (e.target === back) close(); };
  back.append(box); back.hidden = false;
  q.focus();
}

// Clé API (v1.29) : l'IA répond et modifie le plan ici, sans passer par son site.
const keyChats = {};
let keyChatPlan = null;
async function editKey(ai) {
  const has = !!Keys.getKey(ai.id);
  const r = await dialog('Ta clé API ' + ai.name, `Facultatif : sans clé, Volum passe par ${ai.site} avec ton abonnement. Avec une clé (${Keys.CONSOLE[ai.id]}), ${ai.name} répond et modifie le plan directement ici ; l'usage est payé à la demande sur ton compte ${ai.company}. La clé reste dans ce navigateur, sur cet appareil : ne l'enregistre pas sur un ordinateur partagé.`, [
    { id: 'k', label: 'Clé', type: 'password', value: '', placeholder: has ? '••• enregistrée' : Keys.PLACEHOLDER[ai.id] },
    { id: 'm', label: 'Modèle', value: Keys.getModel(ai.id) },
  ], 'Enregistrer', has ? ['Effacer la clé'] : []);
  if (!r) return;
  if (r === 'Effacer la clé') Keys.setKey(ai.id, '');
  else { if (r.k?.trim()) Keys.setKey(ai.id, r.k.trim()); Keys.setModel(ai.id, r.m); }
  delete keyChats[ai.id];
  askClaude();
}
function askWithKey(ai, back, close) {
  if (keyChatPlan !== editor.plan?.id) { for (const k in keyChats) delete keyChats[k]; keyChatPlan = editor.plan?.id; }
  const chat = keyChats[ai.id] || (keyChats[ai.id] = new Keys.KeyChat(ai.id, (name, args) => runAction(editor.plan, name, args)));
  chat.planProvider = () => editor.plan;
  const log = h('div', { class: 'ai-log', style: 'max-height:42vh;overflow:auto;margin:10px 0;font-size:14px;line-height:1.45' });
  const say = (who, text) => { log.append(h('p', { style: 'margin:0 0 8px;white-space:pre-wrap' }, h('b', { style: `color:${who === 'Toi' ? 'var(--accent-text)' : 'var(--warn-text)'}` }, who + ' : '), text)); log.scrollTop = log.scrollHeight; };
  for (const m of chat.shown || []) say(m[0], m[1]);
  chat.shown = chat.shown || [];
  const sayKeep = (who, text) => { chat.shown.push([who, text]); say(who, text); };
  if (!chat.shown.length) say(ai.name, 'Salut ! Je vois ton plan. Demande-moi par exemple : « aménage la chambre avec un lit 140, un bureau et une armoire ».');
  const q = h('textarea', { rows: 2, placeholder: 'Ex. : place un bureau sous la fenêtre', style: 'width:100%;box-sizing:border-box;font:inherit;padding:8px;border-radius:8px;border:1px solid var(--line);background:var(--surface)' });
  const note = h('p', { class: 'muted small' }, '');
  const changesBox = h('div', { class: 'ai-changes' });
  const sendBtn = h('button', { type: 'button', class: 'btn primary' }, 'Envoyer');
  const send = async () => {
    const text = q.value.trim(); if (!text || sendBtn.disabled) return;
    q.value = ''; sayKeep('Toi', text); sendBtn.disabled = true; note.textContent = ai.name + ' réfléchit…'; changesBox.innerHTML = '';
    const before = JSON.parse(JSON.stringify(editor.plan));
    editor.flushJournal(); editor.snapshot();
    let err = null, n = 0;
    try {
      err = await chat.send(text, [], { onText: (t) => sayKeep(ai.name, t), onChanges: (k) => { n = k; note.textContent = `${ai.name} modifie le plan… (${k})`; editor.changed(); } });
    } catch (e) { err = e.message || String(e); }
    sendBtn.disabled = false; note.textContent = '';
    if (n) { editor.flushJournal(aiAuthor(ai.name)); rebuild3D(true); } else editor.undoStack.pop();
    if (err) sayKeep('Volum', err);
    if (n) {
      const d = describeChanges(before, editor.plan);
      plan2d.highlightIds(d.changed);
      changesBox.append(h('b', {}, `Ce que ${ai.name} a changé :`), h('ul', {}, d.lines.slice(0, 25).map((l) => h('li', {}, l))),
        h('button', { type: 'button', class: 'btn', onclick: () => { editor.undo(); changesBox.innerHTML = ''; note.textContent = 'Changements annulés.'; } }, 'Annuler ces changements'));
    }
  };
  sendBtn.onclick = send;
  q.addEventListener('keydown', (e) => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); send(); } e.stopPropagation(); });
  const box = h('div', { class: 'dialog', style: 'width:min(560px,92vw)' },
    h('h3', {}, 'Demander à ' + ai.name),
    h('p', { class: 'muted small' }, `Avec ta clé API ${ai.name} : ${ai.name} voit tout le plan et le modifie directement (⌘Z ou « Annuler ces changements » pour revenir en arrière).`),
    log, q, note, changesBox,
    h('div', { class: 'actions', style: 'justify-content:space-between;align-items:center' },
      h('span', {}, h('button', { type: 'button', class: 'link', onclick: () => editKey(ai) }, 'Clé API…'), ' · ',
        h('button', { type: 'button', class: 'link', onclick: () => { delete keyChats[ai.id]; askClaude(); } }, 'Nouvelle conversation'), ' · ',
        h('button', { type: 'button', class: 'link', onclick: () => { close(); showWelcome(AI_PAGE); } }, 'Changer d\'IA')),
      h('span', {}, h('button', { type: 'button', class: 'btn', onclick: close }, 'Fermer'), ' ', sendBtn)));
  back.innerHTML = ''; back.onclick = (e) => { if (e.target === back) close(); };
  back.append(box); back.hidden = false;
  q.focus();
}

// ---------- « Mes objets » : import d'objets ou d'une bibliothèque (dossier) ----------
function importLibrary(folder, after) {
  const inp = h('input', { type: 'file', multiple: true, accept: '.volumobjet,.volum,.json' });
  if (folder) inp.webkitdirectory = true;
  inp.onchange = async () => {
    let msg;
    try {
      const names = await Lib.importFiles(inp.files);
      msg = names.length ? `${names.length} objet${names.length > 1 ? 's' : ''} ajouté${names.length > 1 ? 's' : ''} à « Mes objets » (bouton Meubles).` : 'Aucun objet Volum (.volumobjet) trouvé.';
    } catch (e) { msg = e.message; }
    if (after) after(msg); else await dialog('Mes objets', msg, [], 'OK');
  };
  inp.click();
}

// ---------- premier lancement : générique, bibliothèque, IA ----------
const SLIDES = [
  ['M4 7V4h3M17 4h3v3M20 17v3h-3M7 20H4v-3', 'Bienvenue dans Volum', 'Dessine le plan de ta chambre, d\'une pièce, de toute la maison ou de l\'extérieur, avec les vraies cotes. Volum s\'occupe des surfaces et des hauteurs.'],
  ['M12 3 4 7.5v9L12 21l8-4.5v-9L12 3Z M4 7.5 12 12l8-4.5M12 12v9', 'Ton plan en 3D', 'Passe en 3D d\'un clic. Lâche le petit personnage dans la pièce pour la visiter à hauteur d\'yeux, à l\'heure que tu veux. Clic droit pour ajouter une prise, une fenêtre ou un meuble.'],
  ['M8 3h8a1 1 0 0 1 1 1v16a1 1 0 0 1-1 1H8a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1Z M11 18h2', 'Scan iPhone et photos', 'Scanne la pièce avec 3d Scanner App sur un iPhone Pro, puis importe-la dans l\'app Mac : murs, portes, meubles et vraies couleurs arrivent tout seuls. Pas de LiDAR ? Demande à l\'IA « ' + SCAN_QUESTION + ' » : elle te guide. Les plans passent du Mac au site avec les fichiers .volum.'],
  ['M13 2 4 14h7l-1 8 9-12h-7l1-8Z', 'Prises, lampes, norme', 'Place prises, interrupteurs, lampes et spots. Volum vérifie la norme électrique NF C 15-100 et garde des versions avant / après travaux.'],
  ['M12 3v4M12 17v4M3 12h4M17 12h4M6 6l2.5 2.5M15.5 15.5 18 18M6 18l2.5-2.5M15.5 8.5 18 6', 'Une IA pour t\'aider', 'Demande à Claude, ChatGPT ou Gemini d\'aménager la pièce : elle voit ton plan et le modifie pour toi. On la choisit juste après.'],
];
const LIB_PAGE = SLIDES.length, AI_PAGE = SLIDES.length + 1, END_PAGE = SLIDES.length + 2;
function showWelcome(start = 0) {
  const back = $('#dialog'); back.innerHTML = '';
  let page = start, timer = null;
  const body = h('div', { style: 'min-height:290px;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;gap:10px;transition:opacity .2s' });
  const dots = h('div', { style: 'display:flex;gap:6px;align-items:center' });
  const prev = h('button', { type: 'button', class: 'btn' }, 'Retour');
  const next = h('button', { type: 'button', class: 'btn primary' }, 'Suivant');
  const skip = h('button', { type: 'button', class: 'link' }, 'Passer le générique');
  const close = () => { clearTimeout(timer); localStorage.setItem('volum.bienvenue', '1'); back.hidden = true; back.innerHTML = ''; buildMenu(); };
  const go = (p) => { body.style.opacity = 0; setTimeout(() => { render(p); body.style.opacity = 1; }, 180); };
  const big = (path) => { const s = svg(path.split(' M').map((d, i) => `<path d="${i ? 'M' + d : d}"/>`).join('')); s.setAttribute('style', 'width:64px;height:64px;stroke:var(--accent-text);fill:none;stroke-width:1.3;stroke-linecap:round;stroke-linejoin:round'); return s; };
  function render(p) {
    page = p; clearTimeout(timer); body.innerHTML = '';
    if (p < SLIDES.length) {
      const [ic, t, x] = SLIDES[p];
      body.append(big(ic), h('h2', { style: 'margin:12px 0 0;color:var(--ink);font-size:24px' }, t), h('p', { style: 'max-width:440px;color:var(--text,#333);font-size:15px;line-height:1.45' }, x));
      if (p < SLIDES.length - 1) timer = setTimeout(() => go(p + 1), 6000);
    } else if (p === LIB_PAGE) {
      const note = h('p', { class: 'muted small' }, Cat.CUSTOM.length ? `${Cat.CUSTOM.length} objet(s) dans « Mes objets ».` : 'Aucun objet perso pour l\'instant.');
      body.append(h('h2', { style: 'margin:0;color:var(--ink);font-size:22px' }, 'Tes objets et ta bibliothèque'),
        h('p', { style: 'max-width:440px' }, 'Volum a déjà un catalogue de meubles. Ajoute tes propres objets (fichiers .volumobjet, faits sur l\'app Mac ou envoyés par quelqu\'un), un par un ou tout un dossier. Ils restent gardés dans ce navigateur.'),
        h('div', { style: 'display:flex;gap:8px;flex-wrap:wrap;justify-content:center' },
          h('button', { type: 'button', class: 'btn', onclick: () => importLibrary(false, (m) => { note.textContent = m; }) }, 'Importer des objets…'),
          h('button', { type: 'button', class: 'btn', onclick: () => importLibrary(true, (m) => { note.textContent = m; }) }, 'Importer un dossier…')),
        note);
    } else if (p === AI_PAGE) {
      const cur = currentAI().id;
      body.append(h('h2', { style: 'margin:0;color:var(--ink);font-size:22px' }, 'Choisis ton IA'),
        h('p', { style: 'max-width:460px;font-size:13.5px' }, 'Elle voit ton plan (pièces, cotes, portes, prises, meubles) et les photos que tu lui donnes. Elle conseille l\'aménagement, propose des meubles aux bonnes dimensions, vérifie les passages, trouve les vraies couleurs… et modifie le plan pour toi (ça s\'annule en un clic). Avec ton propre compte, sans clé API.'),
        ...AIS.map((ai) => h('label', { style: 'display:flex;gap:10px;align-items:flex-start;text-align:left;max-width:460px;width:100%;padding:8px 10px;border:1px solid var(--line);border-radius:10px;cursor:pointer' },
          h('input', { type: 'radio', name: 'ia', checked: ai.id === cur, onchange: () => { setAI(ai.id); buildMenu(); } }),
          h('span', {}, h('b', {}, ai.name + ' '), h('span', { class: 'muted small' }, '(' + ai.company + ') ' + ai.how)))));
    } else {
      body.append(big('M20 6 9 17l-5-5'), h('h2', { style: 'margin:8px 0 0;color:var(--ink);font-size:24px' }, 'C\'est parti !'),
        h('p', { style: 'max-width:440px' }, `Crée ton premier plan depuis l'accueil. Demander à ${currentAI().name} : bouton étoile en haut ou touche K. Pour revoir cette présentation : menu ⋯.`));
    }
    dots.innerHTML = '';
    for (let k = 0; k <= END_PAGE; k++) dots.append(h('span', { style: `display:block;height:7px;border-radius:4px;width:${k === page ? 18 : 7}px;background:${k === page ? 'var(--accent)' : 'var(--fill)'}` }));
    prev.style.visibility = page === 0 ? 'hidden' : 'visible';
    skip.style.visibility = page < SLIDES.length ? 'visible' : 'hidden';
    next.textContent = page === END_PAGE ? 'Commencer' : 'Suivant';
  }
  prev.onclick = () => go(Math.max(0, page - 1));
  next.onclick = () => (page === END_PAGE ? close() : go(page + 1));
  skip.onclick = () => go(LIB_PAGE);
  const box = h('div', { class: 'dialog', id: 'welcome', style: 'width:min(600px,94vw)' }, body,
    h('div', { style: 'display:flex;align-items:center;gap:10px;margin-top:14px' }, skip, h('span', { style: 'flex:1' }), dots, h('span', { style: 'flex:1' }), prev, next));
  back.onclick = null;
  back.append(box); back.hidden = false;
  render(start);
}

function showNorms() {
  const plan = editor.plan; if (!plan) return;
  const all = checkNorms(plan), todo = all.filter((n) => n.level > 0).length;
  const back = $('#dialog'); back.innerHTML = '';
  const close = () => { back.hidden = true; back.innerHTML = ''; };
  const list = h('ul', { style: 'margin:8px 0 12px;padding-left:18px;max-height:50vh;overflow:auto' },
    (all.length ? all : [{ level: 0, text: 'Prises, points lumineux, interrupteurs et hauteurs : tout y est.' }])
      .map((n) => h('li', { class: n.level === 2 ? 'danger-text' : n.level === 1 ? 'warn-text' : '', style: 'margin:6px 0' }, n.text)));
  const box = h('div', { class: 'dialog' },
    h('h3', {}, todo ? `Norme NF C 15-100 : ${todo} point${todo > 1 ? 's' : ''} à revoir` : 'Le plan respecte la norme NF C 15-100'),
    list,
    h('p', { class: 'muted small' }, 'Volum vérifie les minimums du logement : prises par pièce, point de centre, interrupteur à chaque porte, hauteurs, volumes de la salle de bain. Le type de chaque pièce se règle à droite, quand rien n\'est sélectionné.'),
    h('div', { class: 'actions' },
      h('button', { type: 'button', class: 'btn', onclick: close }, 'OK'),
      todo ? h('button', { type: 'button', class: 'btn primary', onclick: () => { close(); editor.acting(VOLUM, () => editor.change((p) => { completeNorms(p); })); } }, 'Compléter selon la norme') : null));
  back.onclick = (e) => { if (e.target === back) close(); };
  back.append(box); back.hidden = false;
}

function exportPNG() {
  const cv = $('#plan');
  const was = editor.sel; editor.sel = null; plan2d.render();
  cv.toBlob((b) => { download(safe(editor.plan.name) + '.png', b, 'image/png'); editor.sel = was; plan2d.draw(); });
}

// IFC : la maquette BIM du projet entier (tous les étages).
async function exportIFC() {
  const { projectToIFC } = await import('./ifc.js');
  download(safe(editor.project.name) + '.ifc', projectToIFC(editor.project, editor.project.name), 'application/x-step');
}
function importIFCFile() {
  const inp = h('input', { type: 'file', accept: '.ifc' });
  inp.onchange = async () => {
    const f = inp.files[0]; if (!f) return;
    const { importIFC } = await import('./ifc.js');
    let r;
    try { r = importIFC(await f.text(), 'maison'); } catch (e) { console.error(e); r = { plans: [] }; }
    if (!r.plans.length) { await dialog('Import IFC', 'Je n\'ai trouvé aucun mur dans ce fichier IFC.', [], 'OK'); return; }
    const first = editor.project.plans.length;
    // les étages de l'IFC s'ajoutent au projet, en gardant leur niveau s'il est libre
    const used = new Set(editor.project.plans.map((p) => p.level).filter((l) => l != null));
    for (const p of r.plans) { if (p.level != null && used.has(p.level)) delete p.level; editor.project.plans.push(p); }
    editor.setPlan(first); editor.persist();
    await dialog('Import IFC', `${r.plans.length} plan(s) ajouté(s) : ${r.counts.walls} murs, ${r.counts.doors} portes, ${r.counts.windows} fenêtres${r.counts.columns || r.counts.beams ? `, ${r.counts.columns} poteaux, ${r.counts.beams} poutres` : ""}.`, [], 'OK');
  };
  inp.click();
}

// Un DXF (AutoCAD…) posé sous le plan en gris, pour redessiner les murs par-dessus.
function importDXF() {
  const inp = h('input', { type: 'file', accept: '.dxf' });
  inp.onchange = async () => {
    const f = inp.files[0]; if (!f) return;
    const { parseDXF } = await import('./dxf.js');
    const bytes = new Uint8Array(await f.arrayBuffer());
    const r = parseDXF(new TextDecoder('windows-1252').decode(bytes), editor.plan);
    if (!r.segs.length) { await dialog('Fond de plan', 'Je n\'ai trouvé aucun trait dans ce DXF (les blocs et les textes ne sont pas lus).', [], 'OK'); return; }
    editor.change((p) => { p.underlay = r.segs; });
    plan2d.fit?.();
    await dialog('Fond de plan importé', `${r.segs.length} traits, en ${r.unit}. Ils sont en gris sous le plan : trace tes murs par-dessus. Menu ⋯ → « Retirer le fond de plan DXF » pour l'enlever.`, [], 'OK');
  };
  inp.click();
}

// Façades nord / sud / est / ouest et coupe A-A, générées depuis le plan.
async function showElevations() {
  const { VIEWS, elevationShapes, drawElevation } = await import('./elevation.js');
  const back = $('#dialog'); back.innerHTML = '';
  const cv = h('canvas', { class: 'elev-canvas' });
  let cur = localStorage.getItem('volum.facade') || 'sud';
  const tabs = h('div', { class: 'seg' }, VIEWS.map((v) => h('button', { type: 'button', 'data-v': v.id, onclick: () => { cur = v.id; localStorage.setItem('volum.facade', cur); draw(); } }, v.label)));
  const close = () => { back.hidden = true; back.innerHTML = ''; };
  const box = h('div', { class: 'dialog elev' }, h('h3', {}, 'Façades et coupe'),
    h('p', {}, 'Générées depuis le plan : tous les étages, les portes, les fenêtres et le toit. La coupe A-A passe au milieu du bâtiment, d\'est en ouest.'),
    tabs, cv, h('div', { class: 'actions' }, h('button', { type: 'button', class: 'btn primary', onclick: close }, 'OK')));
  function draw() {
    for (const b of tabs.children) b.classList.toggle('on', b.dataset.v === cur);
    const r = cv.getBoundingClientRect(), dpr = window.devicePixelRatio || 1;
    cv.width = Math.round(r.width * dpr); cv.height = Math.round(r.height * dpr);
    const g = cv.getContext('2d'); g.setTransform(dpr, 0, 0, dpr, 0, 0); g.fillStyle = '#fff'; g.fillRect(0, 0, r.width, r.height);
    drawElevation(g, elevationShapes(editor.project, editor.plan, cur), 0, 0, r.width, r.height);
  }
  back.onclick = (e) => { if (e.target === back) close(); };
  back.append(box); back.hidden = false;
  requestAnimationFrame(draw);
}

// Métrés (v1.24) : pièces, portes et fenêtres, murs, matériaux, structure, électricité, mobilier ; export CSV pour Excel / Numbers.
async function showQuantities() {
  const { quantities, quantitiesCSV } = await import('./quantities.js');
  const tables = quantities(editor.project);
  const num = (v) => (/^[-\d ,×—]+$/.test(v) ? 'n' : '');
  const back = $('#dialog'); back.innerHTML = '';
  const close = () => { back.hidden = true; back.innerHTML = ''; };
  const body = h('div', { class: 'qty' }, tables.map((t) => h('section', {},
    h('h4', {}, t.title),
    t.rows.length ? h('table', {}, h('thead', {}, h('tr', {}, t.cols.map((c) => h('th', {}, c)))),
      h('tbody', {}, t.rows.map((r) => h('tr', {}, r.map((v) => h('td', { class: num(v) }, v))))),
      t.total ? h('tfoot', {}, h('tr', {}, t.total.map((v) => h('td', { class: num(v) }, v)))) : null) : h('p', { class: 'muted small' }, 'Rien pour l\'instant.'),
    t.note ? h('p', { class: 'muted small' }, t.note) : null)));
  const csv = () => download(safe(editor.project.name) + ' - métrés.csv', quantitiesCSV(tables, editor.project.name), 'text/csv;charset=utf-8');
  const box = h('div', { class: 'dialog elev' }, h('h3', {}, 'Métrés et quantités'),
    h('p', {}, 'Tout le projet, étage par étage. Le CSV s\'ouvre dans Excel ou Numbers.'), body,
    h('div', { class: 'actions' }, h('button', { type: 'button', class: 'btn', onclick: csv }, 'Exporter en CSV'), h('button', { type: 'button', class: 'btn primary', onclick: close }, 'OK')));
  back.onclick = (e) => { if (e.target === back) close(); };
  back.append(box); back.hidden = false;
}

// Schéma électrique unifilaire (v1.30) : tout le tableau, de l'arrivée ENEDIS jusqu'à chaque prise et lampe, avec son éditeur.
async function showSchema() {
  const { mountSchema, ensurePanel } = await import('./schema.js');
  if (!editor.plan) return;
  if (!editor.plan.panel && (editor.plan.circuits || []).length) editor.change((p) => ensurePanel(p), { snap: false });
  const back = $('#dialog'); back.innerHTML = '';
  const close = () => { back.hidden = true; back.innerHTML = ''; editor.flushJournal(); };
  const host = h('div', { style: 'flex:1;min-height:0' });
  const box = h('div', { class: 'dialog schema' },
    h('div', { class: 'schema-head' }, h('h3', {}, 'Schéma électrique — ' + (editor.plan.name || '')),
      h('span', { class: 'muted small' }, 'Schéma unifilaire NF C 15-100, symboles NF EN 60617. Les prises, lampes et interrupteurs posés sur le plan y sont reliés à leur disjoncteur.'),
      h('span', { style: 'flex:1' }),
      h('button', { type: 'button', class: 'btn', onclick: () => { editor.undo(); ui.refresh(editor.plan); } }, 'Annuler'),
      h('button', { type: 'button', class: 'btn primary', onclick: close }, 'Fermer')),
    host);
  back.onclick = null;
  back.append(box); back.hidden = false;
  const ui = mountSchema(host, {
    plan: editor.plan, info: { ...(editor.project.info || {}), titre: editor.project.info?.titre || editor.project.name },
    edit: (fn) => editor.change(fn), getPlan: () => editor.plan,
    onPropose: () => { editor.acting(VOLUM, () => editor.change((p) => { Elec.propose(p); })); },
  });
}

// Dossier PDF de pro : plans choisis, maison / électrique, échelle, page de garde, légende, cartouche.
async function exportPDF() {
  const P0 = editor.project, cur = editor.plan;
  const st = JSON.parse(localStorage.getItem('volum.pdf') || '{}');
  const info = { indice: 'A', auteur: localStorage.getItem('volum.pdf.auteur') || '', ...(P0.info || {}) };
  const { SCALE_LABELS, planLabel, makeDossier } = await import('./pdf.js');
  const opt = (k, d) => (st[k] ?? d);
  const fields = [
    { type: 'section', label: 'Plans' },
    ...P0.plans.map((p, k) => ({ id: 'plan' + k, type: 'checkbox', label: planLabel(p), value: p === cur })),
    { type: 'section', label: 'Contenu' },
    { id: 'content', label: 'Contenu', type: 'select', value: String(opt('content', 0)), options: [['0', 'Plan de la maison'], ['1', 'Plan électrique'], ['2', 'Les deux (une page chacun)']] },
    { id: 'scale', label: 'Échelle', type: 'select', value: String(opt('scale', 2)), options: SCALE_LABELS.map((l, k) => [String(k), l]) },
    { id: 'paper', label: 'Papier', type: 'select', value: String(opt('paper', 0)), options: [['0', 'A4 paysage'], ['1', 'A4 portrait'], ['2', 'A3 paysage'], ['3', 'A3 portrait']] },
    { id: 'cover', type: 'checkbox', label: 'Page de garde', value: opt('cover', true) },
    { id: 'legend', type: 'checkbox', label: 'Légende et nomenclature', value: opt('legend', true) },
    { id: 'elev', type: 'checkbox', label: 'Façades et coupe', value: opt('elev', false) },
    { type: 'section', label: 'Sur le plan' },
    ...[['dims', 'Cotes des murs'], ['areas', 'Surfaces des pièces'], ['openings', 'Portes et fenêtres'], ['floorColor', 'Couleur des sols'], ['furniture', 'Meubles'],
      ['outlets', 'Prises'], ['switches', 'Interrupteurs'], ['lamps', 'Lampes'], ['grid', 'Quadrillage'], ['hatch', 'Murs hachurés'], ['chain', 'Cotes des portes et fenêtres (en chaîne)']].map(([id, label]) => ({ id, type: 'checkbox', label, value: opt(id, !['grid', 'hatch', 'chain'].includes(id)) })),
    { type: 'section', label: 'Cartouche' },
    { id: 'titre', label: 'Titre', value: info.titre || '' }, { id: 'client', label: 'Client', value: info.client || '' },
    { id: 'adresse', label: 'Adresse', value: info.adresse || '' }, { id: 'auteur', label: 'Dessiné par', value: info.auteur || '' },
    { id: 'indice', label: 'Indice', value: info.indice || 'A' }, { id: 'modification', label: 'Modification', value: info.modification || 'Première diffusion' },
  ];
  const pending = dialog('Exporter en PDF', 'Choisis les plans, ce qu\'on y voit et l\'échelle. Le cartouche est gardé dans le projet.', fields, 'Exporter');
  $('#dialog .dialog')?.classList.add('wide');
  const r = await pending;
  if (!r) return;
  const plans = P0.plans.filter((p, k) => r['plan' + k]);
  if (!plans.length) plans.push(cur);
  const keep = { content: +r.content, scale: +r.scale, paper: +r.paper, cover: r.cover, legend: r.legend, elev: r.elev };
  const options = {};
  for (const k of ['dims', 'areas', 'openings', 'floorColor', 'furniture', 'outlets', 'switches', 'lamps', 'grid', 'hatch', 'chain']) { options[k] = r[k]; keep[k] = r[k]; }
  localStorage.setItem('volum.pdf', JSON.stringify(keep));
  const newInfo = {};
  for (const k of ['titre', 'client', 'adresse', 'auteur', 'indice', 'modification']) if (r[k]?.trim()) newInfo[k] = r[k].trim();
  if (newInfo.auteur) localStorage.setItem('volum.pdf.auteur', newInfo.auteur);
  if (JSON.stringify(newInfo) !== JSON.stringify(P0.info || {})) { P0.info = newInfo; editor.persist(); }
  // image 3D pour la page de garde, si la 3D est affichée
  let image = null, imageSize = null;
  if (scene3d && view !== 'plan') { scene3d.render(); const c = scene3d.renderer.domElement; image = c.toDataURL('image/png'); imageSize = [c.width, c.height]; }
  try {
    const { blob } = await makeDossier({ plans, content: keep.content, scale: keep.scale, a3: keep.paper >= 2, landscape: keep.paper % 2 === 0,
      cover: keep.cover, legend: keep.legend, elevations: keep.elev, project: P0, info: newInfo, projectName: P0.name, options, image, imageSize });
    download(safe(plans.length > 1 ? P0.name : cur.name) + '.pdf', blob, 'application/pdf');
  } catch (e) {
    console.error(e);
    await dialog('Export impossible', 'Le PDF n\'a pas pu être fabriqué : ' + (e.message || e), [], 'OK');
  }
}

async function exportDXF() {
  const { planToDXF, toCP1252 } = await import('./dxf.js');
  download(safe(editor.plan.name) + '.dxf', toCP1252(planToDXF(editor.plan)), 'application/dxf');
}

// La 3D du plan dans un fichier : OBJ (tous les logiciels), GLB (Blender, Twinmotion, web), USDZ (Apple, Réalité augmentée), STL (impression 3D).
// Unité : le mètre.
// Matières depuis une photo (v1.28) : une photo de parquet, de carrelage, de papier peint ou de pierre devient une matière du projet.
const photoSwatches = () => Cat.photos().map((t) => ({ id: 'photo:' + t.id, name: t.name, hex: `url(${t.data}) center/cover` }));
function pickImage() {
  return new Promise((resolve) => {
    const inp = h('input', { type: 'file', accept: 'image/*', style: 'display:none' });
    inp.addEventListener('change', () => resolve(inp.files[0] || null)); document.body.append(inp); inp.click(); setTimeout(() => inp.remove(), 60000);
  });
}
/** Carré pris au centre de la photo, 512 px, en JPEG ; et sa couleur moyenne (pour le plan 2D et les façades). */
async function photoToTexture(file) {
  const url = URL.createObjectURL(file);
  try {
    const img = await new Promise((res, rej) => { const i = new Image(); i.onload = () => res(i); i.onerror = rej; i.src = url; });
    const side = Math.min(img.naturalWidth, img.naturalHeight), S = Math.min(512, side);
    const c = document.createElement('canvas'); c.width = c.height = S;
    const g = c.getContext('2d'); g.drawImage(img, (img.naturalWidth - side) / 2, (img.naturalHeight - side) / 2, side, side, 0, 0, S, S);
    const px = g.getImageData(0, 0, S, S).data; let r = 0, gg = 0, b = 0, n = 0;
    for (let k = 0; k < px.length; k += 4 * 16) { r += px[k]; gg += px[k + 1]; b += px[k + 2]; n++; }
    const hex = '#' + [r, gg, b].map((v) => Math.round(v / n).toString(16).padStart(2, '0')).join('').toUpperCase();
    return { data: c.toDataURL('image/jpeg', 0.82), hex };
  } finally { URL.revokeObjectURL(url); }
}
async function addPhotoTexture(apply) {
  const file = await pickImage(); if (!file) return;
  let tx; try { tx = await photoToTexture(file); } catch { await dialog('Photo', 'Je n\'arrive pas à lire cette image.', [], 'OK'); return; }
  const r = await dialog('Matière depuis une photo', 'Volum garde un carré pris au centre de la photo et le répète sur la surface. Indique la largeur réelle de ce que montre la photo (par exemple 60 cm pour un carreau de 60 cm).', [
    { id: 'name', label: 'Nom', value: (file.name || 'Photo').replace(/\.[^.]+$/, '').slice(0, 40) },
    { id: 'size', label: 'Largeur réelle', type: 'number', value: 100, unit: 'cm' },
  ], 'Ajouter');
  if (!r) return;
  const t = { id: uid(), name: (r.name || 'Photo').trim() || 'Photo', size: Math.max(parseFloat(String(r.size).replace(',', '.')) || 100, 5), hex: tx.hex, data: tx.data };
  editor.project.textures = [...(editor.project.textures || []), t];
  apply('photo:' + t.id);
}
function removePhotoTexture(id) {
  const key = 'photo:' + id;
  editor.change((p) => { if (p.floor === key) p.floor = 'parquet-clair'; if (p.wallColor === key) p.wallColor = 'blanc'; for (const w of p.walls) if (w.color === key) delete w.color; });
  for (const pl of editor.project.plans) { if (pl.floor === key) pl.floor = 'parquet-clair'; if (pl.wallColor === key) pl.wallColor = 'blanc'; for (const w of pl.walls) if (w.color === key) delete w.color; }
  editor.project.textures = (editor.project.textures || []).filter((t) => t.id !== id);
  editor.changed(); renderInspector();
}
// Dessin précis (v1.27) : copie parallèle d'un mur.
async function offsetWall(w) {
  const r = await dialog('Décaler le mur', 'Crée une copie parallèle du mur, à la distance choisie (d\'axe en axe). Un nombre négatif la met de l\'autre côté.', [
    { id: 'd', label: 'Distance', type: 'number', value: Math.round(w.thickness + 100), unit: 'cm' },
    { id: 'm', label: 'Le mur d\'origine', type: 'select', value: 'copie', options: [['copie', 'Le garder (copie)'], ['deplace', 'Le déplacer']] },
  ], 'Décaler');
  const d = r ? parseFloat(String(r.d).replace(',', '.')) : 0;
  if (!d) return;
  editor.change((p) => {
    const o = p.walls.find((x) => x.id === w.id); if (!o) return;
    const [a, b] = Pre.offsetSegment(o.a, o.b, d);
    if (r.m === 'deplace') { o.a = a; o.b = b; return; }
    const c = { ...JSON.parse(JSON.stringify(o)), id: uid(), a, b };
    p.walls.push(c); editor.sel = { kind: 'wall', id: c.id };
  });
}
// Terrain (v1.26) : parcelle rectangulaire autour de la maison, ou trouvée au cadastre à partir de l'adresse.
async function editParcel() {
  const plan = editor.plan, t = plan.terrain, b = bounds(plan) || { min: { x: 0, y: 0 }, max: { x: 1000, y: 800 } };
  const bw = b.max.x - b.min.x, bd = b.max.y - b.min.y;
  const r = await dialog('Parcelle', 'Une parcelle rectangulaire autour de la maison. Le recul est la distance entre la maison et la limite.', [
    { id: 'w', label: 'Largeur (est-ouest)', type: 'number', value: Math.round((bw + 1000) / 100) * 100, unit: 'cm' },
    { id: 'd', label: 'Profondeur (nord-sud)', type: 'number', value: Math.round((bd + 1500) / 100) * 100, unit: 'cm' },
    { id: 'l', label: 'Recul à gauche (ouest)', type: 'number', value: 500, unit: 'cm' },
    { id: 'f', label: 'Recul devant (sud)', type: 'number', value: 500, unit: 'cm' },
    { id: 's', label: 'Pente du terrain', type: 'number', value: t?.slope || 0, unit: '%' },
    { id: 'dir', label: 'Le terrain descend vers', type: 'select', value: String(t?.slopeDir || 180), options: Ter.DIRS.map(([a, n]) => [String(a), n]) },
  ], 'Poser la parcelle');
  if (!r) return;
  editor.change((p) => { p.terrain = { ...Ter.rectParcel(p, Math.max(+r.w, 100), Math.max(+r.d, 100), +r.l || 0, +r.f || 0), slope: Math.max(+r.s || 0, 0), slopeDir: +r.dir || 0, ref: 'Parcelle' }; });
  plan2d.fit();
}
async function findCadastre() {
  const r = await dialog('Parcelle du cadastre', 'Tape l\'adresse du terrain (en France). Volum cherche la parcelle cadastrale qui la contient et la pose autour de la maison ; tu pourras ensuite la décaler et la tourner.', [
    { id: 'a', label: 'Adresse', value: localStorage.getItem('volum.adresse') || editor.project.info?.adresse || '' },
  ], 'Chercher');
  if (!r || !r.a) return;
  localStorage.setItem('volum.adresse', r.a);
  try {
    const f = await Ter.fromCadastre(r.a);
    const c = Ter.houseCenter(editor.plan), old = editor.plan.terrain || {};
    editor.change((p) => { p.terrain = { parcel: f.parcel, x: c.x, y: c.y, rot: 0, slope: old.slope || 0, slopeDir: old.slopeDir || 0, ref: f.ref, ...(f.area ? { area: f.area } : {}) }; });
    plan2d.fit();
    await dialog('Parcelle trouvée', `${f.ref}${f.area ? ' · ' + f.area + ' m²' : ''} (${f.label}). Elle est posée au milieu de la maison : règle « Parcelle → est », « → sud » et « Rotation » dans le panneau pour placer la maison au bon endroit.`, [], 'OK');
  } catch (e) {
    await dialog('Cadastre', 'Je n\'ai pas trouvé la parcelle : ' + (e.message || e) + '. Vérifie l\'adresse, ou dessine la parcelle à la main.', [], 'OK');
  }
}

// Rendus de présentation (v1.25) : image HD, panorama 360°, vidéo du tour, réalité virtuelle.
async function renderMedia(kind) {
  if (!editor.plan?.walls.length) { await dialog('Rendu', 'Dessine d\'abord des murs : le rendu se fait depuis la vue 3D.', [], 'OK'); return; }
  if (view === 'plan') setView('3d');
  await ensure3D();
  if (!scene3d) return;
  const R = await import('./render.js');
  const name = safe(editor.plan.name);
  const wait = (txt) => { const back = $('#dialog'); back.innerHTML = ''; const p = h('p', {}, txt); back.append(h('div', { class: 'dialog' }, h('h3', {}, 'Rendu en cours…'), p)); back.hidden = false; return { set: (t) => { p.textContent = t; }, close: () => { back.hidden = true; back.innerHTML = ''; } }; };
  try {
    if (kind === 'image') {
      const w = wait('Image 3840 × 2160…'); await new Promise((r) => setTimeout(r, 30));
      const url = R.imageHD(scene3d); w.close();
      const a = h('a', { href: url, download: name + ' - rendu 4K.png' }); document.body.append(a); a.click(); a.remove();
    } else if (kind === 'pano') {
      const w = wait(scene3d.walking ? 'Panorama depuis l\'endroit où tu es…' : 'Panorama depuis le milieu du plan, à 1,60 m (pour choisir l\'endroit, lance la visite et place-toi).');
      await new Promise((r) => setTimeout(r, 30));
      const blob = await R.panorama360(scene3d, editor.plan); w.close();
      download(name + ' - panorama 360.jpg', blob, 'image/jpeg');
      await dialog('Panorama 360°', 'Le panorama est enregistré. Facebook, Google Photos, Kuula ou Momento360 le reconnaissent comme une photo 360° : on peut regarder tout autour.', [], 'OK');
    } else if (kind === 'video') {
      const w = wait('Le tour du bâtiment est filmé (10 s)…');
      const { blob, ext } = await R.orbitVideo(scene3d, { onProgress: (k) => w.set(`Le tour du bâtiment est filmé… ${Math.round(k * 100)} %`) });
      w.close();
      download(name + ' - tour 3D.' + ext, blob, blob.type);
      if (ext !== 'mp4') await dialog('Vidéo du tour', 'Ce navigateur enregistre en WebM (lu par Chrome, VLC, YouTube). Pour une vidéo MP4, utilise Safari ou l\'app Mac.', [], 'OK');
    } else if (kind === 'vr') {
      if (!(await R.vrSupported())) { await dialog('Réalité virtuelle', 'Ouvre Volum dans le navigateur d\'un casque (Meta Quest, Apple Vision Pro…), puis choisis à nouveau « Réalité virtuelle ». Tu seras debout dans le plan, à taille réelle.', [], 'OK'); return; }
      await R.startVR(scene3d, editor.plan);
    }
  } catch (e) {
    console.error(e);
    $('#dialog').hidden = true;
    await dialog('Rendu', 'Le rendu n\'a pas pu se faire : ' + (e.message || e), [], 'OK');
  }
}

async function export3D() {
  const r = await dialog('Exporter la 3D', 'La maquette 3D du plan (murs, sols, portes, fenêtres, meubles), en mètres.', [
    { id: 'fmt', label: 'Format', type: 'select', value: 'glb', options: [
      ['glb', 'GLB (Blender, SketchUp, Twinmotion, web)'], ['obj', 'OBJ (tous les logiciels 3D)'],
      ['usdz', 'USDZ (iPhone, iPad, Mac : réalité augmentée)'], ['stl', 'STL (impression 3D)']] },
  ], 'Exporter');
  if (!r) return;
  if (view === 'plan') setView('3d');
  await ensure3D();
  if (!scene3d) return;
  scene3d.build(editor.plan, editor.project);
  const root = scene3d.root, name = safe(editor.plan.name);
  root.updateMatrixWorld(true);
  try {
    if (r.fmt === 'obj') {
      const { OBJExporter } = await import('../vendor/OBJExporter.js');
      download(name + '.obj', new OBJExporter().parse(root), 'text/plain');
    } else if (r.fmt === 'stl') {
      const { STLExporter } = await import('../vendor/STLExporter.js');
      download(name + '.stl', new STLExporter().parse(root, { binary: true }), 'model/stl');
    } else if (r.fmt === 'usdz') {
      const { USDZExporter } = await import('../vendor/USDZExporter.js');
      download(name + '.usdz', await new USDZExporter().parseAsync(root), 'model/vnd.usdz+zip');
    } else {
      const { GLTFExporter } = await import('../vendor/GLTFExporter.js');
      download(name + '.glb', await new GLTFExporter().parseAsync(root, { binary: true }), 'model/gltf-binary');
    }
  } catch (e) {
    console.error(e);
    await dialog('Export impossible', 'La 3D n\'a pas pu être exportée dans ce format : ' + (e.message || e), [], 'OK');
  }
}

function showShortcuts() {
  const rows = [...TOOLS.map((t) => [t.key, t.label]), ['Suppr / Retour arrière', 'Supprimer l\'élément choisi'], ['R', 'Pivoter le meuble choisi'],
    ['Échap', 'Finir le tracé / revenir à la sélection'], ['Ctrl/⌘ Z', 'Annuler'], ['Maj Ctrl/⌘ Z', 'Rétablir'], ['1 / 2 / 3', 'Plan / Les deux / 3D'],
    ['Molette, pincer', 'Zoomer'], ['Glisser dans le vide, clic droit', 'Déplacer la feuille']];
  const back = $('#dialog'); back.innerHTML = '';
  const box = h('div', { class: 'dialog' }, h('h3', {}, 'Raccourcis'),
    ...rows.map(([k, l]) => h('div', { class: 'stat' }, h('span', {}, l), h('b', {}, k))),
    h('div', { class: 'actions' }, h('button', { class: 'btn primary', onclick: () => { back.hidden = true; } }, 'OK')));
  back.append(box); back.hidden = false; back.onclick = (e) => { if (e.target === back) back.hidden = true; };
}

// ---------- À propos (v1.49) : Nouveautés, À venir, Notre histoire (même code que l'app Mac : about.js) ----------
async function aboutText(name) {
  // en ligne : copiés par build-web.sh dans about/ ; en local (python3 -m http.server dans web/) : à la racine du dépôt
  for (const url of ['about/' + name, '../' + name]) {
    try { const r = await fetch(url, { cache: 'no-cache' }); if (r.ok) return await r.text(); } catch { /* suivant */ }
  }
  return '';
}
async function showAbout(page) {
  const back = $('#dialog'); back.innerHTML = '';
  const close = () => { back.hidden = true; back.innerHTML = ''; removeEventListener('keydown', onKey, true); };
  const onKey = (e) => { if (e.key === 'Escape') { e.stopPropagation(); close(); } };
  const root = h('div', { class: 'about-root' }, h('p', { class: 'muted', style: 'text-align:center;padding:40px' }, 'Chargement…'));
  const box = h('div', { class: 'dialog about', role: 'dialog', 'aria-label': 'À propos de Volum' },
    h('button', { class: 'about-close', 'aria-label': 'Fermer', onclick: close }, 'OK'), root);
  back.append(box); back.hidden = false; back.onclick = (e) => { if (e.target === back) close(); };
  addEventListener('keydown', onKey, true);
  const [changelog, roadmap, story] = await Promise.all(['CHANGELOG.md', 'A-VENIR.md', 'HISTOIRE.md'].map(aboutText));
  if (back.hidden) return;
  root.innerHTML = '';
  mountAbout(root, { version: VERSION.version, icon: 'icon.png', changelog, roadmap: roadmap || await aboutText('A-FAIRE.md'), story, page });
}

// ---------- fichiers ----------
$('#file-input').addEventListener('change', async (e) => {
  const f = e.target.files[0]; e.target.value = '';
  if (!f) return;
  try {
    const p = importProject(JSON.parse(await f.text()), f.name.replace(/\.(volum|json)$/i, ''));
    await openProject(p);
  } catch (err) {
    await dialog('Ouverture impossible', 'Ce fichier n\'est pas un projet Volum (.volum). ' + (err.message || ''), [], 'OK');
  }
});

// ---------- clavier ----------
addEventListener('keydown', (e) => {
  if ($('#app').hidden || !$('#dialog').hidden) return;
  if (e.target.matches('input, select, textarea')) return;
  if (scene3d?.walking) return;   // en visite 3D, le clavier sert à marcher
  const mod = e.metaKey || e.ctrlKey;
  if (mod && e.key.toLowerCase() === 'z') { e.preventDefault(); e.shiftKey ? editor.redo() : editor.undo(); return; }
  if (mod && e.key.toLowerCase() === 'y') { e.preventDefault(); editor.redo(); return; }
  if (mod && !e.shiftKey && e.key.toLowerCase() === 's') { e.preventDefault(); editor.saveNow(); return; }
  if (mod && e.key.toLowerCase() === 'p') { e.preventDefault(); exportPDF(); return; }
  if (mod && e.key.toLowerCase() === 's') { e.preventDefault(); download(safe(editor.project.name) + '.volum', exportProject(editor.project), 'application/json'); return; }
  if (mod && e.key.toLowerCase() === 'o') { e.preventDefault(); $('#file-input').click(); return; }
  if (mod && e.key.toLowerCase() === 'k') { e.preventDefault(); askClaude(); return; }
  if (!mod && (e.key === 'j' || e.key === 'J')) { showJournal(); return; }
  if (!mod && (e.key === 'g' || e.key === 'G')) { showElevations(); return; }
  if (!mod && (e.key === 'q' || e.key === 'Q')) { showQuantities(); return; }
  if (!mod && (e.key === 'u' || e.key === 'U')) { showSchema(); return; }
  if (mod) return;
  if (e.key === 'k' || e.key === 'K') { askClaude(); return; }
  if (plan2d.key(e)) { e.preventDefault(); return; }
  if (e.key === ' ') { plan2d.spaceDown = true; return; }
  if (e.key === 'Escape' && brush) { setBrush(null); return; }
  if (e.key === 'Escape' && edit3D && !editor.sel) { setEdit3D(false); return; }
  if (e.key === 'Escape') { closeFurniture(); editor.setTool('select'); editor.select(null); return; }
  if (e.key === 'Delete' || e.key === 'Backspace') { e.preventDefault(); deleteSelection(); return; }
  if (e.key === 'r' || e.key === 'R') { if (editor.sel?.kind === 'furniture') { rotateSel(); return; } }
  if (['1', '2', '3'].includes(e.key)) { setView({ 1: 'plan', 2: 'split', 3: '3d' }[e.key]); return; }
  const t = TOOLS.find((x) => x.key === e.key.toUpperCase());
  if (t) pickTool(t.id);
});
addEventListener('keyup', (e) => { if (e.key === ' ' && plan2d) plan2d.spaceDown = false; });

// ---------- mises à jour : la page vérifie si une nouvelle version est en ligne ----------
async function fetchVersion() {
  try {
    const r = await fetch('version.json?t=' + Date.now(), { cache: 'no-store' });
    if (r.ok) return await r.json();
  } catch { /* hors ligne */ }
  return null;
}
async function checkUpdate() {
  const v = await fetchVersion();
  if (!v || !VERSION.sha || v.sha === VERSION.sha) return;
  $('#update-text').textContent = v.version && v.version !== VERSION.version
    ? `Volum v${v.version} est en ligne (tu as la v${VERSION.version}).`
    : 'Une nouvelle version de Volum est en ligne.';
  $('#update-bar').hidden = false;
}
$('#update-btn').addEventListener('click', async () => { if (await leaveProject()) location.reload(); });

/** Avant de quitter le projet : en sauvegarde manuelle, propose d'enregistrer. Rend false si on annule. */
async function leaveProject() {
  if (!editor.project || !editor.unsaved) return true;
  if (editor.autoSave) { editor.saveNow(); return true; }
  const v = await dialog('Enregistrer les modifications ?', 'La sauvegarde auto est désactivée. Si tu n\'enregistres pas, tes derniers changements seront perdus.', [], 'Enregistrer', ['Ne pas enregistrer']);
  if (v === 'Ne pas enregistrer') { editor.revert(); return true; }
  if (!v) return false;
  editor.saveNow(); return true;
}

/** Plan électrique affiché sur le plan (circuits en couleur, liens interrupteur → lampes). */
function setElectric(on) {
  editor.showElectric = on; localStorage.setItem('volum.electrique', on ? 'on' : 'off');
  if (view === '3d') setView('plan');
  plan2d.draw(); renderInspector(); buildMenu();
}

/** Journal des modifications : qui a changé quoi, et quand (Utilisateur / Volum / Assistant IA). */
function showJournal() {
  if (!editor.project) return;
  editor.flushJournal();
  const back = $('#dialog'); back.innerHTML = '';
  const close = () => { back.hidden = true; back.innerHTML = ''; };
  const list = h('div', { class: 'journal' });
  let pick = 'all';
  const fill = () => {
    list.innerHTML = '';
    const all = [...(editor.project.journal || [])].reverse().filter((e) => pick === 'all' || (pick === 'ai' ? e.author.startsWith('Assistant IA') : e.author === pick));
    if (!all.length) list.append(h('p', { class: 'muted small' }, 'Rien pour l\'instant. Chaque changement du plan sera noté ici, avec qui l\'a fait : toi (Utilisateur), Volum (norme, redresser…) ou l\'assistant IA.'));
    for (const e of all) {
      const who = e.author === USER ? 'user' : e.author === VOLUM ? 'volum' : 'ai';
      const d = new Date(e.date);
      list.append(h('div', { class: 'jentry ' + who },
        h('div', {}, h('b', {}, e.author), h('span', { class: 'muted small' }, '  ·  ' + d.toLocaleString('fr-FR', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }) + '  ·  ' + e.plan)),
        h('ul', {}, e.changes.map((c) => h('li', {}, c)))));
    }
  };
  const seg = h('div', { class: 'seg' }, [['all', 'Tout'], [USER, 'Utilisateur'], [VOLUM, 'Volum'], ['ai', 'Assistant IA']].map(([k, l]) =>
    h('button', { type: 'button', class: k === pick ? 'on' : '', onclick: (e) => { pick = k; for (const b of seg.children) b.classList.toggle('on', b === e.target); fill(); } }, l)));
  fill();
  back.append(h('div', { class: 'dialog', style: 'width:min(560px,94vw)' }, h('h3', {}, 'Journal des modifications'), seg, list,
    h('div', { class: 'actions' }, h('button', { type: 'button', class: 'btn primary', onclick: close }, 'Fermer'))));
  back.onclick = (e) => { if (e.target === back) close(); };
  back.hidden = false;
}

/** Bouton Enregistrer + bouton Auto (tout à gauche de la barre). */
function refreshSave() {
  const auto = editor.autoSave, dirty = editor.unsaved && !auto;
  const sb = $('#btn-save'), ab = $('#btn-auto');
  sb.classList.toggle('dirty', dirty);
  sb.dataset.tip = dirty ? 'Enregistrer (Ctrl/⌘ S) : modifications non enregistrées' : 'Enregistrer (Ctrl/⌘ S) : tout est enregistré';
  ab.classList.toggle('on', auto); ab.setAttribute('role', 'switch'); ab.setAttribute('aria-checked', String(auto));
  ab.dataset.tip = auto ? 'Sauvegarde auto activée : chaque changement est enregistré. Clique pour passer en manuel.' : 'Sauvegarde auto désactivée : Ctrl/⌘ S pour enregistrer. Clique pour la réactiver.';
  document.title = (dirty ? '• ' : '') + 'Volum';
}

// ---------- démarrage ----------
async function start() {
  Lib.refresh();
  // v1.45 : le numéro de version arrive pendant que la page se prépare (on ne l'attend plus avant de commencer)
  const versionReady = fetchVersion();
  buildTools();
  plan2d = new PlanCanvas($('#plan'), { onLength: (typed) => updateHint(typed) });
  window.__volumPlan2d = plan2d;   // pour les tests automatiques

  editor.on((what) => {
    if (what === 'open') {
      $('#home').hidden = true; $('#app').hidden = false;
      editor.setTool('select');
      buildMenu(); refreshTitles(); setView(view);
      requestAnimationFrame(() => { plan2d.resize(); plan2d.fit(); if (scene3d) { scene3d.framed = false; rebuild3D(true); } });
    }
    if (what === 'open' || what === 'plan') editor.compareVersion = null;
    if (what === 'plan') { refreshTitles(); if (scene3d) scene3d.framed = false; rebuild3D(true); }
    if (what === 'tool') { refreshToolbar(); updateHint(); }
    if (['open', 'plan', 'select', 'change'].includes(what)) { renderInspector(); refreshToolbar(); }
    if (what === 'change') { refreshTitles(); rebuild3D(); }
    if (what === 'live') rebuild3D();
    if (['open', 'plan', 'select', 'change'].includes(what)) refreshSel3D();
    if (['open', 'saved'].includes(what)) refreshSave();
  });

  $('#btn-home').onclick = async () => { if (await leaveProject()) showHome(); };
  $('#btn-save').onclick = () => editor.saveNow();
  $('#btn-auto').onclick = () => { editor.autoSave = !editor.autoSave; buildMenu(); };
  $('#btn-undo').onclick = () => editor.undo();
  $('#btn-claude').onclick = () => askClaude();
  $('#btn-redo').onclick = () => editor.redo();
  $('#btn-fit').onclick = () => plan2d.fit();
  $('#btn-frame').onclick = () => scene3d?.frame();
  $('#btn-menu').onclick = () => { $('#menu').hidden = !$('#menu').hidden; };
  for (const b of document.querySelectorAll('#view-seg button')) b.onclick = () => setView(b.dataset.view);
  $('#project-name').addEventListener('change', (e) => { editor.project.name = e.target.value.trim() || 'Projet'; editor.persist(); refreshTitles(); });
  $('#project-name').addEventListener('keydown', (e) => { if (e.key === 'Enter') e.target.blur(); });
  $('#plan-select').addEventListener('change', (e) => { if (e.target.value === 'new') addPlan(); else editor.setPlan(+e.target.value); });
  $('#home-import').onclick = () => $('#file-input').click();

  VERSION = (await versionReady) || VERSION;
  // v1.53 : comptes et cloud (adresse du gardien dans version.json)
  Cloud.setup({ exportProject, store: Store });
  Cloud.configure(VERSION.cloud);
  addEventListener('volum-enregistre', (e) => Cloud.queue(e.detail));
  Cloud.on(() => refreshAccountButtons());
  $('#btn-cloud').onclick = () => showAccount();
  refreshAccountButtons();
  if (Cloud.connected()) Cloud.syncAll();
  const skipIntro = new URLSearchParams(location.search).has('nointro') || sessionStorage.getItem('volum.intro');
  // v1.45 : pendant l'intro, la 3D (three.js, le plus gros fichier) se charge en arrière-plan
  if (!skipIntro) import('./scene3d.js').catch(() => {});
  if (!skipIntro) { showHome(); await playIntro(VERSION.version); sessionStorage.setItem('volum.intro', '1'); }
  else showHome();

  // tout premier passage sur le site : la présentation (sauf liens de test)
  const qs = new URLSearchParams(location.search);
  if (!localStorage.getItem('volum.bienvenue') && !qs.has('nowelcome')) showWelcome(0);

  setInterval(checkUpdate, 60 * 1000);
  document.addEventListener('visibilitychange', () => { if (!document.hidden) checkUpdate(); });
  addEventListener('beforeunload', (e) => {
    if (!editor.project || !editor.unsaved) return;
    if (editor.autoSave) { editor.saveNow(); Cloud.flush(); return; }
    e.preventDefault(); e.returnValue = '';   // le navigateur demande de confirmer
  });
}

start();
