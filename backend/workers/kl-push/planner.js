// Notifications V2 - NotificationPlanner "rules_v1" (NOTIF_V2_DESIGN.md section 6 + NOTIF_V2_DECISIONS.md).
// PURE functions: no I/O, no clock, no Math.random. Same input = same output (unit-tested in test/planner.test.mjs,
// used by tools/autopilot/notif_day_sim.mjs). The "brain" later replaces ONLY this module (same interface).
// Hard limits are checked again in SQL (notif_plan_commit / notif_due / notif_event_commit) and in the Outbox:
// a planner can never break them.
//
// Times: minutes of the Algiers day (0..1439). Algeria = UTC+1 all year (no summer time).
// Windows from SQL 153 notif_day_windows(): "allowed" = list of [from, to) minutes (end EXCLUSIVE, may be 1440):
// the quiet rule _push_quiet_reason is false on every minute inside. "channels" = [from, to) of the kind window.
// Inside this module intervals are kept INCLUSIVE ([a, b], see fromSql). Night = from windows.night_from.

export const PLANNER_ID = 'rules_v1';
export const UNASKED = ['study', 'channels', 'broadcast']; // the kinds that count in the budget of 2
export const ASKED = ['nb', 'challenge'];

export const DEFAULTS = {
  budget: 2,
  gap_min: 60,            // between two budget pushes of one student
  nb_gap_min: 20,         // a study push never within 20 min of a Night Battle push
  nb_minutes_before: 10,
  nb_start_ttl_s: 300,
  ttl_s: 3600,
  ladder_days: [2, 4, 7, 14],
  ladder_max: 4,
  study_default: { school: '19:30', free: '17:30', ramadan: '22:00' },
  // decisions: school days Sun Mon Wed Thu 17:05-19:00; Tue afternoon, Fri, Sat, holidays 13:00-17:00;
  // Ramadan = ramadan.channel_window (SQL 123, 22:00-23:15) - passed in windows.channels by SQL.
  channels: { school: ['17:05', '19:00'], afternoon: ['13:00', '17:00'], ramadan: ['22:00', '23:15'] },
  backoff: { ignored_pause: 2, pause_days: 3, ignored_stop: 1, fresh_start_after_days: 30 },
  challenge: { single_max: 3, group_after_min: 60, hold_max_h: 12 },
  broadcast: { spread_min: 120, max_per_day: 1 },
  study_latest_before_night: 15, // no study push in the last 15 min before night quiet time
};

// ------------------------------------------------------------------ small helpers (exported for tests + sim)

/** FNV-1a 32 bit: deterministic, no crypto needed (spreading, not security). */
export function hash32(s) {
  let h = 0x811c9dc5;
  const str = String(s);
  for (let i = 0; i < str.length; i++) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h >>> 0;
}

export function hm(s, fallback = null) {
  if (typeof s !== 'string' || !/^\d{1,2}:\d{2}$/.test(s)) return fallback;
  const [h, m] = s.split(':').map(Number);
  return h <= 23 && m <= 59 ? h * 60 + m : fallback;
}

export const fmt = (m) => `${String(Math.floor(m / 60)).padStart(2, '0')}:${String(m % 60).padStart(2, '0')}`;

export const addDays = (day, n) => new Date(Date.parse(`${day}T00:00:00Z`) + n * 86400_000).toISOString().slice(0, 10);
export const daysBetween = (a, b) => Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86400_000);

/** Algiers wall time of a day + minute as ISO with offset (what SQL and the Outbox read). */
export const isoAt = (day, minute) => `${day}T${fmt(minute)}:00+01:00`;

/** ISO / epoch ms -> {day, minute} in Algiers. */
export function algiersOf(t) {
  const ms = typeof t === 'number' ? t : Date.parse(t);
  const d = new Date(ms + 3600_000);
  return { day: d.toISOString().slice(0, 10), minute: d.getUTCHours() * 60 + d.getUTCMinutes() };
}

/** Normalised allowed intervals: [[a,b], ...] inclusive, sorted, clamped to 0..1439. */
export function normWindows(list) {
  return (Array.isArray(list) ? list : [])
    .filter((w) => Array.isArray(w) && Number.isInteger(w[0]) && Number.isInteger(w[1]) && w[0] <= w[1])
    .map(([a, b]) => [Math.max(0, a), Math.min(1439, b)])
    .sort((x, y) => x[0] - y[0]);
}

/** SQL [from, to) intervals -> inclusive [from, to - 1]. */
export const fromSql = (list) => normWindows((Array.isArray(list) ? list : [])
  .filter((w) => Array.isArray(w) && Number.isInteger(w[0]) && Number.isInteger(w[1]) && w[1] > w[0])
  .map(([a, b]) => [a, b - 1]));

export const isAllowed = (allowed, m) => allowed.some(([a, b]) => m >= a && m <= b);

/** Smallest allowed minute >= m and <= limit, else null. */
export function nextAllowed(allowed, m, limit = 1439) {
  for (const [a, b] of allowed) {
    const x = Math.max(a, m);
    if (x <= b && x <= limit) return x;
  }
  return null;
}

/** Largest allowed minute <= m and >= lower, else null. */
export function prevAllowed(allowed, m, lower = 0) {
  for (let i = allowed.length - 1; i >= 0; i--) {
    const [a, b] = allowed[i];
    const x = Math.min(b, m);
    if (x >= a && x >= lower) return x;
  }
  return null;
}

/** Every allowed minute inside [from, to] (inclusive). */
export function allowedMinutes(allowed, from, to) {
  const out = [];
  for (const [a, b] of allowed) for (let m = Math.max(a, from); m <= Math.min(b, to); m++) out.push(m);
  return out;
}

/** The channel window of a day type (decisions), [from, to) like SQL. SQL passes its own (windows.channels). */
export function channelWindow(dayType, ramadan, cfg = DEFAULTS) {
  const c = { ...DEFAULTS.channels, ...(cfg.channels || {}) };
  const pick = ramadan || dayType === 'ramadan' ? c.ramadan : dayType === 'school' ? c.school : c.afternoon;
  return [hm(pick[0], 0), hm(pick[1], 0)];
}

/** "Varied minute": same student + day = same minute; another day = (usually) another minute. */
export function variedIndex(u, day, salt, len) {
  return len > 0 ? hash32(`${u}|${day}|${salt}`) % len : -1;
}

// ------------------------------------------------------------------ Night Battle

/** Today's game for a stream from live/schedule.json games ({id, starts_at (ms), streams, shared}). */
export function nbGameFor(nbGames, stream, day) {
  const list = Array.isArray(nbGames) ? nbGames : nbGames ? [nbGames] : [];
  const today = list.filter((g) => g && g.starts_at != null && algiersOf(typeof g.starts_at === 'number' ? g.starts_at : Date.parse(g.starts_at)).day === day)
    .filter((g) => !String(g.id || '').startsWith('test-'));
  return today.find((g) => g.shared === true || !Array.isArray(g.streams) || g.streams.length === 0
    || (stream && g.streams.includes(stream))) || null;
}

/** nb_before / nb_start minutes for a game start (Algiers). */
export function nbTimes(game, cfg = DEFAULTS) {
  const ms = typeof game.starts_at === 'number' ? game.starts_at : Date.parse(game.starts_at);
  const { minute } = algiersOf(ms);
  const before = Number.isInteger(cfg.nb_minutes_before) ? cfg.nb_minutes_before : DEFAULTS.nb_minutes_before;
  return { start: minute, before: minute - before, start_ms: ms, before_ms: ms - before * 60_000 };
}

/** Decision 6: the start push is skipped when the student opened the 10-min push or is already in the lobby. */
export const nbStartSkip = (row) => !!(row && (row.nb_before_opened || row.in_lobby));

// ------------------------------------------------------------------ study

/** The study form (section 6) or null with a skip reason. */
export function studyForm(s, day, cfg = DEFAULTS) {
  const b = s.backoff || {};
  const bo = { ...DEFAULTS.backoff, ...(cfg.backoff || {}) };
  if (s.studied_today) return { skip: 'studied' };
  if (b.stopped_on) {
    const since = daysBetween(b.stopped_on, day);
    const freshDone = b.fresh_start_on && b.fresh_start_on >= b.stopped_on;
    if (since >= bo.fresh_start_after_days && !freshDone) return { form: 'fresh_start' };
    return { skip: 'backoff_stopped' };
  }
  if (b.paused_until && day <= b.paused_until) return { skip: 'backoff_paused' };
  const inactive = Number.isInteger(s.days_inactive) ? s.days_inactive : 0;
  if (inactive <= 1) {
    if (s.legacy && !s.v3) return { skip: 'legacy_only_comeback' };
    if (Number.isInteger(s.streak) && s.streak >= 2) return { form: 'streak', params: { streak: s.streak } };
    if (s.did_daily5_before) return { form: 'daily5' };
    return { form: 'regular' };
  }
  const ladder = Array.isArray(cfg.ladder_days) ? cfg.ladder_days : DEFAULTS.ladder_days;
  if (!ladder.includes(inactive)) return { skip: 'ladder_day' };
  if ((b.ladder_step || 0) >= (cfg.ladder_max || DEFAULTS.ladder_max)) return { skip: 'ladder_done' };
  // comeback_q: new build only, a real question stat with >= 30 answers (decision 14)
  const q = s.q_stat;
  if (s.v3 && q && Number.isInteger(q.id) && Number.isInteger(q.n) && q.n >= 30 && Number.isInteger(q.n_wrong)
      && q.n_wrong >= 1 && q.n_wrong <= 10) {
    return { form: 'comeback_q', params: { n_wrong: q.n_wrong, question_id: q.id } };
  }
  return { form: 'comeback', params: Number.isInteger(s.due) && s.due > 0 ? { due: s.due } : {} };
}

/** The study minute: chosen time -> learned average -> day-type default (+ small varied offset); then moved to the
 * next allowed minute, away from the student's Night Battle pushes. null = no window today. */
export function studyMinute(s, day, w, nb, cfg = DEFAULTS) {
  const allowed = w.allowed;
  const nightFrom = Number.isInteger(w.night_from) ? w.night_from : 1320;
  const latest = nightFrom - (cfg.study_latest_before_night ?? DEFAULTS.study_latest_before_night) - 1;
  const def = { ...DEFAULTS.study_default, ...(cfg.study_default || {}) };
  let m0;
  let source;
  // SQL 153: study_minute -1 = none chosen
  if (Number.isInteger(s.study_minute) && s.study_minute >= 0) { m0 = s.study_minute; source = 'chosen'; }
  else if (Number.isInteger(s.study_minute_ema) && s.study_minute_ema >= 0) { m0 = s.study_minute_ema; source = 'ema'; }
  else {
    const key = w.ramadan ? 'ramadan' : w.day_type === 'school' ? 'school' : 'free';
    // SQL 153 gives study_default (minute) per day; Ramadan SQL default = server_nudge earliest (22:00)
    const base = Number.isInteger(w.study_default) ? w.study_default : hm(def[key], 1110);
    m0 = base + variedIndex(s.u, day, 'study', 10);
    source = 'default';
  }
  // brain_v1 hint (m = usual first study minute - 20): if blocked, the latest allowed minute in the hour BEFORE it
  // first, so the push still comes before the student starts. rules_v1 (no flag) is unchanged.
  let m = source === 'ema' && s.study_minute_brain === true ? prevAllowed(allowed, Math.min(m0, latest), m0 - 60) : null;
  if (m == null) m = nextAllowed(allowed, m0, latest);
  if (m == null && source !== 'default') {
    // the chosen time is after the last allowed minute: the latest allowed minute before it (same evening)
    m = prevAllowed(allowed, Math.min(m0, latest), Math.max(0, m0 - 180));
  }
  if (m == null) return null;
  if (nb) {
    const gap = cfg.nb_gap_min ?? DEFAULTS.nb_gap_min;
    const near = (x) => x > nb.before - gap && x < nb.start + gap;
    if (near(m)) {
      const after = nextAllowed(allowed, nb.start + gap, latest);
      const before = prevAllowed(allowed, nb.before - gap, 0);
      m = after != null && !near(after) ? after : before != null && !near(before) ? before : null;
    }
  }
  return m == null ? null : { minute: m, source };
}

// ------------------------------------------------------------------ planDay

/**
 * PlanInput (notif_plan_inputs + notif_day_windows + nb_games) -> PlanOutput {planner, rows, skips, alerts}.
 * rows: {u, kind, seq, form, minute, exact_at?, params?, features}. skips: {u, kind, reason}.
 */
export function planDay(input) {
  const day = input.day;
  const cfg = { ...DEFAULTS, ...(input.cfg || {}) };
  const w0 = input.windows || {};
  const w = {
    allowed: fromSql(w0.allowed),
    night_from: Number.isInteger(w0.night_from) ? w0.night_from : 1320,
    day_type: input.day_type || w0.day_type || 'school',
    ramadan: !!(input.ramadan || w0.ramadan),
    study_default: Number.isInteger(w0.study_default) ? w0.study_default : null,
  };
  const chWin = Array.isArray(w0.channels) && w0.channels.length === 2 && Number.isInteger(w0.channels[0])
    ? w0.channels : channelWindow(w.day_type, w.ramadan, cfg);
  const chMinutes = allowedMinutes(w.allowed, chWin[0], chWin[1] - 1); // [from, to)
  const rows = [];
  const skips = [];
  const alerts = [];
  const features = { dt: w.day_type, ram: w.ramadan ? 1 : 0 };
  const budget = Number.isInteger(cfg.budget) ? cfg.budget : 2;

  for (const s of Array.isArray(input.students) ? input.students : []) {
    if (!s || typeof s.u !== 'string') continue;
    const skip = (kind, reason) => skips.push({ u: s.u, kind, reason });
    const p = { study: true, channels: true, nb: true, challenges: true, announcements: true, paused: false, ...(s.prefs || {}) };
    if (!s.v3 && !s.legacy) continue; // no token at all: nothing to plan
    if (s.perm === false) { skip('study', 'no_perm'); continue; } // decision 15: never send to notif_perm=false
    if (p.paused) { skip('study', 'paused_week'); continue; }
    const legacyOnly = !!s.legacy && !s.v3;
    const already = { study: 0, channels: 0, broadcast: 0, ...(s.already || {}) };
    let used = already.study + already.channels + already.broadcast;
    const budgetMinutes = [];

    // --- Night Battle (asked: not in the budget). New build only.
    let nb = null;
    if (!legacyOnly && p.nb && s.nb_sub) {
      const g = nbGameFor(input.nb_games, s.stream, day);
      if (g) {
        const t = nbTimes(g, cfg);
        if (!isAllowed(w.allowed, t.before) || !isAllowed(w.allowed, t.start)) {
          skip('nb', 'nb_quiet');
          if (!alerts.includes('nb_quiet')) alerts.push('nb_quiet');
        } else {
          nb = t;
          rows.push({ u: s.u, kind: 'nb', seq: 1, form: 'nb_before', minute: t.before,
            exact_at: new Date(t.before_ms).toISOString(), params: { start: fmt(t.start) }, ref: String(g.id || ''), features });
          rows.push({ u: s.u, kind: 'nb', seq: 2, form: 'nb_start', minute: t.start,
            exact_at: new Date(t.start_ms).toISOString(), ref: String(g.id || ''), features });
        }
      } else if (s.nb_sub) skip('nb', 'nb_no_game');
    }

    // --- broadcast: planned by notif_broadcast_send; here it only takes its free slot (decision 2)
    // SQL 153: "bc" = ids of today's broadcasts for this student (switch + audience + new app checked)
    const bcIds = Array.isArray(s.bc) ? s.bc : s.broadcast_id != null ? [s.broadcast_id] : [];
    const hasBroadcast = !legacyOnly && p.announcements && bcIds.length > 0 && already.broadcast === 0;
    if (hasBroadcast) {
      if (used < budget) used += 1; // reserved; budget full = card only (SQL decides at send time)
    }

    // --- study (1 a day)
    if (!p.study) skip('study', 'switch_off');
    else if (already.study > 0) skip('study', 'cap');
    else {
      const f = studyForm(s, day, cfg);
      if (f.skip) skip('study', f.skip);
      else if (legacyOnly && f.form !== 'comeback') skip('study', 'legacy_only_comeback');
      else if (legacyOnly && s.legacy_off) skip('study', 'legacy_off'); // 1.4.0's own "reminders off" (unsubscribed)
      else if (used >= budget) skip('study', 'budget');
      else {
        const sm = studyMinute(s, day, w, nb, cfg);
        if (!sm) skip('study', 'no_window');
        else {
          used += 1;
          budgetMinutes.push(sm.minute);
          rows.push({ u: s.u, kind: 'study', seq: 1, form: f.form, minute: sm.minute, ...(f.params ? { params: f.params } : {}),
            features: { ...features, src: sm.source, st: streakBucket(s.streak), inact: Math.min(30, s.days_inactive || 0) } });
        }
      }
    }

    // --- channels (1 a day): varied minute in allowed ∩ channel window, 60 min away from the study push
    if (legacyOnly) { /* 1.4.0 has no channels */ }
    else if (!p.channels) skip('channels', 'switch_off');
    else if (!(s.bell_channels > 0)) skip('channels', 'no_bell');
    else if (already.channels > 0) skip('channels', 'cap');
    else if (used >= budget) skip('channels', 'budget');
    else if (chMinutes.length === 0) skip('channels', 'no_window');
    else {
      const gap = cfg.gap_min ?? DEFAULTS.gap_min;
      const start = variedIndex(s.u, day, 'channels', chMinutes.length);
      let pick = null;
      for (let i = 0; i < chMinutes.length; i++) {
        const m = chMinutes[(start + i) % chMinutes.length];
        if (budgetMinutes.every((x) => Math.abs(x - m) >= gap)) { pick = m; break; }
      }
      if (pick == null) skip('channels', 'gap');
      else {
        used += 1;
        rows.push({ u: s.u, kind: 'channels', seq: 1, minute: pick, features });
      }
    }
  }
  return { planner: PLANNER_ID, rows, skips, alerts };
}

export function streakBucket(n) {
  if (!Number.isInteger(n) || n <= 0) return '0';
  if (n === 1) return '1';
  if (n <= 3) return '2-3';
  if (n <= 7) return '4-7';
  return '8+';
}

// ------------------------------------------------------------------ back-off (the nightly close mirrors this)

/**
 * Decision 4 + design section 6. outcome of the day's sent study push: {sent, opened, studied_2h, dismissed}.
 * ignored = sent AND (not opened AND no study within 2 h, OR dismissed).
 * 2 ignored in a row -> pause 3 days; after the pause 1 more ignore -> stopped; opened/studied -> reset to 0.
 */
export function nextBackoff(state, outcome, day, cfg = DEFAULTS) {
  const bo = { ...DEFAULTS.backoff, ...(cfg.backoff || {}) };
  const s = { ignored_in_row: 0, paused_until: null, stopped_on: null, fresh_start_on: null, ladder_step: 0, ...(state || {}) };
  if (!outcome || !outcome.sent) return s;
  if (outcome.form === 'fresh_start') s.fresh_start_on = day;
  const engaged = (outcome.opened || outcome.studied_2h) && !outcome.dismissed;
  if (engaged) {
    return { ...s, ignored_in_row: 0, paused_until: null, stopped_on: null, ladder_step: s.ladder_step };
  }
  const afterPause = s.paused_until != null && s.paused_until < day;
  if (s.stopped_on) return { ...s, stopped_on: day }; // fresh_start ignored: stopped again for 30 days
  if (afterPause) {
    const n = s.ignored_in_row + 1;
    if (n >= bo.ignored_pause + bo.ignored_stop) return { ...s, ignored_in_row: n, stopped_on: day };
    return { ...s, ignored_in_row: n };
  }
  const n = s.ignored_in_row + 1;
  if (n >= bo.ignored_pause) return { ...s, ignored_in_row: n, paused_until: addDays(day, bo.pause_days) };
  return { ...s, ignored_in_row: n };
}

// ------------------------------------------------------------------ challenge results (events)

/**
 * Decision 5 + section 2: immediately, max 3 single a day, then ONE grouped push (seq 4) at least 60 min after the
 * 3rd; quiet time -> held to the next allowed minute; held longer than 12 h -> expired.
 * ctx: {singles_today, group_sent, group_pending, now_minute, day, allowed, last_single_minute, held_minutes}
 */
export function decideChallenge(ctx, cfg = DEFAULTS) {
  const c = { ...DEFAULTS.challenge, ...(cfg.challenge || {}) };
  const allowed = fromSql(ctx.allowed); // SQL [from, to)
  const now = ctx.now_minute;
  if (ctx.switch_off) return { action: 'skip', reason: 'switch_off' };
  let seq;
  let earliest = now;
  if ((ctx.singles_today || 0) < c.single_max) seq = (ctx.singles_today || 0) + 1;
  else if (ctx.group_sent) return { action: 'skip', reason: 'cap' };
  else {
    seq = 4;
    if (ctx.group_pending) return { action: 'merge', seq }; // one more friend in the pending group push
    if (Number.isInteger(ctx.last_single_minute)) earliest = Math.max(now, ctx.last_single_minute + c.group_after_min);
  }
  const m = nextAllowed(allowed, earliest, 1439);
  const holdMax = c.hold_max_h * 60;
  if (m == null) return { action: 'hold_next_day', seq, reason: 'quiet', expires_after_min: holdMax };
  if (m - now > holdMax) return { action: 'expire', seq, reason: 'held_12h' };
  return { action: m === now ? 'send' : 'hold', seq, minute: m };
}

// ------------------------------------------------------------------ variants (section 10)

const PLACEHOLDER = /\{([a-z_]+)\}/g;
export const ALLOWED_PARAMS = ['streak', 'due', 'n_wrong', 'subjects', 'start', 'friend', 'their', 'mine', 'n', 'count'];

/** Variants of a kind/form usable with these params. */
export function usableVariants(catalog, kind, form, params = {}) {
  return (Array.isArray(catalog) ? catalog : []).filter((v) => v.kind === kind && v.form === form)
    .filter((v) => (v.params || []).every((k) => params[k] != null && params[k] !== ''));
}

/**
 * rules_v1 chooseVariant: drop the variants used in the last min(7, count-1) sends of this form, pick among the
 * rest by weight with the seed (hash of student + day): never the same text two days in a row.
 * ctx: {kind, form, params, recent: ["study.streak.02", ...newest first], seed}
 */
export function chooseVariant(ctx, catalog) {
  const list = usableVariants(catalog, ctx.kind, ctx.form, ctx.params || {});
  if (list.length === 0) return null;
  const sameForm = (Array.isArray(ctx.recent) ? ctx.recent : []).filter((id) => list.some((v) => v.id === id));
  const window = Math.min(7, list.length - 1);
  const banned = new Set(sameForm.slice(0, window));
  const pool = list.filter((v) => !banned.has(v.id));
  const use = pool.length ? pool : list;
  const total = use.reduce((a, v) => a + (Number(v.weight) > 0 ? Number(v.weight) : 1), 0);
  let r = (hash32(`${ctx.seed}|${ctx.kind}.${ctx.form}`) % 10000) / 10000 * total;
  for (const v of use) {
    r -= Number(v.weight) > 0 ? Number(v.weight) : 1;
    if (r < 0) return v;
  }
  return use[use.length - 1];
}

/** Fill {placeholders}; null when one is missing or unknown (never sends a raw "{x}"). */
export function fillText(text, params) {
  if (typeof text !== 'string') return null;
  let bad = false;
  const out = text.replace(PLACEHOLDER, (_, k) => {
    if (!ALLOWED_PARAMS.includes(k) || params[k] == null || params[k] === '') { bad = true; return ''; }
    return String(params[k]);
  });
  return bad ? null : out;
}

export const rules_v1 = { id: PLANNER_ID, planDay, chooseVariant };
export default rules_v1;
