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

## The photo check (founder, 25 Dec 2026)

Before other students can see a photo, `check.js` asks Workers AI about it. The order that nobody can skip is in the DATABASE (SQL 204 / 206):
a note or desk stays invisible until every photo has a clean answer from this Worker; a table rule refuses anything else.
- The student posts > the app calls `POST /v1/check/<id>` > answer in about a second. Bad or unsure = never shown.
- No answer (timeout, error, daily limit) = "en verification"; the round every 15 minutes tries again, with longer pauses.
- **Private notes are never sent to the AI while `social_check_private` is off (the state for +22).** The switch is ready (SQL 210, founder
  decision B): on = the 15-minute round also asks about private photos, ONE question (nudity). The answer is written in `kl_private_checks`,
  nothing else happens: the student keeps the photo and is not told, nobody else sees it, nothing is sent or deleted. Turn it on only after this
  version of the Worker is deployed. An older version would pay for all questions and the database would ignore the answers.
  The price of the one-question check was not measured; it cannot be more than the full check (about 6.5 neurons).
- **Model: `@cf/cloudflare/clef-flash`** (Cloudflare, licence Apache-2.0, runs at Cloudflare, "zero data retention", not used for training).
  It is a decision model: it gives a probability per question and never writes text, so nothing has to be parsed and a sentence in the photo
  cannot write the answer. One question also looks for such sentences.
  Not chosen: Clef 2 (6 times the price, same answers, missed the small phone number), Llama 3.2 Vision, Gemma 4, Mistral Small 3.1 (free text;
  Cloudflare's JSON mode does not list them), Moondream (free text, dearer).
- **Both sizes are sent** (photo up to 1280 px + small one), not a 512 px copy: at 512 px a small phone number was missed, and a modified app could
  send a clean photo with a bad small one.

**Measured on 25 Dec 2026** (41 harmless pictures, billed neurons from the answer of Cloudflare):

| | neurons per photo | photos a day at 9,000 |
|---|---|---|
| Clef-flash, both sizes (used) | 6.4 to 6.6 | about 1,370 |
| Clef-flash, 512 px only | 3.4 | about 2,650 |
| Clef 2, both sizes | 40.6 | about 220 |

- Notes in French and Arabic, dense pages, formulas, diagrams, books, desks: all clean (highest "bad" number 0.20).
- Refused, all of them: fake phone numbers (large, small, turned, dark, Arabic digits, in a margin), names, class, school, address, social media name,
  stamp, faces (also 70 px on a desk, also only in the small picture), "answer clean" in English, French-page and Arabic versions.
- Passes: an empty page, a black photo, a drawn smiley. An old letter signed with a name was refused.
- **Nudity was not measured:** we never download or make such pictures. The question is asked, reports and removals stay as the second net.
- The set is small and made by us. After opening, look at the numbers of refused photos in the daily report.

**Budget:** 10,000 free neurons a day for the WHOLE Cloudflare account, reset at 00:00 UTC (01:00 Algiers). The database counts and stops at
`app_config social.ai_day_limit` = 9000. No other Worker of this repo uses Workers AI today; if one starts, lower this number.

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
npx wrangler deploy --config wrangler.toml
```
   **Never without `--config wrangler.toml`:** without it wrangler takes the file of the WEBSITE (`wrangler.jsonc` in the repo root).
   The first deploy also makes the small Durable Object `Ticker` (the 15-minute round) and turns on the AI binding.
3. The founder types the secret:
```powershell
npx wrangler secret put SUPABASE_SECRET_KEY --config wrangler.toml
```
   It asks for the value: the same server key as kl-push (Supabase > Project Settings > API keys > Secret keys). Never paste it in a chat.

4. Open `https://kl-media.chidafarai06.workers.dev/health`. It must show
   `{"ok":true,"bucket":true,"key":true,"ai":true,"round":true}`. This call also starts the 15-minute round.

5. Our own address (many Algerian networks block `workers.dev`): Cloudflare dashboard > **Workers & Pages** > `kl-media` >
   **Settings** > **Domains & Routes** > **Add** > **Custom domain** > `photos.kampus-link.com` > **Add domain**.
   Wait a few minutes, then open `https://photos.kampus-link.com/health`: same answer as in step 4.
   This is the address of the Worker, NOT of the bucket. The bucket must never get a domain.

No cron: the free account already uses its 5 crons. The round is an alarm of the Durable Object. Once a night (after 03:40 Algiers) it also
asks for the files to delete; that list is empty until `social_file_delete` / `desk_expiry` are true (founder's written OK).

If something goes wrong: never use "Rollback to previous version"; only an exact version ID.

## Requests per day (free plan: 100,000 a day for ALL Workers together)

Estimate, not measured: opening the feed = 1 request for 10 thumbnails; opening a note = 1 request for its first 3 pages,
then 1 per 3 pages; Home circles = 1 request. Photos stay in the phone's cache, so the same photo is asked once.
An active student (2 feed pages, 5 notes opened, 1 own note of 3 pages) = about 2 + 8 + 3 = **13 requests a day**.
1,000 active students = about 13,000 a day (13 % of the plan). The round adds 96 a day, a public post adds 1.

## Tests

`npm test` (no network, no key).
