// node --test test_web/web_router.test.mjs  (kampus-link.com router: landing at "/", app everywhere else)
import test from 'node:test';
import assert from 'node:assert/strict';
import router from '../web_router.js';

const env = { ASSETS: { fetch: async (req) => new Response(new URL(req.url).pathname + new URL(req.url).search) } };
const go = async (path) => (await router.fetch(new Request('https://kampus-link.com' + path), env)).text();

test('"/" shows the landing page', async () => assert.equal(await go('/'), '/landing'));
test('"/" with marketing tags still shows the landing page', async () => assert.equal(await go('/?utm_source=x'), '/landing'));
test('sign-in answers go to the app (query kept)', async () => {
  assert.equal(await go('/?code=abc'), '/?code=abc');
  assert.equal(await go('/?error=access_denied'), '/?error=access_denied');
});
test('/app and /app/ open the app', async () => {
  assert.equal(await go('/app'), '/');
  assert.equal(await go('/app/'), '/');
});
test('other paths are untouched (challenge links, files)', async () => {
  assert.equal(await go('/c/ABCD23'), '/c/ABCD23');
  assert.equal(await go('/main.dart.js'), '/main.dart.js');
});
