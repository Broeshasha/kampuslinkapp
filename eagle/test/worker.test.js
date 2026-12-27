// Host lock: only eagle.kampus-link.com is served; *.pages.dev (production + previews) and anything else get 403.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const tpl = readFileSync(new URL('../_worker.template.js', import.meta.url), 'utf8');
const headers = { 'X-Robots-Tag': 'noindex, nofollow, noarchive', 'Cache-Control': 'no-store', 'Content-Security-Policy': "default-src 'none'" };
const src = tpl.replace('__HEADERS_JSON__', JSON.stringify(headers));
const worker = (await import('data:text/javascript;base64,' + Buffer.from(src).toString('base64'))).default;

let assetCalls = 0;
const env = { ASSETS: { fetch: async () => { assetCalls++; return new Response('<html>eagle</html>', { status: 200, headers: { 'Content-Type': 'text/html' } }); } } };

for (const url of ['https://fhemt-eagle.pages.dev/', 'https://abc123.fhemt-eagle.pages.dev/index.html',
                   'https://fhemt-eagle.pages.dev/config.js', 'https://eagle.kampus-link.com.evil.example/',
                   'https://kampus-link.com/']) {
  test(`403 and no page on ${url}`, async () => {
    const before = assetCalls;
    const res = await worker.fetch(new Request(url), env);
    assert.equal(res.status, 403);
    assert.equal(assetCalls, before, 'the page files must never be read');
    assert.equal(res.headers.get('X-Robots-Tag'), 'noindex, nofollow, noarchive');
    assert.doesNotMatch(await res.text(), /eagle|anonKey|supabase/i);
  });
}

test('served on eagle.kampus-link.com with the security headers', async () => {
  const res = await worker.fetch(new Request('https://EAGLE.kampus-link.com/'), env);
  assert.equal(res.status, 200);
  assert.equal(await res.text(), '<html>eagle</html>');
  for (const [k, v] of Object.entries(headers)) assert.equal(res.headers.get(k), v);
});
