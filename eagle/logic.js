// EAGLE EYE (founder dashboard, eagle.kampus-link.com): the pure rules, no DOM, no network.
// Same rules as the app (lib/data/god/god_values.dart). Tested with: node --test eagle/test/
// Users are minors: the server only sends TOTALS; a group of 1-9 students arrives as the text "<10"
// and is shown exactly like that, never turned into a number.

/** Algeria has no summer time: Algiers = UTC+1 all year. Returns a Date whose UTC fields are Algiers time. */
export const algiersNow = (now = new Date()) => new Date(now.getTime() + 3600 * 1000);

const two = (n) => String(n).padStart(2, '0');
export const isoDay = (d) => `${d.getUTCFullYear()}-${two(d.getUTCMonth() + 1)}-${two(d.getUTCDate())}`;

export function parseDay(v) {
  if (typeof v !== 'string' || v.length < 10 || !/^\d{4}-\d{2}-\d{2}/.test(v)) return null;
  const d = new Date(v.slice(0, 10) + 'T00:00:00Z');
  return isNaN(d) ? null : d;
}

/** Monday of the week of d (UTC fields). */
export function mondayOf(d) {
  const day = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
  const wd = (day.getUTCDay() + 6) % 7; // Monday = 0
  return new Date(day.getTime() - wd * 86400000);
}

const daysBetween = (a, b) => Math.round((b.getTime() - a.getTime()) / 86400000);

// ------------------------------------------------------------------ numbers

function thousands(n) {
  const s = String(Math.abs(n));
  let out = '';
  for (let i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 === 0) out += ' ';
    out += s[i];
  }
  return (n < 0 ? '-' : '') + out;
}

/** A count as the server sent it: a number, "<10", or nothing. Never turns "<10" into a number. */
export function countText(v) {
  if (v === null || v === undefined) return '—';
  if (typeof v === 'string') return v;
  if (typeof v === 'number' && isFinite(v)) return thousands(Math.round(v));
  return '—';
}

export function pctText(v) {
  if (typeof v !== 'number' || !isFinite(v)) return '—';
  return (v % 1 === 0 ? String(v) : v.toFixed(1)) + '%';
}

/** The number behind a count, or null for "<10" / missing (a chart draws a faint stub, never a made-up height). */
export const countValue = (v) => (typeof v === 'number' && isFinite(v) ? v : null);

/** Sums counts. Any "<10" makes the total a lower bound ("at least N"), shown with a "+". */
export function sumText(values) {
  let s = 0;
  let small = 0;
  for (const v of values) {
    if (typeof v === 'number') s += Math.round(v);
    if (v === '<10') small++;
  }
  return small > 0 ? thousands(s + small) + '+' : thousands(s);
}

/** The server's trend: 1 up, -1 down, 0 same, null = too few students. */
export function trendOf(v) {
  if (typeof v !== 'number') return 'none';
  return v > 0 ? 'up' : v < 0 ? 'down' : 'same';
}

export function buildName(b) {
  const n = parseInt(b, 10);
  if (isNaN(n)) return String(b);
  return n <= 13 ? `1.4.0 (${b})` : `1.4.1+${n}`;
}

export function ageText(ms) {
  const min = Math.floor(ms / 60000);
  if (min < 60) return `${min} min ago`;
  const h = Math.floor(min / 60);
  if (h < 48) return `${h} h ago`;
  return `${Math.floor(h / 24)} days ago`;
}

/** "22 Dec 14:05" in Algiers time (the founder's clock). */
export function whenText(d) {
  if (!(d instanceof Date) || isNaN(d)) return '—';
  const a = algiersNow(d);
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][a.getUTCMonth()];
  return `${a.getUTCDate()} ${m} ${two(a.getUTCHours())}:${two(a.getUTCMinutes())}`;
}

// ------------------------------------------------------------------ server errors

/** "not_admin" from the server (also: permission denied for a signed-out or student account). */
export function isNotAdmin(err) {
  if (!err) return false;
  const msg = `${err.message || ''} ${err.code || ''} ${err.details || ''}`;
  return /not_admin/.test(msg) || err.code === '42501';
}

/** What the login gate shows: 'login' (no session), 'not_admin', 'error' (network), 'ok'. */
export function gateState(session, probe) {
  if (!session) return 'login';
  if (!probe) return 'checking';
  if (probe.error) return isNotAdmin(probe.error) ? 'not_admin' : 'error';
  if (probe.data && probe.data.ok === true) return 'ok';
  return 'error';
}

// ------------------------------------------------------------------ the daily rows

const asMap = (v) => (v && typeof v === 'object' && !Array.isArray(v) ? v : {});
const asList = (v) => (Array.isArray(v) ? v.filter((e) => e && typeof e === 'object') : []);

export function parseDays(j) {
  const days = [];
  for (const r of asList(j && j.days)) {
    const d = parseDay(r.day);
    if (!d) continue;
    days.push({ day: d, data: asMap(r.data), computedAt: r.computed_at ? new Date(r.computed_at) : null });
  }
  days.sort((a, b) => b.day - a.day);
  return { days, manual: asMap(j && j.manual), audit: asList(j && j.audit), today: parseDay(j && j.today) };
}

export const appOf = (d) => asMap(d.data.app);

export function latestSnapshot(g) {
  for (const d of g.days) if (d.data.snapshot && typeof d.data.snapshot === 'object') return asMap(d.data.snapshot);
  return {};
}

/** One value per day, oldest first, for the last n saved days. */
export const series = (g, pick, n = 30) => g.days.slice(0, n).map((d) => ({ day: d.day, v: pick(d) })).reverse();

export const sumApp = (g, k, n = 7) => sumText(g.days.slice(0, n).map((d) => appOf(d)[k]));

export function playInstalls(g) {
  const out = [];
  for (const [k, v] of Object.entries(g.manual)) {
    if (!k.startsWith('play_installs:') || typeof v !== 'number') continue;
    const w = parseDay(k.slice(14));
    if (w) out.push({ week: w, n: v });
  }
  return out.sort((a, b) => b.week - a.week);
}

// ------------------------------------------------------------------ system health

export const LEVELS = ['green', 'amber', 'red', 'grey'];

export function worst(levels) {
  let w = 'green';
  for (const l of levels) {
    if (l === 'red') return 'red';
    if (l === 'amber') w = 'amber';
  }
  return w;
}

export function lastIndexDay(ix) {
  let keys = [];
  if (ix && typeof ix === 'object' && !Array.isArray(ix)) {
    if (ix.days && typeof ix.days === 'object') keys = Array.isArray(ix.days) ? ix.days : Object.keys(ix.days);
  } else if (Array.isArray(ix)) keys = ix;
  let best = null;
  for (const k of keys) {
    const d = parseDay(k && typeof k === 'object' ? k.day : k);
    if (d && (!best || d > best)) best = d;
  }
  return best;
}

export function daily5Horizon(ix) {
  const vals = Object.values(ix || {});
  if (!vals.length) return null;
  let min = null;
  for (const v of vals) {
    const d = lastIndexDay(v);
    if (!d) return null;
    if (!min || d < min) min = d;
  }
  return min;
}

const MB = 1024 * 1024;

/** Every health check {key, name, level, value, todo}. sys = god_system(), cdn = public files, now = Date. */
export function systemChecks(sys, cdn, now = new Date()) {
  sys = asMap(sys);
  cdn = cdn || { readOk: false };
  const out = [];
  const add = (key, name, level, value, todo = '') => out.push({ key, name, level, value, todo });
  const local = algiersNow(now);
  const today = new Date(Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate()));
  const minute = local.getUTCHours() * 60 + local.getUTCMinutes();
  const yesterday = new Date(today.getTime() - 86400000);

  // 1 kl-push heartbeat
  if (!cdn.readOk) {
    add('heartbeat', 'kl-push heartbeat', 'grey', 'could not read the CDN', 'You are offline (or the CDN is blocked). Try again later.');
  } else if (!cdn.heartbeatAt) {
    add('heartbeat', 'kl-push heartbeat', 'amber', 'no heartbeat file',
      'The kl-push version with the heartbeat may not be deployed. Ask Claude; students are not affected.');
  } else {
    const age = now - cdn.heartbeatAt;
    const l = age < 90 * 60000 ? 'green' : age < 3 * 3600000 ? 'amber' : 'red';
    add('heartbeat', 'kl-push heartbeat', l, ageText(age), l === 'green' ? '' : l === 'amber'
      ? 'kl-push missed its last hour. Look again in 1 hour.'
      : 'kl-push looks stopped: no pushes, no autopilot. Cloudflare > Workers > kl-push > Logs, then tell Claude.');
  }

  // 2 brain nightly
  const mode = String(sys.brain_mode ?? 'off').replaceAll('"', '');
  const ran = sys.brain_last_run ? new Date(sys.brain_last_run) : null;
  if (mode === 'off') {
    add('brain', 'Brain nightly', 'grey', 'brain is off');
  } else if (!ran || isNaN(ran)) {
    add('brain', 'Brain nightly', 'amber', 'never ran',
      'The 02:10 job has not saved a run yet (dry runs save nothing). Fine before BRAIN_NIGHTLY_LIVE; else tell Claude.');
  } else {
    const age = now - ran;
    const undo = typeof sys.brain_undo === 'number' && sys.brain_undo > 0;
    const l = undo ? 'amber' : age < 30 * 3600000 ? 'green' : age < 54 * 3600000 ? 'amber' : 'red';
    add('brain', 'Brain nightly', l, ageText(age) + (undo ? ' · undo ON' : ''), undo
      ? 'The nightly undid itself (a model got worse). Students get the safe rules. Tell Claude in the morning.'
      : l === 'green' ? '' : 'The nightly did not run last night. GitHub > Actions > Brain nightly. Students are not affected.');
  }

  // 3 autopilot 09:00 check
  if (cdn.readOk) {
    const c = cdn.check;
    const cday = parseDay(c && c.day);
    let l;
    if (c && c.ok === true && cday && cday.getTime() === today.getTime()) l = 'green';
    else if (!cday || cday < yesterday) l = 'red';
    else if (minute < 13 * 60) l = 'green';
    else l = 'amber';
    add('autopilot', 'Autopilot daily check', l, !c ? 'no check file' : `${c.day ?? '?'} ${c.ok === true ? 'OK' : 'NOT OK'}`,
      l === 'green' ? '' : 'The 09:00 check of the coming days did not pass. It retries by itself; backup content is used. '
        + 'If red 2 days in a row: GitHub > Actions > Autopilot check, tell Claude.');
  }

  // 4 Telegram jobs
  if (cdn.readOk) {
    const t = cdn.telegram;
    const d = t && t.days && typeof t.days === 'object' ? t.days[isoDay(today)] : null;
    const m = asMap(d);
    const missing = [];
    if (minute >= 14 * 60 && m.poll !== true) missing.push('poll');
    if (minute >= 21 * 60 && m.card !== true && m.session !== true) missing.push('card');
    if (minute >= 22 * 60 && m.poll === true && m.solution !== true) missing.push('solution');
    const l = !t ? 'grey' : missing.length ? 'amber' : 'green';
    add('telegram', 'Telegram jobs', l, !t ? 'state file not readable' : missing.length ? `missing today: ${missing.join(', ')}` : 'on time today',
      l === 'amber' ? 'A Telegram post was missed today. They retry by themselves; tomorrow runs normally. Nothing to do.' : '');
  }

  // 5 Night Battle job
  if (cdn.readOk) {
    const h = lastIndexDay(cdn.nbIndex);
    const ahead = h ? daysBetween(today, h) : null;
    const l = ahead === null ? 'amber' : ahead >= 7 ? 'green' : ahead >= 1 ? 'amber' : 'red';
    const last = sys.nb_last_game ? new Date(sys.nb_last_game) : null;
    add('nb', 'Night Battle job', l,
      (ahead === null ? 'no schedule file' : `${ahead} days ready`) + (last && !isNaN(last) ? ` · last game ${ageText(now - last)}` : ''),
      l === 'green' ? '' : 'Night Battle nights are almost not prepared. The weekly prepare job restarts by itself; '
        + 'if still here tomorrow: GitHub > Actions > Night Battle, tell Claude.');
  }

  // 6 Daily 5 horizon
  if (cdn.readOk) {
    const h = daily5Horizon(cdn.daily5Indexes);
    const ahead = h ? daysBetween(today, h) : null;
    const l = ahead === null ? 'red' : ahead >= 30 ? 'green' : ahead >= 7 ? 'amber' : 'red';
    add('daily5', 'Daily 5 days ready', l, ahead === null ? 'unknown' : `${ahead} days (until ${isoDay(h)})`,
      l === 'green' ? '' : `Daily 5 is prepared only ${ahead} days ahead (should be 60). kl-push restarts the prepare job every hour; `
        + 'if still here tomorrow, tell Claude.');
  }

  // 7 database size
  if (typeof sys.db_bytes === 'number') {
    const mb = sys.db_bytes / MB;
    const l = mb < 350 ? 'green' : mb < 450 ? 'amber' : 'red';
    add('db', 'Database size', l, `${mb.toFixed(0)} MB of 500 MB`,
      l === 'green' ? '' : 'The database is getting full. Tell Claude (old logs can be cleaned; never delete lessons).');
  }

  // 8 notifications today
  const nt = sys.notif_today;
  if (nt && typeof nt === 'object') {
    const sent = Number(nt.sent) || 0;
    const failed = Number(nt.failed) || 0;
    const rate = sent + failed === 0 ? 0 : failed / (sent + failed);
    const l = rate > 0.2 ? 'red' : rate > 0.05 ? 'amber' : 'green';
    add('notif', 'Notifications today', l, `sent ${sent} · failed ${failed}`,
      l === 'green' ? '' : 'Many pushes failed today. If red: use the notif_v2 switch below to go back (off), then tell Claude.');
  }

  // 9 this dashboard's own daily job
  const gd = parseDay(sys.god_last_day);
  const late = !gd || gd < yesterday;
  add('god', 'Eagle Eye daily job', late ? 'amber' : 'green', gd ? `last day ${isoDay(gd)}` : 'no day saved yet',
    late ? 'Press "Compute now" in Growth. The 02:50 job "Eagle Eye daily numbers" runs once it is on main.' : '');

  // 10 unfixed alerts today
  if (Array.isArray(sys.alerts)) {
    const open = sys.alerts.filter((a) => a && parseDay(a.day) && parseDay(a.day).getTime() === today.getTime() && a.fixed !== true).length;
    add('alerts', 'Telegram alerts today', open === 0 ? 'green' : 'amber', open === 0 ? 'none open' : `${open} open`,
      open === 0 ? '' : 'Read them below. Each one says if you must act.');
  }

  // 11-12 not readable from here (honest grey)
  add('r2', 'R2 storage size', 'grey', 'not readable here', 'Cloudflare > R2 > Overview shows the size (10 GB free).');
  add('modal', 'Modal spend', 'grey', 'not readable here', "modal.com > Usage shows the month's spend.");
  return out;
}

// ------------------------------------------------------------------ switches

/** Need YES typed (the server checks too). */
export const DANGER_SWITCHES = new Set(['content_v2_percent', 'brain_mode', 'notif_v2_mode']);

/** Only these keys are shown as settable (the server whitelist is the same). */
export const KNOWN_SWITCHES = ['content_v2_percent', 'brain_mode', 'home_ranker', 'notif_planner', 'stage4_models', 'notif_v2_mode', 'play_rollout'];

export const yesTyped = (typed) => String(typed ?? '').trim() === 'YES';

export const sameValue = (a, b) => JSON.stringify(a ?? null) === JSON.stringify(b ?? null);

/** Can the "Change" button be pressed? */
export function canConfirmSwitch({ danger, typed, from, to }) {
  if (to === undefined || to === null || sameValue(to, from)) return false;
  return !danger || yesTyped(typed);
}

export function switchValueText(v) {
  if (v === null || v === undefined) return 'not set';
  if (typeof v === 'object' && !Array.isArray(v)) return Object.entries(v).map(([k, x]) => `${k}: ${x}`).join(', ');
  return String(v);
}

export function switchErrorText(e) {
  switch (e) {
    case 'type_yes': return 'Type YES (capital letters) to confirm.';
    case 'bad_value': return 'This value is not allowed here.';
    case 'unknown_key': return 'This switch cannot be changed here.';
    default: return `Not changed: ${e}`;
  }
}

export const SWITCH_TEXTS = {
  content_v2_percent: {
    title: 'Content V2 for all students (%)',
    happens: (v) => v === 0
      ? 'Only the test accounts get the new V2 lessons. Everybody else reads V1. 1.4.0 phones never see V2.'
      : `${v}% of students on the new app get the new V2 lessons at their next app start. 1.4.0 phones never see V2.`,
    back: 'Set it back to 0: those students read V1 again at the next start. Their progress is kept.',
  },
  brain_mode: {
    title: 'Brain (study plan)',
    happens: (v) => v === 'off' ? 'Nobody gets the brain plan. Reviews go back to the old boxes (Leitner).'
      : v === 'testers' ? 'Only the test accounts get the brain plan.'
        : 'Every student on the new app gets the brain plan, the new reviews (FSRS) and the placement offer.',
    back: 'Set it back to "testers" or "off". Phones read the switch once a day, so the change reaches everybody within a day. Saved brain data stays.',
  },
  home_ranker: {
    title: 'Brain order on Home',
    happens: (v) => v === 'on' ? "Brain students see the Home cards in the brain's order." : 'Home uses the normal order.',
    back: 'Set it back to "off". Phones follow within a day.',
  },
  notif_planner: {
    title: 'Push times planner',
    happens: (v) => v === 'brain_v1' ? "kl-push uses the brain's hints to pick push times (brain students only)."
      : v === 'shadow' ? 'kl-push sends with the normal rules and only logs what the brain would have done.'
        : 'kl-push uses the normal rules (rules_v1), with no brain log.',
    back: 'Set it back to "shadow" (the value now on production). It acts on the next kl-push run (5 minutes).',
  },
  stage4_models: {
    title: 'Nightly models',
    happens: () => 'All 4 nightly models go back to "shadow": they compute but change nothing for students. '
      + '"auto" is for the advisor only and cannot be set here.',
    back: 'Nothing to undo: shadow is the safe value.',
  },
  notif_v2_mode: {
    title: 'Notifications V2',
    happens: (v) => v === 'on'
      ? 'kl-push sends the new V2 notifications. The old Night Battle server reminder is turned off (same as SQL 157).'
      : 'EMERGENCY OFF: V2 stops within 5 minutes, the old push system sends again and the old Night Battle reminder is back on (same as 157_ROLLBACK).',
    back: 'Choose the other value. It acts on the next kl-push run (5 minutes).',
  },
  play_rollout: {
    title: 'Play rollout % (your note)',
    happens: (v) => `Only a note on this dashboard: you write ${v}% because Play Console shows it. Nothing changes for students.`,
    back: 'Change the note.',
  },
};

// ------------------------------------------------------------------ journey

export function decisionLine(x) {
  const opts = Array.isArray(x.options) ? x.options.map(String) : [];
  const c = x.choice;
  const chosen = typeof c === 'number' && c >= 0 && c < opts.length ? `chose "${opts[c]}"` : `not answered (${opts.join(' / ')})`;
  const src = x.source === 'ai' ? 'Monday question' : 'yours';
  return [`${x.week ?? ''} · ${src} · ${chosen}`, x.why ? `why: ${x.why}` : null, x.outcome ? `what happened: ${x.outcome}` : null]
    .filter(Boolean).join('\n');
}

/** Options typed one per line -> max 3, trimmed, no empty ones. */
export const parseOptions = (text) => String(text || '').split('\n').map((s) => s.trim()).filter(Boolean).slice(0, 3);
