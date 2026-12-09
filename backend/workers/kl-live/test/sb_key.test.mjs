import { test } from 'node:test';
import assert from 'node:assert/strict';
import { sbSecret, serviceHeaders } from '../src/sb_key.js';

test('key migration: new secret name first, old SB_SECRET as fallback', () => {
  assert.equal(sbSecret({ SUPABASE_SECRET_KEY: 'sb_secret_NEW', SB_SECRET: 'eyJOLD.x.y' }), 'sb_secret_NEW');
  assert.equal(sbSecret({ SB_SECRET: 'eyJOLD.x.y' }), 'eyJOLD.x.y');
  assert.equal(sbSecret({}), '');
});

test('key migration: sb_secret_ in apikey only; a legacy JWT also as Bearer', () => {
  assert.deepEqual(serviceHeaders({ SUPABASE_SECRET_KEY: 'sb_secret_NEW' }, { 'content-type': 'application/json' }),
    { apikey: 'sb_secret_NEW', 'content-type': 'application/json' });
  assert.deepEqual(serviceHeaders({ SB_SECRET: 'eyJOLD.x.y' }),
    { apikey: 'eyJOLD.x.y', authorization: 'Bearer eyJOLD.x.y' });
});
