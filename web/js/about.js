// about.js — « À propos de Volum » : Nouveautés, À venir, Notre histoire.
// Tout se remplit seul depuis les fichiers du dépôt, réécrits à chaque version :
//   Nouveautés     ← CHANGELOG.md (le journal des versions)
//   À venir        ← A-FAIRE.md, seulement la partie « ## À venir » (écrite simplement, pour tout le monde)
//   Notre histoire ← HISTOIRE.md
// Même code sur le site (menu ⋯) et dans l'app Mac (menu Volum, AboutWindow.swift le charge dans une fenêtre),
// comme schema.js : pas d'import, styles propres (préfixe ab-), mode clair et sombre.

let linkTarget = ' target="_blank" rel="noopener"'; // dans l'app Mac, les liens s'ouvrent par la fenêtre (navigateur du Mac)
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
/** Texte d'une ligne Markdown en HTML : **gras**, `code`, [lien](https://…). */
function inline(s) {
  return esc(s)
    .replace(/\*\*(.+?)\*\*/g, '<b>$1</b>')
    .replace(/`([^`]+)`/g, '<code>$1</code>')
    .replace(/« /g, '«\u00a0').replace(/ ([»:;?!])/g, '\u00a0$1') // espaces insécables à la française
    .replace(/\[([^\]]+)\]\((https?:[^)\s]+)\)/g, '<a href="$2"' + linkTarget + '>$1</a>');
}
const noComments = (md) => String(md || '').replace(/<!--[\s\S]*?-->/g, '');
const indentOf = (l) => l.match(/^\s*/)[0].length;

/** Puces Markdown (« - » et sous-puces) en arbre ; une ligne sans puce continue la puce d'avant. */
function bullets(lines) {
  const out = []; let top = null, last = null;
  for (const raw of lines) {
    if (!raw.trim()) continue;
    const m = raw.match(/^(\s*)[-*]\s+(?:\[[ xX]\]\s+)?(.*)$/);
    if (m && indentOf(raw) < 2) { top = { text: m[2], sub: [] }; out.push(top); last = top; }
    else if (m && top) { last = { text: m[2], sub: [] }; top.sub.push(last); }
    else if (last) last.text += ' ' + raw.trim();
    else { top = { text: raw.trim(), sub: [] }; out.push(top); last = top; }
  }
  return out;
}

/** CHANGELOG.md → [{ version, date, items }] de la plus récente à la plus ancienne. */
export function parseChangelog(md) {
  const list = []; let cur = null;
  for (const line of String(md || '').split('\n')) {
    const h = line.match(/^##\s+v?([\d.]+)\s*(?:[—–-]\s*(\d{4}-\d{2}-\d{2}))?/);
    if (h) { cur = { version: h[1], date: h[2] || '', lines: [] }; list.push(cur); continue; }
    if (/^#\s/.test(line)) continue;
    if (cur) cur.lines.push(line);
  }
  return list.map((v) => ({ version: v.version, date: v.date, items: bullets(v.lines) }));
}

/** Une partie « ## Titre » d'un fichier Markdown → [{ title, items }] (les « ### » font des groupes). */
export function parseSection(md, title) {
  const lines = noComments(md).split('\n');
  const start = lines.findIndex((l) => new RegExp('^##\\s+' + title + '\\s*$', 'i').test(l.trim()));
  if (start < 0) return [];
  const groups = [{ title: '', lines: [] }];
  for (const line of lines.slice(start + 1)) {
    if (/^#{1,2}\s/.test(line)) break;
    const g = line.match(/^###\s+(.*)$/);
    if (g) { groups.push({ title: g[1].trim(), lines: [] }); continue; }
    groups[groups.length - 1].lines.push(line);
  }
  return groups.map((g) => ({ title: g.title, items: bullets(g.lines) })).filter((g) => g.items.length);
}

/** HISTOIRE.md → blocs { kind: 'h' | 'p' | 'quote', text } (sans le titre « # »). */
export function parseStory(md) {
  const blocks = []; let para = [];
  const flush = () => { if (para.length) blocks.push({ kind: 'p', text: para.join(' ') }); para = []; };
  for (const line of noComments(md).split('\n')) {
    const t = line.trim();
    if (!t) { flush(); continue; }
    if (/^#\s/.test(t)) { flush(); continue; }
    if (/^#{2,}\s/.test(t)) { flush(); blocks.push({ kind: 'h', text: t.replace(/^#+\s*/, '') }); continue; }
    if (/^>\s?/.test(t)) { flush(); blocks.push({ kind: 'quote', text: t.replace(/^>\s?/, '') }); continue; }
    para.push(t);
  }
  flush();
  return blocks;
}

const MONTHS = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre'];
function frDate(iso) {
  const m = String(iso || '').match(/^(\d{4})-(\d{2})-(\d{2})$/);
  return m ? `${+m[3]} ${MONTHS[+m[2] - 1]} ${m[1]}` : '';
}

const ICONS = {
  news: '<path d="M12 3l2.4 5 5.6.8-4 3.9.9 5.5L12 15.6 7.1 18.2l.9-5.5-4-3.9 5.6-.8z"/>',
  soon: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>',
  story: '<path d="M4 5.5C6.5 4 9.5 4 12 5.5v14C9.5 18 6.5 18 4 19.5z"/><path d="M20 5.5C17.5 4 14.5 4 12 5.5v14c2.5-1.5 5.5-1.5 8 0z"/>',
  chev: '<path d="M9 5l7 7-7 7"/>',
  back: '<path d="M15 5l-7 7 7 7"/>',
  search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4 4"/>',
};
const svg = (k) => `<svg viewBox="0 0 24 24" aria-hidden="true">${ICONS[k]}</svg>`;

const CSS = `
.ab { --ab-ink:#1D1D1F; --ab-text:#333B45; --ab-dim:#6E6E73; --ab-line:#E3E6EB; --ab-bg:#F5F5F7; --ab-surface:#fff;
  --ab-fill:rgba(120,120,128,.12); --ab-accent:#0066CC; --ab-soft:#E8F1FE;
  color-scheme: light dark; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
  color: var(--ab-text); background: var(--ab-bg); font-size: 14px; line-height: 1.45; height: 100%; overflow: auto; -webkit-font-smoothing: antialiased; }
@media (prefers-color-scheme: dark) {
  .ab { --ab-ink:#F5F5F7; --ab-text:#D1D1D6; --ab-dim:#98989D; --ab-line:#38383A; --ab-bg:#1C1C1E; --ab-surface:#2C2C2E;
    --ab-fill:rgba(120,120,128,.24); --ab-accent:#409CFF; --ab-soft:rgba(10,132,255,.2); }
}
.ab * { box-sizing: border-box; }
.ab svg { width: 20px; height: 20px; fill: none; stroke: currentColor; stroke-width: 1.7; stroke-linecap: round; stroke-linejoin: round; }
.ab-page { max-width: 620px; margin: 0 auto; padding: 22px 22px 28px; }
.ab-head { text-align: center; padding: 14px 0 6px; }
.ab-head img { width: 96px; height: 96px; border-radius: 22px; box-shadow: 0 6px 20px rgba(0,0,0,.18); }
.ab-head h1 { font-size: 26px; font-weight: 600; letter-spacing: -.01em; color: var(--ab-ink); margin: 14px 0 2px; }
.ab-head p { margin: 0; color: var(--ab-dim); }
.ab-list { background: var(--ab-surface); border-radius: 12px; overflow: hidden; margin: 22px 0 0; border: 1px solid var(--ab-line); }
.ab-row { display: flex; align-items: center; gap: 12px; width: 100%; min-height: 44px; padding: 10px 14px; border: 0; background: none;
  cursor: pointer; text-align: left; color: var(--ab-ink); font: inherit; position: relative; }
.ab-row + .ab-row::before { content: ''; position: absolute; top: 0; left: 48px; right: 0; border-top: 1px solid var(--ab-line); }
.ab-row:hover { background: var(--ab-fill); }
.ab-row:active { background: var(--ab-soft); }
.ab-row:focus-visible, .ab-back:focus-visible, .ab summary:focus-visible { outline: 3px solid var(--ab-accent); outline-offset: -3px; }
.ab-ic { width: 24px; flex: none; display: grid; place-items: center; color: var(--ab-accent); }
.ab-label { flex: 1; min-width: 0; }
.ab-value { color: var(--ab-dim); white-space: nowrap; }
.ab-chev { color: var(--ab-dim); display: grid; place-items: center; }
.ab-chev svg { width: 14px; height: 14px; stroke-width: 2.2; }
.ab-foot { text-align: center; color: var(--ab-dim); font-size: 12px; margin-top: 22px; }
.ab-back { display: inline-flex; align-items: center; gap: 2px; border: 0; background: none; color: var(--ab-accent); cursor: pointer;
  padding: 4px 6px 4px 0; margin: 0 0 6px -4px; font: inherit; }
.ab-back svg { width: 18px; height: 18px; stroke-width: 2.2; }
.ab-title { font-size: 24px; font-weight: 600; color: var(--ab-ink); margin: 0 0 4px; letter-spacing: -.01em; }
.ab-sub { color: var(--ab-dim); margin: 0 0 16px; }
.ab-search { display: flex; align-items: center; gap: 6px; background: var(--ab-fill); border-radius: 10px; padding: 0 10px; margin: 0 0 14px; color: var(--ab-dim); }
.ab-search svg { width: 16px; height: 16px; flex: none; }
.ab-search input { flex: 1; border: 0; background: none; font: inherit; color: var(--ab-ink); padding: 8px 0; outline: none; min-width: 0; }
.ab details { background: var(--ab-surface); border: 1px solid var(--ab-line); border-radius: 12px; margin: 0 0 10px; }
.ab summary { list-style: none; display: flex; align-items: baseline; gap: 10px; padding: 12px 14px; cursor: pointer; border-radius: 12px; }
.ab summary::-webkit-details-marker { display: none; }
.ab summary::after { content: ''; margin-left: auto; align-self: center; width: 7px; height: 7px; border-right: 2px solid var(--ab-dim);
  border-bottom: 2px solid var(--ab-dim); transform: rotate(-45deg); transition: transform .2s; }
.ab details[open] > summary::after { transform: rotate(45deg); }
.ab summary b { color: var(--ab-ink); font-size: 15px; font-weight: 600; }
.ab summary span { color: var(--ab-dim); font-size: 13px; }
.ab-tag { font-size: 11px !important; font-weight: 600; color: var(--ab-accent) !important; background: var(--ab-soft); border-radius: 6px; padding: 1px 6px; }
.ab ul { margin: 0; padding: 0 14px 12px 32px; }
.ab ul ul { padding: 4px 0 2px 18px; }
.ab li { margin: 4px 0; }
.ab li li { color: var(--ab-dim); }
.ab li::marker { color: var(--ab-dim); }
.ab code { font-family: ui-monospace, Menlo, monospace; font-size: 12px; background: var(--ab-fill); border-radius: 4px; padding: 0 3px; }
.ab a { color: var(--ab-accent); }
.ab-card { background: var(--ab-surface); border: 1px solid var(--ab-line); border-radius: 12px; padding: 12px 0 2px; margin: 0 0 12px; }
.ab-card h3 { font-size: 13px; font-weight: 600; color: var(--ab-dim); text-transform: none; margin: 0 14px 6px; }
.ab-card ul { padding-top: 0; }
.ab-story p { font-size: 16px; line-height: 1.6; color: var(--ab-ink); margin: 0 0 14px; }
.ab-story h2 { font-size: 18px; font-weight: 600; color: var(--ab-ink); margin: 24px 0 8px; }
.ab-story blockquote { margin: 18px 0; padding: 2px 0 2px 16px; border-left: 3px solid var(--ab-accent); font-size: 17px; color: var(--ab-ink); font-style: italic; }
.ab-empty { color: var(--ab-dim); text-align: center; padding: 30px 10px; }
@media (prefers-reduced-motion: reduce) { .ab summary::after { transition: none; } }
`;

function injectCSS(doc) {
  if (doc.getElementById('ab-css')) return;
  const st = doc.createElement('style'); st.id = 'ab-css'; st.textContent = CSS; doc.head.appendChild(st);
}

const list = (items) => items.length ? '<ul>' + items.map((i) => `<li>${inline(i.text)}${i.sub.length ? list(i.sub) : ''}</li>`).join('') + '</ul>' : '';

/**
 * Affiche « À propos » dans root.
 * data : { version, icon (adresse de l'image), changelog, roadmap, story (textes Markdown), page ('home' | 'news' | 'soon' | 'story') }
 * Rend { show(page) }.
 */
export function mountAbout(root, data) {
  injectCSS(root.ownerDocument);
  if (data.inApp) linkTarget = '';
  const news = parseChangelog(data.changelog);
  const soon = parseSection(data.roadmap, 'À venir');
  const story = parseStory(data.story);
  const soonCount = soon.reduce((n, g) => n + g.items.length, 0);
  const version = data.version || (news[0] && news[0].version) || '';
  root.classList.add('ab');

  const back = '<button class="ab-back" data-go="home">' + svg('back') + 'À propos</button>';
  const pages = {
    home: () => `
      <div class="ab-head">
        ${data.icon ? `<img src="${esc(data.icon)}" alt="">` : ''}
        <h1>Volum</h1>
        <p>Version ${esc(version)}</p>
      </div>
      <div class="ab-list" role="list">
        ${row('news', 'news', 'Nouveautés', news[0] ? 'v' + news[0].version : '')}
        ${row('soon', 'soon', 'À venir', soonCount ? soonCount + (soonCount > 1 ? ' idées' : ' idée') : '')}
        ${row('story', 'story', 'Notre histoire', '')}
      </div>
      <p class="ab-foot">Plans 2D et 3D · app Mac et site web<br>Le site et l'app Mac ont toujours la même version.</p>`,
    news: () => `${back}
      <h2 class="ab-title">Nouveautés</h2>
      <p class="ab-sub">${news.length} versions depuis le ${esc(frDate(news[news.length - 1]?.date) || 'début')}.</p>
      <label class="ab-search">${svg('search')}<input type="search" placeholder="Rechercher (ex. 3D, PDF, électrique)" aria-label="Rechercher dans les nouveautés"></label>
      <div class="ab-versions">${news.map((v, i) => `
        <details${i === 0 ? ' open' : ''} data-text="${esc((v.version + ' ' + JSON.stringify(v.items)).toLowerCase())}">
          <summary><b>Volum ${esc(v.version)}</b>${i === 0 ? '<span class="ab-tag">Actuelle</span>' : ''}<span>${esc(frDate(v.date))}</span></summary>
          ${list(v.items)}
        </details>`).join('')}</div>
      <p class="ab-empty" hidden>Rien trouvé.</p>`,
    soon: () => `${back}
      <h2 class="ab-title">À venir</h2>
      <p class="ab-sub">Ce qui est prévu. Chaque nouveauté arrive en même temps sur le site et sur le Mac, par la mise à jour automatique.</p>
      ${soon.length ? soon.map((g) => `<div class="ab-card">${g.title ? `<h3>${inline(g.title)}</h3>` : ''}${list(g.items)}</div>`).join('')
        : '<p class="ab-empty">Rien de prévu pour l\'instant.</p>'}`,
    story: () => `${back}
      <h2 class="ab-title">Notre histoire</h2>
      <div class="ab-story">${story.length ? story.map((b) => b.kind === 'h' ? `<h2>${inline(b.text)}</h2>`
        : b.kind === 'quote' ? `<blockquote>${inline(b.text)}</blockquote>` : `<p>${inline(b.text)}</p>`).join('')
        : '<p class="ab-empty">L\'histoire de Volum arrive bientôt.</p>'}</div>`,
  };
  function row(go, ic, label, value) {
    return `<button class="ab-row" role="listitem" data-go="${go}"><span class="ab-ic">${svg(ic)}</span><span class="ab-label">${label}</span>`
      + `${value ? `<span class="ab-value">${esc(value)}</span>` : ''}<span class="ab-chev">${svg('chev')}</span></button>`;
  }

  function show(page) {
    if (!pages[page]) page = 'home';
    root.innerHTML = `<div class="ab-page">${pages[page]()}</div>`;
    root.scrollTop = 0;
    root.querySelectorAll('[data-go]').forEach((b) => { b.onclick = () => show(b.dataset.go); });
    const input = root.querySelector('.ab-search input');
    if (input) input.oninput = () => {
      const q = input.value.trim().toLowerCase(); let shown = 0;
      root.querySelectorAll('.ab-versions details').forEach((d, i) => {
        const hit = !q || d.dataset.text.includes(q);
        d.hidden = !hit; if (hit) shown++;
        d.open = q ? hit : i === 0;
      });
      root.querySelector('.ab-empty').hidden = shown > 0;
    };
    (root.querySelector('.ab-back') || root.querySelector('.ab-row'))?.focus({ preventScroll: true });
    if (data.onLink) root.querySelectorAll('a[href]').forEach((a) => { a.onclick = (e) => { e.preventDefault(); data.onLink(a.href); }; });
  }
  show(data.page || 'home');
  return { show };
}
