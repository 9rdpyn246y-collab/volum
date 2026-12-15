// Demander à Claude sans clé API (comme l'app Mac) : Volum prépare la question avec tout le plan, la copie et ouvre claude.ai.
// Claude termine sa réponse par un bloc ```volum (liste d'actions JSON) ; « Appliquer la réponse » relit ce bloc et modifie le plan.
import { setDoorType, DOOR_TYPES } from './doors.js';
import { setLampType, LAMP_TYPES } from './lights.js';
import { setWindowType, WINDOW_TYPES } from './windows.js';
import { SYMBOLS } from './symbols.js';
import * as Cat from './catalog.js';
import { uid, P, wallLength, findRooms, makeItem, makeWall, PLAN_TYPES, ITEM_KINDS } from './model.js';

const r1 = (v) => Math.round(v * 10) / 10;
const short = (id) => String(id).slice(0, 8).toLowerCase();
const KIND_LABEL = { door: 'Porte', window: 'Fenêtre', outlet: 'Prise', lightSwitch: 'Interrupteur', lamp: 'Lampe' };

export const RULES = `Repère du plan : unités en centimètres ; x vers la droite, y vers le bas (comme sur une feuille vue de dessus).
Les murs vont d'un point a à un point b, avec une épaisseur centrée sur ce trait. L'intérieur d'une pièce est donc à une demi-épaisseur de l'axe des murs.
Meubles : pos = centre ; width le long de x et depth le long de y quand rotation = 0 ; rotation en degrés, sens des aiguilles d'une montre.
À rotation 0 : la tête du lit, le dossier d'un canapé ou d'une chaise et le dos d'une armoire sont du côté −y (en haut) ; l'avant regarde vers +y (en bas).
Donc pour plaquer un meuble contre le mur du bas, tourne-le de 180°. Contre le mur de gauche : rotation 270 ; de droite : 90.
Laisse au moins 60 à 70 cm de passage devant les armoires, autour du lit et devant le bureau. Ne bloque pas les portes (regarde leur largeur et leur ouverture) ni les fenêtres avec des meubles hauts.
Éléments sur les murs : wall_id + t = distance en cm depuis le point a du mur jusqu'au centre de l'élément.
Les identifiants courts (8 caractères) suffisent.
Longueurs estimées : quand tu dessines des murs d'après des photos, une vidéo ou un croquis sans cotes, leurs longueurs sont des estimations. Volum les marque « à vérifier » (cote en ambre, « ≈ ») jusqu'à ce que l'utilisateur les confirme ou tape la vraie mesure. Dis-le clairement dans ta réponse : « J'ai estimé les longueurs : vérifie-les au mètre, elles sont en ambre sur le plan (ligne « Cotes à vérifier »). » Mets estime = false seulement pour un mur dont l'utilisateur t'a donné la vraie longueur. Dans le plan (JSON), a_verifier = true marque les murs pas encore vérifiés.`;

// Guide « faire un plan avec un iPhone : scan LiDAR, vidéo ou photos » (v1.39). Même texte que Sources/ScanGuide.swift : le modifier des deux côtés.
export const SCAN_APP = { name: '3d Scanner App', url: 'https://apps.apple.com/fr/app/3d-scanner-app/id1419913995' };
export const SCAN_GUIDE = `Guide « faire un plan avec un iPhone : scan LiDAR, vidéo ou photos ». Si la personne demande comment faire un plan à partir d'un scan, d'une vidéo, de photos ou du LiDAR, guide-la pas à pas (une ou deux étapes à la fois si elle débute) et donne-lui le nom et le lien de l'appli :
1. L'appli à installer : « 3d Scanner App » (gratuite, avec options payantes), sur l'App Store : https://apps.apple.com/fr/app/3d-scanner-app/id1419913995
   Il faut un iPhone ou un iPad avec LiDAR : iPhone Pro ou Pro Max depuis l'iPhone 12 Pro, iPad Pro depuis 2020 (le petit rond noir à côté des objectifs photo).
2. Scanner : dans l'appli, choisir le mode « RoomPlan » (scan de pièce). Allumer la lumière, ouvrir les portes, puis faire le tour de la pièce lentement, l'iPhone à hauteur de poitrine, en visant chaque mur, chaque coin, les portes, les fenêtres et les meubles. On peut enchaîner plusieurs pièces dans le même scan.
3. Exporter : bouton Partager du scan → « All Data ». C'est un fichier zip, le format le plus complet pour Volum : toutes les pièces, portes, fenêtres et meubles avec leurs vraies dimensions, plus les photos du scan pour les vraies couleurs. L'envoyer sur le Mac (AirDrop, iCloud Drive ou mail). L'export USDZ marche aussi, mais il ne donne qu'une pièce.
4. Importer dans l'app Volum sur Mac : menu Plan → « Nouveau plan depuis un scan iPhone (zip All Data ou USDZ)… », puis choisir le zip. Murs, portes, fenêtres, meubles et couleurs arrivent tout seuls. Ensuite : vérifier 2 ou 3 cotes au mètre, et ajouter les prises et interrupteurs (le scan ne les voit pas).
   Sur le site Volum, l'import du scan n'existe pas encore : importer sur l'app Mac, enregistrer le projet (.volum), puis l'ouvrir sur le site.
5. Sans LiDAR (iPhone non Pro, Android) ou avec une vidéo : filmer lentement le tour de la pièce, ou prendre 6 à 10 photos. Les IA ne lisent pas les vidéos : Volum en tire 8 images (sur le site : « Images d'une vidéo… » dans « Demander à Claude » ; sur Mac : choisir la vidéo dans « Nouveau plan depuis des photos ou une vidéo… » ou dans les photos du panneau Claude). Il faut y voir chaque mur, chaque coin, les portes et les fenêtres. Mesurer aussi au mètre au moins le plus grand mur et la hauteur sous plafond. Les longueurs que Claude estime sont marquées « à vérifier » (en ambre) sur le plan : on les confirme ou on tape la vraie mesure, une par une. Puis :
   - sur l'app Mac : menu Plan → « Nouveau plan depuis des photos ou une vidéo… » : Claude dessine un plan de départ, à ajuster ;
   - sinon, ici : envoyer les photos et les mesures à Claude, qui dessine les murs, portes et fenêtres (actions ajouter_mur et ajouter_element).
   Une photo d'un plan papier ou d'un croquis avec les cotes marche aussi.`;
export const SCAN_HINT = "Si on te demande comment faire un plan à partir d'un scan iPhone (LiDAR), d'une vidéo ou de photos, donne le guide pas à pas avec le nom et le lien de l'appli (3d Scanner App, export « All Data », menu Plan → « Nouveau plan depuis un scan iPhone… » de l'app Mac).";
export const SCAN_QUESTION = 'Comment je fais un plan avec mon iPhone ?';
/** La question parle-t-elle de scanner, de vidéo, d'iPhone… ? */
export function scanAsked(q) {
  const t = String(q || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  return ['scan', 'lidar', 'video', 'roomplan', 'iphone', 'ipad', 'telephone', 'smartphone', 'portable', 'appli', 'camera', 'filmer'].some((k) => t.includes(k));
}

/** Le plan en JSON compact (mêmes clés que l'app Mac). */
export function planContext(plan) {
  if (!plan) return 'Aucun plan ouvert.';
  const d = { nom: plan.name, type: (PLAN_TYPES[plan.type] || PLAN_TYPES.piece).label, sol: plan.floor, couleur_murs: plan.wallColor };
  d.murs = plan.walls.map((w) => ({ id: short(w.id), a: [r1(w.a.x), r1(w.a.y)], b: [r1(w.b.x), r1(w.b.y)], longueur: r1(wallLength(w)), epaisseur: r1(w.thickness), hauteur: r1(w.height), ...(w.estimated ? { a_verifier: true } : {}) }));
  d.elements = plan.items.map((i) => {
    const e = { id: short(i.id), type: i.style === 'spot' ? 'Spot' : (KIND_LABEL[i.kind] || i.kind), largeur: r1(i.width), hauteur: r1(i.height), hauteur_du_sol: r1(i.elevation), ...(i.kind === 'door' && i.style ? { modele_porte: i.style } : {}), ...(i.kind === 'lamp' && i.style && i.style !== 'spot' ? { modele_lampe: i.style } : {}), ...(i.kind === 'window' && i.style ? { modele_fenetre: i.style } : {}) };
    if (i.wallID) { e.wall_id = short(i.wallID); e.t = r1(i.t); } else { e.x = r1(i.pos.x); e.y = r1(i.pos.y); }
    return e;
  });
  d.meubles = plan.furniture.map((f) => ({ id: short(f.id), modele: f.model, nom: f.name, x: r1(f.pos.x), y: r1(f.pos.y), rotation: r1(f.rotation || 0), largeur: r1(f.width), profondeur: r1(f.depth), hauteur: r1(f.height), couleur: f.color }));
  d.pieces = findRooms(plan).map((rm) => ({ surface_m2: r1(rm.area / 10000), perimetre_m: r1(rm.perimeter / 100), contour: rm.pts.map((p) => [r1(p.x), r1(p.y)]) }));
  d.catalogue = Cat.MODELS.map((m) => `${m.id}: ${m.name} ${m.width}×${m.depth}×${m.height}`);
  return JSON.stringify(d);
}

const ACTIONS = () => `- ajouter_meuble : ajoute un meuble du catalogue. Paramètres : modele (id du catalogue), x, y, rotation?, largeur?, profondeur?, hauteur?, couleur? (${Cat.COLORS.map((c) => c.id).join('|')} ou #RRGGBB), nom?.
- modifier_meuble : déplace, tourne, redimensionne ou recolore un meuble. Paramètres : id, x?, y?, rotation?, largeur?, profondeur?, hauteur?, couleur?, nom?.
- supprimer : supprime un meuble, un mur ou un élément. Paramètres : id.
- ajouter_mur : ajoute un mur de (x1, y1) à (x2, y2). Paramètres : x1, y1, x2, y2, epaisseur?, hauteur?, estime? (true par défaut : longueur estimée, à vérifier ; false si l'utilisateur a donné la mesure).
- ajouter_element : porte, fenêtre, prise ou interrupteur sur un mur (wall_id, t), ou lampe / spot au plafond (x, y). Suis la norme NF C 15-100 (prises à 30 cm du sol, interrupteurs à 110 cm près des portes). Paramètres : type (porte|fenetre|prise|interrupteur|lampe|spot), wall_id?, t?, x?, y?, largeur?, hauteur?, hauteur_du_sol?, modele_porte? (${DOOR_TYPES.map((t) => t.id).join('|')} ; battant par défaut), modele_fenetre? (battante|${WINDOW_TYPES.filter((t) => t.id).map((t) => t.id).join('|')} ; battante = 2 vantaux, par défaut), modele_lampe? pour une lampe (suspension|${LAMP_TYPES.filter((t) => t.id).map((t) => t.id).join('|')} ; suspension par défaut ; applique, liseuse, balisage et hublot : x, y près d'un mur ; lampadaire et borne : posés au sol), modele_prise? pour une prise ou un interrupteur (${SYMBOLS.filter((s) => (s.kind === 'outlet' || s.kind === 'lightSwitch') && !s.board).map((s) => s.id).join('|')}).
- changer_matieres : matière du sol et/ou couleur des murs. Paramètres : sol? (${Cat.FLOORS.map((f) => f.id).join('|')}), murs? (${Cat.WALL_COLORS.map((c) => c.id).join('|')}).
- couleurs_reelles : vraies couleurs vues sur des photos. Paramètres : murs? (#RRGGBB), sol_type?, sol_couleur? (#RRGGBB), meubles? ([{id, couleur: #RRGGBB}]), remarques?.`;

/** Le texte à coller dans claude.ai. */
export function buildPrompt(plan, question) {
  return `Je dessine un plan dans Volum, une app de plans et de 3D. Réponds en français, simplement, et tutoie-moi.
Aide-moi à aménager : conseils, dimensions, circulation. Si je t'envoie des photos de la pièce, sers-t'en pour les meubles, les couleurs et les matières.

${RULES}

Si tu proposes de modifier le plan, termine ta réponse par UN bloc de code \`\`\`volum qui contient une liste JSON d'actions. Je le colle dans Volum (bouton « Appliquer la réponse ») et le plan se met à jour. Exemple :
\`\`\`volum
[{"action": "ajouter_meuble", "modele": "bureau-120", "x": 120, "y": 40, "rotation": 0},
 {"action": "ajouter_element", "type": "prise", "wall_id": "1a2b3c4d", "t": 80}]
\`\`\`
Actions possibles (le « ? » veut dire facultatif) :
${ACTIONS()}

${scanAsked(question) || !plan?.walls?.length ? '\n' + SCAN_GUIDE + '\n' : SCAN_HINT}

Plan actuel (JSON) :
${planContext(plan)}

Ma question : ${question}`;
}

export const MAX_URL = 14000;
/** Les IA proposées (même choix que l'app Mac). Gemini ne reçoit pas de question par lien : elle est copiée. */
export const AIS = [
  { id: 'claude', name: 'Claude', company: 'Anthropic', site: 'claude.ai', home: 'https://claude.ai/new', q: 'https://claude.ai/new?q=', how: 'claude.ai s\'ouvre avec ta question et le plan.' },
  { id: 'chatgpt', name: 'ChatGPT', company: 'OpenAI', site: 'chatgpt.com', home: 'https://chatgpt.com/', q: 'https://chatgpt.com/?q=', how: 'chatgpt.com s\'ouvre avec ta question et le plan.' },
  { id: 'gemini', name: 'Gemini', company: 'Google', site: 'gemini.google.com', home: 'https://gemini.google.com/app', q: null, how: 'Gemini s\'ouvre, tu colles la question (déjà copiée).' },
];
export const currentAI = () => AIS.find((a) => a.id === localStorage.getItem('volum.ia')) || AIS[0];
export const setAI = (id) => localStorage.setItem('volum.ia', id);
/** Lien vers l'IA, la question déjà écrite si possible. */
export function aiLink(ai, text) {
  const q = encodeURIComponent(text);
  return ai.q && ai.q.length + q.length <= MAX_URL ? { url: ai.q + q, prefilled: true } : { url: ai.home, prefilled: false };
}
export const claudeLink = (text) => aiLink(AIS[0], text);

/** Les actions trouvées dans la réponse : bloc ```volum (ou ```json), ou liste JSON collée seule. */
export function parseActions(text) {
  const cands = [];
  for (const fence of ['```volum', '```json', '```']) {
    let rest = text;
    for (;;) {
      const s = rest.indexOf(fence); if (s < 0) break;
      const after = rest.slice(s + fence.length);
      const e = after.indexOf('```'); if (e < 0) break;
      cands.push(after.slice(0, e));
      rest = after.slice(e + 3);
    }
  }
  cands.push(text);
  for (let c of cands) {
    c = c.trim().replace(/[“”]/g, '"');
    if (!c.startsWith('[') && !c.startsWith('{')) { const nl = c.indexOf('\n'); if (nl >= 0) c = c.slice(nl + 1).trim(); }
    let j; try { j = JSON.parse(c); } catch { continue; }
    let list = Array.isArray(j) ? j : (j && Array.isArray(j.actions) ? j.actions : (j && j.action ? [j] : []));
    list = list.filter((a) => a && typeof a.action === 'string');
    if (list.length) return list;
  }
  return null;
}

const num = (v) => (v === undefined || v === null || v === '' ? null : (Number.isFinite(+v) ? +v : null));
const findID = (list, id) => { const k = String(id || '').toLowerCase(); return k ? list.findIndex((x) => String(x.id).toLowerCase().startsWith(k)) : -1; };
const hex = (v) => (typeof v === 'string' && /^#[0-9A-Fa-f]{6}$/.test(v) ? v.toUpperCase() : null);

/** Exécute une action sur le plan (déjà copié pour l'annulation). Rend [ok, message]. */
export function runAction(plan, name, a) {
  switch (name) {
    case 'ajouter_meuble': {
      const m = Cat.model(a.modele), x = num(a.x), y = num(a.y);
      if (!m || x === null || y === null) return [false, 'Modèle ou position manquants.'];
      const f = { id: uid(), model: m.id, name: a.nom || m.name, shape: m.shape, pos: P(x, y), rotation: num(a.rotation) ?? 0, width: m.width, depth: m.depth, height: m.height, color: m.color };
      if (num(a.largeur) > 0) f.width = num(a.largeur);
      if (num(a.profondeur) > 0) f.depth = num(a.profondeur);
      if (num(a.hauteur) > 0) f.height = num(a.hauteur);
      if (a.couleur) f.color = hex(a.couleur) || a.couleur;
      plan.furniture.push(f);
      return [true, 'Meuble ajouté, id ' + short(f.id) + '.'];
    }
    case 'modifier_meuble': {
      const k = findID(plan.furniture, a.id); if (k < 0) return [false, 'Meuble introuvable.'];
      const f = plan.furniture[k];
      if (num(a.x) !== null) f.pos.x = num(a.x);
      if (num(a.y) !== null) f.pos.y = num(a.y);
      if (num(a.rotation) !== null) f.rotation = num(a.rotation);
      if (num(a.largeur) > 0) f.width = num(a.largeur);
      if (num(a.profondeur) > 0) f.depth = num(a.profondeur);
      if (num(a.hauteur) > 0) f.height = num(a.hauteur);
      if (a.couleur) f.color = hex(a.couleur) || a.couleur;
      if (a.nom) f.name = a.nom;
      return [true, 'ok'];
    }
    case 'supprimer': {
      let k;
      if ((k = findID(plan.furniture, a.id)) >= 0) plan.furniture.splice(k, 1);
      else if ((k = findID(plan.items, a.id)) >= 0) plan.items.splice(k, 1);
      else if ((k = findID(plan.walls, a.id)) >= 0) { const wid = plan.walls[k].id; plan.walls.splice(k, 1); plan.items = plan.items.filter((i) => i.wallID !== wid); }
      else return [false, 'Rien trouvé avec cet id.'];
      return [true, 'ok'];
    }
    case 'ajouter_mur': {
      const [x1, y1, x2, y2] = [a.x1, a.y1, a.x2, a.y2].map(num);
      if ([x1, y1, x2, y2].some((v) => v === null)) return [false, 'Coordonnées manquantes.'];
      const w = makeWall(P(x1, y1), P(x2, y2), plan.type);
      if (num(a.epaisseur) > 0) w.thickness = num(a.epaisseur);
      if (num(a.hauteur) > 0) w.height = num(a.hauteur);
      if (a.estime !== false && a.estime !== 'false') w.estimated = true;   // v1.40 : à vérifier par l'utilisateur
      plan.walls.push(w);
      return [true, 'Mur ajouté, id ' + short(w.id) + '.'];
    }
    case 'ajouter_element': {
      const kinds = { porte: 'door', fenetre: 'window', prise: 'outlet', interrupteur: 'lightSwitch', lampe: 'lamp', spot: 'lamp' };
      const kind = kinds[a.type]; if (!kind) return [false, 'Type inconnu.'];
      const it = makeItem(kind);
      const ceiling = Math.max(...plan.walls.map((w) => w.height), (PLAN_TYPES[plan.type] || PLAN_TYPES.piece).height);
      if (kind === 'lamp') { const ml = a.type === 'spot' ? 'spot' : String(a.modele_lampe || ''); setLampType(it, LAMP_TYPES.some((t) => t.id === ml) ? ml : '', ceiling, false); }   // v1.59
      if (kind === 'door' && a.modele_porte) setDoorType(it, String(a.modele_porte), false);   // v1.46
      if ((kind === 'outlet' || kind === 'lightSwitch') && SYMBOLS.some((x) => x.id === a.modele_prise && x.kind === kind && !x.board)) it.symbol = a.modele_prise;   // v1.60
      if (kind === 'window' && a.modele_fenetre) setWindowType(it, a.modele_fenetre === 'battante' ? '' : String(a.modele_fenetre), false);   // v1.59
      if (num(a.largeur) > 0) it.width = num(a.largeur);
      if (num(a.hauteur) > 0) it.height = num(a.hauteur);
      if (num(a.hauteur_du_sol) !== null) it.elevation = num(a.hauteur_du_sol);
      if (ITEM_KINDS[kind].onWall) {
        const k = findID(plan.walls, a.wall_id); if (k < 0) return [false, 'Mur introuvable.'];
        const w = plan.walls[k], L = wallLength(w);
        it.wallID = w.id;
        const half = ITEM_KINDS[kind].opening ? it.width / 2 : 0;
        it.t = Math.min(Math.max(num(a.t) ?? L / 2, half), Math.max(L - half, half));
      } else {
        const x = num(a.x), y = num(a.y); if (x === null || y === null) return [false, 'Position manquante.'];
        it.pos = P(x, y);
      }
      plan.items.push(it);
      return [true, 'Élément ajouté, id ' + short(it.id) + '.'];
    }
    case 'changer_matieres':
      if (a.sol) plan.floor = a.sol;
      if (a.murs) plan.wallColor = a.murs;
      return [true, 'ok'];
    case 'couleurs_reelles': {
      let n = 0;
      if (hex(a.murs)) { plan.wallColor = hex(a.murs); plan.walls.forEach((w) => { delete w.color; }); n++; }
      const base = Cat.FLOORS.find((f) => f.id === a.sol_type)?.id || String(plan.floor || '').split('#')[0] || 'parquet-clair';
      if (hex(a.sol_couleur)) { plan.floor = base + hex(a.sol_couleur); n++; } else if (a.sol_type) { plan.floor = base; n++; }
      for (const m of a.meubles || []) {
        const k = findID(plan.furniture, m.id); if (k >= 0 && hex(m.couleur)) { plan.furniture[k].color = hex(m.couleur); n++; }
      }
      return n ? [true, 'ok'] : [false, 'Aucune couleur reconnue.'];
    }
    default: return [false, 'Action inconnue.'];
  }
}

/** Applique toutes les actions (le plan doit déjà être copié pour l'annulation). */
export function applyActions(plan, list) {
  let done = 0; const errors = [];
  for (const a0 of list) {
    const { action, ...a } = a0;
    const [ok, msg] = runAction(plan, action, a);
    if (ok) done++; else errors.push(action + ' : ' + msg);
  }
  return { done, errors };
}
