# kl-media: student photos (Study Notes, Study Desk)

Bucket: the EXISTING private `kl-live-private` (founder, 24 Dec 2026), every photo under the prefix `social/`:
`social/notes/<uuid>/<uuid>.jpg` and `social/desk/<uuid>/<uuid>.jpg` (`_t.jpg` = the thumbnail).

**kl-media is the only Worker that touches `social/`, and kl-media touches nothing else.** The same bucket holds the Night Battle
schedule, answers and results under `live/` (kl-live writes them, kl-push reads the schedule). Three locks:
1. `store.js` is the only file that uses the bucket. Any key that does not start with `social/` is refused for read, write and delete (tests).
2. SQL 204 / 206: the database cannot even store another key (rules on the columns).
3. No other Worker may get a key under `social/`. Never add one.

There is no public link to a photo: every read checks the login and asks the database (`media_read`, SQL 204 / 206). Private notes are
answered to their owner only, never to the admin.

## Steps (once, AFTER the SQL 200-209 ran)

1. Cloudflare dashboard > **R2 Object Storage** > `kl-live-private` > **Settings**. Look, change nothing:
   - **Custom Domains**: empty. Never add one.
   - **Public Development URL** (r2.dev): **Disabled**. Never enable it.
   - **Object lifecycle rules**: no rule that deletes objects of the whole bucket or of `social/` (it would delete the students' notes).
     The default rule "abort incomplete multipart uploads" is fine.
2. Deploy, in PowerShell (one line at a time):

```powershell
cd C:\kampuslink-social\backend\workers\kl-media
```
```powershell
npx wrangler deploy
```
3. The founder types the secret:
```powershell
npx wrangler secret put SUPABASE_SECRET_KEY
```
   It asks for the value: the same server key as kl-push (Supabase > Project Settings > API keys > Secret keys). Never paste it in a chat.

4. Open `https://kl-media.chidafarai06.workers.dev/health`. It must show `{"ok":true,"bucket":true,"key":true}`.

5. Our own address (many Algerian networks block `workers.dev`): Cloudflare dashboard > **Workers & Pages** > `kl-media` >
   **Settings** > **Domains & Routes** > **Add** > **Custom domain** > `media.kampus-link.com` > **Add domain**.
   Wait a few minutes, then open `https://media.kampus-link.com/health`: same answer as in step 4.
   This is the address of the Worker, NOT of the bucket. The bucket must never get a domain.

This adds one cron (03:40 Algiers, file deletion). It does nothing until `app_config.social_file_delete` is true, which
needs the founder's written OK.

If something goes wrong: never use "Rollback to previous version"; only an exact version ID.

## Requests per day (free plan: 100,000 a day for ALL Workers together)

Estimate, not measured: opening the feed = 1 request for 10 thumbnails; opening a note = 1 request for its first 3 pages,
then 1 per 3 pages; Home circles = 1 request. Photos stay in the phone's cache, so the same photo is asked once.
An active student (2 feed pages, 5 notes opened, 1 own note of 3 pages) = about 2 + 8 + 3 = **13 requests a day**.
1,000 active students = about 13,000 a day (13 % of the plan).

## Tests

`npm test` (no network, no key).
