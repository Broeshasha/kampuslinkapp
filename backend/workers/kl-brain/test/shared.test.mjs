import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

// kl-brain reuses the login check and CORS of the other Workers unchanged.
test('auth.js and cors.js are the same as kl-challenge', () => {
  for (const f of ['auth.js', 'cors.js']) {
    assert.equal(
      readFileSync(new URL(`../${f}`, import.meta.url), 'utf8'),
      readFileSync(new URL(`../../kl-challenge/${f}`, import.meta.url), 'utf8'),
      f,
    );
  }
});
