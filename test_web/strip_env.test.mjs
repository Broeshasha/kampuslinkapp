// node --test test_web/strip_env.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';

const run = (dir) => spawnSync(process.execPath, ['tools/web/strip_env.mjs', dir], { encoding: 'utf8' });

test('deletes .env files anywhere under the build and passes', () => {
  const d = mkdtempSync(join(tmpdir(), 'web-'));
  mkdirSync(join(d, 'assets', 'x'), { recursive: true });
  writeFileSync(join(d, 'assets', '.env'), 'SUPABASE_URL=x\n');
  writeFileSync(join(d, 'assets', 'x', '.env.local'), 'A=1\n');
  writeFileSync(join(d, 'index.html'), '<html></html>');
  const r = run(d);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(existsSync(join(d, 'assets', '.env')), false);
  assert.equal(existsSync(join(d, 'assets', 'x', '.env.local')), false);
  assert.equal(existsSync(join(d, 'index.html')), true);
});

test('keeps files that only look similar', () => {
  const d = mkdtempSync(join(tmpdir(), 'web-'));
  writeFileSync(join(d, 'env.js'), '');
  writeFileSync(join(d, '.envelope'), '');
  assert.equal(run(d).status, 0);
  assert.equal(existsSync(join(d, 'env.js')), true);
  assert.equal(existsSync(join(d, '.envelope')), true);
});

test('fails when the build folder is missing', () => {
  assert.equal(run(join(tmpdir(), 'no-such-build-folder-xyz')).status, 1);
});
