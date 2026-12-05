// LiveShard: holds up to ~1000 player sockets of one game (WebSocket Hibernation API).
// Receives answers/reactions, forwards them to LiveHost in batches every 200 ms, fans out host broadcasts.
import { DurableObject } from 'cloudflare:workers';
import { verifyUser, getPlayer } from './auth.js';
import { HALF_RTT_CAP_MS } from './scoring.js';

const FLUSH_MS = 150;
const EMOJIS = new Set(['🔥', '👏', '😳', '💪', '😂', '❤️']);

export class LiveShard extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    this.pending = [];
    this.reacts = {};
    this.flushTimer = null;
    this.dirtyCount = false;
  }

  async fetch(request) {
    if (request.headers.get('Upgrade') !== 'websocket') return new Response('expected websocket', { status: 426 });
    const url = new URL(request.url);
    const u = url.searchParams.get('u') || '';
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    this.ctx.acceptWebSocket(server, [u]);
    this.g = url.searchParams.get('g'); this.k = Number(url.searchParams.get('k') || 0);
    server.serializeAttachment({
      u, g: url.searchParams.get('g'), k: Number(url.searchParams.get('k') || 0),
      joined: false, half: 0, sp: 0, lr: 0,
    });
    return new Response(null, { status: 101, webSocket: client });
  }

  host(g) {
    return this.env.LIVE_HOST.get(this.env.LIVE_HOST.idFromName(g));
  }

  send(ws, obj) {
    try { ws.send(typeof obj === 'string' ? obj : JSON.stringify(obj)); } catch (_) { /* closed */ }
  }

  async webSocketMessage(ws, raw) {
    let m;
    try { m = JSON.parse(raw); } catch (_) { return; }
    const a = ws.deserializeAttachment();
    this.g = a.g; this.k = a.k;
    switch (m.t) {
      case 'ping':
        this.send(ws, { v: 1, t: 'pong', c: m.c, s: Date.now() });
        return;
      case 'spr': // echo of our server ping -> RTT
        if (a.sp) { a.half = Math.min(HALF_RTT_CAP_MS, Math.max(0, (Date.now() - a.sp) / 2)); a.sp = 0; ws.serializeAttachment(a); }
        return;
      case 'join':
        return this.onJoin(ws, a, m);
      case 'ans':
        if (!a.joined || !Number.isInteger(m.i) || !Number.isInteger(m.c) || m.c < 0 || m.c > 3) return;
        this.pending.push({ u: a.u, i: m.i, c: m.c, r: Date.now(), h: a.half });
        this.send(ws, { v: 1, t: 'locked', i: m.i });
        this.schedule();
        return;
      case 'react': {
        if (!a.joined || !EMOJIS.has(m.e)) return;
        const now = Date.now();
        if (now - a.lr < 1000) return;
        a.lr = now; ws.serializeAttachment(a);
        this.reacts[m.e] = (this.reacts[m.e] || 0) + 1;
        this.schedule();
        return;
      }
      default:
    }
  }

  async onJoin(ws, a, m) {
    if (a.joined) return;
    let player;
    try {
      const lt = this.env.LOADTEST_KEY && a.g.startsWith('test-') && m.lt === this.env.LOADTEST_KEY;
      if (lt) {
        player = { ok: true, name: `bot${a.u.slice(-5)}`, avatar: null, wilaya: 1 + (parseInt(a.u.slice(-4), 36) % 58) };
      } else {
        const uid = await verifyUser(m.token, this.env);
        if (!uid || uid !== a.u) { this.send(ws, { v: 1, t: 'err', code: 'auth' }); ws.close(4001, 'auth'); return; }
        player = await getPlayer(uid, this.env);
        if (!player.ok) { this.send(ws, { v: 1, t: 'err', code: 'not_eligible' }); ws.close(4003, 'not_eligible'); return; }
      }
    } catch (e) {
      this.send(ws, { v: 1, t: 'err', code: 'server' }); ws.close(1011, 'server'); return;
    }
    // One socket per user: close older sockets of the same user on this shard.
    for (const other of this.ctx.getWebSockets(a.u)) {
      if (other !== ws) { try { other.close(4000, 'replaced'); } catch (_) { /* */ } }
    }
    const res = await this.host(a.g).join({ u: a.u, name: player.name, avatar: player.avatar, w: player.wilaya, k: a.k });
    if (res.error) { this.send(ws, { v: 1, t: 'err', code: res.error }); ws.close(4004, res.error); return; }
    a.joined = true;
    a.sp = Date.now();
    ws.serializeAttachment(a);
    for (const msg of res.msgs) this.send(ws, msg);
    this.send(ws, { v: 1, t: 'sp' });
    this.dirtyCount = true;
    this.schedule();
  }

  async webSocketClose(ws) { const a = ws.deserializeAttachment(); this.g = a?.g; this.k = a?.k; this.dirtyCount = true; this.schedule(); }
  async webSocketError(ws) { this.dirtyCount = true; this.schedule(); }

  schedule() {
    if (this.flushTimer) return;
    this.flushTimer = setTimeout(() => this.flush(), FLUSH_MS);
  }

  joinedCount() {
    let n = 0;
    for (const ws of this.ctx.getWebSockets()) {
      if (ws.readyState === 1 && ws.deserializeAttachment()?.joined) n++;
    }
    return n;
  }

  async flush() {
    this.flushTimer = null;
    const batch = this.pending; this.pending = [];
    const reacts = this.reacts; this.reacts = {};
    const any = batch.length || Object.keys(reacts).length || this.dirtyCount;
    if (!any) return;
    const g = this.g;
    const k = this.k ?? 0;
    this.dirtyCount = false;
    if (!g) return;
    try {
      await this.host(g).answers({ k, batch, reacts, n: this.joinedCount() });
    } catch (e) {
      // keep the answers for the next flush; host dedupes
      this.pending = batch.concat(this.pending);
      this.schedule();
    }
  }

  // Called by LiveHost. common = message for everyone; perUser = { uid: me } merged as "me".
  async push(common, perUser) {
    const base = JSON.stringify(common);
    const head = base.slice(0, -1);
    for (const ws of this.ctx.getWebSockets()) {
      const a = ws.deserializeAttachment();
      if (!a?.joined) continue;
      if (perUser) {
        const me = perUser[a.u];
        this.send(ws, me === undefined ? base : `${head},"me":${JSON.stringify(me)}}`);
      } else {
        this.send(ws, base);
      }
    }
    return true;
  }
}
