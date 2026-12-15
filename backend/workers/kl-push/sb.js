// Supabase calls for the v2 modules (service role key, never logged). Same as worker.js rpc().
import { serviceHeaders } from './sb_key.js';

export function makeRpc(fetchImpl = (...a) => fetch(...a)) {
  return async function rpc(env, name, body) {
    const res = await fetchImpl(`${env.SB_URL}/rest/v1/rpc/${name}`, {
      method: 'POST',
      headers: serviceHeaders(env, { 'content-type': 'application/json' }),
      body: JSON.stringify(body),
    });
    const text = await res.text();
    if (!res.ok) throw new Error(`${name} ${res.status} ${text.slice(0, 200)}`);
    return text ? JSON.parse(text) : null;
  };
}

/** Read rows of a table with the service key (PostgREST GET). query = "key=in.(a,b)&select=key,value". */
export async function sbSelect(env, table, query, fetchImpl = (...a) => fetch(...a)) {
  const res = await fetchImpl(`${env.SB_URL}/rest/v1/${table}?${query}`, { headers: serviceHeaders(env) });
  if (!res.ok) throw new Error(`${table} ${res.status}`);
  return res.json();
}
