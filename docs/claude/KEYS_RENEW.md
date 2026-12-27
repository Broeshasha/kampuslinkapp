# Keys: how to renew them

Telegram tells you. A key that ends soon: a message **every day of the last 7 days** (the domain: once a week from 45 days before). A key that stopped: a message every day.
Once a month you get the whole list. To see it now: https://github.com/Broeshasha/kampuslinkapp/actions/workflows/founder_watch.yml > Run workflow.

**Rules.** Never paste a key in a chat, a file or a message. Make the new key first, save it, and only then delete the old one. If the page offers "no expiration", take it.

**Save a key in GitHub** (used in most parts below): open https://github.com/Broeshasha/kampuslinkapp/settings/secrets/actions , find the name, press the pencil, paste, **Update secret**.

## 1. The domain kampus-link.com (GoDaddy): ends 6 February 2027

**The most important one.** Without it the app loses its lessons, the website stops and old app versions break for ever.
1. Open https://dcc.godaddy.com and sign in.
2. Choose **kampus-link.com**. Look at **Auto-renew**: it must be **On**.
3. Look at the payment method: a card that works, valid after February 2027.
4. Better: renew now for 2 years or more. You do not lose days: they are added at the end.

## 2. GH_DISPATCH_TOKEN: starts the night jobs (GitHub > Cloudflare)

Ends: see the runbook, part 1. If it ends, nothing breaks for students. The jobs then run only on GitHub's own late clock.
1. Open https://github.com/settings/personal-access-tokens . Click the token **kl-push dispatch2**. The end date is there.
2. Press **Regenerate token**. Expiration: **No expiration** (or the longest). Press **Regenerate token** again. Copy it.
   (Not there any more? **Generate new token**: only the repository `kampuslinkapp`; permission **Actions: Read and write**.)
3. In PowerShell. It asks for the value: paste it, press Enter (nothing or stars are shown).
```powershell
wrangler.cmd secret put GH_DISPATCH_TOKEN --name kl-push
```
   It says you are not signed in? Run this once, then line 3 again:
```powershell
wrangler.cmd login
```
4. Good = `Success! Uploaded secret GH_DISPATCH_TOKEN`. The next morning, the 08:00 report must come without a line about this key.

## 3. KAMPUS_SITE_TOKEN: the Monday marketing pack

https://github.com/settings/personal-access-tokens > the token for `kampus-site` > Regenerate. Rights: repository `kampus-site` only, **Contents** and **Pull requests: Read and write**. Save it in GitHub under `KAMPUS_SITE_TOKEN`.

## 4. CLOUDFLARE_API_TOKEN: backup, autopilot, Daily 5 files

https://dash.cloudflare.com/profile/api-tokens (or Manage Account > Account API Tokens) > the token used by GitHub > "..." > **Roll**. Rolling keeps the same rights. Copy the new value and save it in GitHub under `CLOUDFLARE_API_TOKEN` **at once**: the old one stops when you roll.

## 5. The three storage keys (R2)

https://dash.cloudflare.com > R2 > **Manage API tokens**. Make a new one, "Object Read & Write" (videos: "Object Read only"), only for the bucket below. You get two values: save both in GitHub.

| Bucket | Save as |
|---|---|
| `kl-db-backup` | `BACKUP_R2_ACCESS_KEY_ID` and `BACKUP_R2_SECRET` |
| `kl-brain-private` | `BRAIN_R2_ACCESS_KEY_ID` and `BRAIN_R2_SECRET` |
| `fhemt-video-masters` (read only) | `VIDEO_R2_KEY_ID` and `VIDEO_R2_SECRET` |

Then test: Actions > "Database backup (private)" > `plan`, or "Automatic posting" > dry run.

## 6. Meta (Instagram)

It has no end date. If Telegram says it stopped: `AUTO_POST_RUNBOOK.md`, part 2b.

## 7. YouTube

It has no end date if the project is in Personal mode. If it stopped: `AUTO_POST_RUNBOOK.md`, part 2.

## 8. GEMINI_API_KEY: the texts of the Monday pack

https://aistudio.google.com/apikey > make a key > save it in GitHub under `GEMINI_API_KEY`. Without it only the Monday pack stops. Students notice nothing.

## 9. Supabase keys

No end date. They stop only if somebody deletes them, or switches "legacy keys" off (**never do that**: old app versions stop). `SUPABASE_SECRET_KEY`: Supabase > Project settings > API keys > Secret keys > make a new one, save it in GitHub **and** in kl-push (`wrangler.cmd secret put SUPABASE_SECRET_KEY --name kl-push`), then delete the old one.

## 10. Dates that only you can read: KEY_DATES

Cloudflare does not tell our jobs when an R2 key ends. Read the date in part 5's page. Has it one? Then open https://github.com/Broeshasha/kampuslinkapp/settings/variables/actions , make the variable `KEY_DATES` and write:
```
BACKUP_R2=2027-12-26, BRAIN_R2=2027-12-19, VIDEO_R2=2027-12-24
```
(these dates are only examples). Year-month-day, commas between. Any name works, for example `CARD=2027-08-01` for your bank card. Telegram warns you 7 days before each.
