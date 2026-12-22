# Marketing agent: your one-time steps

Do these only AFTER the advisor says OK. Go slowly. Never paste a key or token into a chat, an e-mail or a file:
only into the GitHub "Secret" box. If something looks different on your screen, stop and ask Claude.

---

## Step A. The free AI key (GEMINI_API_KEY) - about 5 minutes

1. Open https://aistudio.google.com and sign in with your own Google account (you, the adult founder).
2. Click **Get API key** (left menu), then **Create API key**.
3. If it asks for a project: choose **Create API key in new project**.
4. Do NOT turn on billing. The free tier is enough (about 6 AI calls a week).
5. A long key appears. Click the copy icon next to it. Leave this tab open.
6. Open a new tab: https://github.com/Broeshasha/kampuslinkapp/settings/secrets/actions
7. Click the green button **New repository secret**.
8. Name: `GEMINI_API_KEY` (exactly like this).
9. Secret: paste the key (Ctrl+V).
10. Click **Add secret**. You will see the name in the list (GitHub never shows the key again; that is normal).
11. Close the AI Studio tab.

## Step B. The website token (KAMPUS_SITE_TOKEN) - about 7 minutes

This token can ONLY touch the kampus-site repository, and only to make a branch and a Pull Request.

1. Open https://github.com/settings/personal-access-tokens/new
2. **Token name**: `fhemt marketing agent`
3. **Expiration**: choose **Custom** and pick a date one year from today. Write the date in your calendar
   ("renew marketing token"): on that day the agent stops until you make a new one.
4. **Resource owner**: Broeshasha.
5. **Repository access**: choose **Only select repositories**, then pick **kampus-site** (only this one).
6. **Permissions** > **Repository permissions**:
   - **Contents**: Read and write
   - **Pull requests**: Read and write
   - leave everything else as it is ("Metadata: Read-only" is added by GitHub, that is fine).
7. Click **Generate token** (bottom), then the copy icon next to the new token.
8. Open https://github.com/Broeshasha/kampuslinkapp/settings/secrets/actions
9. **New repository secret**. Name: `KAMPUS_SITE_TOKEN`. Secret: paste. **Add secret**.

The Telegram secrets (TELEGRAM_BOT_TOKEN, FOUNDER_CHAT_ID) already exist: nothing to do.

## Step C. Google Search Console (one time, about 10 minutes + waiting)

One "Domain" property covers kampus-link.com AND site.kampus-link.com (the blog) together.

1. Open https://search.google.com/search-console and sign in with your Google account.
2. Top left, open the property menu > **Add property**.
3. Choose the LEFT box **Domain**. Type `kampus-link.com` (no https, no www). Click **Continue**.
4. Google shows a line that starts with `google-site-verification=`. Click **Copy**. (This is not a secret.)
   Keep this tab open.
5. New tab: https://dash.cloudflare.com > click **kampus-link.com** > left menu **DNS** > **Records**.
6. Click **Add record**:
   - Type: **TXT**
   - Name: `@`
   - Content: paste the google-site-verification line
   - TTL: Auto
   Click **Save**. Do not change or delete any other record.
7. Back in Search Console, click **Verify**. If it says "not found", wait 10 minutes and click Verify again
   (it can take up to a day). Leave the TXT record in Cloudflare for ever.
8. When verified: left menu **Sitemaps**. In "Add a new sitemap" type the full address
   `https://site.kampus-link.com/sitemap.xml` and click **Submit**.
   Do this AFTER the blog foundation Pull Request on kampus-site is merged (before that the file does not exist).
9. Optional, after your first weekly pack is merged: top search bar (**URL inspection**) > paste the new article
   address > **Request indexing**. Google then usually shows the page within a few days.

## Step D. The first real run (only when you and the advisor say go)

1. https://github.com/Broeshasha/kampuslinkapp/actions > **Marketing weekly pack** (left list).
2. **Run workflow** (right) > leave the boxes empty > green **Run workflow**.
3. About 2 minutes later you get a Telegram message: "Your weekly pack is ready: <link>, N items, M flagged."
   (The weekly Monday runs only start once this workflow is on the main branch.)

## Step E. Later: the journey key (JOURNEY_KEY) - only when Eagle Eye says its part is live

This lets the agent read ONLY the numbers and events you ticked "public" in Eagle Eye, and save your Monday answers.
The agent reaches Eagle Eye with the secret `SUPABASE_SECRET_KEY` that is ALREADY in GitHub (the brain nightly job uses
it). Nothing to add for that, no new Supabase key. The journey key below is a second lock on top of it.
1. Make up a long random password (for example with your password manager: 32 characters). Do not reuse one.
2. Type it into the place Eagle Eye shows you (Eagle Eye keeps only a scrambled copy).
3. https://github.com/Broeshasha/kampuslinkapp/settings/secrets/actions > **New repository secret**.
   Name: `JOURNEY_KEY`. Secret: the same password. **Add secret**.
Monday questions: press a button by Tuesday evening. The agent saves presses Monday 18:30, Tuesday 09:00 and 19:00.
