// Notifications V2 events (no cron): kl-challenge -> service binding PUSH (entrypoint PushEvents, entry.js) ->
// challengeFinished(). Reachable ONLY through the service binding: PushEvents is a named entrypoint, the public
// fetch() of kl-push never calls this. Usernames only (no ids of the friend, no names, no wilaya).
// notif_event_commit (SQL) applies the rules: switch Challenges, max 3 single a day then one grouped push,
// quiet time -> held to the next allowed minute (max 12 h, then expired). It returns the sends due now.
import { readConfig, buildSend, outbox } from './v2.js';
import { makeRpc } from './sb.js';
import { reportArgs } from './outbox.js';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const CODE = /^[A-HJ-NP-Z2-9]{6}$/;
const USERNAME = /^[A-Za-z0-9_.]{2,30}$/;
const int = (v, max = 1000) => Number.isInteger(v) && v >= 0 && v <= max;

/** A clean event, or null (then nothing happens). */
export function cleanEvent(e) {
  if (!e || !UUID.test(String(e.creator)) || !CODE.test(String(e.code)) || !USERNAME.test(String(e.friend))) return null;
  if (!int(e.their) || !int(e.mine) || !int(e.n) || e.n < 1 || e.their > e.n || e.mine > e.n) return null;
  const at = Number.isFinite(Date.parse(e.at)) ? new Date(e.at).toISOString() : new Date().toISOString();
  return { creator: String(e.creator).toLowerCase(), code: e.code, friend: e.friend, their: e.their, mine: e.mine, n: e.n, at };
}

/** Never throws (a push problem must never break the challenge answer). */
export async function challengeFinished(env, evt, deps = {}) {
  const fetchImpl = deps.fetch || ((...a) => fetch(...a));
  const rpc = deps.rpc || makeRpc(fetchImpl);
  const e = cleanEvent(evt);
  if (!e) return { ok: false, why: 'bad_event' };
  try {
    const conf = await readConfig(env, fetchImpl);
    if (conf.mode === 'off') return { ok: true, mode: 'off' };
    const r = await rpc(env, 'notif_event_commit', { p_events: [e] });
    const list = Array.isArray(r) ? r : r?.sends || [];
    const nowMs = deps.nowMs || Date.now();
    const hand = [];
    const results = [];
    for (const send of list) {
      const b = buildSend(send, nowMs, conf.cfg);
      if (b.result) results.push(b.result);
      else if (conf.mode === 'shadow' && !b.send.test) results.push({ sid: send.sid, status: 'held', reason: 'shadow', variant: b.send.variant });
      else hand.push(b.send);
    }
    if (results.length) await rpc(env, 'notif_report', reportArgs(results, []));
    const box = deps.outbox || outbox(env);
    if (hand.length && box) await box.enqueue(hand, { paused: conf.paused, budget: conf.cfg.budget || 2 });
    return { ok: true, mode: conf.mode, sends: hand.length };
  } catch (err) {
    console.error('kl-push events', String(err).slice(0, 160));
    return { ok: false, why: 'server' };
  }
}
