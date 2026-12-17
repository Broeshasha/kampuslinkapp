# kl-brain: Brain V1 collector

Design: `docs/claude/BRAIN_V1_DESIGN.md` 3.1, 5 and 10 (section 10 wins: raw events kept **60 days**, keyed anonymous id).
HTTP only: no cron, no Durable Object, no KV. Founder deploy steps: `docs/claude/DEPLOY_KL_BRAIN.md`.

## API

| Call | Answer |
|---|---|
| `GET /health` | `{ok:true}` |
| `POST /v1/events` + `Authorization: Bearer <Supabase access token>`, body ndjson | `{ok:true, accepted, skipped}` |
| bad / missing / expired token | 401 |
| body > 256 KB or > 500 non-blank lines | 413 (nothing stored) |
| more than 60 requests per student per hour | 429, `retry-after: 3600` |
| `BRAIN_ID_KEY` secret not set | 503 (nothing stored) |
| R2 write failed | 503 (the phone keeps the batch and retries) |
| other method on a known path / other path | 405 / 404 |

One event per line:
`{kind, item, ref?, module_id, skill_id?, difficulty?, time_ms, correct?, hint_used?, offline?, source, at, tz?}`

- `kind`: answer / review / view / hint / video. `source`: plan / daily5 / reels / game / night_battle / challenge / free.
- `item` (string or number, max 64 chars, required), `ref` (max 128), `skill_id` (max 32).
- `module_id`: integer 1..999999 (required). `difficulty`: clamped 0..10. `time_ms`: clamped 0..600000 (missing = 0).
- `correct`, `hint_used`, `offline`: kept only when true/false. `tz`: minutes, clamped -840..840.
- `at`: ISO time or epoch ms; skipped when older than 45 days or more than 1 day in the future. Stored as ISO UTC.
- Any other field (user id, email, name, school, wilaya, ...) is dropped. A line that is not JSON, not an object, or
  fails a rule above is skipped and counted in `skipped`; the other lines are kept.

## Login check (zero Supabase load)

`auth.js` is the same file as kl-challenge / kl-channels (a test keeps them equal): ES256 Supabase tokens are verified
**locally** with Supabase's public key (JWKS from `SB_URL/auth/v1/.well-known/jwks.json`, cached 1 hour per instance).
Only an older-format (non-ES256) token is checked by Supabase auth (`/auth/v1/user`, needs `SB_ANON`, no database
work). No other Supabase call exists in this Worker.

## Anonymous id (minors)

`anon = hex(HMAC-SHA256(BRAIN_ID_KEY, user id)).slice(0, 32)`. The key is a Worker secret (used trimmed), typed or
piped by the founder, never written anywhere. The student id never leaves the Worker; R2 files hold only `anon`.
Changing the key changes every anon id (old files no longer link to the same student): set it once, do not rotate
casually. The stage 4 nightly job needs the same key (store it as a GitHub secret too; see the deploy file).

## R2

Binding `BRAIN` = bucket `kampuslink-uploads` (the files.kampus-link.com bucket, also bound by kl-home `FILES` and
kl-live `CONTENT`). The Worker only writes under `brain/events/`:

```
brain/events/<YYYY-MM-DD UTC>/<anon id>/<epoch ms>-<12 random hex>.ndjson
```

One object per request (R2 has no append). The bucket has a public domain, but a public domain only serves an exact
key and never lists the bucket; every key has an unguessable anon id and random part. If the advisor prefers a
bucket with no public domain at all, create one (e.g. `kl-brain-private`) and change only `bucket_name` in
`wrangler.toml`; the code does not change.

### Retention: 60 days (R2 lifecycle rule, founder sets it once)

Command (from this folder, after `npx wrangler login`):

```
npx wrangler r2 bucket lifecycle add kampuslink-uploads brain-events-60d brain/events/ --expire-days 60
npx wrangler r2 bucket lifecycle list kampuslink-uploads
```

Or in the dashboard: R2 Object Storage > `kampuslink-uploads` > Settings > Object lifecycle rules > Add rule >
name `brain-events-60d`, prefix `brain/events/`, "Delete uploaded objects" after **60** days > Save.
Check that the rule's prefix is exactly `brain/events/` so no lesson file is ever touched.

## Rate limit: in memory, per Worker instance

60 requests per anon id per hour (`RateLimiter` in `worker.js`), counted in a Map inside the Worker instance, at most
20,000 students remembered (then old hours are dropped). Best effort: Cloudflare may run several instances, so a
determined client can get a bit more. Why not the Cache API: `caches.default` writes are ignored on `*.workers.dev`
and the app may reach this Worker there (fallback address), and KV / Durable Objects are not used on purpose (free plan limits, design 3.1).
The real app sends ~2 batches a day (every 30 min at most), far under the limit.

## Tests

```
node --test test/*.test.mjs
```

19 tests: auth (missing, garbage, forged, expired, wrong role, unknown key, older-format token via Supabase), no key =
503, body too big (declared and streamed), too many lines, bad lines skipped, cleaning rules, stable keyed anon id
with no user id, R2 key format, no user id / email in stored files, unique keys, rate limit, routes, CORS, shared files.
