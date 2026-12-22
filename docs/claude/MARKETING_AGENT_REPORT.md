# Fhemt marketing agent - report (21 Dec 2026)

Status: **built and tested. Waiting for the advisor's review.** No real run, no deploy, no merge has happened.
- App repo: PR https://github.com/Broeshasha/kampuslinkapp/pull/5, branch `claude/marketing-agent-1a10b3` (code in `tools/marketing/`, texts in `docs/marketing/`,
  workflow `.github/workflows/marketing_weekly.yml`). PR to main, NOT merged.
- Website repo: PR https://github.com/Broeshasha/kampus-site/pull/4 (blog foundation), NOT merged.

## 1. How it works (one Monday)

1. **07:00 Algiers**, GitHub starts the job (or you press "Run workflow").
2. It reads the **playbook** `docs/marketing/PLAYBOOK.md` (placeholder headings now; paste the advisor's text there).
3. It reads **real facts** from the public CDN only, the same files every phone downloads
   (`files.kampus-link.com/v2/brain/`): skill title + key idea + worked example (ladder), how often the skill came up
   in bac papers and in which years (bac_frequency), common mix-ups and their fix (misconceptions), our own
   practice questions with explanations (placement). Nothing else can be read: the code refuses any other path.
   No Supabase, no student data.
4. **The free AI (Google Gemini)** drafts, in about 5 calls:
   - 2 SEO articles. Types rotate weekly: lesson summary / bac-style exercise with OUR step-by-step correction /
     revision tips. Subjects rotate over 9 subjects; inside a subject the skills most used in the bac come first.
     Languages: one Arabic (MSA) and one French article. Each has a main search query, meta title (60 max),
     meta description (155 max), slug, FAQ (3-6), source ids and a soft Google Play line.
   - 2 LinkedIn posts in English (founder story, build in public).
   - 5 Telegram posts in Darija.
   - Captions + hashtags for this week's videos (list in `docs/marketing/VIDEOS_THIS_WEEK.txt`; if empty: 3 caption
     ideas for "Spark explains a mix-up" clips).
5. **The rule checker** (plain code, no AI) checks every item: invented % or "N students" (only numbers in
   `NUMBERS_WHITELIST.txt`, or written word for word in the cited source, pass), fear / guilt / pressure words
   (ar, Darija, fr, en), "best / #1 / the only / الأفضل / le meilleur", competitor names (`COMPETITORS.txt`), missing
   or unknown sources, too long / too short, Arabic or French not marked NEEDS NATIVE CHECK, anything about a real
   student (names, quotes, reviews), links to unknown sites. A flagged item is **redrafted once** (one AI call for
   all flagged items); if it still fails it is **dropped, with the reason** written in the pack.
6. **One Pull Request** on kampus-site with: the article pages (`/blog/<slug>/`), the updated blog index and
   sitemap.xml, and `packs/PACK_<date>.md` (all social texts, ready to copy; this file is never shown on the website).
7. **One Telegram message** to you: "Your weekly pack is ready: <PR link>, N items, M flagged."

Bac exercises: the public files have no real bac paper text. So the "bac" article uses our own worked example /
practice question and says it is "in the style of the bac, written by Fhemt"; it may say in which bac years the
skill came up (real data). It never claims to be the real bac paper. When a public bac file exists, it can be added.

## 2. Where the blog lives: site.kampus-link.com/blog (my proposal)

kampus-link.com is the app's own Cloudflare Worker (the Flutter web app, every unknown path shows the app). Serving
/blog there means changing the app's web router (`web_router.js` / `wrangler.jsonc`) and deploying the app's main
branch, or adding a second Worker route on the main domain. Both touch the live app domain. site.kampus-link.com is
the plain static website (kampus-site, Cloudflare static files) that already holds the legal pages: adding /blog
there touches nothing in the app and goes live with one merge. So: **site.kampus-link.com/blog now.** The address is
one line in `config.json` (`site_base`); moving to kampus-link.com/blog later is possible with redirects.

## 3. Your one-time steps (slow version: `docs/marketing/FOUNDER_STEPS.md`)
- A. Create the free AI key in Google AI Studio and save it as the GitHub secret `GEMINI_API_KEY` (5 min).
- B. Create a fine-grained GitHub token limited to kampus-site (Contents + Pull requests: read and write), save it
  as the secret `KAMPUS_SITE_TOKEN` (7 min). Expiry 1 year: put a reminder.
- C. Google Search Console: add the Domain property kampus-link.com, add one TXT record in Cloudflare DNS, Verify,
  then submit `https://site.kampus-link.com/sitemap.xml` (after the blog foundation PR is merged).
- D. First real run: Actions > Marketing weekly pack > Run workflow (only after the advisor's OK).
Secrets are typed only into GitHub's secret box. Never in a chat.

## 4. What a weekly approval looks like (about 15 minutes)
1. Telegram: "Your weekly pack is ready: <link>, 11 items, 1 flagged."
2. Open the link (the Pull Request). Tab **Files changed**: open `packs/PACK_<date>.md` (click "..." > View file for
   a readable page). Read the 2 articles' titles and the social posts. Ask a native speaker for the Arabic / French.
3. Happy: click **Merge pull request** > Confirm. The 2 articles are live on site.kampus-link.com/blog a minute later.
   Not happy: click **Close pull request**. Nothing is published.
4. Copy the LinkedIn / Telegram texts and captions from the pack file (copy button on each grey box) and post them
   yourself, when you want.
5. Please merge or close each pack before the next Monday. If an old pack is still open, the Telegram message says
   so; if GitHub then shows a "conflict", press Run workflow with **rebuild** ticked: it makes a fresh pack.

## 5. Costs and limits
- **$0.** Gemini free tier (no billing), GitHub Actions (about 1-2 minutes a run; at most 3 tries on Monday; hard
  cap 10 minutes), Cloudflare static site (free). The agent uses about 6 AI calls a week.
- Google changes the free limits from time to time. If the free quota is used up: the 11:00 and 15:00 tries run
  again; after the 15:00 try you get "Pack delayed". Nothing breaks; no retry storm.
- Free-tier prompts may be used by Google to improve its products: fine here, only public content is sent.
- Quality: the AI can still be wrong about maths. The checker stops lies about numbers and tone, not every maths
  mistake: your read (and the native check) before merging stays the real safety.

## 6. Switch the AI model, or stop the agent (one line each)
- Switch: edit `tools/marketing/config.json`, line `"model": "gemini-2.5-flash"` (and `"fallback_model"`).
- Stop: GitHub > Actions > "Marketing weekly pack" > "..." > **Disable workflow**.

## 7. Safety summary
No auto-posting, no social logins. Nothing is published without your merge or your own hands. No student data goes
to the AI, ever. Gemini terms: you, an adult, are the API user; this is an internal drafting tool, not an app feature
for minors (written in `tools/marketing/README.md`). If the AI or GitHub fails: one Telegram line, then nothing until
the next Monday.

## 8. Tests (48 pass at first build, 66 with section 10, `python -m unittest discover -s tools/marketing -p "test_*.py"`)
- Rule checker with planted violations (18): every rule catches its bad text in its languages; clean items pass;
  a number or name that is in the cited source is allowed; word edges (no false alarm on "blazy").
- HTML template (11): Arabic RTL / French LTR, title, description, canonical, hreflang, Open Graph, JSON-LD Article +
  FAQPage with the fields Google needs, FAQ also visible, only the 2 JSON-LD scripts, AI text escaped (planted
  `<script>`), sitemap valid XML, robots, foundation files, CSS has no left/right.
- Agent (19): full dry run with the fake AI, only `v2/brain/` facts reach the AI, CDN path guard, redraft once then
  keep, still failing -> dropped with reason, quota during redraft keeps the clean items, quota on an early try =
  silent, on the last try = one "Pack delayed", manual failure = one line and no PR, week already done = nothing,
  real run (fake GitHub) = one PR + one message, Gemini client (key only in the header, 429 -> wait once -> fallback
  model -> quota error, 400 not retried), GitHub flow (new branch from main, never merge, failed PR removes the branch).
- Dry run on the LIVE public CDN (fake AI): 12 items, facts from math + philosophy this week. Pages checked on a
  phone-width screen (RTL, FAQ, Arabic Play badge).
- NOT done (on purpose): a real Gemini call, a real PR from the agent, a real Telegram message. One real run only
  when you say go.

## 9. Questions for the advisor - ANSWERED 21 Dec
1. site.kampus-link.com/blog: **YES**.
2. One Arabic (MSA) + one French article a week, Darija only for Telegram posts and captions: **YES** (as built).
3. `gemini-2.5-flash`, fallback `gemini-2.5-flash-lite`: **YES** (as built).
4. Competitor list: **DONE**. `docs/marketing/COMPETITORS.txt` now has Oustad, Bac Feljib / الباك في الجيب, Eljad /
   الجاد, Bac dz, DeepBac, Karras, Darrasni, Nadjah, Study League, MasterBac, BoostBac (+ the 4 earlier examples).
   The checker matches whole words, ignores case and spaces / dashes / dots inside a name ("Bac-DZ", "BacDZ",
   "Deep Bac"), and Arabic names also with و / ف / ب / ل / ك / ال in front. Tested with planted names, and with
   look-alikes that must NOT match ("the bac", "deep learning", "Master the bac", "الجادة"). Arabic spellings and the
   Arabic/Darija word lists stay NEEDS NATIVE CHECK. One side effect for the advisor: "الجاد" is also the normal word
   "serious", so a text that uses it is flagged and redrafted once.
5. `packs/` never public: **DONE, automatic**, in two places.
   - kampus-site (PR #4): `.assetsignore` hides `packs`, `*.md`, `.github`, `tools`. A GitHub check "Drafts never
     public" (`.github/workflows/private-guard.yml` + `tools/check_private.py`, with its own tests) runs on every PR
     and push. It goes red if `.assetsignore` is missing or does not hide packs/ and *.md, or if a wrangler config is
     ever added whose upload folder would include them. After every merge to main it waits 2 minutes for the deploy,
     then asks the live site for every packs/ file: anything other than 404 = red (GitHub e-mails you).
   - The agent: a test builds a full pack (with journey, chart, investor draft) and proves every file it writes is
     either a public page (blog/, sitemap.xml) or hidden by `.assetsignore`, that no page or the sitemap links to
     /packs/, and that the agent's `.assetsignore` is the same as kampus-site's.

## 10. ADDED 21 Dec: Building Fhemt (build in public), with Eagle Eye

The founder's idea (advisor OK 21 Dec). Eagle Eye will hold a weekly journey snapshot of the numbers and events YOU
tick as public, plus a decision log. Agreed with the Eagle Eye session: its SQL 188+ (built after its Phase 1, after
the advisor's OK), functions `god_journey_public`, `god_decision_propose`, `god_decision_answer`.
**Advisor change 21 Dec: these 3 functions are service_role ONLY** (the public app keys cannot run them). The agent
calls them with the EXISTING GitHub secret `SUPABASE_SECRET_KEY` (the same one the brain nightly job uses; sent only
in the request headers, never printed or logged) instead of the anon key. `JOURNEY_KEY` stays as a second lock
checked inside the functions (you type it, stored as a hash), an off switch, and any count 1-9 shown only as "<10". Until that exists, the pack
says "Building Fhemt part skipped" and everything else works as before.

When the snapshot exists, the weekly pack ALSO has:
- **Building Fhemt - Week N**: 1 LinkedIn post (English) + 1 Telegram post (Darija), presented by Spark: what
  happened, 1 public number, 1 decision + why, 1 lesson. Honest, also in a bad week.
- **A chart image** (`packs/charts/building-fhemt-week-N.png`): only your public numbers, Fhemt navy + amber. A value
  "<10" is written as text, never turned into a number.
- **The "Our journey" page** `site.kampus-link.com/blog/journey/`: your public milestones and decisions, in your own
  words, newest first. It grows week by week and changes only through the same Pull Request (your merge).
- **A monthly investor update** (first Monday of the month): English, 1 page (growth, learning results, key
  decisions, next month, honest challenges), in `packs/INVESTOR_UPDATE_<month>.md`. A draft: you edit it and send it.
- **Monday decision questions**: the AI proposes 2-3 questions with 2-3 options from your public numbers. Each comes
  as a Telegram message with buttons. Your press goes only into Eagle Eye's decision log; nothing in the app changes.
  The agent collects presses on Monday 18:30, Tuesday 09:00 and Tuesday 19:00 (Telegram forgets presses after 24 h,
  so answer by Tuesday evening). A press that could not be saved is kept and tried again at the next collection.

Safety: the agent keeps only the agreed fields of the snapshot (anything else is thrown away before the AI sees it).
The rule checker also rejects security details, internal costs and learning-engine internals, and any number that
is not one of your public numbers. One more secret later: `JOURNEY_KEY` (steps in FOUNDER_STEPS.md, step E, only
when Eagle Eye says its part is live). AI calls: about 8 a week (9 on the first Monday of a month).
Tests: 75 pass after the advisor review (18 for this part: public-only fields, "<10", off switch, chart, page, rules, buttons, answers).
