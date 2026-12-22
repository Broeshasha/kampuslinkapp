# Update for the lead engineer: 22 Dec (evening)

Every PR below is **OPEN, not merged**. Nothing new is live since the morning update (LEAD_UPDATE_22DEC.md).
No SQL was written or run today. Build +21 is not built.

## What is live already
- **Eagle Eye (ex-God mode) database:** SQL 184–190 all ran and passed on production (21 Dec).
- **Marketing agent:**
  - Merged 22 Dec: app PR #5 (merge `b0cd29f`) and the kampus-site blog PR #4 (merge `17313f2`).
  - The secrets GEMINI_API_KEY and KAMPUS_SITE_TOKEN are set.
  - The first real run worked. It made the pack PR kampus-site #6: 12 items, 0 flagged.
- **Website:** kampus-link.com still shows 1.4.1 (build 16). The blog loads, and /packs/ gives 404.

## New today, waiting for the founder

### 1. Marketing: the advisor's review of the first pack (all 6 points fixed)
| PR | What | State |
|---|---|---|
| kampus-site #6 https://github.com/Broeshasha/kampus-site/pull/6 | The first weekly pack (commit e781a45). **Merging it publishes the 2 articles.** Changes: maths step fixed to (x² − 2x − 3)/(x − 1)², every formula rechecked, "session spéciale 2017" removed, the missing correction line added, French "tu" everywhere | open. Needs a native check of the Arabic first |
| kampuslinkapp #7 https://github.com/Broeshasha/kampuslinkapp/pull/7 | Generator fixes: 3 new rule checks (French "tu", no real bac session or year, every common mistake needs its correction), plus a **sympy check** that re-tests "A = B = C" steps at 6 points. 91 tests pass | open |

Limits of the sympy check: it only reads one-line equalities with one-letter variables. It skips sign tables, limits and inequalities. A human read is still the real safety.
"Coming soon" on the blog index: this was a misread. PR #6 was removing that line, and a test now locks it.

### 2. SEO + AI search
| PR | What | State |
|---|---|---|
| kampuslinkapp #6 https://github.com/Broeshasha/kampuslinkapp/pull/6 | web/ static files only: robots.txt (all search engines + AI bots allowed; /packs, /tools, /admin, /founder, /c/, /diag, /doctor and /design hidden), llms.txt, sitemap.xml, the new title + meta + Open Graph + JSON-LD (Organization + MobileApplication) on landing.html and index.html, a Blog link, a "Fhemt (formerly KampusLink)" footer. The Cloudflare build passed | open |
| kampus-site #7 https://github.com/Broeshasha/kampus-site/pull/7 | robots.txt, llms.txt, home page says Fhemt, links to the blog and the web app, bac 2027 text; removed the false "real past bac questions" line | open (the preview build fails as usual on PRs) |

**Found:** Cloudflare's "managed robots.txt" is ON for both domains. It blocks ClaudeBot, GPTBot, Google-Extended, Applebot-Extended, CCBot and about 20 more. The founder must turn it off (steps below).
After merging, the SEO session checks the live robots.txt, llms.txt and sitemaps with curl.

### 3. Eagle Eye (rename + standalone page)
- **Rename done** on feat/phase2-design (commits 073a5dd, b1556a4):
  - page title "Eagle Eye", the menu entry "Eagle Eye (founder)", the guide is now `EAGLE_EYE_GUIDE.md`, reports and job texts updated
  - SQL `god_*`, the routes `/founder/god` and the Dart names are unchanged
  - Tests 37/37, screenshots 11/11. It ships with +21.

| PR | What | State |
|---|---|---|
| kampuslinkapp #8 https://github.com/Broeshasha/kampuslinkapp/pull/8 | The nightly numbers job ALONE: exactly 3 new files (`.github/workflows/god_daily.yml`, `tools/god/god_daily.py`, `tools/god/test_god_daily.py`), runs at 02:50 UTC, uses the existing secrets. No app code | open, **waits for the founder's OK** |
| kampuslinkapp #9 https://github.com/Broeshasha/kampuslinkapp/pull/9 | Marketing texts now say "Eagle Eye" (words only; 80/80 tests). It doesn't touch the same lines as #7 | open |
| kampuslinkapp #10 https://github.com/Broeshasha/kampuslinkapp/pull/10 | Standalone page in `eagle/`: plain HTML/JS, no build, Cloudflare Pages, all sections, Google sign-in (the app has no email login), anon key added only at upload (never in git), strict CSP, noindex, no caching. Tests: 8/8 logic, 13/13 in a browser. Screenshots in `docs/claude/screens_eagle/` | open, **not deployed** (wrangler is not logged in on the laptop) |

### Still waiting from before
- kampus-site #5 https://github.com/Broeshasha/kampus-site/pull/5 (the privacy page): **DO NOT MERGE** until build +21. Also update Play Data safety from `PLAY_DATA_SAFETY_21.md` then.
- Build order: +20 goes to production first, then +21 (the in-app Eagle Eye + usage counters). After the +21 phone test, merge feat/phase2-design into main.

---

## FOUNDER TO-DO, in order

### A. Merges (GitHub: open the link > green "Merge pull request" > "Confirm merge")
1. kampus-site #7 (SEO): https://github.com/Broeshasha/kampus-site/pull/7
2. kampus-site #6 (this week's pack): https://github.com/Broeshasha/kampus-site/pull/6. Get a native read of the Arabic first. **This publishes it.**
3. kampuslinkapp #6 (SEO): https://github.com/Broeshasha/kampuslinkapp/pull/6
4. kampuslinkapp #7 (pack checks): https://github.com/Broeshasha/kampuslinkapp/pull/7
5. kampuslinkapp #8 (nightly job): https://github.com/Broeshasha/kampuslinkapp/pull/8
6. kampuslinkapp #9 (Eagle Eye texts): https://github.com/Broeshasha/kampuslinkapp/pull/9
7. kampuslinkapp #10 (Eagle Eye page): https://github.com/Broeshasha/kampuslinkapp/pull/10
- Each merge to main rebuilds kampus-link.com. That is safe, because none of these change the app.
- If GitHub says "conflict" on #9 or #10 after the others, stop and tell Claude.
- **Do NOT merge kampus-site #5.**

### B. Cloudflare: let AI search see Fhemt (2 min)
1. https://dash.cloudflare.com > click **kampus-link.com**.
2. Open **AI Crawl Control**. On older menus it is under **Security > Bots**.
3. Turn **OFF** "Manage your robots.txt" (it may say "Managed robots.txt").
4. Make sure **"Block AI bots" is OFF**.
5. Tell Claude. The SEO session then checks the live files.

### C. Put Eagle Eye online (about 15 min; slow steps in `eagle/README.md`)
1. **Supabase** > Authentication > URL Configuration > Redirect URLs > add `https://eagle.kampus-link.com/**` > Save.
2. **PowerShell** (you log in to Cloudflare in the browser window that opens):

   ```powershell
   wrangler login
   ```

   ```powershell
   python C:\kampuslink-eagle\eagle\deploy.py --create
   ```

3. **Cloudflare** > Workers & Pages > **fhemt-eagle** > Custom domains > add `eagle.kampus-link.com`.
4. **Cloudflare Zero Trust** (free plan) > Access > Applications > Add > **Self-hosted**:
   - name "Eagle Eye", hostname `eagle.kampus-link.com`
   - policy **Allow** > **Emails** > type your own email
   - login method: one-time PIN
5. Open https://eagle.kampus-link.com: type your email, enter the code, then sign in with Google (your admin account).

### D. Every Monday
- Telegram says "Your weekly pack is ready". Read the PR, get the Arabic/French checked, then merge or close it.
- Answer the decision buttons by Tuesday evening. This only works once the journey is set up (step F).

### E. Later, in order
1. +20 to production.
2. Ask for build +21. Phone test: Me > Founder tools > **Eagle Eye** > "Compute now".
3. Before +21 goes to Play: merge kampus-site #5 (privacy) and update Play Data safety.
4. After the +21 phone test: merge feat/phase2-design into main.

### F. When you want the "Building Fhemt" posts
- Make a long random password.
- Type it in Eagle Eye > Journey (with your chat id). Tick the public numbers and switch the journey on.
- Save the same password in GitHub as the secret `JOURNEY_KEY`.

## Small things for later (not blocking)
- kampus-site's Cloudflare preview build fails on every PR branch. Main deploys fine.
- «الجاد» (a competitor name) is also the ordinary word "serious", so a draft that uses it is flagged and redrafted once.
- The Arabic/Darija rule word lists still need a native check.
- Phase 2: a marketing card in Eagle Eye, a weekly "3 decisions" note, and a public investor page.
