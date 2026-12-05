// Night Battle reminder BACKUP (founder decisions D + E, Dec 2026): when a game's lobby opens (10 min before the
// start = 20:20), ONE FCM data message to the game's topic. The app shows it unless the student already has the
// reminder in the tray (same notification id), so a student never gets two (fix 5 Dec: before, a merely PLANNED
// local reminder silenced the backup, also when the phone held that alarm). DATA ONLY (no notification block): Android never
// shows it by itself. Only phones whose student turned the Night Battle reminder on are subscribed to the topics.
//   shared night (one game for every stream) -> topic nb_shared;  a stream game -> nb_<stream> (nb_se, nb_m, nb_mtm)
// Secret FCM_SA = the Firebase service-account JSON (same as kl-push). Missing -> nothing is sent.
// The JWT / Google token code is the same as backend/workers/kl-push/worker.js (googleToken). Never logs a token.

const enc = new TextEncoder();
const b64url = (buf) =>
  btoa(String.fromCharCode(...new Uint8Array(buf))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
const b64urlText = (s) => b64url(enc.encode(s));

let cached = { token: null, until: 0 };
export function _resetTokenCache() { cached = { token: null, until: 0 }; } // tests

async function googleToken(sa, fetchImpl) {
  const now = Math.floor(Date.now() / 1000);
  if (cached.token && cached.until > now + 60) return cached.token;
  const header = b64urlText(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = b64urlText(JSON.stringify({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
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

const STREAM = /^[a-z]{1,8}$/;

// The topic of a game, null = no reminder (test game, no stream, unknown shape).
export function nbTopic(game) {
  if (!game?.id || String(game.id).startsWith('test-')) return null;
  const streams = Array.isArray(game.streams) ? game.streams.filter((s) => STREAM.test(String(s))) : [];
  if (game.shared === true || streams.length > 1) return 'nb_shared';
  if (streams.length === 1) return `nb_${streams[0]}`;
  return null;
}

// FCM HTTP v1 body: data only, strings only, high priority, gone after the start. analytics_label: the Firebase
// console (Messaging > Reports) shows sent / delivered counts for 'nb_reminder', so a send can be proven.
export function nbMessage(topic, game, now = Date.now()) {
  const ttl = Math.max(60, Math.min(1800, Math.round((game.starts_at - now) / 1000) + 300));
  return {
    message: {
      topic,
      data: { kind: 'nb', game_id: String(game.id), starts_at: String(game.starts_at) },
      android: { priority: 'high', ttl: `${ttl}s` },
      fcm_options: { analytics_label: 'nb_reminder' },
    },
  };
}

// FCM said "try again" (rate limit, server error): one more try after a short pause. Other errors are final.
const retryable = (status) => status === 429 || status >= 500;

// Send once when the lobby opens (one retry when FCM says "try again"). Answers {sent: bool, reason}. Never throws,
// never logs the service account.
export async function sendNbReminder(env, game, fetchImpl = fetch, retryDelayMs = 2000) {
  const topic = nbTopic(game);
  if (!topic) return { sent: false, reason: 'no_topic' };
  if (!env.FCM_SA) return { sent: false, reason: 'no_secret' };
  try {
    const sa = JSON.parse(env.FCM_SA);
    const send = async () => {
      const access = await googleToken(sa, fetchImpl);
      return fetchImpl(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
        method: 'POST',
        headers: { authorization: `Bearer ${access}`, 'content-type': 'application/json' },
        body: JSON.stringify(nbMessage(topic, game)),
      });
    };
    let res;
    try {
      res = await send();
    } catch {
      res = null; // network: one more try below
    }
    if (!res || (!res.ok && retryable(res.status))) {
      await new Promise((r) => setTimeout(r, retryDelayMs));
      res = await send();
    }
    if (!res.ok) {
      // FCM's error status text (e.g. INVALID_ARGUMENT, PERMISSION_DENIED): never contains the key or token
      const why = await res.json().then((j) => j?.error?.status || '').catch(() => '');
      return { sent: false, reason: `fcm ${res.status}${why ? ` ${why}` : ''}` };
    }
    return { sent: true, topic };
  } catch (e) {
    return { sent: false, reason: String(e?.message || e).slice(0, 80) };
  }
}

// When the host alarm fires: true = this is the lobby-open moment and the reminder was not sent yet.
export function nbReminderDue(game, now, lobbyOpenMs, alreadySent) {
  if (alreadySent || !game?.starts_at) return false;
  return now >= game.starts_at - lobbyOpenMs - 5000 && now < game.starts_at;
}
