// UI tests in a real browser (open test/harness.html through a local server; see eagle/README.md).
// The real page code (app.js) runs with a FAKE server and FAKE login: no network, no keys.
import { startEagle } from '../app.js';
import { fakeServer, fakeAuth, demoCdn, demoToday, demoDays, NOT_ADMIN } from './fixture.js';

const results = [];
const box = document.getElementById('stage');
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function until(fn, ms = 3000) {
  const t0 = Date.now();
  for (;;) {
    const v = fn();
    if (v) return v;
    if (Date.now() - t0 > ms) throw new Error('timed out waiting');
    await sleep(15);
  }
}
const $ = (s) => box.querySelector(s);
function ok(cond, what) { if (!cond) throw new Error(what); }

function mount({ session = { user: { email: 'founder@example.test' } }, answers = {} } = {}) {
  box.replaceChildren();
  const root = document.createElement('div');
  box.append(root);
  const server = fakeServer(answers);
  const auth = fakeAuth(session);
  startEagle({ root, api: server, auth, cdn: async () => demoCdn() });
  return { server, auth, root };
}

async function t(name, fn) {
  try {
    await fn();
    results.push({ name, ok: true });
  } catch (e) {
    results.push({ name, ok: false, error: String(e && e.message || e) });
  }
  const d = document.querySelector('dialog[open]');
  if (d) d.close();
}

await t('login gate: signed out -> only the sign-in button, no server call', async () => {
  const { server, auth } = mount({ session: null });
  await until(() => $('#gate-login'));
  ok(server.calls.length === 0, `server called: ${JSON.stringify(server.calls)}`);
  ok(!$('#tiles'), 'numbers shown while signed out');
  $('#signin').click();
  await sleep(10);
  ok(auth.log.includes('signIn'), 'sign in not started');
});

await t('not_admin: a student account sees "Not available" and nothing else is asked', async () => {
  const { server } = mount({ answers: { god_today: NOT_ADMIN } });
  await until(() => $('#gate-not-admin'));
  await sleep(100);
  ok(server.calls.map((c) => c.name).join() === 'god_today', `calls: ${server.calls.map((c) => c.name)}`);
  ok(!$('#tiles') && !$('.card'), 'numbers shown to a non-admin');
});

await t('not_admin later (admin removed while open): the whole page closes', async () => {
  mount({ answers: { god_days: NOT_ADMIN } });
  await until(() => $('#gate-not-admin'));
  ok(!$('.card'), 'cards still shown');
});

await t('not_admin gate: Sign out goes back to the login', async () => {
  const { auth } = mount({ answers: { god_today: NOT_ADMIN } });
  await until(() => $('#gate-not-admin'));
  $('#signout-gate').click();
  await until(() => $('#gate-login'));
  ok(auth.log.includes('signOut'), 'not signed out');
});

await t('"<10" is shown as "<10" in a tile, a table and the journey (never a number)', async () => {
  mount({ answers: { god_today: { ...demoToday(), new_today: { now: '<10', before: 12, trend: null } } } });
  await until(() => $('#tile-new .v') && $('#tile-new .v').textContent === '<10');
  await until(() => $('#card-content table'));
  const cells = [...box.querySelectorAll('#card-content td')].map((c) => c.textContent);
  ok(cells.includes('<10'), `content table: ${cells}`);
  await until(() => $('#tick-nb_players'));
  ok($('#tick-nb_players').textContent.includes('last week: <10'), $('#tick-nb_players').textContent);
  ok(/16\+|\d+\+/.test(box.querySelector('#card-learning').textContent), 'a sum with "<10" has no "+"');
});

await t('dashboard: 5 tiles, every section, the time of the last data', async () => {
  const { server } = mount();
  for (const k of ['new', 'active', 'week', 'd7', 'status']) await until(() => $(`#tile-${k}`));
  await until(() => $('#tile-status .v').textContent === 'GREEN');
  for (const k of ['growth', 'learning', 'content', 'notif', 'features', 'system', 'switches', 'journey']) {
    await until(() => $(`#card-${k} .card-foot`) && $(`#card-${k} .card-foot`).textContent.startsWith('Data from'));
  }
  ok($('#card-growth .card-foot').textContent.includes('last day computed'), 'no computed day shown');
  const names = new Set(server.calls.map((c) => c.name));
  for (const n of ['god_today', 'god_days', 'god_system', 'god_switches', 'god_journey_admin']) ok(names.has(n), `${n} not called`);
  ok(server.calls.filter((c) => c.name === 'god_days').length === 1, 'god_days asked more than once');
});

await t('switches: only the whitelist is clickable (no "videos" button)', async () => {
  mount();
  await until(() => $('#switch-brain_mode'));
  ok($('#switch-videos') && $('#switch-videos').tagName !== 'BUTTON', 'videos is clickable');
  ok(box.querySelectorAll('#card-switches button.switch-row').length === 7, 'not 7 switches');
});

await t('YES sheet: a danger switch needs YES typed, then sends p_confirm=YES', async () => {
  const { server } = mount();
  await until(() => $('#switch-brain_mode'));
  $('#switch-brain_mode').click();
  await until(() => document.querySelector('#switch-sheet'));
  const sheet = document.querySelector('#switch-sheet');
  const change = sheet.querySelector('#sheet-change');
  ok(change.disabled, 'Change enabled before a value');
  ok(sheet.querySelector('.chip[data-value=\'"testers"\']').disabled, 'current value selectable');
  sheet.querySelector('.chip[data-value=\'"on"\']').click();
  ok(sheet.querySelector('#sheet-back'), 'no way back shown');
  ok(change.disabled, 'Change enabled without YES');
  const yes = sheet.querySelector('#sheet-yes');
  yes.value = 'yes'; yes.dispatchEvent(new Event('input'));
  ok(change.disabled, 'lowercase yes accepted');
  yes.value = 'YES'; yes.dispatchEvent(new Event('input'));
  ok(!change.disabled, 'YES not accepted');
  change.click();
  await until(() => server.calls.some((c) => c.name === 'god_set_switch'));
  const call = server.calls.find((c) => c.name === 'god_set_switch');
  ok(JSON.stringify(call) === JSON.stringify({ name: 'god_set_switch', p_key: 'brain_mode', p_value: 'on', p_confirm: 'YES' }), JSON.stringify(call));
  await until(() => !document.querySelector('dialog[open]'));
  await until(() => !$('#toast').hidden && $('#toast').textContent.startsWith('Changed brain_mode'));
});

await t('YES sheet: a normal switch has no YES box and sends p_confirm=null', async () => {
  const { server } = mount();
  await until(() => $('#switch-notif_planner'));
  $('#switch-notif_planner').click();
  const sheet = await until(() => document.querySelector('#switch-sheet'));
  ok(!sheet.querySelector('#sheet-yes'), 'YES box on a normal switch');
  sheet.querySelector('.chip[data-value=\'"rules_v1"\']').click();
  sheet.querySelector('#sheet-change').click();
  await until(() => server.calls.some((c) => c.name === 'god_set_switch'));
  const call = server.calls.find((c) => c.name === 'god_set_switch');
  ok(call.p_confirm === null && call.p_value === 'rules_v1', JSON.stringify(call));
});

await t('YES sheet: the server refusal is shown in plain English', async () => {
  mount({ answers: { god_set_switch: { ok: false, error: 'type_yes' } } });
  await until(() => $('#switch-notif_v2_mode'));
  $('#switch-notif_v2_mode').click();
  const sheet = await until(() => document.querySelector('#switch-sheet'));
  sheet.querySelector('.chip[data-value=\'"off"\']').click();
  const yes = sheet.querySelector('#sheet-yes');
  yes.value = 'YES'; yes.dispatchEvent(new Event('input'));
  sheet.querySelector('#sheet-change').click();
  await until(() => sheet.querySelector('#sheet-error').textContent === 'Type YES (capital letters) to confirm.');
  ok(document.querySelector('dialog[open]'), 'sheet closed on a refusal');
});

await t('a card that fails shows "Try again" and loads on its own', async () => {
  const { server } = mount({ answers: { god_days: 'throw' } });
  await until(() => $('[data-retry="growth"]'));
  ok($('#card-system .card-foot').textContent.startsWith('Data from'), 'a failing card blocked another card');
  server.answers.god_days = demoDays();
  $('[data-retry="growth"]').click();
  await until(() => $('#card-growth .card-foot').textContent.startsWith('Data from'));
});

await t('network down at start: "Try again" page, not the numbers', async () => {
  mount({ answers: { god_today: 'throw' } });
  await until(() => $('#gate-error'));
});

await t('sign out: back to the login, nothing left on the page', async () => {
  const { auth } = mount();
  await until(() => $('#signout'));
  $('#signout').click();
  await until(() => $('#gate-login'));
  ok(auth.log.includes('signOut') && !$('.card'), 'not signed out');
});

box.replaceChildren();
const pass = results.filter((r) => r.ok).length;
const out = document.getElementById('results');
out.replaceChildren(...results.map((r) => {
  const li = document.createElement('li');
  li.textContent = `${r.ok ? 'PASS' : 'FAIL'}  ${r.name}${r.ok ? '' : '  ->  ' + r.error}`;
  li.className = r.ok ? 'pass' : 'fail';
  return li;
}));
document.getElementById('summary').textContent = `${pass}/${results.length} passed`;
window.__eagleResults = { pass, total: results.length, results };
