// Clés API (v1.29) : Claude, ChatGPT ou Gemini répondent et modifient le plan directement dans Volum, comme sur l'app Mac
// (Sources/AIKeys.swift, Sources/ClaudeChat.swift). La clé reste dans ce navigateur, sur cet appareil.
import * as Cat from './catalog.js';
import { DOOR_TYPES } from './doors.js';
import { WINDOW_TYPES } from './windows.js';
import { LAMP_TYPES } from './lights.js';
import { SYMBOLS } from './symbols.js';
import { RULES, planContext, SCAN_GUIDE } from './claude.js';

export const SYSTEM = `Tu es l'assistant de Volum, une app de plans et de 3D. Tu parles français, simplement, et tu tutoies.
Tu aides à aménager la pièce : conseils, dimensions, circulation, et tu modifies le plan avec tes outils quand c'est utile.

${RULES}

Après avoir modifié le plan, dis en une ou deux phrases ce que tu as fait. Reste bref : l'utilisateur lit dans un petit panneau.

${SCAN_GUIDE}`;

const DEFAULT_MODEL = { claude: 'claude-opus-5-5', chatgpt: 'gpt-6.2-astra', gemini: 'gemini-3.8-flash' };
export const CONSOLE = { claude: 'console.anthropic.com → API Keys', chatgpt: 'platform.openai.com → API keys', gemini: 'aistudio.google.com → Get API key' };
export const PLACEHOLDER = { claude: 'sk-ant-…', chatgpt: 'sk-…', gemini: 'AIza…' };
export const getKey = (ai) => localStorage.getItem('volum.cle.' + ai) || '';
export const setKey = (ai, k) => { if (k) localStorage.setItem('volum.cle.' + ai, k); else localStorage.removeItem('volum.cle.' + ai); };
export const defaultModel = (ai) => DEFAULT_MODEL[ai];
export const getModel = (ai) => (localStorage.getItem('volum.modele.' + ai) || '').trim() || DEFAULT_MODEL[ai];
export const setModel = (ai, m) => { m = (m || '').trim(); if (!m || m === DEFAULT_MODEL[ai]) localStorage.removeItem('volum.modele.' + ai); else localStorage.setItem('volum.modele.' + ai, m); };

/** Les outils (mêmes noms et paramètres que l'app Mac). Schéma au format Claude : name, description, input_schema. */
export function tools() {
  const num = { type: 'number' }, str = { type: 'string' };
  const obj = (properties, required) => ({ type: 'object', properties, required });
  const colors = { type: 'string', enum: Cat.COLORS.map((c) => c.id) };
  return [
    { name: 'ajouter_meuble', description: 'Ajoute un meuble du catalogue au plan. Dimensions facultatives (sinon celles du catalogue).',
      input_schema: obj({ modele: { type: 'string', enum: Cat.MODELS.map((m) => m.id) }, x: num, y: num, rotation: num, largeur: num, profondeur: num, hauteur: num, couleur: colors, nom: str }, ['modele', 'x', 'y']) },
    { name: 'modifier_meuble', description: 'Déplace, tourne, redimensionne ou recolore un meuble existant.',
      input_schema: obj({ id: str, x: num, y: num, rotation: num, largeur: num, profondeur: num, hauteur: num, couleur: colors, nom: str }, ['id']) },
    { name: 'supprimer', description: 'Supprime un meuble, un mur ou un élément (porte, fenêtre, prise, interrupteur, lampe) par son id.', input_schema: obj({ id: str }, ['id']) },
    { name: 'ajouter_mur', description: 'Ajoute un mur de (x1, y1) à (x2, y2). Par défaut sa longueur est marquée « estimée, à vérifier » ; estime = false si l\'utilisateur a donné la vraie mesure.', input_schema: obj({ x1: num, y1: num, x2: num, y2: num, epaisseur: num, hauteur: num, estime: { type: 'boolean' } }, ['x1', 'y1', 'x2', 'y2']) },
    { name: 'ajouter_element', description: 'Ajoute une porte, une fenêtre, une prise ou un interrupteur sur un mur (wall_id, t), ou une lampe / un spot encastré au plafond (x, y). Suis la norme NF C 15-100 (prises à 30 cm du sol, interrupteurs à 110 cm près des portes, pas de prise à moins de 60 cm de la douche ou de la baignoire).',
      input_schema: obj({ type: { type: 'string', enum: ['porte', 'fenetre', 'prise', 'interrupteur', 'lampe', 'spot'] }, wall_id: str, t: num, x: num, y: num, largeur: num, hauteur: num, hauteur_du_sol: num, modele_porte: { type: 'string', enum: DOOR_TYPES.map((t) => t.id) }, modele_fenetre: { type: 'string', enum: ['battante', ...WINDOW_TYPES.filter((t) => t.id).map((t) => t.id)] }, modele_lampe: { type: 'string', enum: ['suspension', ...LAMP_TYPES.filter((t) => t.id).map((t) => t.id)] }, modele_prise: { type: 'string', enum: SYMBOLS.filter((s) => (s.kind === 'outlet' || s.kind === 'lightSwitch') && !s.board).map((s) => s.id) } }, ['type']) },
    { name: 'changer_matieres', description: 'Change la matière du sol et/ou la couleur des murs du plan.',
      input_schema: obj({ sol: { type: 'string', enum: Cat.FLOORS.map((f) => f.id) }, murs: { type: 'string', enum: Cat.WALL_COLORS.map((c) => c.id) } }, []) },
  ];
}
export const openAITools = () => tools().map((t) => ({ type: 'function', name: t.name, description: t.description, parameters: t.input_schema }));
export const geminiTools = () => [{ functionDeclarations: tools().map((t) => { const p = { ...t.input_schema }; if (!p.required?.length) delete p.required; return { name: t.name, description: t.description, parameters: p }; }) }];

const AI_NAME = { claude: 'Claude', chatgpt: 'ChatGPT', gemini: 'Gemini' };
const COMPANY = { claude: 'Anthropic', chatgpt: 'OpenAI', gemini: 'Google' };
function failure(ai, code, json, err) {
  const name = AI_NAME[ai];
  if (err) return `Pas de connexion à ${name} : ${err.message || err}`;
  const msg = json?.error?.message || '';
  if (code === 400 && /api key/i.test(msg)) return `Ta clé API ${name} est refusée. Vérifie-la (bouton « Clé API »).`;
  if (code === 401 || code === 403) return `Ta clé API ${name} est refusée ou n'a pas accès. Vérifie-la (bouton « Clé API »). ${msg}`;
  if (code === 402) return `Le compte de ta clé API ${name} n'a plus de crédit. ${msg}`;
  if (code === 404) return `Le modèle « ${getModel(ai)} » n'existe pas chez ${COMPANY[ai]}. Change-le dans « Clé API ». ${msg}`;
  if (code === 429) return `Trop de demandes d'un coup, ou plus de crédit chez ${COMPANY[ai]}. Réessaie dans un instant. ${msg}`;
  if (code >= 500) return `${name} est surchargé. Réessaie dans un instant.`;
  return `Erreur ${code}. ${msg}`;
}
async function post(ai, url, headers, body) {
  let res, json = null;
  try { res = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body: JSON.stringify(body) }); }
  catch (e) { throw new Error(failure(ai, 0, null, e)); }
  try { json = await res.json(); } catch { /* pas de JSON */ }
  if (!res.ok || !json) throw new Error(failure(ai, res.status, json));
  return json;
}

/**
 * Une conversation par clé API. `run(name, args)` applique un outil au plan et rend [ok, message].
 * send(text, photos, { onText, onChanges }) : photos = liste de JPEG en base64 (sans « data: »).
 */
export class KeyChat {
  constructor(ai, run) { this.ai = ai; this.run = run; this.reset(); }
  reset() { this.claude = []; this.gemini = []; this.prevID = null; }

  async send(text, photos, { onText = () => {}, onChanges = () => {} } = {}) {
    const key = getKey(this.ai); if (!key) throw new Error(`Ajoute d'abord ta clé API ${AI_NAME[this.ai]} (bouton « Clé API »).`);
    const ctx = 'Plan actuel (JSON) :\n' + planContext(this.planProvider?.());
    let total = 0;
    const runAll = (calls) => calls.map((c) => { const [ok, msg] = this.run(c.name, c.args || {}); if (ok) total++; return { ...c, ok, msg }; });
    if (this.ai === 'claude') {
      this.claude.push({ role: 'user', content: [...photos.map((d) => ({ type: 'image', source: { type: 'base64', media_type: 'image/jpeg', data: d } })), { type: 'text', text: ctx }, { type: 'text', text }] });
      for (let turn = 0; turn < 10; turn++) {
        let r;
        try {
          r = await post('claude', 'https://api.anthropic.com/v1/messages', { 'x-api-key': key, 'anthropic-version': '2026-10-21', 'anthropic-dangerous-direct-browser-access': 'true' },
            { model: getModel('claude'), max_tokens: 16000, system: SYSTEM, tools: tools(), messages: this.claude, output_config: { effort: 'medium' } });
        } catch (e) { if (turn === 0) this.claude.pop(); throw e; }
        const content = r.content || [];
        this.claude.push({ role: 'assistant', content });
        for (const b of content) if (b.type === 'text' && b.text) onText(b.text);
        if (r.stop_reason === 'refusal') return 'Claude n\'a pas pu répondre à cette demande.';
        const uses = content.filter((b) => b.type === 'tool_use');
        if (r.stop_reason !== 'tool_use' || !uses.length) return r.stop_reason === 'max_tokens' ? 'La réponse a été coupée (trop longue).' : null;
        const done = runAll(uses.map((u) => ({ id: u.id, name: u.name, args: u.input })));
        onChanges(total);
        this.claude.push({ role: 'user', content: done.map((d) => ({ type: 'tool_result', tool_use_id: d.id, content: d.msg, ...(d.ok ? {} : { is_error: true }) })) });
      }
      return null;
    }
    if (this.ai === 'chatgpt') {
      let input = [{ role: 'user', content: [...photos.map((d) => ({ type: 'input_image', image_url: 'data:image/jpeg;base64,' + d })), { type: 'input_text', text: ctx }, { type: 'input_text', text }] }];
      for (let turn = 0; turn < 10; turn++) {
        const r = await post('chatgpt', 'https://api.openai.com/v1/responses', { Authorization: 'Bearer ' + key },
          { model: getModel('chatgpt'), instructions: SYSTEM, tools: openAITools(), input, ...(this.prevID ? { previous_response_id: this.prevID } : {}) });
        this.prevID = r.id || null;
        const calls = [];
        for (const o of r.output || []) {
          if (o.type === 'message') for (const c of o.content || []) { if (c.text) onText(c.text); if (c.type === 'refusal' && c.refusal) onText(c.refusal); }
          else if (o.type === 'function_call') { let args = {}; try { args = JSON.parse(o.arguments || '{}'); } catch { /* arguments illisibles */ } calls.push({ id: o.call_id, name: o.name, args }); }
        }
        if (!calls.length) return r.status === 'incomplete' ? 'La réponse a été coupée (trop longue).' : null;
        const done = runAll(calls);
        onChanges(total);
        input = done.map((d) => ({ type: 'function_call_output', call_id: d.id, output: d.ok ? d.msg : 'Erreur : ' + d.msg }));
      }
      return null;
    }
    // Gemini
    this.gemini.push({ role: 'user', parts: [...photos.map((d) => ({ inlineData: { mimeType: 'image/jpeg', data: d } })), { text: ctx }, { text }] });
    const model = encodeURIComponent(getModel('gemini'));
    for (let turn = 0; turn < 10; turn++) {
      let r;
      try {
        r = await post('gemini', `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`, { 'x-goog-api-key': key },
          { systemInstruction: { parts: [{ text: SYSTEM }] }, tools: geminiTools(), contents: this.gemini });
      } catch (e) { if (turn === 0) this.gemini.pop(); throw e; }
      const cand = (r.candidates || [])[0];
      if (!cand?.content) { if (turn === 0) this.gemini.pop(); return 'Gemini n\'a pas pu répondre à cette demande.'; }
      this.gemini.push(cand.content);   // telle quelle : les signatures de réflexion doivent revenir
      const calls = [];
      for (const p of cand.content.parts || []) {
        if (p.text && !p.thought) onText(p.text);
        if (p.functionCall) calls.push({ id: p.functionCall.id, name: p.functionCall.name, args: p.functionCall.args });
      }
      if (!calls.length) return cand.finishReason === 'MAX_TOKENS' ? 'La réponse a été coupée (trop longue).' : null;
      const done = runAll(calls);
      onChanges(total);
      this.gemini.push({ role: 'user', parts: done.map((d) => ({ functionResponse: { name: d.name, ...(d.id ? { id: d.id } : {}), response: d.ok ? { result: d.msg } : { error: d.msg } } })) });
    }
    return null;
  }
}
