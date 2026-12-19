# kl-brain deploy (Brain V1 collector) - founder steps

What it is: a small Cloudflare Worker that receives the app's study events in batches and saves them to R2 with an
anonymous id (never the student id, name, email, school or wilaya). No Supabase load, no cron. Code:
`backend/workers/kl-brain` (README.md there). Nothing breaks if it is not deployed: the app keeps the events on the phone.

Run every line in PowerShell, one at a time. Nothing here asks you to paste a key in the chat.

## 0. Go to the Worker folder
```
cd C:\kampuslink\backend\workers\kl-brain
```
(The folder exists once Claude has put the kl-brain branch in C:\kampuslink. Check: `Test-Path .\wrangler.toml` = True.)

## 1. Log in to Cloudflare (opens the browser, click Allow)
```
npx wrangler login
```

## 2. Make the private bucket (once), then deploy
```
npx wrangler r2 bucket create kl-brain-private
```
(No public domain on it, ever.) Then:
```
npx wrangler deploy --config wrangler.toml
```
It prints the address: `https://kl-brain.chidafarai06.workers.dev`.

## 3. The anonymous-id key (BRAIN_ID_KEY) - made on your PC, never shown
Recommended (also saves it as a GitHub secret for the stage 4 nightly job; needs `gh auth login` once):
```
$b=[byte[]]::new(32); [Security.Cryptography.RNGCryptoServiceProvider]::new().GetBytes($b); $k=($b|%{$_.ToString('x2')}) -join ''; $k | npx wrangler secret put BRAIN_ID_KEY --config wrangler.toml; $k | gh secret set BRAIN_ID_KEY; Remove-Variable b,k
```
If you do not have `gh` (GitHub CLI), Worker only:
```
$b=[byte[]]::new(32); [Security.Cryptography.RNGCryptoServiceProvider]::new().GetBytes($b); (($b|%{$_.ToString('x2')}) -join '') | npx wrangler secret put BRAIN_ID_KEY --config wrangler.toml; Remove-Variable b
```
Set it ONCE. A new key = new anonymous ids (old files no longer match the same student). With the second line the
nightly job cannot get the same key later; then it must be set again (both places) before stage 4, and only the
raw events from before lose the link.

## 4. Supabase public key (optional, for older-format login tokens)
```
npx wrangler secret put SB_ANON
```
At the prompt, type or paste the Supabase **anon / publishable** key (Supabase > Project Settings > API keys). It is a
public value (every phone has it). Without it, new-format tokens still work (checked locally with Supabase's public key).

## 5. Keep raw events 60 days (R2 lifecycle rule, once)
The bucket was made in step 2. The 60-day rule:
```
npx wrangler r2 bucket lifecycle add kl-brain-private brain-events-60d brain/events/ --expire-days 60
```
Check: `npx wrangler r2 bucket lifecycle list kl-brain-private` shows `brain-events-60d`, prefix `brain/events/`, 60 days.
Dashboard instead: R2 Object Storage > kl-brain-private > Settings > Object lifecycle rules > Add rule > name
`brain-events-60d`, prefix `brain/events/` (exactly this, so lesson files are never touched), delete after 60 days > Save.

## 6. Own domain (Algerian networks often block *.workers.dev)
Dashboard: Workers & Pages > kl-brain > Settings > Domains & Routes > Add > Custom domain > `brain.kampus-link.com` > Add.
(Same as challenge / channels / live / push.kampus-link.com.)

## 7. Test
```
curl.exe https://brain.kampus-link.com/health
```
Answer: `{"ok":true}`. And `curl.exe -X POST https://brain.kampus-link.com/v1/events` must answer `{"error":"auth"}`
(401: no login = refused). Before step 6, use `https://kl-brain.chidafarai06.workers.dev/health`.

## 8. What the app needs
`KL_BRAIN_URL = https://brain.kampus-link.com` (the app sends to `/v1/events`). Fallback address for
`lib/core/net/host_fallback.dart`: `'brain.kampus-link.com': 'kl-brain.chidafarai06.workers.dev'`.

## Undo
Workers & Pages > kl-brain > Settings > Disable (or delete the Worker). The app keeps its events on the phone; no
other service changes. The lifecycle rule only deletes files under `brain/events/`.
