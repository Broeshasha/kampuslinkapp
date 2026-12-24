// Notifications V2: FCM HTTP v1 messages (NOTIF_V2_DESIGN.md section 8) + the Google access token + one send.
// New build (token notif_v = 3): notification + data, channel *_v3, tag/collapse key per kind, data.route for the tap.
// Legacy token (notif_v null = Play 1.4.0): ONLY study/comeback, exactly today's shape (worker.js fcmMessage):
// channel study_reminders, tag kl_study, data {kind:'comeback'}, high priority; study TTL until 23:00 Algiers (founder 24 Dec), others 1 h.
// All data values are strings. Never a name, a token or a wilaya.
import { routeOf, formOf } from './variants.js';

export const BRAND_COLOR = '#FFB703'; // android/app/src/main/res/values/colors.xml notification_color
const KIND_CHANNEL = {
  study: 'study_v3', channels: 'channels_v3', nb: 'night_battle_v3', challenge: 'challenges_v3', broadcast: 'announcements_v3',
};
export const RETRY_STATUS = new Set([429, 500, 502, 503, 504]);

/** A test row (kind 'test', form 'channels.multi' / 'nb.nb_start' / 'study' ...) -> the kind + form it imitates. */
export function realKindForm(send) {
  if (send.kind !== 'test') return { kind: send.kind, form: send.form, test: send.test === true };
  const [k, f] = String(send.form || 'study').split('.');
  const kind = KIND_CHANNEL[k] ? k : 'study';
  const defForm = { study: 'daily5', channels: 'multi', nb: 'nb_before', challenge: 'single', broadcast: null }[kind];
  return { kind, form: f || defForm, test: true };
}

/** Daily reminder (founder 24 Dec): a phone that was offline still gets it until 23:00 Algiers the same evening
 * (never less than 1 h, e.g. Ramadan late reminders). Algeria = UTC+1 all year, so 23:00 = 22:00 UTC. */
export const STUDY_UNTIL_MIN = 23 * 60;
export function studyTtl(nowMs) {
  const minute = Math.floor(((nowMs + 3600_000) % 86_400_000) / 1000) / 60; // minutes of the Algiers day
  return Math.max(3600, Math.round((STUDY_UNTIL_MIN - minute) * 60));
}

function ttlFor(send, kind, form, now) {
  if (send.test) return 600;
  if (kind === 'nb' && form === 'nb_start') return 300;
  if (kind === 'nb' && form === 'nb_before') {
    const start = send.nb_start_at ? Date.parse(send.nb_start_at) : send.exact_at ? Date.parse(send.exact_at) + 600_000 : now + 600_000;
    return Math.max(30, Math.min(900, Math.round((start - now) / 1000)));
  }
  if (kind === 'study') return studyTtl(now);
  if (kind === 'broadcast') {
    const end = Date.parse(send.bc?.ends_at || send.params?.ends_at || '');
    if (Number.isFinite(end)) return Math.max(60, Math.min(3600, Math.round((end - now) / 1000)));
  }
  return Number.isInteger(send.ttl_s) && send.ttl_s > 0 && send.ttl_s <= 3600 ? send.ttl_s : 3600;
}

function tagFor(send, kind, form) {
  if (send.test) return 'fh_test';
  if (kind === 'challenge') return form === 'group' ? 'fh_chal_more' : `fh_chal_${send.ref || 'x'}`;
  if (kind === 'broadcast') return `fh_bc_${String((send.broadcast || send.bc)?.id ?? send.ref ?? 'x').replace(/^bc_/, '')}`;
  if (kind === 'nb') return 'fh_nb';
  return `fh_${kind}`;
}

/**
 * The FCM message for ONE token of the new build.
 * send: {sid, kind, form, ref, params, day, test, ...}; text: {title, body}; variant: variant id.
 */
export function fcmV3Message(token, send, text, variant, now = Date.now()) {
  const { kind, form: f0, test } = realKindForm(send);
  const s = { ...send, kind, form: f0, test };
  const form = formOf(s) || '';
  const high = kind === 'study' || kind === 'nb' || kind === 'challenge' || test;
  const tag = tagFor(s, kind, form);
  const title = test ? `${send.test_prefix || 'Test: '}${text.title}` : text.title;
  return {
    message: {
      token,
      notification: { title, body: text.body },
      data: {
        v: '3', kind, form: String(form), sid: String(send.sid ?? ''), route: routeOf(s), var: String(variant || ''),
        day: String(send.day || ''), ...(test ? { test: '1' } : {}),
      },
      android: {
        priority: high ? 'high' : 'normal',
        ttl: `${ttlFor(s, kind, form, now)}s`,
        collapse_key: tag,
        notification: {
          channel_id: KIND_CHANNEL[kind] || 'study_v3', tag, icon: 'ic_stat_kampuslink', color: BRAND_COLOR,
          sound: 'fhemt_chime',
          notification_priority: kind === 'nb' || kind === 'challenge' ? 'PRIORITY_HIGH' : 'PRIORITY_DEFAULT',
          visibility: kind === 'challenge' ? 'PRIVATE' : 'PUBLIC',
        },
      },
      fcm_options: { analytics_label: test ? 'test' : kind },
    },
  };
}

/** Play 1.4.0 (legacy token): study/comeback only, today's format. null for anything else (never sent). */
export function fcmLegacyMessage(token, send, text, now = Date.now()) {
  if (send.kind !== 'study' || send.form !== 'comeback') return null;
  return {
    message: {
      token,
      notification: { title: text.title, body: text.body },
      data: { kind: 'comeback' },
      android: { priority: 'high', ttl: `${studyTtl(now)}s`, notification: { channel_id: 'study_reminders', icon: 'ic_stat_kampuslink', tag: 'kl_study' } },
    },
  };
}

// ------------------------------------------------------------------ Google token + one send

const enc = new TextEncoder();
const b64url = (buf) =>
  btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const b64urlText = (s) => b64url(enc.encode(s));
let cached = { token: null, until: 0 };
export function _resetGoogleToken() { cached = { token: null, until: 0 }; }

export async function googleAccessToken(sa, fetchImpl = fetch) {
  const now = Math.floor(Date.now() / 1000);
  if (cached.token && cached.until > now + 60) return cached.token;
  const header = b64urlText(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = b64urlText(JSON.stringify({
    iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600,
  }));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, enc.encode(`${header}.${claims}`));
  const res = await fetchImpl('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: `grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=${header}.${claims}.${b64url(sig)}`,
  });
  if (!res.ok) throw new Error(`google token ${res.status}`);
  const j = await res.json();
  cached = { token: j.access_token, until: now + (j.expires_in || 3600) };
  return cached.token;
}

/** Same rules as worker.js isDeadToken / errorLabel (kept here so the Outbox does not import the Worker). */
export function isDeadToken(status, text) {
  if (status === 404 || text.includes('UNREGISTERED')) return true;
  return status === 400 && /registration token/i.test(text);
}
export function errorLabel(status, text) {
  const m = text.match(/"status"\s*:\s*"([A-Z_]+)"/);
  const code = text.match(/"errorCode"\s*:\s*"([A-Z_]+)"/);
  return `${status} ${code ? code[1] : m ? m[1] : text.slice(0, 40).replace(/[^\w .:-]/g, '')}`.slice(0, 60);
}
/** Temporary FCM error = retry once (429 / 5xx / UNAVAILABLE / INTERNAL). */
export const isTemporary = (status, text = '') => RETRY_STATUS.has(status) || /UNAVAILABLE|INTERNAL/.test(text);

/** One FCM call: {ok, status, dead, temporary, error}. Never throws, never logs a token. */
export async function fcmSend(sa, access, message, fetchImpl = fetch) {
  try {
    const res = await fetchImpl(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: 'POST',
      headers: { authorization: `Bearer ${access}`, 'content-type': 'application/json' },
      body: JSON.stringify(message),
    });
    if (res.ok) return { ok: true, status: res.status };
    const txt = await res.text();
    return { ok: false, status: res.status, dead: isDeadToken(res.status, txt), temporary: isTemporary(res.status, txt), error: errorLabel(res.status, txt) };
  } catch {
    return { ok: false, status: 0, dead: false, temporary: true, error: '0 NETWORK' };
  }
}
