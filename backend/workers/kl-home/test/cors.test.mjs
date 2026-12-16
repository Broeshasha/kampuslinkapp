import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { corsFetch, preflight } from '../cors.js';

const req = (method, origin, url = 'https://w.example/v1/x') =>
  new Request(url, { method, headers: origin ? { origin } : {} });
const handler = async () => new Response('{"ok":true}', { status: 200, headers: { 'content-type': 'application/json' } });

test('OPTIONS from kampus-link.com: 204 + allows the login header', async () => {
  const r = preflight(req('OPTIONS', 'https://kampus-link.com'));
  assert.equal(r.status, 204);
  assert.equal(r.headers.get('access-control-allow-origin'), 'https://kampus-link.com');
  assert.match(r.headers.get('access-control-allow-headers'), /authorization/);
});

test('OPTIONS from another site: refused, no CORS header', async () => {
  const r = preflight(req('OPTIONS', 'https://evil.example'));
  assert.equal(r.status, 403);
  assert.equal(r.headers.get('access-control-allow-origin'), null);
});

test('GET from the website gets the header; the answer itself is unchanged', async () => {
  const r = await corsFetch(handler)(req('GET', 'https://kampus-link.com'));
  assert.equal(r.status, 200);
  assert.equal(r.headers.get('access-control-allow-origin'), 'https://kampus-link.com');
  assert.match(r.headers.get('vary'), /Origin/);
  assert.deepEqual(await r.json(), { ok: true });
});

test('the phone app (no Origin) and other sites: no CORS header, same answer', async () => {
  for (const o of [null, 'https://evil.example']) {
    const r = await corsFetch(handler)(req('GET', o));
    assert.equal(r.status, 200);
    assert.equal(r.headers.get('access-control-allow-origin'), null);
  }
});

test('local dev server allowed', () => {
  assert.equal(preflight(req('OPTIONS', 'http://localhost:5173')).status, 204);
});

test('the same cors.js in kl-home, kl-channels and kl-challenge', () => {
  const here = readFileSync(new URL('../cors.js', import.meta.url), 'utf8');
  for (const w of ['kl-channels', 'kl-challenge']) {
    assert.equal(readFileSync(new URL(`../../${w}/cors.js`, import.meta.url), 'utf8'), here, w);
  }
});
