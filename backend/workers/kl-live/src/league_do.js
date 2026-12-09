// LeagueDO: one instance per stream ("se"). Keeps divisions, weekly groups and seasons in SQLite (DO storage).
// LiveHost calls applyGame() after each game; the Monday cron calls rollover(); the app reads me() via the Worker.
// Supabase: ONE batch call per week (live_week_finish) with division per user + season results.
import { DurableObject } from 'cloudflare:workers';
import { DIVS, weekOf, makeGroups, settleGroup, seasonReset, higher, moveCounts, GROUP_MAX } from './league.js';
import { divisionGamePoints } from './scoring.js';
import { sbSecret, serviceHeaders } from './sb_key.js';

export class LeagueDO extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.sql = ctx.storage.sql;
    this.sql.exec(`
      CREATE TABLE IF NOT EXISTS users (uid TEXT PRIMARY KEY, div TEXT NOT NULL DEFAULT 'bronze', best TEXT NOT NULL DEFAULT 'bronze',
        name TEXT, avatar TEXT, last_move INTEGER DEFAULT 0, last_week TEXT, season_best TEXT DEFAULT 'bronze');
      CREATE TABLE IF NOT EXISTS groups (week TEXT, gid INTEGER, div TEXT, PRIMARY KEY (week, gid));
      CREATE TABLE IF NOT EXISTS members (week TEXT, uid TEXT, gid INTEGER, div TEXT, pts INTEGER DEFAULT 0,
        correct INTEGER DEFAULT 0, ms INTEGER DEFAULT 0, games INTEGER DEFAULT 0, golden INTEGER DEFAULT 0,
        PRIMARY KEY (week, uid));
      CREATE INDEX IF NOT EXISTS members_group ON members (week, gid);
      CREATE TABLE IF NOT EXISTS kv (k TEXT PRIMARY KEY, v TEXT);
      CREATE TABLE IF NOT EXISTS season_results (season TEXT, uid TEXT, div TEXT, PRIMARY KEY (season, uid));
    `);
  }

  get(k) { const r = this.sql.exec('SELECT v FROM kv WHERE k = ?', k).toArray()[0]; return r ? JSON.parse(r.v) : null; }
  set(k, v) { this.sql.exec('INSERT INTO kv (k, v) VALUES (?, ?) ON CONFLICT(k) DO UPDATE SET v = excluded.v', k, JSON.stringify(v)); }

  // seasons: [{ id, name, start, end, reset }] (ms). reset=false for the Bac Championship / last season.
  async setSeasons(seasons) { this.set('seasons', seasons); return { ok: true, n: seasons.length }; }

  seasonAt(ts) { return (this.get('seasons') || []).find((s) => ts >= s.start && ts < s.end) || null; }

  user(uid) {
    return this.sql.exec('SELECT * FROM users WHERE uid = ?', uid).toArray()[0] || null;
  }

  place(week, uid, div) {
    const open = this.sql.exec(
      `SELECT g.gid, COUNT(m.uid) AS n FROM groups g LEFT JOIN members m ON m.week = g.week AND m.gid = g.gid
       WHERE g.week = ? AND g.div = ? GROUP BY g.gid HAVING n < ? ORDER BY n ASC LIMIT 1`, week, div, GROUP_MAX).toArray()[0];
    let gid = open?.gid;
    if (gid === undefined) {
      gid = (this.sql.exec('SELECT COALESCE(MAX(gid), -1) + 1 AS g FROM groups WHERE week = ?', week).toArray()[0].g);
      this.sql.exec('INSERT INTO groups (week, gid, div) VALUES (?, ?, ?)', week, gid, div);
    }
    this.sql.exec('INSERT INTO members (week, uid, gid, div) VALUES (?, ?, ?, ?)', week, uid, gid, div);
  }

  // rows: [{ u, name, avatar, rank, n, correct, ms, golden, prep }] from one finished game.
  async applyGame({ ts, rows }) {
    const week = weekOf(ts).id;
    this.ctx.storage.transactionSync(() => {
      for (const r of rows) {
        this.sql.exec(`INSERT INTO users (uid, name, avatar) VALUES (?, ?, ?)
          ON CONFLICT(uid) DO UPDATE SET name = excluded.name, avatar = excluded.avatar`, r.u, r.name, r.avatar);
        const u = this.user(r.u);
        if (!this.sql.exec('SELECT 1 FROM members WHERE week = ? AND uid = ?', week, r.u).toArray().length) this.place(week, r.u, u.div);
        const pts = divisionGamePoints({ rank: r.rank, n: r.n, finished: true, goldenOk: !!r.golden, prepDone: !!r.prep });
        this.sql.exec(`UPDATE members SET pts = pts + ?, correct = correct + ?, ms = ms + ?, games = games + 1,
          golden = golden + ? WHERE week = ? AND uid = ?`, pts, r.correct, r.ms, r.golden ? 1 : 0, week, r.u);
      }
    });
    return { ok: true, week, rows: rows.length };
  }

  // Monday 00:00 Algiers. Settles last week, applies season end, builds this week's groups. Idempotent per week.
  async rollover(ts = Date.now()) {
    const now = weekOf(ts);
    const prev = weekOf(now.start - 1);
    if (this.get('last_rollover') === now.id) return { skipped: true, week: now.id };
    const out = { week: now.id, settled: 0, promoted: 0, demoted: 0, active: 0, groups: 0, season_closed: null };
    const changes = [];
    this.ctx.storage.transactionSync(() => {
      const gids = this.sql.exec('SELECT gid FROM groups WHERE week = ?', prev.id).toArray();
      const active = [];
      for (const { gid } of gids) {
        const rows = this.sql.exec('SELECT * FROM members WHERE week = ? AND gid = ?', prev.id, gid).toArray();
        for (const r of settleGroup(rows)) {
          const u = this.user(r.uid);
          const best = higher(u.best, r.newDiv);
          const seasonBest = higher(u.season_best || 'bronze', r.newDiv);
          this.sql.exec('UPDATE users SET div = ?, best = ?, season_best = ?, last_move = ?, last_week = ? WHERE uid = ?',
            r.newDiv, best, seasonBest, r.move, prev.id, r.uid);
          out.settled++; if (r.move > 0) out.promoted++; if (r.move < 0) out.demoted++;
          if (r.games > 0) active.push(r.uid);
          changes.push({ u: r.uid, div: r.newDiv, best, move: r.move });
        }
      }
      // season end: the season that contained last week ended before this Monday
      const closed = this.seasonAt(prev.start + 86400000);
      if (closed && now.start >= closed.end) {
        out.season_closed = closed.id;
        for (const u of this.sql.exec('SELECT uid, div FROM users').toArray()) {
          this.sql.exec('INSERT OR REPLACE INTO season_results (season, uid, div) VALUES (?, ?, ?)', closed.id, u.uid, u.div);
        }
        if (closed.reset !== false) {
          for (const u of this.sql.exec('SELECT uid, div FROM users').toArray()) {
            this.sql.exec("UPDATE users SET div = ?, season_best = 'bronze' WHERE uid = ?", seasonReset(u.div), u.uid);
          }
        }
      }
      // this week's groups from last week's active players (others are placed when they play again)
      const players = active.map((uid) => ({ uid, div: this.user(uid).div }));
      for (const g of makeGroups(players)) {
        const gid = this.sql.exec('SELECT COALESCE(MAX(gid), -1) + 1 AS g FROM groups WHERE week = ?', now.id).toArray()[0].g;
        this.sql.exec('INSERT INTO groups (week, gid, div) VALUES (?, ?, ?)', now.id, gid, g.div);
        for (const uid of g.members) {
          this.sql.exec('INSERT OR IGNORE INTO members (week, uid, gid, div) VALUES (?, ?, ?, ?)', now.id, uid, gid, this.user(uid).div);
        }
        out.groups++;
      }
      out.active = active.length;
      // keep 8 weeks of groups
      const old = weekOf(now.start - 8 * 7 * 86400000).id;
      this.sql.exec('DELETE FROM members WHERE week < ?', old);
      this.sql.exec('DELETE FROM groups WHERE week < ?', old);
      this.set('last_rollover', now.id);
    });
    await this.pushToSupabase(prev.id, changes, out.season_closed);
    return out;
  }

  async pushToSupabase(week, changes, seasonClosed) {
    if (!this.env.SB_URL || !sbSecret(this.env) || this.ctx.id.name === 'test' || !changes.length) return;
    const seasonRows = seasonClosed
      ? this.sql.exec('SELECT uid AS u, div FROM season_results WHERE season = ?', seasonClosed).toArray() : [];
    const r = await fetch(`${this.env.SB_URL}/rest/v1/rpc/live_week_finish`, {
      method: 'POST', headers: serviceHeaders(this.env, { 'content-type': 'application/json' }),
      body: JSON.stringify({ p_week: week, p_rows: changes, p_season: seasonClosed, p_season_rows: seasonRows }),
    });
    if (!r.ok) {
      console.log('live_week_finish failed', r.status, (await r.text()).slice(0, 200));
      this.set('pending_week_push', { week, changes, seasonClosed });
    }
  }

  // What the Live home shows: my division, my group board, zones, week end, season progress, Monday animation.
  async me(uid, ts = Date.now()) {
    const w = weekOf(ts);
    const u = this.user(uid);
    const season = this.seasonAt(ts);
    const base = {
      div: u?.div || 'bronze', best: u?.best || 'bronze', week_ends: w.end,
      season: season ? { id: season.id, name: season.name, week: Math.floor((w.start - weekOf(season.start).start) / 604800000) + 1,
        weeks: Math.round((season.end - weekOf(season.start).start) / 604800000), ends: season.end } : null,
      last_move: u && u.last_week === weekOf(w.start - 1).id ? u.last_move : null,
    };
    const m = this.sql.exec('SELECT gid FROM members WHERE week = ? AND uid = ?', w.id, uid).toArray()[0];
    if (!m) return { ...base, group: null };
    const rows = this.sql.exec(`SELECT m.uid, m.pts, m.correct, m.ms, m.games, m.div, u.name, u.avatar FROM members m
      JOIN users u ON u.uid = m.uid WHERE m.week = ? AND m.gid = ?`, w.id, m.gid).toArray();
    const settled = settleGroup(rows);
    const { up, down } = moveCounts(rows.length);
    return { ...base, group: {
      up, down, size: rows.length,
      rows: settled.map((r) => ({ p: r.pos, n: r.name, a: r.avatar, s: r.pts, me: r.uid === uid ? 1 : undefined })),
      my_pos: settled.find((r) => r.uid === uid)?.pos,
    } };
  }

  async stats() {
    const by = this.sql.exec('SELECT div, COUNT(*) AS n FROM users GROUP BY div').toArray();
    return { users: Object.fromEntries(DIVS.map((d) => [d, by.find((x) => x.div === d)?.n || 0])),
      last_rollover: this.get('last_rollover'), seasons: this.get('seasons') };
  }
}
