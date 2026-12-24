# MARKETING STATE (read this first to continue the marketing work)

Updated: 24 Dec 2026, evening. Branch: `claude/marketing-daily-133245`. Founder approved this work on 24 Dec.
Rules: users are minors (no fake people, reviews or numbers; no guilt, fear or bac countdown). All Arabic = "needs native
check". Never print secrets. Never write in `C:\fhemt-video-factory`. No Flutter build. The founder types keys himself.

## 1. Daily drafts (Telegram)

- Details and commands: `docs/marketing/POSTING_ASSISTANT.md`.
- Why nothing was sent before: all 109 videos were `ready = false` and the old code waited for `/ready`. Also GitHub's
  schedule was hours late (24 Dec: the 09:00 run came at 16:24, the 12:30 run never came).
- Fixed on the branch: no `/ready`, on time (follows "Telegram daily posts"), `/done`, `/science-ok`, LinkedIn, daily report.
- Tested on GitHub from the branch, 24 Dec 21:31: dry run green; then ONE REAL DRAFT (FH-A01) sent to the founder.
- **It runs every day only after the PR is merged to main** (GitHub runs schedules only from main).

Captions against the videos (frames of all 109 videos looked at, 24 Dec): every caption fits its video. Notes:
- FH-A02, A03, A06, A09, A16, A17, T-A2, T-A4, FH-C01 show the app's home screen with a small line "about 25 weeks before the
  bac". It is out of date and can look like a countdown. They come last in their group and the draft warns the founder.
  Best fix later: render them again with a screen without that line (video factory is on hold).
- FH-A04, A07, A10, A11, A13, A15, A19, T-A3, FH-C02 show a chemistry question on the phone. Its text is in the checked
  bank (content repo, `bac/3AS/SE/CHEM/chapter_01/extras.json`, "2023"). The draft says so.
- FH-A08: the Arabic says "24 colours"; the video shows 24 pens, some with the same colour. Ask the native reader.

## 2. LinkedIn

12 drafts in `drafts.json` (LI-01 to LI-12), Tuesday + Friday 09:00, first one Friday 25 Dec if merged before. No numbers:
`docs/marketing/NUMBERS_WHITELIST.txt` is empty and `JOURNEY_KEY` is not set, so the bot has no real totals to use.

## 3. Search engines

Live on 24 Dec: `robots.txt` and `sitemap.xml` answer 200 on both site.kampus-link.com and kampus-link.com (short version).

| PR | State | Why |
| --- | --- | --- |
| [app PR 6](https://github.com/Broeshasha/kampuslinkapp/pull/6) | OPEN | it changes Arabic text (list below) |
| [site PR 7](https://github.com/Broeshasha/kampus-site/pull/7) | OPEN | it adds the Arabic brand name (list below) |
| [site PR 9](https://github.com/Broeshasha/kampus-site/pull/9) | OPEN | IndexNow: key file + ping after each deploy |

The founder's condition was "merge if NO Arabic text changes". Arabic strings for the native check:
1. App PR 6, title of the home page. Old: `فهمت · Fhemt — راجع للباك`. New: `Fhemt (فهمت) – free bac 2027 revision app for Algeria`.
2. App PR 6, new footer link: `المدونة · Blog` ("the blog").
3. Both PRs: the brand name `فهمت` in titles, descriptions, search data and `llms.txt`. No other Arabic.

Merging app PR 6 rebuilds the live web app (static files only; no app code changed since the last live build, checked 24 Dec).
Site PR 7 has a red "Workers Builds" check. Every branch of kampus-site has it (PR 5, 6, 7, 8 too) and main still deploys.
After a merge, check that these answer 200: robots.txt, sitemap.xml, llms.txt on both sites.

IndexNow is only for site.kampus-link.com. Google does not use it. After merging PR 9: Actions > "Tell the search engines"
must say "answer 200" or "answer 202".

## 4. Google Search Console: the founder's clicks

1. Open https://search.google.com/search-console and sign in with your Google account.
2. Top left menu > **Add property** > the RIGHT box **URL prefix** > type `https://site.kampus-link.com/` > **Continue**.
3. Open **HTML file**. Copy only the file name (like `google1234567890abcdef.html`) and send it to Claude. It is not a secret.
   Do NOT press Verify yet. Keep the tab open.
4. Claude adds the file, deploys, and says "ready".
5. Press **Verify**.
6. Left menu **Sitemaps** > type `sitemap.xml` > **Submit**.
7. Do the same for `https://kampus-link.com/` if you want (its file goes in the app repo, folder `web/`).

For Claude, step 4: Cloudflare redirects `/x.html` to `/x`, and Google does not follow redirects for this file. So add to
kampus-site TWO things: the file (content: `google-site-verification: <file name>`), and a file `_redirects` with
`/<name>.html /<name> 200`. Before "ready", `curl -i` on the exact address must answer **200**, not 307.
If it does not: use the DNS way (Step C in `docs/marketing/FOUNDER_STEPS.md`), one TXT record covers both sites.

## 5. Waits for the founder

1. Merge the daily drafts PR.  2. Merge site PR 9.  3. Decide on app PR 6 and site PR 7 (Arabic list above).
4. Search Console clicks.  5. A native reader for the Arabic captions, a teacher for the science videos.

Not touched: app PR 2, 7, 9, 10 and site PR 5, 6, 8. (App PR 7 and 9 change no file of this work.)
