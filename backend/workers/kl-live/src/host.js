// LiveHost: one per game. Owns the clock (alarms), the questions + answers (server only), every score, ranks,
// % per option, top lists, wilaya battle. Talks to the LiveShards by RPC. Writes results to R2 + ONE Supabase call.
import { DurableObject } from 'cloudflare:workers';
import {
  ROUND_MULT, GRACE_MS, HALF_RTT_CAP_MS, SHOW_COUNT_MIN, assignRanks, betterThanPct, buildTimeline, divisionGamePoints,
  figuresOf, neighbours, pointsParts, revealDist, showCount, wilayaBattle,
} from './scoring.js';
import { nbReminderDue, sendNbReminder } from './nb_push.js';
import { armStatus } from './schedule.js';
import { sbSecret, serviceHeaders } from './sb_key.js';

const LOBBY_OPEN_MS = 10 * 60 * 1000;
const LOBBY_TICK_MS = 2000;
const REACT_TICK_MS = 1000;
const CHUNK = 500;

export class LiveHost extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.game = null; this.tl = null; this.step = 0; this.players = new Map();
    this.shardN = {}; this.reacts = {}; this.lastReactAt = 0; this.lastLobbyAt = 0;
    this.cur = null; this.lastReveal = null; this.lastTop = null; this.prevRank = new Map(); this.ended = null;
    ctx.blockConcurrencyWhile(async () => {
      const meta = await ctx.storage.get('meta');
      if (!meta) return;
      this.game = meta.game; this.tl = meta.tl; this.step = meta.step || 0; this.nbSent = !!meta.nbSent;
      const n = meta.chunks || 0;
      for (let c = 0; c < n; c++) {
        const rows = (await ctx.storage.get(`p:${c}`)) || [];
        for (const p of rows) this.players.set(p.uid, p);
      }
      if (meta.ended) this.ended = { common: meta.ended, me: this.finalRows(assignRanks(this.players.values())) };
      this.rebuildCur();
    });
  }

  // ---------- admin ----------
  async arm(game) {
    if (!game?.id || !Array.isArray(game.questions) || !game.questions.length) return { error: 'bad_game' };
    if (this.game && this.step > 0 && !this.ended) return { error: 'running' };
    this.game = game; this.tl = buildTimeline(game); this.step = 0; this.players = new Map(); this.ended = null;
    this.cur = null; this.lastReveal = null; this.lastTop = null; this.prevRank = new Map(); this.nbSent = false;
    await this.ctx.storage.deleteAll();
    await this.saveMeta(0);
    await this.ctx.storage.setAlarm(Math.max(Date.now() + 100, game.starts_at - LOBBY_OPEN_MS));
    return { ok: true, starts_at: game.starts_at, ends_at: this.tl[this.tl.length - 1].at, steps: this.tl.length };
  }

  async status() {
    return armStatus(this.game, this.step, this.tl, this.players.size, this.connected(), this.ended);
  }

  // ---------- shards ----------
  async join(p) {
    if (!this.game) return { error: 'no_game' };
    const now = Date.now();
    if (now < this.game.starts_at - LOBBY_OPEN_MS) return { error: 'not_open' };
    let me = this.players.get(p.u);
    if (this.ended) {
      return { msgs: [this.hello(now), me ? { ...this.ended.common, me: this.ended.me[p.u] } : this.ended.common] };
    }
    if (!me) {
      if (this.lateClosed()) return { error: 'closed' };
      me = { uid: p.u, name: p.name, avatar: p.avatar, wilaya: p.w, k: p.k, score: 0, correct: 0, totalMs: 0,
        streak: 0, ans: {}, rounds: {}, missed: [], golden: false, rank: null };
      this.players.set(p.u, me);
    } else {
      me.k = p.k; // may have moved shard if shard count changed (same hash -> same shard normally)
    }
    return { msgs: this.snapshot(me, now) };
  }

  async answers({ k, batch, reacts, n }) {
    this.shardN[k] = n;
    for (const [e, c] of Object.entries(reacts || {})) this.reacts[e] = (this.reacts[e] || 0) + c;
    const cur = this.cur;
    if (!cur || cur.revealed) return { ok: true };
    const nOpts = this.game.questions[cur.i]?.opts?.length || 4;
    for (const a of batch) {
      if (a.i !== cur.i || a.c >= nOpts) continue;
      const p = this.players.get(a.u);
      if (!p || p.ans[a.i]) continue;
      const half = Math.min(HALF_RTT_CAP_MS, Math.max(0, a.h || 0));
      if (a.r > cur.t_close + GRACE_MS + half) continue; // late
      const elapsed = Math.min(cur.ans_ms, Math.max(0, a.r - half - cur.t_open));
      p.ans[a.i] = { c: a.c, ms: elapsed };
    }
    return { ok: true };
  }

  // ---------- clock ----------
  async alarm() {
    if (!this.game) return;
    if (this.ended) {
      if (await this.ctx.storage.get('results_pending')) {
        const list = assignRanks(this.players.values());
        await this.publishResults(list, wilayaBattle(list));
      }
      return;
    }
    const now = Date.now();
    // Night Battle reminder backup: ONE FCM data message to the game's topic when the lobby opens (nb_push.js).
    if (nbReminderDue(this.game, now, LOBBY_OPEN_MS, this.nbSent)) {
      this.nbSent = true;
      await this.saveMeta();
      const r = await sendNbReminder(this.env, this.game);
      console.log('nb reminder', r.sent ? `sent ${r.topic}` : `not sent: ${r.reason}`);
    }
    while (this.step < this.tl.length && this.tl[this.step].at <= now + 5) {
      const s = this.tl[this.step];
      this.step++;
      await this.runStep(s);
      if (this.ended) break;
    }
    if (this.ended) { await this.saveMeta(); return; }
    // ticks: lobby count (before start) and reactions (during the game)
    if (now < this.game.starts_at) {
      if (now - this.lastLobbyAt >= LOBBY_TICK_MS - 50) { this.lastLobbyAt = now; await this.broadcast(this.lobbyMsg(now)); }
    } else if (Object.keys(this.reacts).length && now - this.lastReactAt >= REACT_TICK_MS - 50) {
      this.lastReactAt = now;
      const counts = this.reacts; this.reacts = {};
      await this.broadcast({ v: 1, t: 'react', counts });
    }
    await this.ctx.storage.put('meta', { ...(await this.ctx.storage.get('meta')), step: this.step });
    const nextStep = this.tl[this.step]?.at ?? Infinity;
    const tick = now < this.game.starts_at ? now + LOBBY_TICK_MS : now + REACT_TICK_MS;
    await this.ctx.storage.setAlarm(Math.max(Date.now() + 20, Math.min(nextStep, tick)));
  }

  async runStep(s) {
    const g = this.game;
    if (s.type === 'round') {
      await this.broadcast({ v: 1, t: 'round', name: s.round, mult: ROUND_MULT[s.round] || 1 });
    } else if (s.type === 'q') {
      const q = g.questions[s.i];
      this.cur = { ...s, revealed: false };
      await this.broadcast(this.qMsg(s, q));
    } else if (s.type === 'reveal') {
      await this.reveal(s.i);
    } else if (s.type === 'ranks') {
      await this.broadcast(this.lastTop);
    } else if (s.type === 'end') {
      await this.finish();
    }
  }

  qMsg(s, q) {
    return { v: 1, t: 'q', i: s.i, n: this.game.questions.length, round: q.round, kind: q.kind, text: q.text,
      opts: q.opts, read_ms: s.read_ms, ans_ms: s.ans_ms, t_open: s.t_open, fig: q.fig || null,
      bac: q.bac_year || null };
  }

  async reveal(i) {
    const q = this.game.questions[i];
    const cur = this.cur;
    cur.revealed = true;
    const mult = ROUND_MULT[q.round] || 1;
    const dist = q.opts.map(() => 0);
    let answered = 0; let right = 0;
    for (const p of this.players.values()) {
      const a = p.ans[i];
      let ok = 0; let pts = 0; let speed = 0;
      if (a) {
        dist[a.c]++; answered++;
        if (a.c === q.correct) {
          ok = 1; right++;
          ({ total: pts, speed } = pointsParts({ correct: true, mult, ansMs: cur.ans_ms, elapsedMs: a.ms,
            streakBefore: p.streak }));
          p.streak++; p.correct++;
          if (q.round === 'golden') p.golden = true;
        } else { p.streak = 0; p.missed.push(i); }
        p.totalMs += a.ms;
      } else {
        ok = -1; p.streak = 0; p.missed.push(i); p.totalMs += cur.ans_ms;
      }
      p.score += pts;
      p.rounds[q.round] = (p.rounds[q.round] || 0) + pts;
      p.last = [ok, pts, speed];
    }
    const list = assignRanks(this.players.values());
    const n = list.length;
    const total = Math.max(1, n);
    const perShard = {};
    // me = [ok, pts, score, rank, delta, streak, speed bonus, above name, points to pass them, below name, lead]
    list.forEach((p, idx) => {
      const prev = this.prevRank.get(p.uid);
      const delta = prev ? prev - p.rank : 0;
      this.prevRank.set(p.uid, p.rank);
      p.row = [p.last[0], p.last[1], p.score, p.rank, delta, p.streak, p.last[2] || 0, ...neighbours(list, idx)];
      (perShard[p.k] ||= {})[p.uid] = p.row;
    });
    // n = the REAL number of players, only from SHOW_COUNT_MIN up (else null: the app shows no count)
    this.lastReveal = { v: 1, t: 'reveal', i, correct: q.correct, dist: revealDist(dist, q.opts.length, total),
      right: Math.round((right / total) * 100), n: showCount(n) };
    const top = list.slice(0, 10).map((p) => ({ n: p.name, a: p.avatar, s: p.score }));
    this.lastTop = { v: 1, t: 'top', i, top10: top, top5: top.slice(0, 5), n: showCount(n),
      t10: list[Math.min(9, n - 1)]?.score ?? 0 };
    await this.broadcast(this.lastReveal, perShard);
    await this.savePlayers();
  }

  async finish() {
    const g = this.game;
    const list = assignRanks(this.players.values());
    const n = list.length;
    const me = this.finalRows(list);
    const perShard = {};
    for (const p of list) (perShard[p.k] ||= {})[p.uid] = me[p.uid];
    const top50 = list.slice(0, 50).map((p) => ({ r: p.rank, n: p.name, a: p.avatar, s: p.score }));
    const wil = wilayaBattle(list);
    const common = { v: 1, t: 'end', podium: top50.slice(0, 3), top50, wilayas: wil.slice(0, 5), n: showCount(n),
      next: g.next || null };
    this.ended = { common, me };
    await this.broadcast(common, perShard);
    await this.saveMeta();
    await this.savePlayers();
    await this.ctx.storage.put('results_pending', true);
    await this.publishResults(list, wil);
    try {
      const league = this.env.LEAGUE.get(this.env.LEAGUE.idFromName(g.id.startsWith('test-') ? 'test' : (g.stream || 'se')));
      await league.applyGame({ ts: g.starts_at, rows: list.map((p) => ({ u: p.uid, name: p.name, avatar: p.avatar,
        rank: p.rank, n, correct: p.correct, ms: p.totalMs, golden: p.golden })) });
    } catch (e) { console.log('league applyGame failed', String(e)); }
  }

  async publishResults(list, wil) {
    const g = this.game;
    const n = list.length;
    const results = {
      game_id: g.id, subject: g.subject, starts_at: g.starts_at, n,
      questions: g.questions.map((q) => ({ id: q.id, round: q.round, text: q.text, opts: q.opts, correct: q.correct,
        ref: q.ref || null, bac: q.bac_year || null, sol: q.sol || '', fig: q.fig || null })),
      rows: Object.fromEntries(list.map((p) => [p.uid, { r: p.rank, s: p.score, c: p.correct, gd: p.golden,
        rd: p.rounds, m: p.missed, ms: p.totalMs }])),
      top50: this.ended.common.top50, wilayas: wil,
    };
    try {
      if (this.env.PRIVATE) {
        await this.env.PRIVATE.put(`live/results/${g.id}.json`, JSON.stringify(results),
          { httpMetadata: { contentType: 'application/json' } });
      }
      if (this.env.CONTENT) {
        await this.env.CONTENT.put(`live/last.json`, JSON.stringify({ game_id: g.id, subject: g.subject,
          starts_at: g.starts_at, n, podium: results.top50.slice(0, 3), top50: results.top50, wilayas: wil.slice(0, 10) }),
        { httpMetadata: { contentType: 'application/json', cacheControl: 'public, max-age=60' } });
      }
      if (this.env.SB_URL && sbSecret(this.env) && !g.id.startsWith('test-')) {
        const rows = list.map((p) => ({ u: p.uid, s: p.score, r: p.rank, c: p.correct, gd: p.golden }));
        const r = await fetch(`${this.env.SB_URL}/rest/v1/rpc/live_finish`, {
          method: 'POST',
          headers: serviceHeaders(this.env, { 'content-type': 'application/json' }),
          body: JSON.stringify({ p_game_id: g.id, p_n: n, p_rows: rows }),
        });
        if (!r.ok) throw new Error('live_finish ' + r.status + ' ' + (await r.text()).slice(0, 200));
      }
      await this.ctx.storage.delete('results_pending');
    } catch (e) {
      console.log('publishResults failed, retry in 60 s', String(e));
      this.retryAt = Date.now() + 60000;
      await this.ctx.storage.setAlarm(this.retryAt);
    }
  }

  // ---------- helpers ----------
  finalRows(list) {
    const n = list.length;
    const me = {};
    for (const p of list) {
      // league = the division points LeagueDO.applyGame adds for this game (same pure rule)
      me[p.uid] = { rank: p.rank, score: p.score, pct: betterThanPct(p.rank, n), correct: p.correct,
        golden: p.golden, rounds: p.rounds,
        league: divisionGamePoints({ rank: p.rank, n, finished: true, goldenOk: p.golden, prepDone: false }) };
    }
    return me;
  }

  lateClosed() {
    const goldenIdx = this.game.questions.findIndex((q) => q.round === 'golden');
    if (goldenIdx < 0) return false;
    return this.cur && this.cur.i >= goldenIdx;
  }

  connected() { return Object.values(this.shardN).reduce((s, x) => s + x, 0); }

  hello(now) {
    return { v: 1, t: 'hello', clock: now, starts: this.game.starts_at, id: this.game.id, subject: this.game.subject,
      n: this.game.questions.length, golden: this.game.golden_teaser || null, figs: figuresOf(this.game) };
  }

  lobbyMsg(now) {
    const c = this.connected();
    return { v: 1, t: 'lobby', n: c >= SHOW_COUNT_MIN ? c : null, starts: this.game.starts_at, clock: now };
  }

  snapshot(me, now) {
    const msgs = [this.hello(now)];
    if (now < this.game.starts_at || !this.cur) { msgs.push(this.lobbyMsg(now)); return msgs; }
    const s = this.cur;
    const q = this.game.questions[s.i];
    msgs.push({ ...this.qMsg(s, q), snap: 1, answered: me.ans[s.i] ? me.ans[s.i].c : null });
    if (s.revealed && this.lastReveal) {
      msgs.push({ ...this.lastReveal, snap: 1, me: me.row || [me.ans[s.i] ? (me.ans[s.i].c === q.correct ? 1 : 0) : -1,
        me.last?.[1] || 0, me.score, me.rank, 0, me.streak, 0, null, null, null, null] });
      if (this.lastTop) msgs.push(this.lastTop);
    }
    return msgs;
  }

  rebuildCur() {
    if (!this.tl) return;
    for (let j = this.step - 1; j >= 0; j--) {
      const s = this.tl[j];
      if (s.type === 'q') { this.cur = { ...s, revealed: this.tl.slice(j, this.step).some((x) => x.type === 'reveal') }; break; }
    }
  }

  shardCount() { return this.game?.shards || Math.max(1, Number(this.env.SHARDS || 4)); }

  async broadcast(common, perShard) {
    common.ts = Date.now();
    const n = this.shardCount();
    const jobs = [];
    for (let k = 0; k < n; k++) {
      const stub = this.env.LIVE_SHARD.get(this.env.LIVE_SHARD.idFromName(`${this.game.id}:${k}`));
      jobs.push(stub.push(common, perShard ? (perShard[k] || {}) : null).catch((e) => console.log('push fail', k, String(e))));
    }
    await Promise.all(jobs);
  }

  async saveMeta(chunks) {
    const old = (await this.ctx.storage.get('meta')) || {};
    await this.ctx.storage.put('meta', { game: this.game, tl: this.tl, step: this.step, ended: this.ended?.common || null,
      chunks: chunks ?? old.chunks ?? 0, nbSent: !!this.nbSent });
  }

  async savePlayers() {
    const rows = [...this.players.values()];
    const chunks = Math.ceil(rows.length / CHUNK);
    const entries = {};
    for (let c = 0; c < chunks; c++) entries[`p:${c}`] = rows.slice(c * CHUNK, (c + 1) * CHUNK);
    for (const [key, val] of Object.entries(entries)) await this.ctx.storage.put(key, val);
    await this.saveMeta(chunks);
  }
}
