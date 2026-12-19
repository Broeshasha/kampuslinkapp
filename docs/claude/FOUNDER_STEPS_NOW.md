# Your steps from now (founder) — 19 Dec 2026

Already done: everything up to SQL 174, and A + B (secrets checked by Claude 19 Dec 22:20). Next: **C**.
Never paste a key into the chat. You type keys only on Cloudflare's, GitHub's or Supabase's own pages.

---

## A. Make the key for the nightly job (Cloudflare)
1. Cloudflare dashboard → **R2 Object Storage** → **Manage API tokens** (top right) → **Create API token**.
   If it asks, choose **Account API token**.
2. Name: `brain-nightly`
3. Permissions: **Object Read & Write**
4. **Specify bucket(s)** → choose ONLY `kl-brain-private`
5. TTL: **Forever** → **Create API Token**
6. You now see **Access Key ID** and **Secret Access Key**. They are shown ONE time only.
   **Keep this page open** and go to B.

(If you made a `brain-nightly` key before and closed the page: delete it, and make a new one.)

---

## B. Put the 3 secrets on GitHub
1. Open a new browser tab: `https://github.com/Broeshasha/kampuslinkapp` → **Settings** → **Secrets and variables**
   → **Actions** → **New repository secret**.
2. Name `BRAIN_R2_ACCESS_KEY_ID` → paste the **Access Key ID** from A → **Add secret**.
3. **New repository secret** → Name `BRAIN_R2_SECRET` → paste the **Secret Access Key** from A → **Add secret**.
   Now you can close the Cloudflare page.
4. Supabase dashboard → **Project Settings** → **API Keys** → **Secret keys** → **New secret key**.
   Name: `brain-nightly` → create → copy it (it starts with `sb_secret_`).
5. Back on GitHub: **New repository secret** → Name `SUPABASE_SECRET_KEY` → paste it → **Add secret**.

✅ Then tell Claude: **"B done"**. Claude checks that the 3 names are there (Claude sees only the names, never the
values).

---

## C. Send the advisor the review file
Send the advisor: `docs/claude/ADVISOR_19DEC_NIGHT_RESULTS.md`.
Then **wait** for the advisor's answer. Do NOT merge anything before the advisor's OK.

---

## D. Merge 4 small PRs (ONLY after the advisor says OK)
On GitHub, for each one: open the link → **Merge pull request** → **Confirm merge**.
1. Nightly job file: https://github.com/Broeshasha/kampuslinkapp/pull/3
2. Stop the false alarms: https://github.com/Broeshasha/kampuslinkapp/pull/4
3. Legal pages: https://github.com/Broeshasha/kampus-site/pull/2

Do NOT merge https://github.com/Broeshasha/kampuslinkapp/pull/2 (.env) yet: it needs step G first.

✅ Tell Claude: **"D done"**. Claude checks that the website still works.

---

## E. First nightly run, as a TEST only (after D and B)
1. GitHub → **Actions** → **Brain nightly (stage 4)** → **Run workflow**.
2. Leave **dry run** ticked → **Run workflow**.
3. Wait 2 minutes → open the run → the job → step **Run the night**.

What you should see:
- "DRY RUN" and some numbers → good. Send Claude a photo or the lines.
- "Missing GitHub secrets: ..." → step B is missing those names.
- "BRAIN NIGHTLY FAILED" → send Claude that one line.

---

## F. Later, only when Claude says the advisor gave "go"
- SQL 175 + test 176 (gives the brain the push numbers it needs).
- SQL 181 + test 182, then send the new push Worker (kl-push). Claude gives you the exact lines then.
- New app test build.

---

## G. When you have 5 minutes (any time)
1. **Website build command** (for the .env fix, PR #2): Cloudflare → **Workers & Pages** → `kampuslinkapp` →
   **Settings** → **Build**. Send Claude the text in **Build command** (it is not secret).
2. **Old store workers**: Cloudflare → **Workers & Pages**. Send Claude the list of all Worker names, and for each
   one whether it has a **Cron trigger** (Settings → Triggers). Claude tells the advisor which ones belong to the old
   store, so they can be removed.

---

## Never
- Never run a file with ROLLBACK in its name.
- Never change a brain switch yourself.
- Never use "Rollback to previous version" in the Cloudflare dashboard. Ask Claude for the exact version.
