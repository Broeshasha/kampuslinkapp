// Notifications V2: message texts from variants.json (section 10) + routes for the tap (section 8).
// Never {name}; only real numbers and usernames as params. A text with a missing param is never sent.
import CATALOG from './variants.json' with { type: 'json' };
import { chooseVariant, fillText, hash32, ALLOWED_PARAMS } from './planner.js';
import { chooseVariantBrain } from './brain_planner.js';

export { CATALOG };
export const LANGS = ['ar', 'fr', 'en'];
export const FORMS = {
  study: ['daily5', 'streak', 'regular', 'comeback', 'comeback_q', 'fresh_start'],
  channels: ['one', 'multi'],
  nb: ['nb_before', 'nb_start'],
  challenge: ['single', 'group'],
};
const USERNAME = /^[A-Za-z0-9_.]{2,30}$/;
const CHANNEL_ID = /^[a-z0-9-]{2,40}$/;
const CODE = /^[A-HJ-NP-Z2-9]{6}$/;

/** Deploy-time check of the catalogue: [] = fine, else the problems (test/variants.test.mjs fails on any). */
export function validateCatalog(doc = CATALOG) {
  const p = [];
  const list = Array.isArray(doc?.variants) ? doc.variants : [];
  const ids = new Set();
  for (const v of list) {
    if (ids.has(v.id)) p.push(`${v.id}: duplicate id`);
    ids.add(v.id);
    if (v.id !== `${v.kind}.${v.form}.${v.id.split('.').pop()}`) p.push(`${v.id}: id must be kind.form.NN`);
    for (const l of LANGS) {
      for (const [field, max] of [['t', 50], ['b', 140]]) {
        const s = v[field]?.[l];
        if (typeof s !== 'string' || !s.trim()) { p.push(`${v.id}: missing ${field}.${l}`); continue; }
        if (s.includes('{name}')) p.push(`${v.id}: {name} is not allowed`);
        if (s.replace(/\{[a-z_]+\}/g, 'XXXXXXXXXX').length > max) p.push(`${v.id}: ${field}.${l} longer than ${max}`);
        for (const [, k] of s.matchAll(/\{([a-z_]+)\}/g)) {
          if (!ALLOWED_PARAMS.includes(k)) p.push(`${v.id}: unknown placeholder {${k}}`);
          else if (!(v.params || []).includes(k)) p.push(`${v.id}: {${k}} not listed in params`);
        }
        if (/!!|‼/.test(s)) p.push(`${v.id}: "!!" not allowed`);
      }
    }
    for (const l of ['ar', 'fr']) {
      if (v.native?.[l] !== 'NEEDS NATIVE CHECK' && v.native?.[l] !== 'checked') p.push(`${v.id}: native.${l} must say NEEDS NATIVE CHECK`);
    }
    if (!FORMS[v.kind] || !FORMS[v.kind].includes(v.form)) p.push(`${v.id}: unknown kind/form`);
  }
  for (const [kind, forms] of Object.entries(FORMS)) {
    for (const form of forms) {
      const n = list.filter((v) => v.kind === kind && v.form === form).length;
      if (n < 3) p.push(`${kind}.${form}: only ${n} variants (need >= 3)`);
    }
  }
  return p;
}

/** "Maths and Physics" / "Maths et Physique" / "الرياضيات والعلوم الفيزيائية" from channel ids (se-maths, m-physics). */
export function subjectsText(channels, lang, doc = CATALOG) {
  const names = [];
  for (const c of Array.isArray(channels) ? channels : []) {
    const subj = String(c).includes('-') ? String(c).split('-').slice(1).join('-') : 'general';
    const n = doc.subjects?.[subj]?.[lang] || doc.subjects?.general?.[lang];
    if (n && !names.includes(n)) names.push(n);
  }
  if (names.length <= 1) return names[0] || null;
  const and = doc.and?.[lang] || ' and ';
  const comma = lang === 'ar' ? '، ' : ', ';
  return `${names.slice(0, -1).join(comma)}${and}${names[names.length - 1]}`;
}

/** The form of a send (channels: one / multi from the channel list). */
export function formOf(send) {
  if (send.kind === 'channels') {
    const ch = Array.isArray(send.params?.channels) ? send.params.channels : [];
    return ch.length === 1 ? 'one' : 'multi';
  }
  return send.form;
}

/** data.route for the tap (section 8). Only app routes, never a web address. */
export function routeOf(send) {
  const p = send.params || {};
  const form = formOf(send);
  switch (send.kind) {
    case 'study':
      if (form === 'comeback_q' && Number.isInteger(p.question_id)) return `/question/${p.question_id}`;
      return '/daily5'; // every daily reminder opens the Daily 5 directly (founder 24 Dec)
    case 'channels': {
      const ch = Array.isArray(p.channels) ? p.channels : [];
      return ch.length === 1 && CHANNEL_ID.test(ch[0]) ? `/channels/${ch[0]}` : '/channels';
    }
    case 'nb': return '/nb';
    case 'challenge': {
      const code = form === 'group' ? (p.code || send.ref) : send.ref;
      return CODE.test(String(code || '')) ? `/c/${code}` : '/home';
    }
    case 'broadcast': return appRoute((send.broadcast || send.bc)?.route ?? p.route) || '/home';
    default: return '/home';
  }
}

/** Same rule as kl-home appRoute (worker.js:121-122). */
export const appRoute = (r) =>
  typeof r === 'string' && /^\/[A-Za-z0-9/_\-?=&,.%:]*$/.test(r) && !r.startsWith('//') && r.length <= 200 ? r : null;

/** Params usable in texts (cleaned: numbers stay numbers, usernames checked, subjects joined per language). */
export function textParams(send, lang) {
  const p = send.params || {};
  const out = {};
  for (const k of ['streak', 'due', 'n_wrong', 'their', 'mine', 'n', 'count']) {
    if (Number.isInteger(p[k]) && p[k] >= 0 && p[k] <= 100000) out[k] = p[k];
  }
  if (typeof p.start === 'string' && /^\d{2}:\d{2}$/.test(p.start)) out.start = p.start;
  if (typeof p.friend === 'string' && USERNAME.test(p.friend)) out.friend = p.friend;
  if (send.kind === 'channels') {
    const s = subjectsText(p.channels, lang);
    if (s) out.subjects = s;
  }
  return out;
}

/**
 * Pick ONE variant for the send (same id for every token / language of the student), then fill it per language.
 * Returns {variant_id, texts: {lang: {title, body}}} or null (= do not send: no usable variant).
 * Broadcast: the founder's own text (no variants), {name} refused.
 */
export function pickTexts(send, langs, catalog = CATALOG.variants) {
  const realKind = send.kind;
  const form = formOf(send);
  if (realKind === 'broadcast') {
    const bc = send.broadcast || send.bc; // SQL 153 notif_due: "broadcast": {id, title, body, route}
    const t = bc?.title ?? send.params?.title;
    const b = bc?.body ?? send.params?.body;
    const texts = {};
    for (const l of langs) {
      const title = (t && (t[l] || t.ar || t.fr || t.en)) || 'Fhemt';
      const body = b && (b[l] || b.ar || b.fr || b.en);
      if (typeof body !== 'string' || !body || /\{name\}/.test(title + body)) return null;
      texts[l] = { title: String(title).slice(0, 50), body: body.slice(0, 140) };
    }
    return { variant_id: `broadcast.${String(bc?.id ?? send.ref ?? 'x').replace(/[^a-z0-9_]/g, '')}`, texts };
  }
  // the params check uses the first language (subjects exist in every language when in one)
  const params0 = textParams(send, langs[0] || 'ar');
  // brain_v1 rows carry the student's variant weights (params.vw, stage 3b): only among the variants rules_v1 allows
  const vw = send.params?.vw && typeof send.params.vw === 'object' ? send.params.vw : null;
  const pick = (f) => {
    const ctx = { kind: realKind, form: f, params: params0, recent: send.recent_variants || [], seed: `${send.u || send.sid}|${send.day || ''}` };
    return vw ? chooseVariantBrain(ctx, catalog, vw) : chooseVariant(ctx, catalog);
  };
  // comeback_q without a real number (n_wrong absent, INTERFACE): the comeback text without a number
  const v = pick(form) || (realKind === 'study' && form === 'comeback_q' ? pick('comeback') : null);
  if (!v) return null;
  const texts = {};
  for (const l of langs) {
    const ps = textParams(send, l);
    const title = fillText(v.t[l], ps);
    const body = fillText(v.b[l], ps);
    if (title == null || body == null) return null;
    texts[l] = { title, body };
  }
  return { variant_id: v.id, texts };
}

export const _hash = hash32;
