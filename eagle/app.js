// EAGLE EYE (founder dashboard): the page. Plain DOM, no framework, no build step.
// startEagle({root, auth, api, cdn}) is called by main.js (real Supabase) or by test/harness.html (fakes).
// Rules: every number comes from the admin-only god_* functions (the server's is_admin check is the real lock).
// Totals only, "<10" shown as is. Nothing is saved in the browser (no offline copies); every load asks the server.
// Text from the server is always set with textContent (never as HTML).
import * as L from './logic.js';

// ------------------------------------------------------------------ tiny DOM helper
export function h(tag, attrs = {}, ...kids) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs || {})) {
    if (v === null || v === undefined || v === false) continue;
    if (k === 'class') el.className = v;
    else if (k === 'text') el.textContent = v;
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else if (k === 'disabled' || k === 'checked' || k === 'hidden') el[k] = !!v;
    else if (k === 'value') el.value = v;
    else el.setAttribute(k, v === true ? '' : String(v));
  }
  for (const c of kids.flat(Infinity)) {
    if (c === null || c === undefined || c === false) continue;
    el.append(c instanceof Node ? c : document.createTextNode(String(c)));
  }
  return el;
}

const RANGE_KEY = 'eagle_range'; // the only thing kept in the browser: 30 or 90 days (no numbers)

export function startEagle({ root, auth, api, cdn, now = () => new Date() }) {
  const st = { session: null, probe: null, range: 30, gen: 0, cache: new Map(), cdnFacts: null };
  try { st.range = Number(localStorage.getItem(RANGE_KEY)) === 90 ? 90 : 30; } catch (_) { /* private window */ }

  // -------------------------------------------------------------- server calls
  class NotAdmin extends Error {}

  async function rpc(name, params) {
    let res;
    try {
      res = await api.rpc(name, params);
    } catch (e) {
      throw new Error('No network.');
    }
    if (res.error) {
      if (L.isNotAdmin(res.error)) {
        showGate('not_admin');
        throw new NotAdmin('not_admin');
      }
      throw new Error(res.error.message || 'Server error.');
    }
    return res.data;
  }

  /** One read per section, shared by the cards that need it, until a refresh. */
  function load(section, fn, force = false) {
    if (force) st.cache.delete(section);
    if (!st.cache.has(section)) {
      const p = fn().then((data) => {
        if (!data || data.ok !== true) throw new Error((data && data.error) || 'bad answer');
        return { data, at: now() };
      });
      p.catch(() => st.cache.delete(section));
      st.cache.set(section, p);
    }
    return st.cache.get(section);
  }

  const sections = {
    today: () => rpc('god_today'),
    days: () => rpc('god_days', { p_days: 90 }),
    system: () => rpc('god_system'),
    switches: () => rpc('god_switches'),
    journey: () => rpc('god_journey_admin'),
  };
  const get = (s, force) => load(s, sections[s], force);

  function getCdn(force) {
    if (force || !st.cdnFacts) st.cdnFacts = cdn().catch(() => ({ readOk: false }));
    return st.cdnFacts;
  }

  // -------------------------------------------------------------- gate (login / not admin / ok)
  function showGate(state) {
    root.replaceChildren();
    if (state === 'login') {
      root.append(h('main', { class: 'gate', id: 'gate-login' },
        h('div', { class: 'gate-box' },
          h('div', { class: 'logo', 'aria-hidden': 'true' }),
          h('h1', { text: 'Eagle Eye' }),
          h('p', { class: 'muted', text: 'The Fhemt founder dashboard. Sign in with your Fhemt admin account.' }),
          h('button', { class: 'btn primary', id: 'signin', onclick: () => auth.signIn() }, 'Sign in with Google'),
          h('p', { class: 'small muted', text: 'Only admin accounts see numbers: the server checks every request.' }))));
    } else if (state === 'not_admin') {
      st.cache.clear();
      root.append(h('main', { class: 'gate', id: 'gate-not-admin' },
        h('div', { class: 'gate-box' },
          h('h1', { text: 'Not available' }),
          h('p', { text: 'This account is not a Fhemt admin. Nothing is shown.' }),
          h('button', { class: 'btn', id: 'signout-gate', onclick: () => signOut() }, 'Sign out'))));
    } else if (state === 'error') {
      root.append(h('main', { class: 'gate', id: 'gate-error' },
        h('div', { class: 'gate-box' },
          h('h1', { text: 'Eagle Eye' }),
          h('p', { text: 'Could not reach the server. Check the internet, then try again.' }),
          h('button', { class: 'btn primary', id: 'gate-retry', onclick: () => boot() }, 'Try again'),
          h('button', { class: 'btn', onclick: () => signOut() }, 'Sign out'))));
    } else if (state === 'checking') {
      root.append(h('main', { class: 'gate', id: 'gate-checking' }, h('div', { class: 'gate-box' }, h('p', { class: 'muted', text: 'Checking your account…' }))));
    }
  }

  async function signOut() {
    st.cache.clear();
    st.session = null;
    try { await auth.signOut(); } catch (_) { /* still show the login */ }
    showGate('login');
  }

  async function boot() {
    st.cache.clear();
    st.session = await auth.getSession();
    if (!st.session) return showGate('login');
    showGate('checking');
    // the probe = the first real call (god_today); "not_admin" -> the gate, nothing else is asked
    let probe;
    try {
      const data = await api.rpc('god_today');
      probe = data && data.error ? { error: data.error } : { data: data.data };
    } catch (e) {
      probe = { error: { message: 'network' } };
    }
    const state = L.gateState(st.session, probe);
    if (state !== 'ok') return showGate(state);
    st.cache.set('today', Promise.resolve({ data: probe.data, at: now() }));
    renderDashboard();
  }

  // -------------------------------------------------------------- the dashboard
  let toastTimer;
  function toast(text) {
    const t = root.querySelector('#toast');
    if (!t) return;
    t.textContent = text;
    t.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { t.hidden = true; }, 6000);
  }

  function renderDashboard() {
    const email = st.session && st.session.user && st.session.user.email;
    root.replaceChildren(
      h('header', { class: 'top' },
        h('div', { class: 'brand' }, h('div', { class: 'logo small', 'aria-hidden': 'true' }), h('h1', { id: 'title', text: 'Eagle Eye' })),
        h('div', { class: 'top-actions' },
          h('span', { class: 'small muted who', text: email || '' }),
          h('button', { class: 'btn', id: 'refresh-all', onclick: () => refreshAll() }, 'Refresh all'),
          h('button', { class: 'btn', id: 'signout', onclick: () => signOut() }, 'Sign out'))),
      h('main', { class: 'wrap' },
        h('section', { id: 'tiles', class: 'tiles' }),
        h('div', { class: 'grid' },
          cardShell('growth', 'Growth', 'Sign-ups, active students, who comes back, which app version.'),
          cardShell('learning', 'Learning (brain)', 'Plans, success, skills that became solid, where students struggle. Plans etc. come from the new app only.'),
          cardShell('content', 'Content health', 'Mistake reports, the most reported items, the hardest questions, modules on V2.'),
          cardShell('notif', 'Notifications (7 days)', 'Per kind: sent, opened, studied within 2 hours, failed. Paused kinds.'),
          cardShell('features', 'Features', 'Daily 5, Night Battle, challenges, Reels cards.'),
          cardShell('system', 'System health', 'Green = fine. Amber = look again later. Red = do what the line says.'),
          cardShell('switches', 'Switches', 'Every launch switch now. Click one to change it: you see what happens and the way back first.'),
          cardShell('journey', 'Journey + decisions', 'Build in public. Only what you tick "public" leaves Eagle Eye (weekly totals, "<10" for small groups). Off = nothing leaves.')),
        h('p', { class: 'small muted foot', text: 'Totals only. "<10" = a group of 1 to 9 students (never shown exactly). Nothing is saved in this browser.' })),
      h('div', { id: 'toast', class: 'toast', hidden: true, role: 'status' }),
      h('dialog', { id: 'sheet', class: 'sheet' }));
    renderTiles();
    for (const k of Object.keys(CARDS)) renderCard(k);
  }

  function refreshAll() {
    st.cache.clear();
    getCdn(true);
    renderTiles(true);
    for (const k of Object.keys(CARDS)) renderCard(k, true);
  }

  function cardShell(key, title, meaning) {
    return h('section', { class: 'card', id: `card-${key}` },
      h('div', { class: 'card-head' },
        h('div', {}, h('h2', { text: title }), h('p', { class: 'small muted', text: meaning })),
        h('button', { class: 'icon-btn', title: 'Reload this card', 'aria-label': `Reload ${title}`, onclick: () => renderCard(key, true) }, '↻')),
      h('div', { class: 'card-body' }),
      h('div', { class: 'card-foot small muted' }));
  }

  /** Card -> the sections it needs + the body builder. */
  const CARDS = {
    growth: { needs: ['days'], body: (d) => growthBody(d.days) },
    learning: { needs: ['days'], body: (d) => learningBody(d.days) },
    content: { needs: ['days'], body: (d) => contentBody(d.days) },
    notif: { needs: ['days'], body: (d) => notifBody(d.days) },
    features: { needs: ['days'], body: (d) => featuresBody(d.days) },
    system: { needs: ['system', 'cdn'], body: (d) => systemBody(d.system, d.cdn) },
    switches: { needs: ['switches', 'days?', 'cdn?'], body: (d) => switchesBody(d.switches, d.days, d.cdn) },
    journey: { needs: ['journey'], body: (d) => journeyBody(d.journey) },
  };

  async function renderCard(key, force = false) {
    const card = root.querySelector(`#card-${key}`);
    if (!card) return;
    const body = card.querySelector('.card-body');
    const foot = card.querySelector('.card-foot');
    const myGen = (card.dataset.gen = String(Number(card.dataset.gen || 0) + 1));
    card.classList.add('loading');
    body.replaceChildren(h('div', { class: 'skeleton' }), h('div', { class: 'skeleton short' }));
    foot.textContent = '';
    const spec = CARDS[key];
    try {
      const got = {};
      let at = null;
      for (const need of spec.needs) {
        const optional = need.endsWith('?');
        const s = need.replace('?', '');
        try {
          if (s === 'cdn') got.cdn = await getCdn(force);
          else {
            const r = await get(s, force);
            got[s] = s === 'days' ? L.parseDays(r.data) : r.data;
            if (!optional && (!at || r.at > at)) at = r.at;
          }
        } catch (e) {
          if (!optional || e instanceof NotAdmin) throw e;
        }
      }
      if (card.dataset.gen !== myGen) return;
      body.replaceChildren(spec.body(got));
      const last = got.days && got.days.days[0];
      foot.textContent = `Data from ${L.whenText(at)}` + (spec.needs[0] === 'days' && last
        ? ` · last day computed: ${L.isoDay(last.day)}${last.computedAt ? ` (${L.whenText(last.computedAt)})` : ''}` : '');
    } catch (e) {
      if (e instanceof NotAdmin || card.dataset.gen !== myGen || !root.querySelector(`#card-${key}`)) return;
      body.replaceChildren(h('div', { class: 'error-box' },
        h('p', { text: `Could not load: ${e.message || 'error'}` }),
        h('button', { class: 'btn', 'data-retry': key, onclick: () => renderCard(key, true) }, 'Try again')));
    } finally {
      card.classList.remove('loading');
    }
  }

  // -------------------------------------------------------------- 1 tiles
  async function renderTiles(force = false) {
    const box = root.querySelector('#tiles');
    if (!box) return;
    const tile = (id, label, value, meaning, extra = {}) => h('div', { class: `tile ${extra.level ? 'lvl-' + extra.level : ''}`, id: `tile-${id}` },
      h('div', { class: 'tile-label', text: label }),
      h('div', { class: 'tile-value' }, h('span', { class: 'v', text: value }), extra.trend ? h('span', { class: `trend ${extra.trend}`, title: 'vs last week', text: { up: '▲', down: '▼', same: '■', none: '' }[extra.trend] }) : null),
      extra.before ? h('div', { class: 'small muted', text: `last week: ${extra.before}` }) : null,
      h('div', { class: 'small muted', text: meaning }));
    box.replaceChildren(...['new', 'active', 'week', 'd7', 'status'].map((k) => tile(k, '…', '…', '')));
    let t;
    try {
      t = (await get('today', force)).data;
    } catch (e) {
      if (e instanceof NotAdmin) return;
      box.replaceChildren(h('div', { class: 'error-box wide' }, h('p', { text: `Tiles: could not load (${e.message}).` }),
        h('button', { class: 'btn', 'data-retry': 'tiles', onclick: () => renderTiles(true) }, 'Try again')));
      return;
    }
    const m = (k) => (t[k] && typeof t[k] === 'object' ? t[k] : {});
    const d7 = m('d7');
    const tiles = [
      tile('new', 'New students today', L.countText(m('new_today').now), 'Sign-ups since midnight (vs the same time last week).',
        { trend: L.trendOf(m('new_today').trend), before: m('new_today').error ? null : L.countText(m('new_today').before) }),
      tile('active', 'Active today', L.countText(m('active_today').now), 'Did at least 1 learning action today (vs the whole same day last week).',
        { trend: L.trendOf(m('active_today').trend), before: L.countText(m('active_today').before) }),
      tile('week', 'Active this week', L.countText(m('active_week').now), 'Learned at least once in the last 7 days.',
        { trend: L.trendOf(m('active_week').trend), before: L.countText(m('active_week').before) }),
      tile('d7', 'Came back after 7 days', d7.pct != null ? L.pctText(d7.pct) : L.countText(d7.came_back),
        `Of last week's ${L.countText(d7.cohort)} new students, how many learned this week.`,
        { trend: L.trendOf(d7.trend), before: d7.before_pct == null ? null : L.pctText(d7.before_pct) }),
      tile('status', 'System', '…', 'Worst of the health checks. Red = read "What to do".'),
    ];
    box.replaceChildren(...tiles, h('div', { class: 'tiles-foot small muted', text: `Tiles: data from ${L.whenText(t.at ? new Date(t.at) : now())}` }));
    try {
      const [sys, facts] = await Promise.all([get('system'), getCdn()]);
      const lvl = L.worst(L.systemChecks(sys.data, facts, now()).map((c) => c.level));
      const el = box.querySelector('#tile-status');
      if (el) {
        el.classList.add('lvl-' + lvl);
        el.querySelector('.v').textContent = lvl.toUpperCase();
      }
    } catch (_) { /* the system card shows its own Try again */ }
  }

  // -------------------------------------------------------------- small blocks
  const line = (label, value, id) => h('div', { class: 'line', id }, h('span', { text: label }), h('b', { text: value }));
  const sub = (text) => h('h3', { text });
  const table = (head, rows) => rows.length === 0
    ? h('p', { class: 'small muted', text: 'Nothing yet.' })
    : h('div', { class: 'table-wrap' }, h('table', {},
      h('thead', {}, h('tr', {}, head.map((c) => h('th', { text: c })))),
      h('tbody', {}, rows.map((r) => h('tr', {}, r.map((c) => h('td', { text: c })))))));

  function bars(label, points) {
    const nums = points.map((p) => L.countValue(p.v)).filter((v) => v !== null);
    const max = Math.max(1, ...nums);
    const last = points.length ? points[points.length - 1] : null;
    return h('div', { class: 'bars-block' },
      h('div', { class: 'bars-head' }, h('span', { text: label }), h('b', { text: last ? `last: ${L.countText(last.v)}` : '—' })),
      points.length === 0 ? h('p', { class: 'small muted', text: 'No saved days yet. Press "Compute now" in Growth.' })
        : h('div', { class: 'bars', role: 'img', 'aria-label': label }, points.map((p) => {
          const v = L.countValue(p.v);
          const b = h('div', { class: v === null ? 'bar stub' : 'bar', title: `${L.isoDay(p.day)}: ${L.countText(p.v)}` });
          b.style.height = v === null ? '' : `${Math.max(2, Math.round((v / max) * 100))}%`;
          return b;
        })));
  }

  // -------------------------------------------------------------- 2 growth
  function growthBody(g) {
    const n = st.range;
    const snap = L.latestSnapshot(g);
    const streams = {};
    for (const d of g.days.slice(0, n)) {
      const m = d.data.signups_by_stream;
      if (m && typeof m === 'object') for (const [k, v] of Object.entries(m)) (streams[k] ||= []).push(v);
    }
    const versions = snap.versions_7d && typeof snap.versions_7d === 'object' ? snap.versions_7d : {};
    const ret = Array.isArray(snap.retention) ? snap.retention.filter((r) => r && typeof r === 'object') : [];
    const monday = L.isoDay(L.mondayOf(L.algiersNow(now())));
    const msg = h('p', { class: 'small msg', id: 'growth-msg' });
    const input = h('input', { type: 'number', min: '0', step: '1', id: 'installs', inputmode: 'numeric', 'aria-label': `Play installs, week of ${monday}`, placeholder: `Week of ${monday}` });
    const busy = (b) => root.querySelectorAll('#card-growth button').forEach((x) => { x.disabled = b; });
    const compute = async () => {
      busy(true);
      try {
        const r = await rpc('god_refresh');
        msg.textContent = r.ok ? 'Computed.' : r.error === 'too_soon' ? 'Done less than 10 minutes ago.' : `Not done: ${r.error}`;
        if (r.ok) setTimeout(() => refreshDays(), 400);
      } catch (e) { if (!(e instanceof NotAdmin)) msg.textContent = e.message; }
      busy(false);
    };
    const save = async () => {
      const v = input.value.trim();
      if (!/^\d+$/.test(v)) { msg.textContent = 'Type a whole number.'; return; }
      busy(true);
      try {
        const r = await rpc('god_set_manual', { p_key: `play_installs:${monday}`, p_value: Number(v) });
        msg.textContent = r.ok ? 'Saved.' : `Not saved: ${r.error}`;
        if (r.ok) { input.value = ''; setTimeout(() => refreshDays(), 400); }
      } catch (e) { if (!(e instanceof NotAdmin)) msg.textContent = e.message; }
      busy(false);
    };
    const rangeBtn = (v) => h('button', { class: `seg ${n === v ? 'on' : ''}`, 'aria-pressed': String(n === v), onclick: () => {
      st.range = v;
      try { localStorage.setItem(RANGE_KEY, String(v)); } catch (_) { /* fine */ }
      renderCard('growth');
    } }, `${v} days`);
    return h('div', {},
      h('div', { class: 'row' }, h('div', { class: 'segs' }, rangeBtn(30), rangeBtn(90)), h('button', { class: 'btn', id: 'compute', onclick: compute }, 'Compute now')),
      bars('Sign-ups per day', L.series(g, (d) => d.data.signups, n)),
      h('p', { class: 'small muted', text: `By stream (${n} days): ${Object.keys(streams).length ? Object.entries(streams).map(([k, v]) => `${k} ${L.sumText(v)}`).join(' · ') : '—'}` }),
      bars('Active students per day', L.series(g, (d) => d.data.active, n)),
      sub('Come back by sign-up week'),
      table(['Week', 'New', 'D1', 'D7', 'D30'], ret.map((r) => [String(r.week ?? ''), L.countText(r.signups), L.pctText(r.d1), L.pctText(r.d7), L.pctText(r.d30)])),
      sub('App versions (last 7 days)'),
      Object.entries(versions).map(([k, v]) => line(L.buildName(k), L.countText(v))),
      line('Older app (1.4.0 or 1.4.1+20, they do not report)', L.countText(snap.older_app_7d)),
      sub('Play installs (you type them, from Play Console, once a week)'),
      L.playInstalls(g).slice(0, 6).map((i) => line(`Week of ${L.isoDay(i.week)}`, L.countText(i.n))),
      h('div', { class: 'row' }, input, h('button', { class: 'btn primary', id: 'installs-save', onclick: save }, 'Save')),
      msg);
  }

  function refreshDays() {
    st.cache.delete('days');
    for (const k of ['growth', 'learning', 'content', 'notif', 'features', 'switches']) renderCard(k);
  }

  // -------------------------------------------------------------- 3 learning
  function learningBody(g) {
    const snap = L.latestSnapshot(g);
    const struggle = Array.isArray(snap.struggle) ? snap.struggle.filter((s) => s && typeof s === 'object') : [];
    const weeks = new Map();
    for (const d of g.days.slice(0, 28)) {
      const w = L.isoDay(L.mondayOf(d.day));
      if (!weeks.has(w)) weeks.set(w, []);
      weeks.get(w).push(L.appOf(d).solid_total);
    }
    return h('div', {},
      line('Plans started (student-days, 7 days)', L.sumApp(g, 'plan_start')),
      line('Plans finished (student-days, 7 days)', L.sumApp(g, 'plan_done')),
      line('Placement done (7 days)', L.sumApp(g, 'placement')),
      line('Offline "Get ready" used (7 days)', L.sumApp(g, 'offline_prep')),
      [...weeks.entries()].map(([w, v]) => line(`Skills solid, week of ${w}`, L.sumText(v))),
      bars('Average success of answers (%)', L.series(g, (d) => d.data.success_pct, 30)),
      sub('Top 10 chapters where students struggle (30 days, 10+ students)'),
      table(['Chapter', 'Students', 'Success'], struggle.map((s) => [`${s.module} · ${s.chapter}`, L.countText(s.students), L.pctText(s.success)])));
  }

  // -------------------------------------------------------------- 4 content
  function contentBody(g) {
    const snap = L.latestSnapshot(g);
    const l = (k) => (Array.isArray(snap[k]) ? snap[k].filter((x) => x && typeof x === 'object') : []);
    const v2 = snap.v2_live && typeof snap.v2_live === 'object' ? snap.v2_live : {};
    return h('div', {},
      bars('Mistake reports per day', L.series(g, (d) => d.data.reports, 30)),
      sub('10 most reported items (30 days)'),
      table(['Item', 'Students', 'Reason'], l('top_reported').map((r) => [`${r.kind} ${r.item}`, L.countText(r.students), String(r.reason ?? '')])),
      sub('10 questions most often answered wrong (first try)'),
      table(['Question', 'Students', 'Wrong'], l('wrong_questions').map((q) => [`${q.module}: ${q.question}`, L.countText(q.students), L.pctText(q.wrong_pct)])),
      line('Modules live in V2', L.countText(v2.count)),
      Array.isArray(v2.modules) && v2.modules.length ? h('p', { class: 'small muted', text: v2.modules.join(', ') }) : null);
  }

  // -------------------------------------------------------------- 5 notifications
  function notifBody(g) {
    const snap = L.latestSnapshot(g);
    const n = snap.notif_7d && typeof snap.notif_7d === 'object' ? snap.notif_7d : {};
    const p = snap.paused && typeof snap.paused === 'object' ? snap.paused : {};
    const withPct = (c, pc) => `${L.countText(c)}${pc == null ? '' : ` (${L.pctText(pc)})`}`;
    return h('div', {},
      table(['Kind', 'Sent', 'Opened', 'Studied 2h', 'Failed'], Object.entries(n).filter(([, v]) => v && typeof v === 'object')
        .map(([k, v]) => [k, L.countText(v.sent), withPct(v.opened, v.open_pct), withPct(v.studied_2h, v.studied_pct), L.countText(v.failed)])),
      line('Held kinds (V2)', L.switchValueText(p.notif_v2_held)),
      line('Paused kinds (old pushes)', L.switchValueText(p.push_paused_kinds)));
  }

  // -------------------------------------------------------------- 6 features
  function featuresBody(g) {
    return h('div', {},
      bars('Daily 5 done per day', L.series(g, (d) => d.data.daily5, 30)),
      bars('Night Battle players per night', L.series(g, (d) => d.data.nb_players, 30)),
      line('Challenges sent (student-days, 7 days)', L.sumApp(g, 'challenge_sent')),
      line('Challenges played (student-days, 7 days)', L.sumApp(g, 'challenge_played')),
      line('Reels cards seen (7 days)', L.sumApp(g, 'reels_cards')),
      line('Students who used Reels (student-days, 7 days)', L.sumApp(g, 'reels_students')));
  }

  // -------------------------------------------------------------- 7 system
  function systemBody(sys, facts) {
    const checks = L.systemChecks(sys, facts, now());
    const alerts = Array.isArray(sys.alerts) ? sys.alerts.filter((a) => a && typeof a === 'object') : [];
    return h('div', {},
      checks.map((c) => h('div', { class: 'check', id: `check-${c.key}` },
        h('span', { class: `dot lvl-${c.level}`, title: c.level, 'aria-label': c.level }),
        h('div', {}, h('div', { text: `${c.name}: ${c.value}` }), c.todo ? h('div', { class: 'small muted', text: `What to do: ${c.todo}` }) : null))),
      facts && facts.videos != null ? line('Videos switch (CDN file)', String(facts.videos)) : null,
      h('details', { id: 'alerts' }, h('summary', { text: `Last ${alerts.length} Telegram alerts` }),
        alerts.map((a) => h('div', { class: 'alert' },
          h('div', { class: 'small', text: `${a.day ?? ''} · ${a.key ?? ''}${a.fixed === true ? ' (fixed itself)' : ''}` }),
          h('div', { class: 'small muted', text: String(a.text ?? '') })))));
  }

  // -------------------------------------------------------------- 8 switches
  function switchesBody(sw, g, facts) {
    const list = Array.isArray(sw.switches) ? sw.switches.filter((s) => s && L.KNOWN_SWITCHES.includes(s.key)) : [];
    const audit = g ? g.audit : [];
    return h('div', {},
      list.map((s) => {
        const danger = L.DANGER_SWITCHES.has(s.key) || s.danger === true;
        return h('button', { class: 'switch-row', id: `switch-${s.key}`, onclick: () => openSwitchSheet(s) },
          h('div', {}, h('div', { text: (L.SWITCH_TEXTS[s.key] || {}).title || s.key }),
            h('div', { class: 'small muted', text: `${s.key} = ${L.switchValueText(s.value)}${s.key === 'notif_v2_mode' ? ` · old NB reminder enabled = ${L.switchValueText(sw.nb_server_reminder)}` : ''}` })),
          h('span', { class: danger ? 'warn' : 'muted', text: danger ? '⚠ YES' : '›' }));
      }),
      h('div', { class: 'switch-row static', id: 'switch-videos' },
        h('div', {}, h('div', { text: 'Videos (CDN file, not settable here)' }),
          h('div', { class: 'small muted', text: `videos = ${facts && facts.videos != null ? facts.videos : 'unknown'} · off line: NOTIF_RUNBOOK A7b · "on" is advisor-only` }))),
      audit.length ? [sub('Last changes (audit)'), h('div', { id: 'audit' }, audit.slice(0, 10).map((a) => h('div', { class: 'small', text:
        `${L.whenText(new Date(a.at))} · ${a.key}: ${L.switchValueText(a.old)} → ${L.switchValueText(a.new)}` })))] : null);
  }

  function openSheet(build) {
    const dlg = root.querySelector('#sheet');
    dlg.replaceChildren(build(() => dlg.close()));
    if (typeof dlg.showModal === 'function') dlg.showModal(); else dlg.setAttribute('open', '');
    return dlg;
  }

  function openSwitchSheet(s) {
    const key = s.key;
    const danger = L.DANGER_SWITCHES.has(key) || s.danger === true;
    const txt = L.SWITCH_TEXTS[key];
    const values = Array.isArray(s.values) ? s.values : [];
    let to = null;
    openSheet((close) => {
      const happens = h('div', { id: 'sheet-happens' });
      const yes = danger ? h('input', { id: 'sheet-yes', type: 'text', autocomplete: 'off', placeholder: 'YES', 'aria-label': 'Type YES to confirm' }) : null;
      const err = h('p', { class: 'error', id: 'sheet-error' });
      const change = h('button', { class: 'btn primary', id: 'sheet-change', disabled: true }, 'Change');
      const chips = h('div', { class: 'chips' }, values.map((v) => h('button', {
        class: 'chip', 'data-value': JSON.stringify(v), disabled: L.sameValue(v, s.value), onclick: (ev) => {
          to = v;
          chips.querySelectorAll('.chip').forEach((c) => c.classList.toggle('on', c === ev.currentTarget));
          happens.replaceChildren(...(txt ? [h('h3', { text: 'What will happen' }), h('p', { text: txt.happens(v) }),
            h('h3', { text: 'The way back' }), h('p', { id: 'sheet-back', text: txt.back })] : []));
          upd();
        },
      }, L.switchValueText(v))));
      const upd = () => { change.disabled = !L.canConfirmSwitch({ danger, typed: yes ? yes.value : '', from: s.value, to }); };
      if (yes) yes.addEventListener('input', upd);
      change.addEventListener('click', async () => {
        change.disabled = true;
        err.textContent = '';
        try {
          const r = await rpc('god_set_switch', { p_key: key, p_value: to, p_confirm: danger ? yes.value.trim() : null });
          if (r.ok) {
            close();
            toast(`Changed ${key}: ${L.switchValueText(r.old)} → ${L.switchValueText(r.new)}`);
            for (const sct of ['switches', 'days', 'system']) st.cache.delete(sct);
            renderCard('switches'); renderCard('system'); refreshDays();
            return;
          }
          err.textContent = L.switchErrorText(r.error);
        } catch (e) {
          if (e instanceof NotAdmin) return;
          err.textContent = 'No network. Nothing changed.';
        }
        upd();
      });
      return h('div', { class: 'sheet-body', id: 'switch-sheet' },
        h('h2', { id: 'sheet-title', text: 'Are you sure?' }),
        h('p', { text: `${txt ? txt.title : key} · now: ${L.switchValueText(s.value)}` }),
        chips, happens,
        danger ? [h('p', { class: 'warn', text: 'This switch reaches students. Type YES to confirm.' }), yes] : null,
        err,
        h('div', { class: 'row end' }, h('button', { class: 'btn', id: 'sheet-cancel', onclick: close }, 'Cancel'), change));
    });
  }

  // -------------------------------------------------------------- 9 journey
  function journeyBody(d) {
    const items = Array.isArray(d.items) ? d.items.filter((i) => i && typeof i === 'object') : [];
    const week = d.last_week && typeof d.last_week === 'object' ? d.last_week : {};
    const nums = week.numbers && typeof week.numbers === 'object' ? week.numbers : {};
    const numberItems = items.filter((i) => i.kind === 'number');
    const msg = h('p', { class: 'small msg', id: 'journey-msg' });
    const act = async (name, params, okText) => {
      try {
        const r = await rpc(name, params);
        msg.textContent = r.ok ? okText : `Not saved: ${r.error || 'refused'}`;
        if (r.ok) { st.cache.delete('journey'); setTimeout(() => renderCard('journey'), 300); }
        return r.ok;
      } catch (e) {
        if (!(e instanceof NotAdmin)) msg.textContent = 'No network. Nothing saved.';
        return false;
      }
    };
    const keyIn = h('input', { type: 'password', id: 'journey-key', autocomplete: 'off', placeholder: 'Journey key (24+ characters)', 'aria-label': 'Journey key' });
    const chatIn = h('input', { type: 'text', inputmode: 'numeric', id: 'journey-chat', autocomplete: 'off', placeholder: `Your Telegram chat id${d.has_chat ? ' (set)' : ''}`, 'aria-label': 'Telegram chat id' });
    return h('div', {},
      h('label', { class: 'toggle' }, h('input', { type: 'checkbox', id: 'journey-enabled', checked: d.enabled === true,
        onchange: (e) => act('god_journey_set', { p_what: 'enabled', p_value: e.target.checked }, e.target.checked ? 'Journey on.' : 'Journey off: nothing leaves.') }),
      h('span', {}, 'Journey feed on ', h('span', { class: 'small muted', text: d.has_key ? '(key set)' : '(no key yet: type it below first)' }))),
      h('div', { class: 'row' }, keyIn, h('button', { class: 'btn', onclick: () => {
        const k = keyIn.value.trim();
        if (k.length < 24) { msg.textContent = 'The key needs 24 or more characters.'; return; }
        keyIn.value = '';
        act('god_journey_set', { p_what: 'key', p_value: k }, 'Key saved (only a scrambled copy is kept).');
      } }, 'Save')),
      h('p', { class: 'small muted', text: 'Same as JOURNEY_KEY in GitHub. The page never shows it again.' }),
      h('div', { class: 'row' }, chatIn, h('button', { class: 'btn', onclick: () => {
        const v = chatIn.value.trim();
        if (!/^-?\d{1,20}$/.test(v)) { msg.textContent = 'Type the number only.'; return; }
        chatIn.value = '';
        act('god_journey_set', { p_what: 'founder_chat_id', p_value: Number(v) }, 'Chat id saved.');
      } }, 'Save')),
      msg,
      sub(`Public ticks${week.week_start ? ` (last week ${week.week_start})` : ''}`),
      items.map((i) => h('label', { class: 'toggle', id: `tick-${i.id}` },
        h('input', { type: 'checkbox', checked: i.public === true, onchange: (e) => act('god_journey_set', { p_what: `tick:${i.id}`, p_value: e.target.checked }, e.target.checked ? 'Public.' : 'Private again.') }),
        h('span', {}, String(i.label ?? i.id), ' ', h('span', { class: 'small muted', text: i.kind === 'number'
          ? `last week: ${i.id in nums ? L.countText(nums[i.id]) + (i.unit || '') : '—'}` : 'a list (dated)' })))),
      sub('Milestones (reached when a finished week gets there)'),
      (Array.isArray(d.milestones) ? d.milestones : []).map((m) => h('div', { class: 'line' },
        h('span', { text: `${m.title} · ${m.metric} ≥ ${m.threshold} · ${m.reached_on ? 'reached ' + m.reached_on : 'not yet'}` }),
        h('button', { class: 'icon-btn', title: 'Remove', 'aria-label': `Remove milestone ${m.title}`, onclick: () => act('god_milestone_save', { p_id: m.id, p_metric: null, p_threshold: null, p_title: null }, 'Removed.') }, '✕'))),
      h('button', { class: 'btn', id: 'milestone-add', disabled: !numberItems.length, onclick: () => openMilestoneSheet(numberItems, act) }, '+ Add a milestone'),
      h('div', { class: 'row' }, h('h3', { text: 'Decision log' }), h('button', { class: 'btn', id: 'decision-add', onclick: () => openDecisionSheet({}, numberItems, act) }, '+ New')),
      (Array.isArray(d.decisions) ? d.decisions : []).map((x) => h('button', { class: 'decision', id: `decision-${x.id}`, onclick: () => openDecisionSheet(x, numberItems, act) },
        h('div', { text: String(x.question ?? '') }),
        h('div', { class: 'small muted pre', text: L.decisionLine(x) }),
        h('span', { class: x.public ? 'badge pub' : 'badge', text: x.public ? 'public' : 'private' }))));
  }

  function openMilestoneSheet(metrics, act) {
    openSheet((close) => {
      const sel = h('select', { 'aria-label': 'Number' }, metrics.map((m) => h('option', { value: m.id, text: m.label ?? m.id })));
      const n = h('input', { type: 'number', min: '1', placeholder: 'Reached at (number)', 'aria-label': 'Reached at' });
      const title = h('input', { type: 'text', maxlength: '120', placeholder: 'Title (public if ticked)', 'aria-label': 'Title' });
      return h('div', { class: 'sheet-body' }, h('h2', { text: 'New milestone' }), sel, n, title,
        h('div', { class: 'row end' }, h('button', { class: 'btn', onclick: close }, 'Cancel'),
          h('button', { class: 'btn primary', onclick: async () => {
            const th = parseInt(n.value, 10);
            if (!th || !title.value.trim()) return;
            close();
            await act('god_milestone_save', { p_id: null, p_metric: sel.value, p_threshold: th, p_title: title.value.trim() }, 'Milestone added.');
          } }, 'Add')));
    });
  }

  function openDecisionSheet(x, metrics, act) {
    const isNew = x.id == null;
    let choice = typeof x.choice === 'number' ? x.choice : null;
    openSheet((close) => {
      const q = h('input', { type: 'text', maxlength: '300', value: x.question ?? '', placeholder: 'Question', 'aria-label': 'Question' });
      const opts = h('textarea', { rows: '3', placeholder: 'Options (one per line, max 3)', 'aria-label': 'Options' });
      opts.value = Array.isArray(x.options) ? x.options.join('\n') : '';
      const chips = h('div', { class: 'chips' });
      const drawChips = () => chips.replaceChildren(...L.parseOptions(opts.value).map((o, i) => h('button', { class: `chip ${choice === i ? 'on' : ''}`, onclick: () => { choice = choice === i ? null : i; drawChips(); } }, o)));
      opts.addEventListener('input', drawChips);
      drawChips();
      const why = h('input', { type: 'text', maxlength: '300', value: x.why ?? '', placeholder: 'Why (optional)', 'aria-label': 'Why' });
      const metric = h('select', { 'aria-label': 'Number to check after 2 weeks' }, h('option', { value: '', text: 'No automatic check (2 weeks)' }),
        metrics.map((m) => h('option', { value: m.id, text: m.label ?? m.id })));
      metric.value = x.metric ?? '';
      const out = h('input', { type: 'text', maxlength: '300', value: x.outcome ?? '', placeholder: 'What happened (later)', 'aria-label': 'What happened' });
      const pub = h('input', { type: 'checkbox', checked: x.public === true });
      return h('div', { class: 'sheet-body' }, h('h2', { text: isNew ? 'New decision' : 'Decision' }), q, opts, chips, why, metric, out,
        h('label', { class: 'toggle' }, pub, h('span', { text: 'Public (in the journey, if "Decisions" is ticked)' })),
        h('div', { class: 'row end' }, h('button', { class: 'btn', onclick: close }, 'Cancel'),
          h('button', { class: 'btn primary', onclick: async () => {
            if (!q.value.trim()) return;
            const o = L.parseOptions(opts.value);
            const p = { question: q.value.trim(), options: o, choice: choice !== null && choice < o.length ? choice : null, why: why.value.trim(),
              metric: metric.value || null, outcome: out.value.trim(), public: pub.checked };
            if (!isNew) p.id = x.id;
            close();
            await act('god_decision_save', { p }, 'Decision saved.');
          } }, 'Save')));
    });
  }

  // -------------------------------------------------------------- go
  if (auth.onChange) auth.onChange((ev) => { if (ev === 'SIGNED_OUT') showGate('login'); });
  boot();
  return { boot, refreshAll, state: st };
}
