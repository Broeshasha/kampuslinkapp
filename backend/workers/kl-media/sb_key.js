// Supabase key migration (founder 9 Dec 2026): the new secret key is set under a NEW Cloudflare secret name,
// SUPABASE_SECRET_KEY; the old SB_SECRET stays until every Worker passes, then it is removed.
// The new key (sb_secret_...) is not a JWT: it goes in `apikey` only. A legacy service_role JWT (eyJ...) is also
// sent as Bearer, as Supabase needs for those.

/** The server key: the new name first, the old one as fallback. */
export function sbSecret(env) {
  return env?.SUPABASE_SECRET_KEY || env?.SB_SECRET || '';
}

/** Headers for a server call (no student token). */
export function serviceHeaders(env, extra = {}) {
  const key = sbSecret(env);
  const h = { apikey: key, ...extra };
  if (key.startsWith('eyJ')) h.authorization = `Bearer ${key}`;
  return h;
}
