// Social alerts (HANDOVER_SOCIAL.md, SQL 200 + 202): Study Buddy nudge, the optional 20:00 reminder, the night job.
// All rules (switch, quiet times, 22:00-08:00, build filter, once a day) live in SQL social_due. This file only turns
// a send into the text + the FCM message. Lock screen: never a name, never an id, never a number about a student.
// These alerts are opt-in and do not count in the 2-a-day budget. They go through the same Outbox and the same log.
import { BRAND_COLOR } from './fcm.js';

export const SOCIAL_KINDS = ['buddy_nudge', 'buddy_reminder_20h', 'desk_reaction', 'note_reaction', 'new_followers'];
export const SOCIAL_CHANNEL = 'social_v3';
const LANGS = ['ar', 'fr', 'en'];

// Founder's words (24 Dec 2026). native: ar needs a native check.
// TODO(native-check): every "ar" text below.
export const SOCIAL_TEXTS = {
  buddy_nudge: {
    route: '/buddies', tag: 'fh_buddy',
    b: { fr: "Ton buddy t'attend", en: 'Your buddy is waiting for you', ar: 'رفيق دراستك ينتظرك' },
  },
  buddy_reminder_20h: {
    route: '/buddies', tag: 'fh_buddy',
    b: { fr: "Ton buddy a révisé aujourd'hui. Une petite session ?", en: 'Your buddy studied today. A short session?',
      ar: 'رفيق دراستك راجع اليوم. ما رأيك في حصة قصيرة؟' },
  },
};
const TITLE = { fr: 'Fhemt', en: 'Fhemt', ar: 'فهمت' };

/** The FCM message for one phone. */
export function socialMessage(token, send, lang) {
  const t = SOCIAL_TEXTS[send.kind];
  return {
    message: {
      token,
      notification: { title: TITLE[lang], body: t.b[lang] },
      data: { v: '3', kind: send.kind, form: String(send.form || ''), sid: String(send.sid ?? ''), route: t.route, var: `${send.kind}.1`, day: String(send.day || '') },
      android: {
        priority: 'high', ttl: '3600s', collapse_key: t.tag,
        notification: { channel_id: SOCIAL_CHANNEL, tag: t.tag, icon: 'ic_stat_kampuslink', color: BRAND_COLOR, sound: 'fhemt_chime',
          notification_priority: 'PRIORITY_DEFAULT', visibility: 'PRIVATE' },
      },
      fcm_options: { analytics_label: send.kind },
    },
  };
}

/** One social_due send -> {send: Outbox hand-over} or {result: report now}. */
export function buildSocialSend(send, nowMs) {
  const skip = (reason) => ({ result: { sid: send.sid, status: 'skipped', reason } });
  if (!SOCIAL_TEXTS[send.kind]) return skip('no_variant');
  const tokens = (Array.isArray(send.tokens) ? send.tokens : []).filter((t) => t && typeof t.t === 'string' && !t.legacy);
  if (!tokens.length) return skip('no_token');
  const langOf = (t) => (LANGS.includes(t.lang) ? t.lang : LANGS.includes(send.lang) ? send.lang : 'fr');
  return {
    send: {
      sid: send.sid, u: send.u, kind: send.kind, form: send.form, day: send.day, test: false, variant: `${send.kind}.1`,
      due_ms: nowMs, exp_ms: nowMs + 3600_000, nb_start: false, in_lobby: false,
      items: tokens.map((t) => ({ token: t.t, legacy: false, msg: socialMessage(t.t, send, langOf(t)) })),
    },
  };
}

/** Every 5 min (v2Tick, mode on). A 404 (SQL 202 not run yet) is handled quietly by v2Tick's step. */
export async function socialStep(env, rpc, box, conf, nowMs, reportArgs) {
  const due = await rpc(env, 'social_due', { p_now: new Date(nowMs).toISOString() });
  const list = due?.sends || [];
  if (!list.length) return { due: 0 };
  const results = [];
  const hand = [];
  for (const s of list) { const b = buildSocialSend(s, nowMs); if (b.send) hand.push(b.send); else results.push(b.result); }
  if (results.length) await rpc(env, 'notif_report', reportArgs(results, []));
  if (hand.length) {
    if (!box) throw new Error('no OUTBOX binding');
    await box.enqueue(hand, { paused: conf.paused, budget: conf.cfg.budget || 2, planned: {} });
  }
  return { due: list.length, handed: hand.length };
}

/** 00:10 Algiers, after the streak close: the flames of yesterday. Never throws (the streak close must not fail
 * because of it); a missed night is caught up by the next run. Max 20 pages of 500 pairs. */
export async function buddyNight(env, rpc) {
  let pairs = 0;
  try {
    for (let i = 0; i < 20; i++) {
      const r = await rpc(env, 'buddy_nightly', {});
      if (!r || r.ok !== true) return { pairs, error: r?.error || 'no answer' };
      pairs += r.pairs || 0;
      if (!r.more) return { pairs };
    }
    return { pairs, more: true };
  } catch (e) {
    if (/ 404 /.test(String(e))) return { pairs, skipped: 'sql not installed' };
    console.error('kl-push buddy night', String(e).slice(0, 200));
    return { pairs, error: String(e).slice(0, 80) };
  }
}
