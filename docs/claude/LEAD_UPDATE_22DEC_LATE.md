# Update for the lead engineer: 22 Dec (late, whole day)

This file covers everything done on 22 Dec. It replaces LEAD_UPDATE_22DEC.md and LEAD_UPDATE_22DEC_EVENING.md as the latest summary.
No SQL was written or run today. Build +21 is not built, and +20 is still not in production.

## 1. Done and live today
| What | Where | Proof |
|---|---|---|
| Marketing agent (weekly pack, Gemini free tier) | app PR #5 merged (b0cd29f), kampus-site blog PR #4 merged (17313f2) | First real run made the pack PR kampus-site #6: 12 items, 0 flagged |
| Eagle Eye nightly numbers job | app PR #8 + PR #11 (YAML fix) merged, 024e9fa | Dry run passed (reads only). The first real run is at 02:50 UTC and fills about 33 days of history |
| Cloudflare "Managed robots.txt" | turned OFF by the founder on both domains | AI bots (ClaudeBot, GPTBot, Google-Extended …) are no longer blocked |
| Eagle Eye rename (in the app) | feat/phase2-design (073a5dd, b1556a4) | 37/37 tests, 11/11 screenshots. Ships with +21 |
| SQL 184–190 (Eagle Eye database) | production, 21 Dec | 187 rerun: ALL 12 PASSED |

## 2. Done today, waiting for a merge (all OPEN)
| PR | What | Tests | Note |
|---|---|---|---|
| kampus-site #7 | SEO: robots.txt, llms.txt, home page says Fhemt | — | preview build fails on PRs as usual; main is fine |
| kampus-site #6 | Weekly pack (all 6 advisor points fixed, e781a45). **Merging publishes it** | — | Arabic needs a native read first |
| app #6 | SEO for kampus-link.com (web/ static files only) | Cloudflare build passed | |
| app #7 | Pack generator fixes: French "tu", no real bac session, every mistake needs its fix, sympy step check | 91 | sympy only reads one-line equalities |
| app #9 | Marketing texts say "Eagle Eye" (words only) | 80 | |
| app #10 | Eagle Eye standalone page (`eagle/`, Cloudflare Pages) **+ new today: host lock** (d7f1a38) | 14 (node) + 13 browser | see 3a |
| app #12 | **New:** Daily posting assistant (sends ready videos to the founder on Telegram at 12:30 / 18:00 / 20:30; **never posts by itself**; /ready /hold /status; private state in R2) | 105 | needs secrets + bucket, see 4 |
| app #2 (old) | Website never ships a .env file | — | still open from before; check if still wanted |
| kampus-site #5 | Privacy page for +21 | — | **DO NOT MERGE** until +21 |

## 3. Decisions and checks made today

### 3a. Eagle Eye second address (fhemt-eagle.pages.dev)
- Problem: Cloudflare Access protects only eagle.kampus-link.com. The pages.dev address would be open.
- **Chosen:** the page refuses every hostname except eagle.kampus-link.com. A Cloudflare `_worker.js` runs on the server, before any file is sent, and returns 403 "Not available here." This covers previews (`xxxx.fhemt-eagle.pages.dev`), trick hosts like `eagle.kampus-link.com.evil.example`, and direct file paths like `/config.js`.
- Not chosen: Access on `*.pages.dev`. It is more clicks for the founder, and easy to forget for preview addresses.
- deploy.py now finds `C:\kampuslink\.env` by itself (the founder's earlier "SUPABASE_URL not found" error).
- **Still true right now:** both addresses show the old page (curl 200). Re-upload is needed, and Access on eagle.kampus-link.com is not set up yet.

### 3b. Secret scan of kampuslinkapp (PUBLIC repo)
- gitleaks 8.30.1 scanned the full history: all branches, 792 commits. No values were printed.
- **No leaked secret.**
  - 33 of the 34 hits are false alarms: setting names, preference keys, RPC names, and a test key that is generated when the test runs.
  - 1 hit is the Firebase Android key in `google-services.json`. It is public by design because it ships in the APK.
- No .env, keystore, key.properties, service-account, .pem or .p12 file was ever committed. There are no full `sb_secret_` keys and no JWTs.
- Note: SQL 155 holds the founder's admin user id. It is not a secret, and the server checks is_admin anyway.
- **Recommend:** in Google Cloud Console, check that the Firebase key is restricted to Android apps, package `com.kampuslink.kampuslink` + SHA-1.

### 3c. Public vs private repo (open decision, see 5)
- Public: Actions are free and unlimited, but code, docs/claude, advisor bundles and Actions logs can be read by anyone.
- Private (Free plan): **2,000 Actions minutes a month**, and every job counts as at least 1 minute.
- Estimate: about **2,450 min/month**, so jobs would stop before the month ends.

| Job | Minutes / month |
|---|---|
| telegram_daily (64 runs a day) | ~1,920 |
| Night Battle | ~120 |
| Posting assistant (when on) | ~150 |
| Autopilot, brain nightly, Eagle Eye nightly | ~120 |
| Tests and deploys on push | ~100+ |
| Weekly jobs | ~40 |

- To go private: move telegram_daily to a Cloudflare Worker cron (free, like kl-push). The rest then fits in about 550 minutes.

## 4. FOUNDER TO-DO (in order)
1. **Merges** (link > "Merge pull request" > "Confirm merge"):
   1. kampus-site #7
   2. kampus-site #6 (after a native Arabic read)
   3. app #6, #7, #9, #10, then #12 last
   - Stop and tell Claude if GitHub says "conflict".
   - Do NOT merge kampus-site #5.
2. **Eagle Eye online** (details in `eagle/README.md`):
   1. Supabase > Authentication > URL Configuration > add the redirect `https://eagle.kampus-link.com/**`.
   2. Re-upload the page from PowerShell: `python C:\kampuslink-eagle\eagle\deploy.py` (no `--create`; the project already exists).
   3. In Cloudflare, check that the custom domain `eagle.kampus-link.com` is on fhemt-eagle.
   4. In Zero Trust > Access, add a Self-hosted app for `eagle.kampus-link.com`: Allow > your email > one-time PIN.
   5. Tell Claude. Claude checks that pages.dev gives 403 and eagle asks for the email code.
3. **Posting assistant** (after #12 is merged; steps in `docs/marketing/POSTING_ASSISTANT.md`):
   - Make the R2 bucket `fhemt-social-state`.
   - Make 2 R2 tokens (video read-only; state read+write).
   - Put 4 GitHub secrets: VIDEO_R2_KEY_ID / SECRET and STATE_R2_KEY_ID / SECRET. Type them yourself, never in chat.
   - Then set the variable `POSTING_LIVE`.
   - It does nothing until the video factory writes `social/manifest.json`. That repo is ON HOLD.
4. **Firebase key check** (2 min, see 3b).
5. **Mondays:** read the weekly pack PR, get the Arabic/French checked, then merge or close it.
6. **Later:**
   - +20 to production.
   - Ask for +21 and do the phone test (Me > Founder tools > Eagle Eye > "Compute now").
   - Merge kampus-site #5 and update Play Data safety.
   - Merge feat/phase2-design into main.
   - Journey: JOURNEY_KEY when you want the "Building Fhemt" posts.

## 5. Pending decisions for the lead engineer / founder
1. **Repo public or private?**
   - Recommended: keep it public for now, with the rule that nothing private goes in the repo.
   - If you want private, Claude first moves telegram_daily to a Cloudflare Worker cron.
2. **Posting assistant without Gemini Search grounding:** it uses fixed hashtags for now, because the free tier is not confirmed. Keep it that way?
3. **Video factory:** it stays ON HOLD. The posting assistant needs it to write `social/manifest.json`. When does it restart?
4. **app PR #2 (old .env guard):** merge or close?
5. **Build +21:** only after +20 is in production and the founder asks.

## 6. Small things for later
- kampus-site preview builds fail on PR branches; main deploys fine.
- The Arabic/Darija rule word lists, and every new Arabic/French text, are marked NEEDS NATIVE CHECK.
- A failed god_daily run shows on the branch claude/daily-posting-assistant. It is an old copy of the file and harmless; it goes away with the merge.
