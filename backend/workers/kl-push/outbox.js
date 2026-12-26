// Notifications V2 Outbox: Durable Object PushOutbox (SQLite-backed class = allowed on the Workers FREE plan;
// wrangler.toml new_sqlite_classes). ONE instance (idFromName('outbox-v1')).
//   - The cron Worker / PushEvents hand over ready messages (enqueue). Nothing is "sent" before FCM said OK:
//     the status goes to Supabase ONLY after the send, in ONE notif_report per flush (fixes F2 "marked sent first").
//   - An alarm sends at most 40 tokens per invocation (F17: 50 subrequests on Free, minus Google + report),
//     then re-arms 1 s later. Night Battle rows wait for their exact millisecond (alarm at due time).
//   - TTL: the message expires 1 h after it was due (Night Battle: before = until the start, start = 300 s).
//   - Temporary FCM errors (429 / 5xx / UNAVAILABLE / INTERNAL): ONE retry 2 s later.
//   - SELF-PROTECTION (protect.js): paused kinds held; budget / spike / failure-rate pause + Telegram alert.
// Storage: the DO key-value API (stored in its SQLite). Keys:
//   q:<due ms, 13 digits>:<n>  one token to send      s:<sid>  per-send aggregate      r:<sid>  result to report
//   b:<day>:<user>  unasked pushes queued today       c:<day>:<kind>  sends of a kind today      m:<name> meta
import { fcmSend, googleAccessToken } from './fcm.js';
import { isPaused, overBudget, expectedDaily, spike, failingKinds, alertText, pausedKey, heldKinds } from './protect.js';
import { makeRpc, sbSelect } from './sb.js';
import { alertOnce } from './autopilot.js';
import { addDays } from './planner.js';
import { SOCIAL_KINDS } from './social.js';

export const MAX_SENDS_PER_RUN = 40;
export const RETRY_DELAY_MS = 2000;
export const TTL_MS = 3600_000;
const pad = (n) => String(Math.max(0, Math.floor(n))).padStart(13, '0');

/** Final status of one send from its aggregate. */
export function finalStatus(a) {
  if (a.ok > 0) return 'sent';
  if (a.held > 0 && a.held + a.expired >= a.total) return 'held';
  if (a.expired > 0 && a.expired >= a.total) return 'expired';
  if (a.skipped > 0 && a.skipped + a.expired >= a.total) return 'skipped';
  return 'failed';
}

/** The notif_report arguments (one call per flush). Kept in one place: NOTIF_V2_INTERFACE.md decides the shape. */
// SQL 153 notif_report(p_results) = {"results": [{sid, status: sent|failed|held|expired|skipped, reason (skipped:
// a-z0-9_, max 40), ok, legacy, variant, error}], "dead": [...]} (NOTIF_V2_INTERFACE.md).
const REASON = /^[a-z0-9_]{1,40}$/;
export const reportArgs = (results, dead) => ({
  p_results: {
    results: results.map((r) => (r.status === 'skipped'
      ? { ...r, reason: REASON.test(String(r.reason || '')) ? r.reason : 'worker' } : r)),
    dead,
  },
});

export class PushOutbox {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.s = ctx.storage;
    this.env = env;
    this.deps = { fetch: (...a) => fetch(...a), now: () => Date.now(), sleep: null };
    this.rpc = (env2, name, body) => makeRpc(this.deps.fetch)(env2, name, body);
  }

  async fetch(request) {
    const b = await request.json();
    if (b.op === 'enqueue') return Response.json(await this.enqueue(b.sends || [], b.opts || {}));
    if (b.op === 'meta_get') return Response.json({ value: (await this.s.get(`m:${b.key}`)) ?? null });
    if (b.op === 'meta_set') { await this.s.put(`m:${b.key}`, b.value); return Response.json({ ok: true }); }
    if (b.op === 'counts') return Response.json(await this.counts(b.day));
    return Response.json({ error: 'bad_op' }, { status: 400 });
  }

  async counts(day) {
    const out = {};
    for (const [k, v] of await this.s.list({ prefix: `c:${day}:` })) out[k.split(':')[2]] = v;
    return out;
  }

  async localPaused() { return (await this.s.get('m:paused')) || []; }

  async pause(kind, type, detail) {
    const p = await this.localPaused();
    if (!p.includes(pausedKey(kind))) { p.push(pausedKey(kind)); await this.s.put('m:paused', p); }
    try { await this.rpc(this.env, SOCIAL_KINDS.includes(kind) ? 'social_hold_kind' : 'notif_hold_kind', { p_kind: kind, p_why: `auto ${type}` }); } catch (e) { console.error('outbox pause', String(e).slice(0, 120)); }
    try { await alertOnce(this.env, this.rpc, `notif_${type}:${kind}`, alertText(type, { kind, ...detail })); } catch { /* never fails a send run */ }
  }

  /**
   * sends: [{sid, u, kind, form, day, test, variant, due_ms, exp_ms, nb_start, in_lobby, items: [{token, legacy, msg}]}]
   * opts: {paused: [...app_config push_paused_kinds], budget: 2, planned: {kind: n}}
   */
  async enqueue(sends, opts = {}) {
    const now = this.deps.now();
    // the founder's release (app_config notif_v2_held) clears the local copy; a new hold is added by this object
    if (opts.paused != null) await this.s.put('m:paused', heldKinds(opts.paused));
    const paused = [...heldKinds(opts.paused), ...(await this.localPaused())];
    const budget = Number.isInteger(opts.budget) ? opts.budget : 2;
    const out = { queued: 0, held: 0 };
    const hold = async (s, reason) => {
      await this.s.put(`r:${s.sid}`, { sid: s.sid, status: 'held', ok: 0, legacy: 0, variant: s.variant || null, error: null, reason });
      out.held++;
    };
    // spike check per kind for this hand-over (tests never count)
    const runCount = {};
    for (const s of sends) if (!s.test) runCount[s.kind] = (runCount[s.kind] || 0) + 1;
    const spiking = new Set();
    for (const [kind, n] of Object.entries(runCount)) {
      const day = sends.find((x) => x.kind === kind).day;
      const today = (await this.s.get(`c:${day}:${kind}`)) || 0;
      const hist = [];
      for (let i = 1; i <= 7; i++) { const v = await this.s.get(`c:${addDays(day, -i)}:${kind}`); if (v != null) hist.push(v); }
      const expected = expectedDaily(kind, opts.planned?.[kind], hist);
      if (!isPaused(paused, kind) && spike(today, n, expected)) {
        spiking.add(kind);
        await this.pause(kind, 'spike', { count: today + n, expected });
      }
    }
    const pausedNow = new Set();
    let n = (await this.s.get('m:n')) || 0;
    for (const s of sends) {
      if (!s.test && (isPaused(paused, s.kind) || spiking.has(s.kind) || pausedNow.has(s.kind))) { await hold(s, 'paused'); continue; }
      const items = (s.items || []).filter((it) => it && it.token && it.msg);
      if (items.length === 0) { await this.s.put(`r:${s.sid}`, { sid: s.sid, status: 'skipped', ok: 0, legacy: 0, variant: s.variant || null, error: null, reason: 'no_token' }); continue; }
      if (!s.test && ['study', 'channels', 'broadcast'].includes(s.kind)) {
        // budget check per student: notif_due gives the user id "u" in every send; without it = unsure = hold
        if (!s.u) { await hold(s, 'no_user'); continue; }
        const bk = `b:${s.day}:${s.u}`;
        const used = (await this.s.get(bk)) || 0;
        if (overBudget(s.kind, false, used, budget)) {
          pausedNow.add(s.kind);
          await this.pause(s.kind, 'budget', {});
          await hold(s, 'budget_bug');
          continue;
        }
        await this.s.put(bk, used + 1);
      }
      if (!s.test) await this.s.put(`c:${s.day}:${s.kind}`, ((await this.s.get(`c:${s.day}:${s.kind}`)) || 0) + 1);
      const due = Math.max(now, Number(s.due_ms) || now);
      const exp = Number(s.exp_ms) || due + TTL_MS;
      await this.s.put(`s:${s.sid}`, { sid: s.sid, u: s.u, kind: s.kind, day: s.day, variant: s.variant || null,
        total: items.length, done: 0, ok: 0, legacy: 0, held: 0, expired: 0, skipped: 0, error: null });
      for (const it of items) {
        n++;
        await this.s.put(`q:${pad(due)}:${n}`, { sid: s.sid, u: s.u, kind: s.kind, day: s.day, test: !!s.test,
          token: it.token, legacy: !!it.legacy, msg: it.msg, exp, attempts: 0, nb_start: !!s.nb_start, in_lobby: !!s.in_lobby });
      }
      out.queued++;
    }
    await this.s.put('m:n', n);
    await this.arm(now);
    return out;
  }

  async arm(now) {
    const first = [...(await this.s.list({ prefix: 'q:', limit: 1 })).keys()][0];
    const pending = (await this.s.list({ prefix: 'r:', limit: 1 })).size > 0;
    let at = null;
    if (first) at = Math.max(Number(first.split(':')[1]), now);
    if (pending) at = at == null ? now : Math.min(at, now);
    if (at != null) await this.s.setAlarm(at);
  }

  async finish(sid, field, extra = {}) {
    const a = await this.s.get(`s:${sid}`);
    if (!a) return;
    a.done++;
    a[field] = (a[field] || 0) + 1;
    if (extra.legacy) a.legacy++;
    if (extra.error && !a.error) a.error = extra.error;
    if (a.done >= a.total) {
      await this.s.put(`r:${sid}`, { sid, status: finalStatus(a), ok: a.ok, legacy: a.legacy, variant: a.variant,
        error: a.ok > 0 ? null : a.error, reason: extra.reason || null });
      await this.s.delete(`s:${sid}`);
    } else await this.s.put(`s:${sid}`, a);
  }

  /** Decision 6, re-checked at the exact start (SQL checks it when it hands the row out, 10 min early): the
   * students whose 10-min push was opened. One read by the service key. On a read error: none (start push sent).
   * "Already in the lobby" is done in SQL (app event nb_lobby -> the start row ends skipped/in_lobby). */
  async nbOpened(items) {
    const users = [...new Set(items.map((i) => i.u).filter((u) => /^[0-9a-f-]{36}$/i.test(String(u))))];
    if (!users.length) return new Set();
    try {
      const rows = await sbSelect(this.env, 'kl_notif_sends',
        `select=user_id&kind=eq.nb&seq=eq.1&day=eq.${items[0].day}&opened_at=not.is.null&user_id=in.(${users.join(',')})`, this.deps.fetch);
      return new Set((rows || []).map((r) => r.user_id));
    } catch { return new Set(); }
  }

  async alarm() {
    const now = this.deps.now();
    const list = await this.s.list({ prefix: 'q:', limit: 200 });
    const due = [];
    for (const [k, v] of list) {
      if (Number(k.split(':')[1]) > now) break;
      due.push([k, v]);
    }
    const paused = await this.localPaused();
    const stats = {};
    let sends = 0;
    let sa = null;
    let access = null;
    const dead = (await this.s.get('m:dead')) || [];
    const nbItems = due.filter(([, v]) => v.nb_start).map(([, v]) => v);
    const opened = nbItems.length ? await this.nbOpened(nbItems) : new Set();
    for (const [k, it] of due) {
      if (now > it.exp) { await this.s.delete(k); await this.finish(it.sid, 'expired', { reason: 'ttl' }); continue; }
      if (!it.test && isPaused(paused, it.kind)) { await this.s.delete(k); await this.finish(it.sid, 'held', { reason: 'paused' }); continue; }
      if (it.nb_start && (it.in_lobby || opened.has(it.u))) { await this.s.delete(k); await this.finish(it.sid, 'skipped', { reason: 'nb_before_opened' }); continue; }
      if (sends >= MAX_SENDS_PER_RUN) break;
      if (!sa) {
        try {
          sa = JSON.parse(this.env.FCM_SA);
          access = await googleAccessToken(sa, this.deps.fetch);
        } catch (e) {
          console.error('outbox google', String(e).slice(0, 80));
          await this.s.setAlarm(now + 60_000); // nothing sent, nothing lost: try again in a minute
          return;
        }
      }
      sends++;
      const r = await fcmSend(sa, access, it.msg, this.deps.fetch);
      const st = (stats[it.kind] ||= { sends: 0, failed: 0, dead: 0 });
      if (!it.test) st.sends++;
      await this.s.delete(k);
      if (r.ok) { await this.finish(it.sid, 'ok', { legacy: it.legacy }); continue; }
      if (r.temporary && it.attempts === 0) {
        await this.s.put(`q:${pad(now + RETRY_DELAY_MS)}:${k.split(':')[2]}r`, { ...it, attempts: 1 });
        continue;
      }
      if (!it.test) { if (r.dead) st.dead++; else st.failed++; }
      if (r.dead) dead.push(it.token);
      await this.finish(it.sid, 'failed', { error: r.error });
    }
    if (dead.length) await this.s.put('m:dead', dead.slice(-2000));
    for (const kind of failingKinds(stats)) {
      await this.pause(kind, 'fail_rate', { failed: stats[kind].failed, sends: stats[kind].sends - stats[kind].dead });
      const p = await this.localPaused();
      for (const [k, it] of await this.s.list({ prefix: 'q:', limit: 1000 })) {
        if (!it.test && isPaused(p, it.kind)) { await this.s.delete(k); await this.finish(it.sid, 'held', { reason: 'paused' }); }
      }
    }
    await this.flush(now);
  }

  /** ONE notif_report for every finished send + the dead tokens. A failed report is kept and retried. */
  async flush(now) {
    const results = [];
    const keys = [];
    for (const [k, v] of await this.s.list({ prefix: 'r:', limit: 500 })) { results.push(v); keys.push(k); }
    const dead = (await this.s.get('m:dead')) || [];
    if (results.length || dead.length) {
      try {
        await this.rpc(this.env, 'notif_report', reportArgs(results, dead));
        for (let i = 0; i < keys.length; i += 128) await this.s.delete(keys.slice(i, i + 128));
        await this.s.delete('m:dead');
      } catch (e) {
        console.error('outbox report', String(e).slice(0, 120));
        await this.s.setAlarm(now + 60_000);
        return;
      }
    }
    const first = [...(await this.s.list({ prefix: 'q:', limit: 1 })).keys()][0];
    if (first) await this.s.setAlarm(Math.max(Number(first.split(':')[1]), now + 1000));
  }
}
