// Supabase data out (founder 25 Dec 2026: "watch the cost"). Once an hour the cron reads ONE number, the network counter of the
// Supabase server (metrics page, server key), and adds the difference to the day. No table, no student data, nothing stored in Supabase.
// It counts EVERYTHING the server sends (also backups and inner traffic), so it is a little higher than the bill: a safe estimate.
export const COUNTER = /^node_network_transmit_bytes_total\{[^}]*device="(?!lo")[^"]+"[^}]*\}\s+([0-9.e+]+)$/gm;
export const ALERT_AT = 0.7;
const KEEP_DAYS = 31;

/** Total bytes sent since the server started, from the metrics text; null when the number is not there. */
export function readCounter(text) {
  let sum = null;
  for (const m of String(text).matchAll(COUNTER)) { const n = Number(m[1]); if (Number.isFinite(n)) sum = (sum ?? 0) + n; }
  return sum;
}

/** Adds the new reading. The counter starts again at 0 when the server restarts: then the new value itself is the difference. */
export function addReading(state, day, counter) {
  const s = state && typeof state === 'object' ? { last: state.last ?? null, days: { ...(state.days || {}) } } : { last: null, days: {} };
  if (counter == null) return s;
  if (s.last != null) s.days[day] = (s.days[day] || 0) + (counter >= s.last ? counter - s.last : counter);
  else s.first = day;
  if (state?.first && !s.first) s.first = state.first;
  s.last = counter;
  for (const d of Object.keys(s.days).sort().slice(0, -KEEP_DAYS)) delete s.days[d];
  return s;
}

/** {yesterday, month, share}: month = the last 30 full days, or the average day x 30 while we have fewer. null = no full day yet. */
export function costOf(state, yesterday, planGb) {
  const days = Object.entries(state?.days || {}).filter(([d]) => d <= yesterday && d !== state.first).sort().slice(-30).map(([, b]) => b);
  if (!days.length) return null;
  const month = (days.reduce((a, b) => a + b, 0) / days.length) * 30;
  return { yesterday: state.days[yesterday] ?? null, month, share: month / (planGb * 1e9), full: days.length >= 30 };
}

const mb = (b) => `${Math.round(b / 1e6)} MB`;
export function costLine(c, planGb) {
  if (!c || c.yesterday == null) return null;
  return `Supabase data out: ${mb(c.yesterday)} yesterday, ${c.full ? '' : 'on the way to '}${(c.month / 1e9).toFixed(1)} GB in 30 days = ${Math.round(c.share * 100)}% of the ${planGb} GB plan`;
}
export const costAlert = (c, planGb) => (c && c.share > ALERT_AT
  ? `Supabase data out is on the way to ${(c.month / 1e9).toFixed(1)} GB in 30 days: ${Math.round(c.share * 100)}% of the ${planGb} GB plan. Tell Claude.` : null);
export const planGbOf = (env) => { const n = Number(env?.SUPABASE_EGRESS_GB); return n > 0 ? n : 5; };

/** The hourly reading. */
export async function costStep(env, box, day, fetchImpl, key) {
  const res = await fetchImpl(`${env.SB_URL}/customer/v1/privileged/metrics`, {
    headers: { authorization: `Basic ${btoa(`service_role:${key}`)}` }, signal: AbortSignal.timeout(20_000),
  });
  if (!res.ok) throw new Error(`metrics ${res.status}`);
  const n = readCounter(await res.text());
  if (n == null) throw new Error('metrics: no network counter');
  await box.set('egress', addReading(await box.get('egress'), day, n));
  return 'read';
}
