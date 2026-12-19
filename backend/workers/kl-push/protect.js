// Notifications V2 SELF-PROTECTION (NOTIF_V2_DECISIONS.md "nobody watching"). Pure functions + the alert texts.
// Auto-pause a kind (rows held, not lost, + one Telegram alert) when, in one run:
//   - the failure rate is above 20 % with at least 20 sends (dead tokens = phones gone, not counted as failures), or
//   - the kind's sends today would go above 3x its expected daily count, or
//   - a student would go over the budget of 2 unasked pushes a day (that is a bug).
// When unsure: send nothing. Every alert carries the exact fix line of docs/claude/NOTIF_RUNBOOK.md.

// Held kinds live in app_config notif_v2_held (SQL 153: {"study": {"at", "why"}, ...}); set by notif_hold_kind,
// cleared by notif_release_kind. SQL _notif_dispatch holds those rows too (two locks).
export const FAIL_RATE = 0.2;
export const FAIL_MIN_SENDS = 20;
export const SPIKE_FACTOR = 3;
// floors so a tiny first day never pauses by accident (expected = max(floor, planned today, 7-day average))
export const EXPECTED_FLOOR = { study: 50, channels: 50, broadcast: 50, nb: 50, challenge: 50, test: 50 };

export const pausedKey = (kind) => String(kind);
/** held: the notif_v2_held object (or a list of kinds). */
export function heldKinds(held) {
  if (Array.isArray(held)) return held.map(String);
  return held && typeof held === 'object' ? Object.keys(held) : [];
}
export const isPaused = (held, kind) => heldKinds(held).includes(String(kind));

/** Expected daily count of a kind: the biggest of the floor, today's plan and the 7-day average. */
export function expectedDaily(kind, planned, history) {
  const h = Array.isArray(history) ? history.filter((n) => Number.isFinite(n)) : [];
  const avg = h.length ? h.reduce((a, b) => a + b, 0) / h.length : 0;
  return Math.max(EXPECTED_FLOOR[kind] ?? 50, Number(planned) || 0, Math.ceil(avg));
}

/** true = pause: today's sends of the kind (already + this run) above 3x expected. */
export const spike = (sentToday, thisRun, expected) => sentToday + thisRun > SPIKE_FACTOR * expected;

/** Failure rate of one run per kind: {kind: {sends, failed, dead}} -> kinds to pause. */
export function failingKinds(stats) {
  const out = [];
  for (const [kind, s] of Object.entries(stats || {})) {
    const sends = (s.sends || 0) - (s.dead || 0);
    if (sends >= FAIL_MIN_SENDS && (s.failed || 0) / sends > FAIL_RATE) out.push(kind);
  }
  return out;
}

/** true = this send would take the student over the budget (unasked kinds only, tests never count). */
export function overBudget(kind, test, usedToday, budget = 2) {
  if (test || !['study', 'channels', 'broadcast'].includes(kind)) return false;
  return usedToday + 1 > budget;
}

// ------------------------------------------------------------------ alert texts (plain English + the fix line)

export const FIX = {
  off: `update public.app_config set value = value || '{"mode": "off"}'::jsonb, updated_at = now() where key = 'notif_v2';`,
  resume: (kind) => `select public.notif_release_kind('${kind}');`,
  pause: (kind) => `select public.notif_hold_kind('${kind}', 'founder');`,
};

export function alertText(type, d = {}) {
  const k = d.kind;
  switch (type) {
    case 'fail_rate':
      return `Notifications: "${k}" pushes failed too often in one run (${d.failed} of ${d.sends}). That kind is PAUSED (held, nothing lost); the other kinds continue. Tell Claude. After the check, resume with (runbook R5): ${FIX.resume(k)}`;
    case 'spike':
      return `Notifications: too many "${k}" pushes today (${d.count}, expected about ${d.expected}). That kind is PAUSED (held). This looks like a bug: tell Claude. After the check, resume with (runbook R5): ${FIX.resume(k)}`;
    case 'budget':
      return `Notifications: a student would have received more than 2 unasked pushes today ("${k}"). That kind is PAUSED (held). This is a bug: tell Claude. After the fix, resume with (runbook R5): ${FIX.resume(k)}`;
    case 'over_budget':
      return `Notifications: yesterday ${d.n} student(s) got more than 2 unasked pushes. This is a bug: tell Claude. To stop everything at once (runbook R1): ${FIX.off}`;
    case 'nb_quiet':
      return `Notifications: tonight's Night Battle push time falls in quiet time (Maghrib or night), so the Night Battle pushes were NOT planned. The season time in nb_schedule.json is wrong for this date. Tell Claude. Nothing to run now (runbook R8).`;
    case 'config_bad':
      return `Notifications: app_config notif_v2 has an unknown mode "${d.mode}". Nothing new is sent until it is fixed. Fix (runbook R1, back to off): ${FIX.off}`;
    case 'prayer_end':
      return `Notifications: the prayer-times table ends on ${d.until} (less than 60 days away). After that day the Maghrib quiet time is not known. Tell Claude to add the next year (runbook R9). Nothing to run now.`;
    case 'calendar_gap':
      return `Notifications: school calendar gaps in the next 60 days (${d.what}). Those days may be treated as school days. Tell Claude (runbook R10). Nothing to run now.`;
    case 'dead_spike':
      return `Notifications: ${d.n} phones were removed yesterday as "gone" (usual: about ${d.usual}). If this repeats, Firebase may be broken. Tell Claude. To stop everything at once (runbook R1): ${FIX.off}`;
    case 'worker_errors':
      return `Notifications: the kl-push Worker had ${d.n} errors yesterday (${d.what}). Pushes may be missing. Tell Claude. To stop everything at once (runbook R1): ${FIX.off}`;
    default:
      return `Notifications: ${type}. Tell Claude. To stop everything at once (runbook R1): ${FIX.off}`;
  }
}

/** The 08:00 daily summary in plain English (decisions). w = notif_watch(yesterday) (SQL 153). */
export function summaryText(w) {
  const n = (v) => (Number.isFinite(Number(v)) ? Number(v) : 0);
  const sum = (f) => Object.values(w?.by_kind || {}).reduce((a, k) => a + n(k?.[f]), 0);
  const kinds = heldKinds(w?.held);
  return `Notifications - Yesterday: ${sum('sent')} sent, ${sum('failed')} failed, ${sum('opened')} opened, `
    + `${sum('studied_2h')} studied within 2 h; tokens: ${n(w?.tokens?.new_app)} new-app / ${n(w?.tokens?.old_app)} old-app; `
    + `paused kinds: ${kinds.length ? kinds.join(', ') : 'none'}`;
}

/** One line under the summary when V2 is not ON (health check 19 Dec): which system sends, and the old system's
 * reminder numbers (SQL 113 autopilot_watch_state: 7-day average + today so far). mode on -> no line. */
export function modeLine(mode, legacy) {
  if (mode === 'on') return null;
  const what = mode === 'shadow' ? 'Notifications V2 is in SHADOW mode (plans only)' : 'Notifications V2 is OFF';
  const avg = legacy && legacy.pushes_7d_avg != null ? Number(legacy.pushes_7d_avg) : null;
  const old = avg == null ? 'old reminder numbers not available'
    : `old reminder pushes: about ${avg} a day (last 7 days), ${Number(legacy.pushes_today || 0)} so far today`;
  return `${what}; the old system sends. ${old}.`;
}

export const DEAD_SPIKE_MIN = 50;

/** Daily checks on notif_watch(yesterday) -> [{key, text}]. prev = notif_watch of the day before (dead-token base). */
export function dailyProblems(w, today, prev = null) {
  const p = [];
  if (!w) return p;
  if (w.prayer_days_left != null && Number(w.prayer_days_left) < 60) {
    const until = new Date(Date.parse(`${today}T00:00:00Z`) + Number(w.prayer_days_left) * 86400_000).toISOString().slice(0, 10);
    p.push({ key: 'notif_prayer_end', text: alertText('prayer_end', { until }) });
  }
  if (w.calendar_last_day && w.calendar_last_day < new Date(Date.parse(`${today}T00:00:00Z`) + 60 * 86400_000).toISOString().slice(0, 10)) {
    p.push({ key: 'notif_calendar_gap', text: alertText('calendar_gap', { what: `no calendar day after ${w.calendar_last_day}` }) });
  }
  const dead = Number(w.dead_tokens || 0);
  const usual = Number(prev?.dead_tokens || 0);
  if (dead >= DEAD_SPIKE_MIN && dead > 3 * Math.max(usual, 5)) p.push({ key: 'notif_dead_spike', text: alertText('dead_spike', { n: dead, usual }) });
  if (Number(w.over_budget || 0) > 0) p.push({ key: 'notif_over_budget', text: alertText('over_budget', { n: Number(w.over_budget) }) });
  return p;
}
