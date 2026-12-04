// Login token check, same as kl-home: Supabase ES256 tokens verified with the PUBLIC key (JWKS); any other token
// is checked by Supabase's auth server (GET /auth/v1/user, no database work).

const b64urlBytes = (s) => {
  const b = atob(s.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((s.length + 3) % 4));
  return Uint8Array.from(b, (c) => c.charCodeAt(0));
};
const b64urlJson = (s) => JSON.parse(new TextDecoder().decode(b64urlBytes(s)));

export function decodeJwt(token) {
  const parts = String(token || '').split('.');
  if (parts.length !== 3) return null;
  try {
    return { header: b64urlJson(parts[0]), payload: b64urlJson(parts[1]), parts };
  } catch {
    return null;
  }
}

let jwksCache = { at: 0, keys: [] };

async function jwks(env, fetchImpl) {
  if (Date.now() - jwksCache.at < 3600_000 && jwksCache.keys.length) return jwksCache.keys;
  const r = await fetchImpl(`${env.SB_URL}/auth/v1/.well-known/jwks.json`);
  if (!r.ok) return jwksCache.keys;
  const d = await r.json();
  jwksCache = { at: Date.now(), keys: Array.isArray(d.keys) ? d.keys : [] };
  return jwksCache.keys;
}

/// The student id when the token is a valid ES256 Supabase token, else null (=> not cached, Supabase decides).
export async function verifiedUser(token, env, now = Date.now(), fetchImpl = fetch, keys = null) {
  const t = decodeJwt(token);
  if (!t || t.header.alg !== 'ES256') return null;
  const p = t.payload;
  if (!p.sub || p.role !== 'authenticated' || !(p.exp * 1000 > now)) return null;
  const list = keys || (await jwks(env, fetchImpl));
  const jwk = list.find((k) => k.kid === t.header.kid) || (t.header.kid ? null : list[0]);
  if (!jwk) return null;
  try {
    const key = await crypto.subtle.importKey('jwk', jwk, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['verify']);
    const ok = await crypto.subtle.verify(
      { name: 'ECDSA', hash: 'SHA-256' },
      key,
      b64urlBytes(t.parts[2]),
      new TextEncoder().encode(`${t.parts[0]}.${t.parts[1]}`),
    );
    return ok ? String(p.sub) : null;
  } catch {
    return null;
  }
}


/// The student id for any valid token: ES256 locally, else Supabase auth (null = signed out).
export async function userOf(token, env, fetchImpl = fetch, keys = null) {
  if (!token) return null;
  const local = await verifiedUser(token, env, Date.now(), fetchImpl, keys);
  if (local) return local;
  if (decodeJwt(token)?.header?.alg === 'ES256') return null; // a bad ES256 token: no second chance
  try {
    const r = await fetchImpl(`${env.SB_URL}/auth/v1/user`, { headers: { apikey: env.SB_ANON, authorization: `Bearer ${token}` } });
    if (!r.ok) return null;
    const u = await r.json();
    return u && u.id ? String(u.id) : null;
  } catch {
    return null;
  }
}
