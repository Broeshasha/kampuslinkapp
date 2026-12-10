// kl-channels: reactions, poll answers, preset replies and "this is wrong" reports for the in-app channels
// (launch job 5). Counted on Cloudflare, never a row per tap in Supabase.
//
//   GET  /v1/counts?channel=se-physics&posts=id1,id2,...   -> what the feed shows for those posts (max 60)
//   POST /v1/act  {channel, post, action, value}            -> one tap; answers the post's new counts
//        action: react (value = one of 5 emojis, or null = remove) | poll (value = option index, once)
//                reply (value = got_it / again / hard, once each) | report (once; 3 reports hide the post)
//   Authorization: Bearer <the student's Supabase login token> (checked: see auth.js)
//
// Why a Durable Object (one per channel, SQLite-backed = allowed on the Free plan): every tap of a channel goes to
// one place, so counts are exact at once, "one answer per student" is enforced there, and "hidden after 3 reports"
// happens in one step. KV is limited to ~1,000 writes/day on the Free plan and is not consistent; D1 would still
// be a row per tap. Students are stored only as a salted hash of their id (no raw ids here).
//
// Honest by design: poll counts only for a student who answered, and only from 5 answers ("إجابات التلاميذ");
// counts are real (no padding).

import { userOf } from './auth.js';
import { corsFetch } from './cors.js';

export const EMOJIS = ['👍', '🔥', '💡', '🤯', '😮'];
export const PRESETS = ['got_it', 'again', 'hard'];
export const HIDE_AFTER = 3;
export const POLL_MIN = 5;
const ID = /^[a-z0-9-]{2,40}$/;
const POST = /^[A-Za-z0-9:._-]{1,80}$/;

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'private, no-store' },
  });

async function hashUser(uid, salt) {
  const d = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(`${salt}:${uid}`));
  return [...new Uint8Array(d).slice(0, 12)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

// ------------------------------------------------------------------ the counter (pure, tested)

/// Per post: counts `c:<post>` = {r: {emoji: n}, p: [n...], rep: {key: n}, rpt: n, hidden: bool}
///          votes  `v:<post>:<user>` = {r: emoji|null, p: index|null, rep: [keys], rpt: bool}
export class Counter {
  constructor(storage) {
    this.s = storage;
  }

  async _get(post) {
    return (await this.s.get(`c:${post}`)) || { r: {}, p: [], rep: {}, rpt: 0, hidden: false };
  }

  async _vote(post, user) {
    return (await this.s.get(`v:${post}:${user}`)) || { r: null, p: null, rep: [], rpt: false };
  }

  view(c, v) {
    const pollTotal = c.p.reduce((a, b) => a + (b || 0), 0);
    const out = { reactions: { ...c.r }, replies: { ...c.rep }, hidden: !!c.hidden };
    if (v.r) out.my_reaction = v.r;
    if (v.rep.length) out.my_replies = [...v.rep];
    if (v.p !== null && v.p !== undefined) {
      out.my_choice = v.p;
      if (pollTotal >= POLL_MIN) out.poll_counts = [...c.p];
    }
    if (v.rpt) out.reported = true;
    return out;
  }

  async counts(posts, user) {
    const out = {};
    for (const post of posts) out[post] = this.view(await this._get(post), await this._vote(post, user));
    return out;
  }

  async act(post, user, action, value) {
    const c = await this._get(post);
    const v = await this._vote(post, user);
    if (action === 'react') {
      if (value !== null && !EMOJIS.includes(value)) return { error: 'bad_value' };
      if (v.r === value) return { post: this.view(c, v) };
      if (v.r) c.r[v.r] = Math.max(0, (c.r[v.r] || 0) - 1);
      if (v.r && !c.r[v.r]) delete c.r[v.r];
      if (value) c.r[value] = (c.r[value] || 0) + 1;
      v.r = value;
    } else if (action === 'poll') {
      if (!Number.isInteger(value) || value < 0 || value > 5) return { error: 'bad_value' };
      if (v.p !== null && v.p !== undefined) return { post: this.view(c, v) }; // one answer, never changed
      while (c.p.length <= value) c.p.push(0);
      c.p[value] += 1;
      v.p = value;
    } else if (action === 'reply') {
      if (!PRESETS.includes(value)) return { error: 'bad_value' };
      if (v.rep.includes(value)) return { post: this.view(c, v) };
      c.rep[value] = (c.rep[value] || 0) + 1;
      v.rep.push(value);
    } else if (action === 'report') {
      if (v.rpt) return { post: this.view(c, v) };
      c.rpt += 1;
      v.rpt = true;
      if (c.rpt >= HIDE_AFTER && !c.hidden) {
        c.hidden = true;
        await this.s.put(`h:${post}`, { at: new Date().toISOString(), reports: c.rpt }); // the log of hidden posts
      }
    } else {
      return { error: 'bad_action' };
    }
    await this.s.put(`c:${post}`, c);
    await this.s.put(`v:${post}:${user}`, v);
    return { post: this.view(c, v) };
  }

  async hiddenLog() {
    const m = await this.s.list({ prefix: 'h:' });
    return [...m.entries()].map(([k, v]) => ({ post: k.slice(2), ...v }));
  }
}

// ------------------------------------------------------------------ Durable Object (one per channel)

export class ChannelDO {
  constructor(ctx) {
    this.counter = new Counter(ctx.storage);
  }

  async fetch(request) {
    const body = await request.json();
    if (body.op === 'counts') return json(await this.counter.counts(body.posts, body.user));
    if (body.op === 'act') {
      const r = await this.counter.act(body.post, body.user, body.action, body.value);
      return json(r, r.error ? 400 : 200);
    }
    if (body.op === 'hidden') return json(await this.counter.hiddenLog());
    return json({ error: 'bad_op' }, 400);
  }
}

// ------------------------------------------------------------------ the Worker

export async function handle(request, env, deps = {}) {
  const url = new URL(request.url);
  const token = (request.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  const stub = (channel) => (deps.stub ? deps.stub(channel) : env.CHANNEL.get(env.CHANNEL.idFromName(channel)));
  const call = async (channel, payload) => {
    const r = await stub(channel).fetch('https://do/', { method: 'POST', body: JSON.stringify(payload) });
    return [await r.json(), r.status];
  };

  if (request.method === 'GET' && url.pathname === '/v1/counts') {
    const uid = await userOf(token, env, deps.fetch || fetch, deps.keys || null);
    if (!uid) return json({ error: 'signed_out' }, 401);
    const channel = url.searchParams.get('channel') || '';
    const posts = (url.searchParams.get('posts') || '').split(',').filter((p) => POST.test(p)).slice(0, 60);
    if (!ID.test(channel) || !posts.length) return json({ error: 'bad_request' }, 400);
    const [b, s] = await call(channel, { op: 'counts', posts, user: await hashUser(uid, env.SALT || 'kl') });
    return json(b, s);
  }
  if (request.method === 'POST' && url.pathname === '/v1/act') {
    const uid = await userOf(token, env, deps.fetch || fetch, deps.keys || null);
    if (!uid) return json({ error: 'signed_out' }, 401);
    let b;
    try {
      b = await request.json();
    } catch {
      return json({ error: 'bad_request' }, 400);
    }
    if (!ID.test(b.channel || '') || !POST.test(b.post || '')) return json({ error: 'bad_request' }, 400);
    const value = b.value === undefined ? null : b.value;
    const [r, s] = await call(b.channel, {
      op: 'act', post: b.post, user: await hashUser(uid, env.SALT || 'kl'), action: b.action, value,
    });
    return json(r, s);
  }
  if (request.method === 'GET' && url.pathname === '/v1/hidden') {
    // the founder's list of hidden posts (needs ADMIN_TOKEN, set with `wrangler secret put ADMIN_TOKEN`)
    if (!env.ADMIN_TOKEN || token !== env.ADMIN_TOKEN) return json({ error: 'not_found' }, 404);
    const channel = url.searchParams.get('channel') || '';
    if (!ID.test(channel)) return json({ error: 'bad_request' }, 400);
    const [b, s] = await call(channel, { op: 'hidden' });
    return json(b, s);
  }
  return json({ error: 'not_found' }, 404);
}

export default {
  // CORS for the website (cors.js): OPTIONS answered, our site can read the answers
  fetch: corsFetch((request, env) => handle(request, env)),
};
