# Brain: your steps (founder), in order

**How to use this list:**
- Do one step at a time. After each step, compare what you see with "You should see".
- If you see something else, stop and send Claude the exact text.
- You type every secret yourself, in a prompt, never in the chat.
- **Never run a file with ROLLBACK in its name.**

---

## DONE
- SQL 164 → `ready = true` ✅
- SQL 165 → "ALL 4 PASSED" ✅ (the red error is the good result)
- kl-brain Worker deployed, `brain.kampus-link.com/health` answers ✅ (checked by Claude 19 Dec)
- SQL 167 → `streams 4 | subjects 26 | modules_missing 0 | ready true` ✅
- SQL 168 → "ALL 5 PASSED" ✅
- SQL 166 → `mode testers | testers 2 | ready true` ✅ (run early; the advisor accepted it on 19 Dec.
  From now on: never a step out of order.)
- BRAIN_ID_KEY secret on kl-brain ✅ and the 60-day delete rule `brain-events-60d` ✅ (you checked, 19 Dec)
- STEP 3: brain help files for all 9 subjects on the CDN ✅
- STEP 9: SQL 169 → `home_ranker off | notif_planner rules_v1 | ... | ready true` ✅, 170 → "ALL 9 PASSED" ✅ (19 Dec)
- STEP 10: SQL 171 → all 4 models shadow, `ready true` ✅, 172 → "ALL 9 PASSED" ✅ (19 Dec)
- STEP 11: SQL 173 → `true | false | true` ✅, 174 → "ALL 4 PASSED" ✅ (19 Dec)

---

## STEP 0: Website version: DONE by Claude (19 Dec, founder asked)
Claude rolled `kampuslinkapp` back to version `f1bcdbee` (built from main on 16 Dec). Checked: kampus-link.com shows
1.4.1 build 16, the page loads, and the version has no R2 binding (only its web files).
**Never use "Rollback to previous version" in the dashboard:** the list also holds test builds of the new design.
Ask Claude for the exact version ID.

---

## STEP 1: Phone test of build +18 (if not done yet)
Install it from Play Console Internal testing and use the app normally for a few minutes.
Tell Claude: "+18 OK", or what was wrong.

---

## STEP 2: Deploy the brain Worker (kl-brain)

Open **PowerShell**. Run each line alone and wait for it to finish.

**2.1 Go to the Worker folder**
```
cd C:\kampuslink\backend\workers\kl-brain
```
```
Test-Path .\wrangler.toml
```
You should see: `True`

**2.2 Log in to Cloudflare**
```
npx wrangler login
```
A browser page opens. Click **Allow**.
You should see in PowerShell: "Successfully logged in".

**2.3 Make the private box for the brain data (once)**
```
npx wrangler r2 bucket create kl-brain-private
```
You should see: "Created bucket 'kl-brain-private'".
If it says the bucket already exists, that is fine: go on.

**2.4 Send the Worker to Cloudflare**
```
npx wrangler deploy --config wrangler.toml
```
You should see a line with `https://kl-brain.chidafarai06.workers.dev`.

**2.5 Make the secret key (made on your PC, never shown to anyone)**

First check if you have the GitHub tool:
```
gh auth status
```
- **If it says "Logged in"**, paste this ONE line. It saves the key in Cloudflare AND in GitHub, for the nightly job
  later:
```
$b=[byte[]]::new(32); [Security.Cryptography.RNGCryptoServiceProvider]::new().GetBytes($b); $k=($b|%{$_.ToString('x2')}) -join ''; $k | npx wrangler secret put BRAIN_ID_KEY --config wrangler.toml; $k | gh secret set BRAIN_ID_KEY --repo Broeshasha/kampuslinkapp; Remove-Variable b,k
```
- **If `gh` is not found or not logged in**, tell Claude first. Do not make the key twice.

You should see: "Success! Uploaded secret BRAIN_ID_KEY", and a ✓ line from gh.
**Do this only ONCE.** A second key breaks the link with the old data.

**2.6 Delete raw data after 60 days (once)**
```
npx wrangler r2 bucket lifecycle add kl-brain-private brain-events-60d brain/events/ --expire-days 60
```
Then check it:
```
npx wrangler r2 bucket lifecycle list kl-brain-private
```
You should see `brain-events-60d`, `brain/events/`, `60`.

**2.7 Own address (Algerian networks often block workers.dev)**

In the browser:
1. Cloudflare dashboard → **Workers & Pages** → **kl-brain** → **Settings**.
2. **Domains & Routes** → **Add** → **Custom domain**.
3. Type `brain.kampus-link.com` → **Add**.

Wait 2 minutes.

**2.8 Test**
```
curl.exe https://brain.kampus-link.com/health
```
You should see: `{"ok":true}`
```
curl.exe -X POST https://brain.kampus-link.com/v1/events
```
You should see: `{"error":"auth"}`. That is good: it means "no login = refused".

Tell Claude: "kl-brain deployed".

---

## STEP 3: Put the brain help files online (hints, key ideas, worked examples, placement questions)

**3.1 Make the files**
```
cd C:\kampuslink
```
```
python tools/brain/make_brain_cdn.py --content C:\kampuslink-content --out C:\kampuslink-content\_cdn_out
```
You should see a short list per subject, and no "Error".

**3.2 Upload them.** Paste this as ONE line. It uploads every brain file, one by one, and takes a few minutes:
```
cd C:\kampuslink\backend\workers\kl-brain; $root='C:\kampuslink-content\_cdn_out\'; Get-ChildItem -Recurse -File "$root\v2\brain" | ForEach-Object { $key = $_.FullName.Substring($root.Length).Replace('\','/'); Write-Host $key; npx wrangler r2 object put "kampuslink-uploads/$key" --file $_.FullName --content-type application/json --remote }
```
You should see each file name, then "Upload complete" for each one.

**3.3 Check in the browser.** Open:
https://files.kampus-link.com/v2/brain/chem/ladder.json

You should see text starting with `{"skills":`.

Tell Claude: "brain files online".

---

## STEP 4: Official coefficients: SQL 167, then the test 168 (WAIT for the advisor's OK)
Same way as 164:
1. Supabase → SQL Editor → New query.
2. Paste all of `C:\kampuslink\backend\sql\167_BRAIN_BAC_COEFFICIENTS.sql` → Run.

   You should see: `streams = 4 | subjects = 26 | modules_missing = 0 | ready = true`
3. New query → paste all of `168_TEST_BRAIN_BAC_COEFFICIENTS.sql` → Run.

   You should see the red line: "BRAIN COEFFICIENTS TEST: ALL 5 PASSED (rolled back on purpose)"

---

## STEP 5: Native check of the brain texts
A native Arabic speaker and a native French speaker read the brain texts: about 52 short lines in
`C:\kampuslink\lib\features\brain\brain_strings.dart`.
Ask Claude for "the brain text list". You will get a simple table to send them, with no code.

---

## STEP 6: Test build
Tell Claude: "make the brain test build". Claude builds it, and you upload it to Internal testing as usual.

---

## STEP 7: Switch the brain on for your test accounts: SQL 166 (ONLY after the advisor says "go")
1. Supabase → SQL Editor → New query.
2. Paste all of `C:\kampuslink\backend\sql\166_BRAIN_MODE_TESTERS.sql` → Run.

You should see: `mode = testers | testers = 2 (or your number of test accounts) | ready = true`

---

## STEP 8: Phone test with the brain on
On a test account, after the app's daily check (or reopen the app the next day):
- Home: a plan card comes first.
- Tap it: a session with a finish line, then "Done for today".
- The subject page has a small skill-map icon.
- The placement quiz can be skipped.
- Your founder page `/founder/brain` shows what the brain sees.

Tell Claude what you see.

---

## STEP 9: Stage 3 SQL: 169, then the test 170 (advisor APPROVED 19 Dec night: do 9, 10, 11 in this order)
1. Supabase → SQL Editor → New query.
2. Paste all of `C:\kampuslink\backend\sql\169_BRAIN_STAGE3.sql` → Run.

   You should see: `home_ranker = off | notif_planner = rules_v1 | ... | ready = true` (every switch stays OFF).
3. New query → paste all of `170_TEST_BRAIN_STAGE3.sql` → Run.

   You should see the red line: "BRAIN STAGE 3 TEST: ALL 9 PASSED (rolled back on purpose)"

If you see "STOP: ..." instead: nothing changed. Send Claude that line.

---

## STEP 10: Stage 4 SQL: 171, then the test 172
1. New query → paste all of `171_BRAIN_STAGE4.sql` → Run.

   You should see: `{"fsrs": "shadow", "bandit": "shadow", "dropout": "shadow", "calibration": "shadow"} | t | f | t | f | t | f | t`
   (the last column, `ready`, must be `t` = true).
2. New query → paste all of `172_TEST_BRAIN_STAGE4.sql` → Run.

   You should see the red line: "BRAIN STAGE 4 TEST: ALL 9 PASSED (rolled back on purpose)"

---

## STEP 11: Your founder view of the nightly job: SQL 173, then the test 174
1. New query → paste all of `173_BRAIN_FOUNDER_NIGHTLY.sql` → Run.

   You should see: `admins_can_call = t | anon_can_call = f | ready = t`
2. New query → paste all of `174_TEST_BRAIN_FOUNDER_NIGHTLY.sql` → Run.

   You should see the red line: "BRAIN FOUNDER NIGHTLY TEST: ALL 4 PASSED (rolled back on purpose)"

---

## STEP 12: A key for the nightly job to read the brain box (R2)
In the browser:
1. Cloudflare dashboard → **R2 Object Storage** → **Manage API tokens** (top right) → **Create API token**
   (choose the **Account** token if it asks).
2. Name: `brain-nightly`.
3. Permissions: **Object Read & Write**.
4. **Specify bucket(s)** → choose ONLY `kl-brain-private`.
5. TTL: Forever → **Create API Token**.
6. The next page shows **Access Key ID** and **Secret Access Key** ONE time. Keep this page open for step 13.
   Do not copy them anywhere else, and never into the chat.

---

## STEP 13: The nightly job's secrets on GitHub (you type each one on GitHub's own screen)
1. Browser → `https://github.com/Broeshasha/kampuslinkapp` → **Settings** → **Secrets and variables** → **Actions**.
2. Look at the list **Repository secrets**. These must already be there (from earlier work):
   `BRAIN_ID_KEY` (step 2.5), `SUPABASE_URL`, `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN`,
   `TELEGRAM_BOT_TOKEN`, `FOUNDER_CHAT_ID`. Tell Claude the names of any that are missing. Do not make them yet.
3. **New repository secret** → Name `BRAIN_R2_ACCESS_KEY_ID` → Secret: paste the **Access Key ID** from step 12
   → **Add secret**.
4. **New repository secret** → Name `BRAIN_R2_SECRET` → Secret: paste the **Secret Access Key** from step 12
   → **Add secret**. Now you can close the Cloudflare page.
5. Supabase dashboard → **Project Settings** → **API Keys** → **Secret keys** → **New secret key**, name
   `brain-nightly` → copy it (it starts with `sb_secret_`).
6. Back on GitHub: **New repository secret** → Name `SUPABASE_SECRET_KEY` → paste it → **Add secret**.

You should see 3 new names in the list: `BRAIN_R2_ACCESS_KEY_ID`, `BRAIN_R2_SECRET`, `SUPABASE_SECRET_KEY`.

---

## STEP 14: First nightly run, as a dry run (reads and computes, writes nothing)
0. First, Claude's small PR #3 must be merged (it puts only the nightly job file on main; GitHub shows the
   "Run workflow" button only for files on main). Wait until Claude tells you it is merged.
1. GitHub → **Actions** → **Brain nightly (stage 4)** → **Run workflow**. Leave **dry run** ticked → **Run workflow**.
2. Wait about 2 minutes, then open the run → the job → the step **Run the night**.

You should see a short report: "DRY RUN", then numbers only (students, events, 4 models "shadow").
If you see "Missing GitHub secrets: ...", go back to step 13 for those names.
If you see "BRAIN NIGHTLY FAILED", send Claude that one line.

From now on it also runs by itself every night at 03:10 Algiers time, but ONLY as a dry run until the advisor says
"live" (then Claude tells you one setting to add on GitHub). Every model only watches ("shadow").

---

## STEP 15: Send the new push Worker (kl-push) — only after the advisor's go
In PowerShell, one line at a time:
```
cd C:\kampuslink\backend\workers\kl-push
```
```
npx wrangler deploy --config wrangler.toml
```
You should see `Uploaded kl-push`. **It must say kl-push.** If it says another name, stop and send Claude the text.
If wrangler asks "add it on your behalf?" or anything like it, answer **no**.

Nothing changes for students: the push planner stays `rules_v1` until the advisor approves a switch.

---

## STEP 16: App test build with the stage 3 Home order
Tell Claude: "make the brain test build". The Home order stays OFF until the advisor approves the switch.

---

## Switches (advisor only, later)
The advisor turns things on later, one at a time, with a small SQL file from Claude:
home order (`home_ranker`), push planner (`notif_planner` shadow → brain_v1), nightly models (`stage4_models`).
You never change them by hand.
