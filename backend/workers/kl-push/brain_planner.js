// Brain V1 stage 3b - NotificationPlanner "brain_v1" (docs/claude/BRAIN_STAGE34_DESIGN.md "Stage 3b").
// brain_v1 does NOT re-implement the rules. It gives rules_v1 a per-student hint, rules_v1 plans exactly as today,
// and the result only gets a kinder form (gentle) and variant weights (bandit). So every Notifications V2 rule stays
// true by construction: max 2 unasked a day, the quiet rule, channel windows, Night Battle timing, one sound, the
// catalog's word rules. SQL (notif_plan_commit / notif_due) and the Outbox check the hard limits again.
// PURE: no I/O, no clock, no Math.random. A missing / bad hint = that student gets rules_v1 exactly.
//
// Hint (SQL 169 brain_notif_hints, written by the nightly job, <= 1 KB):
//   m       usual study minute (0..1439): the study push moves toward it (at most MOVE_MAX_MIN a day), only when the
//           student did NOT choose a time; rules_v1's own nextAllowed / prevAllowed / Night Battle gap then apply
//   due     cards due tomorrow: the comeback `due` param, only when SQL gave none
//   idle    days since the last open: logged only (never changes the ladder)
//   gentle  dropout model: a kinder form (streak -> regular, comeback_q -> comeback), NEVER more pushes
//   w       {variant id: weight 0..1}: only among the variants rules_v1 allows (chooseVariantBrain), each keeps >= 10 %
import { planDay as rulesPlanDay, chooseVariant, usableVariants } from './planner.js';

export const BRAIN_PLANNER_ID = 'brain_v1';
export const PLANNER_MODES = ['rules_v1', 'shadow', 'brain_v1'];
export const MOVE_MAX_MIN = 30;
export const VARIANT_FLOOR = 0.1;
const VARIANT_ID = /^[a-z0-9_]{1,20}\.[a-z0-9_]{1,20}\.[0-9]{2}$/;

/** brain_worker_config() answer -> the planner mode. Anything unknown / missing / an error = rules_v1. */
export function plannerMode(conf) {
  const p = conf && typeof conf === 'object' ? conf.notif_planner : null;
  return PLANNER_MODES.includes(p) ? p : 'rules_v1';
}

const int = (v, lo, hi) => (Number.isInteger(v) && v >= lo && v <= hi ? v : null);

/** A clean hint, or null (= rules_v1 for this student). */
export function cleanHint(h) {
  if (!h || typeof h !== 'object' || Array.isArray(h)) return null;
  const out = {};
  const m = int(h.m, 0, 1439);
  if (m != null) out.m = m;
  const due = int(h.due, 0, 100000);
  if (due != null) out.due = due;
  const idle = int(h.idle, 0, 3650);
  if (idle != null) out.idle = idle;
  if (h.gentle === true) out.gentle = true;
  if (h.w && typeof h.w === 'object' && !Array.isArray(h.w)) {
    const w = {};
    for (const [k, v] of Object.entries(h.w).slice(0, 40)) {
      if (VARIANT_ID.test(k) && typeof v === 'number' && Number.isFinite(v) && v >= 0 && v <= 1) w[k] = Math.round(v * 1000) / 1000;
    }
    if (Object.keys(w).length) out.w = w;
  }
  return Object.keys(out).length ? out : null;
}

/** rows of brain_notif_hints_page -> {u: clean hint}. */
export function hintMap(rows) {
  const out = {};
  for (const r of Array.isArray(rows) ? rows : []) {
    if (!r || typeof r.u !== 'string') continue;
    const h = cleanHint(r.h);
    if (h) out[r.u] = h;
  }
  return out;
}

/** The student as rules_v1 sees it with the hint applied (a copy; the input is never changed). */
export function hintedStudent(s, h) {
  if (!h) return s;
  const out = { ...s };
  const chosen = Number.isInteger(s.study_minute) && s.study_minute >= 0;
  if (h.m != null && !chosen) {
    const cur = Number.isInteger(s.study_minute_ema) && s.study_minute_ema >= 0 ? s.study_minute_ema : null;
    out.study_minute_ema = cur == null ? h.m : cur + Math.max(-MOVE_MAX_MIN, Math.min(MOVE_MAX_MIN, h.m - cur));
    // advisor 19 Dec night: a brain minute that falls in a blocked time moves EARLIER first (planner.studyMinute)
    out.study_minute_brain = true;
  }
  if (h.due != null && !(Number.isInteger(s.due) && s.due >= 0)) out.due = h.due;
  return out;
}

const GENTLE_FORM = { streak: 'regular', comeback_q: 'comeback' };

/**
 * brain_v1 planDay: same input as rules_v1 + hints {u: hint}. Same output shape, planner 'brain_v1'.
 * Students without a hint: their rows are exactly rules_v1's.
 */
export function planDay(input, hints = {}) {
  const hs = hints && typeof hints === 'object' ? hints : {};
  const all = Array.isArray(input?.students) ? input.students : [];
  const hinted = new Map();
  const students = all.map((s) => {
    if (!s || typeof s.u !== 'string' || !hs[s.u]) return s;
    const x = hintedStudent(s, hs[s.u]);
    hinted.set(s.u, x);
    return x;
  });
  const out = rulesPlanDay({ ...input, students });
  // never more pushes than rules_v1: a hinted student keeps only rows rules_v1 would also plan (same kind + seq)
  const key = (r) => `${r.u}|${r.kind}|${r.seq}`;
  const base = hinted.size ? new Set(rulesPlanDay(input).rows.map(key)) : null;
  const skips = [...out.skips];
  const rows = [];
  for (const r of out.rows) {
    const h = hs[r.u];
    if (!h) { rows.push(r); continue; }
    if (!base.has(key(r))) { skips.push({ u: r.u, kind: r.kind, reason: 'brain_no_extra' }); continue; }
    let row = r;
    if (h.gentle && r.kind === 'study' && GENTLE_FORM[r.form]) {
      const { params: _drop, ...rest } = r;
      const due = hinted.get(r.u)?.due;
      const keep = GENTLE_FORM[r.form] === 'comeback' && Number.isInteger(due) && due > 0 ? { due } : null;
      row = { ...rest, form: GENTLE_FORM[r.form], ...(keep ? { params: keep } : {}) };
    }
    if (h.w && (r.kind === 'study' || r.kind === 'channels')) row = { ...row, params: { ...(row.params || {}), vw: h.w } };
    rows.push({ ...row, features: { ...(row.features || {}), br: 1, ...(h.gentle ? { gt: 1 } : {}), ...(h.idle != null ? { idle: Math.min(30, h.idle) } : {}) } });
  }
  return { ...out, planner: BRAIN_PLANNER_ID, rows, skips };
}

/** Weights -> shares of the usable variants: every variant keeps >= VARIANT_FLOOR (when <= 10 of them). */
export function variantShares(list, weights) {
  const n = list.length;
  const given = list.map((v) => (typeof weights?.[v.id] === 'number' && weights[v.id] >= 0 ? weights[v.id] : null));
  const known = given.filter((x) => x != null);
  if (!known.length || n === 0) return null;
  const mean = known.reduce((a, b) => a + b, 0) / known.length;
  const raw = given.map((x) => (x == null ? mean : x));
  const total = raw.reduce((a, b) => a + b, 0);
  const norm = total > 0 ? raw.map((x) => x / total) : raw.map(() => 1 / n);
  if (n * VARIANT_FLOOR >= 1) return list.map(() => 1 / n);
  return norm.map((x) => VARIANT_FLOOR + (1 - VARIANT_FLOOR * n) * x);
}

/**
 * brain_v1 chooseVariant: rules_v1's chooseVariant with the student's weights put on the variants rules_v1 may use
 * (same recent-variant ban, same seed). No weights = rules_v1 exactly.
 */
export function chooseVariantBrain(ctx, catalog, weights) {
  if (!weights || typeof weights !== 'object') return chooseVariant(ctx, catalog);
  const list = usableVariants(catalog, ctx.kind, ctx.form, ctx.params || {});
  const shares = variantShares(list, weights);
  if (!shares) return chooseVariant(ctx, catalog);
  const w = new Map(list.map((v, i) => [v.id, Math.max(1, Math.round(shares[i] * 10000))]));
  return chooseVariant(ctx, (Array.isArray(catalog) ? catalog : []).map((v) => (w.has(v.id) ? { ...v, weight: w.get(v.id) } : v)));
}

/** Shadow: what brain_v1 would change compared with rules_v1 (counts only, no user ids). */
export function planDiff(rulesOut, brainOut, hints = {}) {
  const key = (r) => `${r.u}|${r.kind}|${r.seq}`;
  const a = new Map(rulesOut.rows.map((r) => [key(r), r]));
  const b = new Map(brainOut.rows.map((r) => [key(r), r]));
  const d = { hinted: 0, rows: brainOut.rows.length, same: 0, moved: 0, form: 0, weights: 0, added: 0, removed: 0 };
  const us = new Set([...rulesOut.rows, ...brainOut.rows].map((r) => r.u));
  for (const u of us) if (hints[u]) d.hinted++;
  for (const [k, r] of b) {
    const o = a.get(k);
    if (!o) { d.added++; continue; }
    let same = true;
    if (o.minute !== r.minute) { d.moved++; same = false; }
    if (o.form !== r.form) { d.form++; same = false; }
    if (r.params?.vw) { d.weights++; same = false; }
    if (same) d.same++;
  }
  for (const k of a.keys()) if (!b.has(k)) d.removed++;
  return d;
}

/** Adds two diffs (the run keeps one per day). */
export function addDiff(x, y) {
  const out = { ...(x || {}) };
  for (const [k, v] of Object.entries(y || {})) out[k] = (out[k] || 0) + v;
  return out;
}

/** The one line of the 08:00 summary (null = nothing to say: rules_v1 all day). */
export function brainSummaryLine(st) {
  if (!st || !st.mode || st.mode === 'rules_v1') return null;
  const d = st.diff || {};
  const n = (k) => Number(d[k] || 0);
  return `Brain pushes (${st.mode}): ${n('hinted')} students with a hint; ${n('rows')} planned, ${n('same')} same as rules_v1, `
    + `${n('moved')} time moved, ${n('form')} kinder form, ${n('weights')} with variant weights, `
    + `${n('added')} added, ${n('removed')} removed${st.errors ? `; ${st.errors} hint read errors (rules_v1 used)` : ''}`;
}

/**
 * Stage 4: one line about last night's brain job (brain_nightly_summary, SQL 171) for the 08:00 summary.
 * Only a run of `night` (YYYY-MM-DD, today's Algiers date or the day before) gives a line; no run / old run / bad
 * answer = null (= today's summary text exactly). Counts only, no ids.
 */
export function brainNightLine(res, nights) {
  if (!res || typeof res !== 'object' || res.ok !== true || typeof res.line !== 'string') return null;
  const ok = Array.isArray(nights) ? nights : [nights];
  if (!res.night || !ok.includes(String(res.night))) return null;
  const f = res.fields && typeof res.fields === 'object' ? res.fields : {};
  const undo = Number(f.undo || 0) > 0 ? ' (automatic undo ran: check /founder/brain)' : '';
  return `${res.line.slice(0, 160)}${undo}`;
}

export const brain_v1 = { id: BRAIN_PLANNER_ID, planDay, chooseVariant: chooseVariantBrain };
export default brain_v1;
