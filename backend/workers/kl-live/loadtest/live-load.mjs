// KampusLink Live load test: N simulated players play one full game against kl-live.
// node loadtest/live-load.mjs --base https://live.kampus-link.com --n 3000 --start-in 60 [--speed 1]
// Env: KL_ADMIN (admin token), KL_LT (loadtest key). Game id always starts with "test-" (no Supabase write).
// PASS = every bot connected, 0 lost answers, every bot got the end message, p95 server->bot latency < 300 ms.
// `ws` package if installed (npm ci), else Node's built-in WebSocket (Node 22+) with the same small API.
let WebSocket;
try {
  WebSocket = (await import('ws')).default;
} catch (_) {
  WebSocket = class {
    constructor(url) { this.w = new globalThis.WebSocket(url); this.h = {}; }
    get readyState() { return this.w.readyState; }
    on(ev, fn) {
      this.w.addEventListener(ev, (e) => { if (!this.h[ev]) fn(ev === 'message' ? e.data : undefined); });
    }
    removeAllListeners(ev) { this.h[ev] = true; } // muted from now on
    send(s) { this.w.send(s); }
    close() { try { this.w.close(); } catch (_) { /* */ } }
    terminate() { this.close(); }
  };
}

const arg = (k, d) => { const i = process.argv.indexOf(`--${k}`); return i > 0 ? process.argv[i + 1] : d; };
const BASE = arg('base', 'http://127.0.0.1:8787');
const N = Number(arg('n', 300));
const START_IN = Number(arg('start-in', 30));
const SPEED = Number(arg('speed', 1));
const RAMP_PER_S = Number(arg('ramp', 300));
const P95_MAX = Number(arg('p95', 300));
const DROP = Number(arg('drop', 0)); // % of bots that lose connection for 2 s at question 6
const ADMIN = process.env.KL_ADMIN; const LT = process.env.KL_LT;
if (!ADMIN || !LT) { console.error('set KL_ADMIN and KL_LT'); process.exit(2); }
const GAME = `test-${Date.now().toString(36)}`;
const WS_BASE = BASE.replace(/^http/, 'ws');

// ---- a realistic 15-question game (Arabic text, 4 options) ----
const ROUNDS = ['warmup', 'warmup', 'warmup', 'warmup', 'warmup', 'bac', 'bac', 'bac', 'bac', 'bac', 'bac', 'final', 'final', 'final', 'golden'];
const KINDS = ['recall', 'recall', 'concept', 'concept', 'concept', 'concept', 'document', 'concept', 'calc', 'concept', 'document', 'calc', 'document', 'boss', 'boss'];
const questions = ROUNDS.map((round, i) => ({
  id: `lt-${i}`, round, kind: KINDS[i], correct: i % 4,
  text: `سؤال تجريبي رقم ${i + 1}: ما هي الإجابة الصحيحة حول \\(f(x)=e^{-x}\\) في هذا المثال؟`,
  opts: ['الخيار أ', 'الخيار ب', 'الخيار ج', 'الخيار د'], bac_year: round === 'bac' ? 2019 : null,
}));

async function admin(method, path, body) {
  const r = await fetch(`${BASE}/live/admin/${path}`, { method, headers: { authorization: `Bearer ${ADMIN}`,
    'content-type': 'application/json' }, body: body ? JSON.stringify(body) : undefined });
  const j = await r.json();
  if (!r.ok || j.error) throw new Error(`${path}: ${JSON.stringify(j)}`);
  return j;
}

const lat = {}; // type -> ms[]
const stats = { connected: 0, joined: 0, errors: 0, closes: 0, sent: 0, locked: 0, lost: 0, okMismatch: 0, ended: 0, reconnects: 0 };
const pct = (a, p) => { if (!a.length) return 0; const s = [...a].sort((x, y) => x - y); return s[Math.min(s.length - 1, Math.floor((p / 100) * s.length))]; };

function bot(idx) {
  const uid = `bot-${idx.toString(36).padStart(6, '0')}-${GAME.slice(-4)}`;
  const st = { offset: 0, bestRtt: 1e9, answers: {}, done: false };
  let ws;
  const open = () => {
    ws = new WebSocket(`${WS_BASE}/live/${GAME}/ws?u=${uid}`);
    ws.on('open', () => {
      stats.connected++;
      ws.send(JSON.stringify({ t: 'join', lt: LT, app: 'loadtest' }));
      for (let p = 0; p < 3; p++) setTimeout(() => ws.readyState === 1 && ws.send(JSON.stringify({ t: 'ping', c: Date.now() })), 200 * p);
    });
    ws.on('message', (raw) => {
      const now = Date.now();
      const m = JSON.parse(raw);
      if (m.ts) (lat[m.t] ||= []).push(now + st.offset - m.ts);
      switch (m.t) {
        case 'pong': { const rtt = now - m.c; if (rtt < st.bestRtt) { st.bestRtt = rtt; st.offset = m.s + rtt / 2 - now; } break; }
        case 'sp': ws.send(JSON.stringify({ t: 'spr' })); break;
        case 'hello': if (!st.helloed) { st.helloed = true; stats.joined++; } break;
        case 'q': {
          if (m.i === 5 && !st.dropped && Math.random() * 100 < DROP) {
            st.dropped = true; stats.reconnects++;
            ws.removeAllListeners('close'); ws.terminate();
            setTimeout(open, 2000);
            break;
          }
          if (m.snap) stats.snapshots = (stats.snapshots || 0) + 1;
          if (m.snap && m.answered != null) break;
          const q = questions[m.i];
          const right = Math.random() < 0.6;
          const c = right ? q.correct : (q.correct + 1 + Math.floor(Math.random() * 3)) % 4;
          const at = m.t_open + Math.random() * m.ans_ms * 0.9; // server clock
          if (at < Date.now() + st.offset) break; // reconnected too late for this one
          const delay = Math.max(0, at - (Date.now() + st.offset));
          setTimeout(() => {
            if (ws.readyState !== 1) return;
            ws.send(JSON.stringify({ t: 'ans', i: m.i, c }));
            st.answers[m.i] = { c, right, acked: false };
            stats.sent++;
          }, delay);
          break;
        }
        case 'locked': if (st.answers[m.i]) { st.answers[m.i].acked = true; stats.locked++; } break;
        case 'reveal': {
          const a = st.answers[m.i];
          if (a && m.me) {
            if (m.me[0] === -1) stats.lost++;
            else if ((m.me[0] === 1) !== a.right) stats.okMismatch++;
          }
          break;
        }
        case 'end': if (!st.done) { st.done = true; stats.ended++; } break;
        case 'err': stats.errors++; console.log('err', uid, m.code); break;
        default:
      }
    });
    ws.on('error', () => { stats.errors++; });
    ws.on('close', () => { stats.closes++; });
  };
  open();
  return { st, close: () => ws.close() };
}

(async () => {
  console.log(`game ${GAME}  players ${N}  base ${BASE}  speed x${SPEED}`);
  await admin('PUT', `game/${GAME}`, { subject: 'MATH', questions });
  const armed = await admin('POST', `arm/${GAME}`, { starts_at: Date.now() + START_IN * 1000, speed: SPEED });
  console.log('armed', armed);
  const bots = [];
  const t0 = Date.now();
  for (let i = 0; i < N; i++) {
    bots.push(bot(i));
    if (i % 50 === 49) await new Promise((r) => setTimeout(r, (50 / RAMP_PER_S) * 1000));
  }
  console.log(`opened ${N} sockets in ${((Date.now() - t0) / 1000).toFixed(1)} s`);
  const deadline = armed.ends_at + 30000;
  while (Date.now() < deadline && stats.ended < N) {
    await new Promise((r) => setTimeout(r, 5000));
    const st = await admin('GET', `status/${GAME}`).catch(() => ({}));
    console.log(`t+${Math.round((Date.now() - armed.starts_at) / 1000)}s joined=${stats.joined} host=${st.players}/${st.connected} sent=${stats.sent} locked=${stats.locked} lost=${stats.lost} ended=${stats.ended} errors=${stats.errors}`);
  }
  bots.forEach((b) => b.close());
  const all = Object.values(lat).flat();
  console.log('\nLATENCY server->bot (ms)  p50 / p95 / p99 / max');
  for (const [t, a] of Object.entries(lat)) console.log(`  ${t.padEnd(7)} n=${String(a.length).padEnd(7)} ${pct(a, 50)} / ${pct(a, 95)} / ${pct(a, 99)} / ${Math.max(...a)}`);
  console.log(`  ALL     n=${all.length}  p95=${pct(all, 95)}`);
  const pass = stats.joined === N && stats.lost === 0 && stats.okMismatch === 0 && stats.ended === N && stats.locked === stats.sent && pct(all, 95) < P95_MAX;
  console.log('\nRESULT', JSON.stringify(stats));
  console.log(pass ? 'PASS ✅' : 'FAIL ❌');
  process.exit(pass ? 0 : 1);
})().catch((e) => { console.error(e); process.exit(1); });
