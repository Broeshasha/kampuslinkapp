// Morning watch (founder + advisor 26 Dec 2026): database size, Cloudflare usage, last night's backup. Once a day, for the 08:00 report.
// Every part is optional: SQL 240 not run, no token, workflow not there or a network error = that line is left out, never an error.
// Secrets (only for the Cloudflare line): CF_ANALYTICS_TOKEN (permission: Account > Account Analytics > Read, nothing else), CF_ACCOUNT_ID.
import { REPO } from './autopilot.js';
import { slimReport } from './slim.js';

export const ALERT_AT = 0.7;
// Free plan limits (Cloudflare docs, read 26 Dec 2026): Workers per UTC day; R2 per month (Standard storage)
export const FREE = { workers_day: 100_000, r2_gb: 10, r2_a: 1_000_000, r2_b: 10_000_000 };
const TIMEOUT = 15_000;
const pct = (x) => `${Math.round(x * 100)}%`;
const short = (n) => (n >= 1e6 ? `${(n / 1e6).toFixed(1)} M` : n >= 1000 ? `${Math.round(n / 1000)}k` : String(n));

// ------------------------------------------------------------------ database (SQL 240 db_health)
export const dbLimitOf = (env) => { const n = Number(env?.SUPABASE_DB_MB); return n > 0 ? n : 500; };

export function dbLines(h, limit) {
  if (!h || !(h.db_mb > 0)) return null;
  const out = [`Database: ${Math.round(h.db_mb)} MB of ${limit} (${pct(h.db_mb / limit)}). Lessons ${Math.round(h.lessons_mb)} MB, students ${Math.round(h.students_mb)} MB`];
  if (h.active_7d > 0) out.push(`Per active student: ${h.mb_per_active} MB (${h.active_7d} active in 7 days)`);
  if (h.top?.length) out.push(`Biggest tables: ${h.top.map((t) => `${t.t} ${Math.round(t.mb)}`).join(', ')} MB`);
  return out.join('\n');
}
export const dbAlert = (h, limit) => (h && h.db_mb >= limit * ALERT_AT
  ? `The Supabase database is ${Math.round(h.db_mb)} MB: ${pct(h.db_mb / limit)} of the ${limit} MB plan. Above the plan Supabase can block the app. See the runbook, "The database comes near 500 MB".` : null);

// ------------------------------------------------------------------ Cloudflare usage
const FREE_OPS = new Set(['DeleteObject', 'DeleteBucket', 'AbortMultipartUpload']);
const CLASS_B = new Set(['HeadBucket', 'HeadObject', 'GetObject', 'UsageSummary', 'GetBucketEncryption', 'GetBucketLocation', 'GetBucketCors', 'GetBucketLifecycleConfiguration']);

const QUERY = `query($a: string!, $day: Time!, $end: Time!, $month: Time!, $recent: Time!) { viewer { accounts(filter: {accountTag: $a}) {
  workersInvocationsAdaptive(limit: 1000, filter: {datetime_geq: $day, datetime_lt: $end}) { sum { requests } }
  r2OperationsAdaptiveGroups(limit: 10000, filter: {datetime_geq: $month, datetime_lt: $end}) { sum { requests } dimensions { actionType } }
  r2StorageAdaptiveGroups(limit: 10000, filter: {datetime_geq: $recent, datetime_lt: $end}) { max { payloadSize metadataSize } dimensions { bucketName } }
} } }`;

/** The answer of Cloudflare -> {workers, gb, a, b}. An operation we do not know counts as class A (the small limit). */
export function usageOf(data) {
  const acc = data?.viewer?.accounts?.[0];
  if (!acc) return null;
  const u = { workers: 0, gb: 0, a: 0, b: 0 };
  for (const r of acc.workersInvocationsAdaptive || []) u.workers += r.sum?.requests || 0;
  for (const r of acc.r2OperationsAdaptiveGroups || []) {
    const t = r.dimensions?.actionType;
    if (!FREE_OPS.has(t)) u[CLASS_B.has(t) ? 'b' : 'a'] += r.sum?.requests || 0;
  }
  for (const r of acc.r2StorageAdaptiveGroups || []) u.gb += ((r.max?.payloadSize || 0) + (r.max?.metadataSize || 0)) / 1e9;
  return u;
}

/** One question to Cloudflare about day `y` (UTC) and its month so far. null = no secrets. */
export async function cfUsage(env, y, fetchImpl) {
  const token = String(env?.CF_ANALYTICS_TOKEN || '').trim();
  const account = String(env?.CF_ACCOUNT_ID || '').trim();
  if (!token || !account) return null;
  const at = (ms) => new Date(ms).toISOString();
  const start = Date.parse(`${y}T00:00:00Z`);
  const res = await fetchImpl('https://api.cloudflare.com/client/v4/graphql', {
    method: 'POST',
    headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
    body: JSON.stringify({ query: QUERY, variables: { a: account, day: at(start), end: at(start + 86400_000), month: `${y.slice(0, 7)}-01T00:00:00Z`, recent: at(start - 86400_000) } }),
    signal: AbortSignal.timeout(TIMEOUT),
  });
  if (!res.ok) throw new Error(`cloudflare usage ${res.status}`);
  const d = await res.json();
  if (d.errors?.length) throw new Error('cloudflare usage: query refused'); // never the text: it can hold the account id
  return usageOf(d.data);
}

export const cfLine = (u) => (u
  ? `Cloudflare: Workers ${short(u.workers)} requests yesterday (${pct(u.workers / FREE.workers_day)} of the free day). R2 ${u.gb.toFixed(1)} of ${FREE.r2_gb} GB, this month ${short(u.a)} writes (${pct(u.a / FREE.r2_a)}), ${short(u.b)} reads (${pct(u.b / FREE.r2_b)})` : null);

export function cfAlert(u) {
  if (!u) return null;
  const high = [
    ['Workers requests yesterday', u.workers / FREE.workers_day], ['R2 storage', u.gb / FREE.r2_gb],
    ['R2 writes this month', u.a / FREE.r2_a], ['R2 reads this month', u.b / FREE.r2_b],
  ].filter(([, x]) => x >= ALERT_AT);
  return high.length ? `Cloudflare is near a free limit: ${high.map(([n, x]) => `${n} ${pct(x)}`).join(', ')}. See the runbook, "Cloudflare near a limit".` : null;
}

// ------------------------------------------------------------------ last night's backup (.github/workflows/db_backup.yml)
/** Hours since the last good backup run; null = never one (not switched on yet) or not known. */
export async function backupAge(env, nowMs, fetchImpl) {
  const token = String(env?.GH_DISPATCH_TOKEN || '').trim();
  const res = await fetchImpl(`https://api.github.com/repos/${REPO}/actions/workflows/db_backup.yml/runs?status=success&per_page=30`, {
    headers: { accept: 'application/vnd.github+json', 'user-agent': 'kl-push', ...(token ? { authorization: `Bearer ${token}` } : {}) }, signal: AbortSignal.timeout(TIMEOUT),
  });
  if (!res.ok) return null;
  const run = ((await res.json()).workflow_runs || []).find((r) => r.display_title === 'Database backup (backup)');
  return run ? (nowMs - Date.parse(run.run_started_at)) / 3600_000 : null;
}
export const backupLine = (h) => (h == null ? null : h <= 36 ? 'Database backup: OK' : `Database backup: the last good one is ${Math.round(h / 24)} days old`);
export const backupAlert = (h) => (h != null && h > 36 ? `No good database backup for ${Math.round(h)} hours. Older backups are still there. See the runbook, "No good backup".` : null);

/** Everything for the report: {lines, alerts: [{key, text}]}. Never throws. */
export async function healthReport(env, rpc, y, nowMs, fetchImpl = (...a) => fetch(...a)) {
  const quiet = (name, p) => p.catch((e) => { if (!/ 404 /.test(String(e))) console.error('kl-push health', name, String(e?.message || e).slice(0, 80)); return null; });
  const [h, u, b, slim] = await Promise.all([
    quiet('database', (async () => rpc(env, 'db_health', {}))()),
    quiet('cloudflare', cfUsage(env, y, fetchImpl)),
    quiet('backup', backupAge(env, nowMs, fetchImpl)),
    slimReport(env, rpc, nowMs),
  ]);
  const limit = dbLimitOf(env);
  return {
    lines: [dbLines(h, limit), cfLine(u), backupLine(b), ...slim.lines].filter(Boolean),
    alerts: [['db_size_high', dbAlert(h, limit)], ['cloudflare_usage_high', cfAlert(u)], ['db_backup_old', backupAlert(b)]].filter(([, t]) => t).map(([key, text]) => ({ key, text })).concat(slim.alerts),
  };
}
