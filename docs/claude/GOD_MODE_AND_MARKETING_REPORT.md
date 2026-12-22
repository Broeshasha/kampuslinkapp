# Eagle Eye + Marketing agent: one report (21 Dec 2026)

This report is for the founder and the lead engineer. It covers what was built, how it was tested, what went well,
and **every step and SQL file the founder must do, in order**.

**Status: nothing is live.** No SQL has been run on production. Nothing has been deployed or merged, no switch was
changed, and no release was built. Everything waits for the advisor's OK.

Details are in these documents:
- Eagle Eye: `docs/claude/GOD_MODE_REPORT.md`, the runbook `docs/claude/EAGLE_EYE_GUIDE.md`, and the SQL bundle
  `docs/claude/ADVISOR_BUNDLE_GOD_MODE.md`.
- Marketing: `docs/claude/MARKETING_AGENT_REPORT.md` and `docs/marketing/FOUNDER_STEPS.md`. Both are on the branch
  `claude/marketing-agent-1a10b3` (PR #5).

---

## 1. Where everything is

| Piece | Where | State |
|---|---|---|
| Eagle Eye (Phase 1 + 1.5): app, SQL, daily job, docs | branch `feat/phase2-design`, commits 613a08d … 72fedf0 (pushed) | done, tested, waits for the advisor |
| Marketing agent (weekly pack + Building Fhemt) | https://github.com/Broeshasha/kampuslinkapp/pull/5 (branch `claude/marketing-agent-1a10b3`) | done, tested, NOT merged |
| Blog foundation (site.kampus-link.com/blog) | https://github.com/Broeshasha/kampus-site/pull/4 | done, NOT merged |

---

## 2. Eagle Eye: what was built

**One founder-only page.**
- On the phone: Me > Founder tools > "Eagle Eye (founder)".
- On the web: kampus-link.com/#/founder/god, after the next merge to main.
- Only `profiles.is_admin` accounts see it. A student sees "This page is not available." and the app makes no call.

**Phase 1 (the brief's 11 points):**
1. **5 tiles** at the top: new today, active today, active this week, came back after 7 days, and system status.
   Each has an arrow vs last week. They are live, with a 5-minute cache.
2. **Growth:**
   - sign-ups per day over 30 or 90 days, by stream
   - active per day
   - D1 / D7 / D30 by sign-up week
   - the app version split
   - the Play installs number you type each week
3. **Learning:**
   - plans started vs finished, and average success
   - skills that became solid per week
   - the top 10 chapters where students struggle (= content to fix)
   - placement done, and "Get ready" used
4. **Content:** reports per day, the top 10 reported items, the top 10 wrong questions, and the modules live in V2.
5. **Notifications** for 7 days, per kind: sent, opened, studied within 2 h, and failed. Plus the paused kinds.
6. **Features:** Daily 5, Night Battle players, challenges, and Reels cards.
7. **System health** in green, amber or red, each with "what to do". It covers:
   - the kl-push heartbeat, the brain nightly (+ undo), the autopilot check, Telegram, the NB job
   - the Daily 5 horizon, DB size vs 500 MB, and the last 20 alerts
8. **Switches panel:** every launch switch in one list.
   - Changing one opens an "Are you sure?" sheet that says what happens and how to undo it.
   - notif_v2, brain mode and content % need you to type **YES**.
   - Only whitelisted values can be set. stage4 "auto" and videos "on" cannot be set here.
   - Every change writes an audit row: who, when, old value, new value.
9. **Daily job:** the heavy numbers are computed once a night at 02:50 UTC, after the brain nightly, into one row
   per day. There is also a "Compute now" button, usable at most once per 10 minutes.
10. **Offline and cheap:**
    - Each card loads on its own, with "Try again" if it fails.
    - The last numbers are saved on the phone with their date.
11. **Runbook** `EAGLE_EYE_GUIDE.md` in plain English: what each number means, what "good" looks like, what to do when
    a tile is red, and how to undo every switch.

**Phase 1.5 (journey + decisions):** a page at /founder/god/journey.
- The journey has an on/off switch and starts **off**.
- A key you type; only a scrambled copy (a hash) is stored.
- Your Telegram chat id.
- "Public" ticks on each number. **Nothing is public at the start.**
- Milestones (thresholds you set) and a decision log: question, options, your choice, why, and later "what
  happened".

**Privacy (users are minors):**
- Totals only.
- Any count from 1 to 9 leaves the server as the text "<10". A percentage based on fewer than 10 students is not shown.
- No names, ids, usernames or wilaya.
- Students and anon get `not_admin` (tested).

---

## 3. Marketing agent: what was built

**Every Monday at 07:00 Algiers** (or when you press "Run workflow"), a GitHub job does these steps:
1. It reads the playbook `docs/marketing/PLAYBOOK.md`. **It has headings only. You paste the advisor's text in.**
2. It reads real facts, only from the public CDN files every phone downloads: skills, worked examples, mix-ups,
   bac years, practice questions. No Supabase student data, ever.
3. The free Google Gemini AI drafts the pack:
   - 2 SEO articles (one in Arabic, one in French)
   - 2 LinkedIn posts (English)
   - 5 Telegram posts (Darija)
   - video captions
4. A **rule checker** (plain code, not AI) rejects any of these:
   - invented numbers
   - fear or pressure words
   - "best / #1 / الأفضل / le meilleur"
   - competitor names
   - missing sources
   - text that is too long
   - a missing NEEDS NATIVE CHECK mark
   - anything about real students

   A flagged item is redrafted once. If it still fails, it is dropped with the reason.
5. It opens **one Pull Request on kampus-site**. It contains the articles and `packs/PACK_<date>.md` with all the
   social texts, ready to copy.
6. It sends **one Telegram message** to you: "Your weekly pack is ready: <link>, N items, M flagged."
7. **You merge = published. You close = nothing happens.** It never posts anywhere by itself.

**The Building Fhemt part** works once Eagle Eye Phase 1.5 is live and JOURNEY_KEY is set:
- "Building Fhemt – Week N": 1 LinkedIn post + 1 Telegram post, with a chart made only from your public numbers.
- An "Our journey" page on the blog.
- A monthly investor update, as a draft you send yourself.
- Monday decision questions on Telegram with buttons. A button only writes to the Eagle Eye decision log and never
  changes the app. **Answer by Tuesday evening**, because Telegram forgets a press after 24 h.

**The blog address:** the agent proposes site.kampus-link.com/blog. Serving it from kampus-link.com/blog would touch
the live app's web router; the site option touches nothing in the app. The address can move later.

**Cost:**
- **$0**: Gemini free tier, about 8 AI calls a week, and about 1–2 GitHub minutes per run.
- If the free quota runs out, it tries again at 11:00 and 15:00. Then you get "Pack delayed", once.

---

## 4. How it was tested (what was done well)

| Check | Result |
|---|---|
| Eagle Eye SQL 184–189 on a local Postgres copy | all pass. Each TEST fails before RUN and after ROLLBACK, and RUN, TEST and ROLLBACK each work twice |
| Old app 1.4.0 safety | after each SQL step, the **1.4.0 fingerprint and the md5 + grants of 74 old functions are IDENTICAL**. Live switch values are unchanged. Only NEW tables and functions. No DROP, and the Store is not touched |
| Eagle Eye app tests | 36/36 pass. They cover "<10", the YES sheet, the whitelist, the audit row, offline copies, one slow card with Try again, and a student seeing nothing |
| Eagle Eye screenshots (demo data) | 11/11, in `docs/claude/screens_god/` (phone, laptop, each section, the switch sheet, the journey page) |
| Older app tests on the screens Eagle Eye touches | 125/125 pass. `flutter analyze` is clean |
| Eagle Eye daily job | 5/5 Python tests pass |
| Marketing agent | 66/66 tests pass. They cover: the rule checker with planted violations, the HTML (RTL, meta, schema), a full dry run with a fake AI, the public-only journey fields, "<10", the off switch, and the buttons |
| Marketing dry run on the LIVE public CDN (fake AI) | 12 items made. The pages were checked at phone width |
| The two sessions agreed one interface | the Eagle Eye SQL 188 functions match the agent's step E exactly |

**Good things worth noting:**
- Nothing was changed on production.
- Every secret is typed by you into GitHub or the app, never written in a file or chat.
- Every number that leaves Eagle Eye is one **you** ticked as public.
- Every post is a draft **you** approve.

**Honest limits:**
- R2 size and Modal spend cannot be read from the app. They show grey, with where to look.
- Versions, plans, placement, "Get ready", Reels and challenges are counted **only from build +21**. Older apps
  show as "Older app".
- The marketing articles: the AI can still make a maths mistake. The checker stops lies about numbers and tone, but
  not every maths error. **Your read and a native speaker's check before merging remain the real safety.**
- The public files have no real bac paper text. So "bac" articles use our own worked examples, "in the style of the
  bac", and never claim to be the real paper.
- The marketing Arabic/Darija word lists and the competitor list (4 names) need a native check and more names.

---

## 5. Questions for the advisor (send these with the bundles)

Eagle Eye (in `ADVISOR_BUNDLE_GOD_MODE.md`):
1. Is "anon + key (hash compare)" enough for the 3 journey functions, or should they be service-role only?
2. Is it OK that `kl_app_seen` keeps one row per student per day (build number + 8 small counters, deleted after 60
   days)?

Marketing (in `MARKETING_AGENT_REPORT.md`, section 9):
1. Is site.kampus-link.com/blog OK?
2. Each week, one Arabic (MSA) + one French article, with Darija only for Telegram and captions?
3. Model `gemini-2.5-flash`, with fallback `gemini-2.5-flash-lite`?
4. The word lists and the competitor list.
5. After the first pack merge, confirm that site.kampus-link.com/packs/... shows 404.

---

## 6. FOUNDER STEPS, all in one list (in order)

Do nothing before **step 1's OK**. Secrets go only into the GitHub "Secret" box or the Eagle Eye page, never into a
chat.

### Step 1. Send to the advisor (today)
- [ ] Send `docs/claude/ADVISOR_BUNDLE_GOD_MODE.md` (Eagle Eye SQL + 2 questions).
- [ ] Send the marketing PR https://github.com/Broeshasha/kampuslinkapp/pull/5, `MARKETING_AGENT_REPORT.md` and the
      blog PR https://github.com/Broeshasha/kampus-site/pull/4.
- [ ] Wait for the OK.

### Step 2. The SQL (only after the advisor's OK) — Supabase > SQL editor > New query
Run them in this order. Paste the whole file, then press Run. Send Claude the last line of each TEST.

| # | Run this file | Then this TEST | The TEST must end with |
|---|---|---|---|
| 1 | `backend/sql/184_GOD_MODE_SCHEMA.sql` | `backend/sql/185_TEST_GOD_MODE_SCHEMA.sql` | `ALL 5 PASSED` |
| 2 | `backend/sql/186_GOD_MODE_FUNCTIONS.sql` | `backend/sql/187_TEST_GOD_MODE_FUNCTIONS.sql` | `ALL 10 PASSED` |
| 3 | `backend/sql/188_GOD_JOURNEY.sql` | `backend/sql/189_TEST_GOD_JOURNEY.sql` | `ALL 10 PASSED` |

- If a file says **STOP**, stop and send that line to Claude. Nothing will have changed.
- **Never run a ROLLBACK file.** Those are for the advisor only.
- If the advisor answers "service-role only" to Eagle Eye question 1, file 188 changes first. Wait for the new file.

### Step 3. The app (build +21) — only when you ask for the build
- [ ] Ask Claude for build 1.4.1+21 and install it on your phone.
- [ ] Phone test: Me > Founder tools > **Eagle Eye** > press **Compute now** once. Check that the 5 tiles show numbers,
      then open each section.
- [ ] Open the switch list, but **do not change a switch** unless you mean to. Every change is recorded.
- [ ] If it is OK on the phone: upload to Play (internal testing first) as usual.

### Step 4. Merge to main (only after your phone test passes)
- [ ] `feat/phase2-design` → main. After that:
  - the web Eagle Eye works at kampus-link.com/#/founder/god
  - the nightly job "Eagle Eye daily numbers" starts. It needs no new secret: SUPABASE_URL and SUPABASE_SECRET_KEY
    already exist.

### Step 5. Marketing agent (after the advisor's OK) — slow steps in `docs/marketing/FOUNDER_STEPS.md`
- [ ] **A.** Create a free key in Google AI Studio and save it as the GitHub secret **`GEMINI_API_KEY`** (5 min, no
      billing).
- [ ] **B.** Create a fine-grained GitHub token for **kampus-site only** (Contents + Pull requests: read and write,
      1 year). Save it as the secret **`KAMPUS_SITE_TOKEN`** (7 min). Put a calendar reminder to renew it.
- [ ] Paste the advisor's playbook text into `docs/marketing/PLAYBOOK.md`. Also add your real public numbers to
      `NUMBERS_WHITELIST.txt` and more competitor names to `COMPETITORS.txt`.
- [ ] Merge PR #5 (the agent) into main. The Monday runs only start from main.
- [ ] Merge kampus-site PR #4 (the blog foundation).
- [ ] **C.** Google Search Console: add the Domain property `kampus-link.com` and add one TXT record in Cloudflare DNS.
      Click Verify, then submit `https://site.kampus-link.com/sitemap.xml`.
- [ ] **D.** First real run: GitHub > Actions > "Marketing weekly pack" > Run workflow. About 2 minutes later you get a
      Telegram message with the PR link.

The other secrets the agent uses already exist: TELEGRAM_BOT_TOKEN, FOUNDER_CHAT_ID, SUPABASE_URL and
SUPABASE_ANON_KEY.

### Step 6. Building Fhemt journey (when you want it, after Steps 2 and 4)
- [ ] Make a long random password (32 characters, from a password manager). Do not reuse one.
- [ ] Open Eagle Eye > **Journey + decisions**. Type the password as the key, type your Telegram chat id, tick what may
      be public, then switch the journey **on**.
- [ ] Save the same password in GitHub as the secret **`JOURNEY_KEY`** (step E in FOUNDER_STEPS.md).
- [ ] From the next Monday, the pack has the Building Fhemt posts and chart. The decision questions come to Telegram:
      press a button by Tuesday evening.

### Every week after that (about 15 minutes)
- Monday: open the Telegram link, read the pack (ask a native speaker for the Arabic and French), then merge or close
  it. Copy the posts and post them yourself.
- Answer the decision buttons by Tuesday evening.
- Glance at Eagle Eye. If a tile is red, follow `EAGLE_EYE_GUIDE.md`.

### How to stop or undo things (one line each)
- Stop the marketing agent: GitHub > Actions > "Marketing weekly pack" > "…" > **Disable workflow**.
- Change the AI model: edit `tools/marketing/config.json`, the `"model"` line.
- Stop the journey feed: Eagle Eye > Journey > switch **off**. The agent then skips the Building Fhemt part.
- Undo a switch: Eagle Eye > Switches. Each sheet shows the way back, and `EAGLE_EYE_GUIDE.md` lists every one.
- Stop the Eagle Eye nightly job: GitHub > Actions > "Eagle Eye daily numbers" > Disable workflow.

---

## 7. Left for later (Phase 2)
- A marketing card inside Eagle Eye: pack status, Search Console clicks and top queries, Telegram channel views.
- A weekly "3 decisions" summary note at the top of Eagle Eye. The Monday questions already work; the summary note
  does not exist yet.
- A public investor page (e.g. kampus-link.com/traction). It would read only your public numbers and have an off
  switch.
- Later: the Play installs API, instead of typing the number by hand.
