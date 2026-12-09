import { sbSecret, serviceHeaders } from './sb_key.js';

// Supabase JWT check + player profile lookup (cached). Zero Supabase calls when the project signs with
// asymmetric keys (JWKS, cached 10 min). Legacy HS256 tokens fall back to GET /auth/v1/user (one call per token,
// cached in memory for the token's life).

const enc = new TextEncoder();
let jwksCache = { at: 0, keys: [] };
const tokenCache = new Map(); // sha -> { uid, exp }

function b64urlToBytes(s) {
  s = s.replace(/-/g, '+').replace(/_/g, '/');
  while (s.length % 4) s += '=';
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}
function b64urlJson(s) { return JSON.parse(new TextDecoder().decode(b64urlToBytes(s))); }

async function sha(s) {
  const d = await crypto.subtle.digest('SHA-256', enc.encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

async function getJwks(env) {
  if (Date.now() - jwksCache.at < 600000 && jwksCache.keys.length) return jwksCache.keys;
  const r = await fetch(`${env.SB_URL}/auth/v1/.well-known/jwks.json`);
  if (!r.ok) throw new Error('jwks ' + r.status);
  const j = await r.json();
  jwksCache = { at: Date.now(), keys: j.keys || [] };
  return jwksCache.keys;
}

async function verifyAsym(token, header, env) {
  const keys = await getJwks(env);
  const jwk = keys.find((k) => k.kid === header.kid);
  if (!jwk) return null;
  const algo = header.alg === 'ES256'
    ? { import: { name: 'ECDSA', namedCurve: 'P-256' }, verify: { name: 'ECDSA', hash: 'SHA-256' } }
    : { import: { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, verify: { name: 'RSASSA-PKCS1-v1_5' } };
  const key = await crypto.subtle.importKey('jwk', jwk, algo.import, false, ['verify']);
  const [h, p, sig] = token.split('.');
  const ok = await crypto.subtle.verify(algo.verify, key, b64urlToBytes(sig), enc.encode(`${h}.${p}`));
  return ok ? b64urlJson(p) : null;
}

// Returns the user id (sub) or null.
export async function verifyUser(token, env) {
  if (!token || token.split('.').length !== 3) return null;
  const key = await sha(token);
  const hit = tokenCache.get(key);
  if (hit && hit.exp * 1000 > Date.now()) return hit.uid;
  const header = b64urlJson(token.split('.')[0]);
  let claims = null;
  if (header.alg === 'ES256' || header.alg === 'RS256') {
    claims = await verifyAsym(token, header, env);
  } else {
    const r = await fetch(`${env.SB_URL}/auth/v1/user`, {
      headers: { apikey: sbSecret(env), authorization: `Bearer ${token}` },
    });
    if (r.ok) {
      const u = await r.json();
      claims = { sub: u.id, exp: b64urlJson(token.split('.')[1]).exp };
    }
  }
  if (!claims || !claims.sub || (claims.exp && claims.exp * 1000 < Date.now())) return null;
  if (tokenCache.size > 20000) tokenCache.clear();
  tokenCache.set(key, { uid: claims.sub, exp: claims.exp || Math.floor(Date.now() / 1000) + 300 });
  return claims.sub;
}

// Player card for Live: { ok, name, avatar, wilaya }. ok=false -> not bac SE (cannot play).
// Source: Supabase RPC live_player(p_uid) with the secret key. Cached in memory (6 h) and, if a KV binding
// exists, in KV for 24 h. KV is optional: the FREE plan allows only 1,000 KV writes a day, so a KV error
// never blocks a join (Phase 1 step 3).
const playerCache = new Map(); // uid -> { at, card }
const PLAYER_MS = 6 * 3600 * 1000;

export async function getPlayer(uid, env) {
  const mem = playerCache.get(uid);
  if (mem && Date.now() - mem.at < PLAYER_MS) return mem.card;
  const k = `p:${uid}`;
  const cached = env.KV ? await env.KV.get(k, 'json').catch(() => null) : null;
  if (cached) { playerCache.set(uid, { at: Date.now(), card: cached }); return cached; }
  const r = await fetch(`${env.SB_URL}/rest/v1/rpc/live_player`, {
    method: 'POST',
    headers: serviceHeaders(env, { 'content-type': 'application/json' }), // sb_secret_: apikey only (sb_key.js)
    body: JSON.stringify({ p_uid: uid }),
  });
  if (!r.ok) throw new Error('live_player ' + r.status);
  const p = await r.json();
  const card = { ok: !!p?.ok, name: p?.username || 'player', avatar: p?.avatar || null, wilaya: p?.wilaya || null };
  if (playerCache.size > 20000) playerCache.clear();
  playerCache.set(uid, { at: Date.now(), card });
  if (env.KV) await env.KV.put(k, JSON.stringify(card), { expirationTtl: 86400 }).catch((e) => console.log('kv put', String(e)));
  return card;
}
