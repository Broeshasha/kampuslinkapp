# kl-media: student photos (Study Notes, Study Desk)

Private bucket `kl-social-private` + this Worker. There is no public link to a photo: every read checks the login and
asks the database (`media_read`, SQL 204). Private notes are answered to their owner only, never to the admin.

## Founder steps (once, AFTER SQL 200-209 ran)

1. Cloudflare dashboard > **R2 Object Storage** > **Create bucket**.
   - Name: `kl-social-private` (exactly). Location: **Automatic**. Storage class: **Standard**. Click **Create bucket**.
2. Open the bucket > **Settings**. Check, change nothing:
   - **Custom Domains**: empty. Never add one.
   - **Public Development URL** (r2.dev): **Disabled**. Never enable it.
3. In PowerShell (one line at a time):

```powershell
cd C:\kampuslink-social\backend\workers\kl-media
```
```powershell
npx wrangler deploy
```
```powershell
npx wrangler secret put SUPABASE_SECRET_KEY
```
   It asks for the value: paste the same server key as kl-push (Supabase > Project Settings > API keys > Secret keys).
   Never paste it in a chat.

4. Open `https://kl-media.chidafarai06.workers.dev/health`. It must show `{"ok":true,"bucket":true,"key":true}`.

5. Our own address (many Algerian networks block `workers.dev`): Cloudflare dashboard > **Workers & Pages** > `kl-media` >
   **Settings** > **Domains & Routes** > **Add** > **Custom domain** > `media.kampus-link.com` > **Add domain**.
   Wait a few minutes, then open `https://media.kampus-link.com/health`: same answer as in step 4.
   This is the address of the Worker, NOT of the bucket. The bucket still has no domain.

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
