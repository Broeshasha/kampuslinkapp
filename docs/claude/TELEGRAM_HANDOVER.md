# Telegram auto-posting fix: handover to the lead engineer (2 Dec 2026)

Done by a separate parallel session. It did NOT touch app code or `feat/phase2-design`.
Files changed: `tools/social/telegram_post.py`, `tools/social/test_telegram_post.py`,
`.github/workflows/telegram_daily.yml`, plus this note.
Branch `fix/telegram-reliable` -> fast-forwarded into `main` (commit a119200, founder approved this merge).
Please copy the short summary at the end into `docs/claude/ENGINEER_STATE.md` (this session could not
write into your working folder).

## 1. Cause (why the channel posted almost nothing)

Run history of "Telegram daily posts" on main:

| Run | Fired (UTC) | Cron that fired | Result |
|---|---|---|---|
| 46738641172 | 1 Dec 20:31 | manual dispatch | solution posted (msg 11) |
| 46916115398 | 2 Dec 15:33 | `0 19 * * *` | session message posted at 16:33 Algiers (msg 12) |
| 46924417098 | 2 Dec 16:19 | `30 20 * * *` | red: "no poll state for 2026-12-02" |
| (none) | 2 Dec 12:00 | `0 12 * * *` | never fired |

- GitHub fired the 1 Dec 19:00 / 20:30 UTC crons about 20 hours late, and never fired the 2 Dec 12:00 poll.
  (The workflow reached main at 18:52 UTC on 1 Dec; top-of-the-hour crons are the most delayed ones.)
- The old workflow chose WHAT to post from WHICH cron string fired (`github.event.schedule`), not from the
  clock. A late cron therefore posted the wrong thing at the wrong time.
- The 21:30 solution needed the poll's message id from the Actions cache. No poll that day meant a red run.
- Checked and fine: default branch = main, secret names (`TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHANNEL`,
  `SUPABASE_URL`, `SUPABASE_ANON_KEY`), bot token valid. The old workflow did not commit files, so
  permissions were not the problem.

## 2. New design

**Schedule:** cron `2,17,32,47 5-20 * * *` = every 15 min from 06:02 to 21:47 Algiers (UTC+1, no DST).
The :02 offset avoids GitHub's busy top of the hour. The repo is public, so Actions minutes are free.

**Catch-up slots** (`WINDOWS` in the script, Algiers time). Each run sends only a slot that is due now and not
yet sent today:

| Slot | Window | Post |
|---|---|---|
| poll | 13:00-17:59 | «سؤال اليوم» quiz poll, short explanation |
| session | 20:00-21:29 | «حصة المراجعة الآن · 5 أسئلة جديدة في التطبيق» |
| solution | 21:30-21:59 | full reviewed solution as a REPLY to today's poll; skipped if no poll today |

- A passed window is skipped (never post late). Nothing after 22:00.
- The windows never overlap, so a run sends at most one post.

**Idempotency / state:** `sent.json` lives on the orphan branch **`telegram-state`** (never merge it anywhere).
- The workflow checks it out into `tg_state/`.
- The script writes the file right after a successful send.
- The "Save" step (`if: always()`, push retried 3 times) commits it. The workflow has `permissions: contents: write`.
- It is not on main, so the website deploy never sees these commits.
- Format: `{"days": {"YYYY-MM-DD": {"poll": {"message_id", "at", "item", "explanation"}, "session": {...},
  "solution": {...}, "health_alarm": "HH:MM"}}}`. Only the last 30 days are kept.
- The poll's explanation is stored in the state, so the 21:30 solution no longer needs Supabase or the CDN.
- `concurrency: telegram-post` serialises runs, so two runs never race on the state.
- Why not read the channel through the Bot API: a bot cannot read a channel's past messages
  (getUpdates only keeps 24 h and is consumed once), so that check would not be reliable.
- Known small risk: if Telegram accepts a post but the git push fails 3 times, the next run could send that
  post again. That run is red with "could not save sent.json".

**Health check:** in auto mode from 18:00, if today's poll was not sent, ONE run that day exits 1 (red, GitHub
emails the founder) with the reason in the job summary. It then sets `health_alarm` so later runs stay green.
A missing poll also means that night's solution is skipped (noted in the summary).

**Errors:** everything is built before the single API call. Any error means nothing is posted and the run is red.
The token is never printed (unchanged `send()`).

**Play Store link** (founder request: the pinned post already has it): only on **Sunday's solution** and
**Wednesday's session**. The line rotates through 5 Arabic lines (`LINK_LINES`, meanings in the comments):

- «حمّل فهمت مجانًا 👇» = "Download Fhemt for free 👇"
- «أسئلة أخرى مثل هذا في تطبيق فهمت 👇» = "More questions like this in the Fhemt app 👇"
- «تدرّب أكثر مع تطبيق فهمت 👇» = "Practise more with the Fhemt app 👇"
- «راجع للبكالوريا مع فهمت، مجانًا 👇» = "Revise for the bac with Fhemt, for free 👇"
- «كل يوم أسئلة جديدة في فهمت 👇» = "New questions every day in Fhemt 👇"

All other posts end without a link. The old «أسئلة أخرى مثل هذا في التطبيق 👇» line plus the link on every
solution is gone. Please add these 5 lines to `docs/claude/ARABIC_GLOSSARY.md`.

**Unchanged:** question picking (same Daily 5 pools, SE/M alternate, no repeat within 42 days), the `plain_math`
rule that skips items whose maths would not read as plain text, and the length limits.

## 3. Script and workflow interface

`python tools/social/telegram_post.py [--kind auto|poll|session|solution] [--dry-run] [--state-dir tg_state] [--now YYYY-MM-DDTHH:MM]`

- `auto` (default): sends what is due now.
- A kind: sends that post by hand, 07:00-22:00, and still never twice a day.
- `--dry-run`: prints the status, what is due now, and all 3 posts of today. It sends and saves nothing.
- `--now`: for tests only.
- Removed: `--day`, `--reply-to`, and the Actions-cache state.

Workflow dispatch input `mode`: `dry-run` (default) | `auto` | `poll` | `session` | `solution`.
Removed: the `push: telegram-test` trigger (it posted a real poll on every push to that branch).

**Tests:** `python -m unittest discover -s tools/social -p "test_*.py"` gives 16 OK. They cover the windows, a full day
with late and repeated runs, the missed-poll alarm once, no solution without a poll, the dry run writing nothing,
by-hand runs still once a day, a failed send recording nothing, and the link days and rotation.

## 4. Test done on 2 Dec

1. Dry run on `fix/telegram-reliable`: green. It showed the poll (q:6512, math, pools m=553 / se=297),
   the Wednesday session with a link line, and the solution with no link.
   https://github.com/Broeshasha/kampuslinkapp/actions/runs/46943742955
2. Seeded `telegram-state` for 2 Dec with `health_alarm: "known: old workflow missed the 13:00 poll"`, so the
   founder gets no email for a problem already known.
3. Real catch-up run at 20:01 Algiers: sent the session message (msg 13, with the Wednesday link). `sent.json`
   was committed. Checked on https://t.me/s/fehmtapp.
   https://github.com/Broeshasha/kampuslinkapp/actions/runs/46946426273
4. Fast-forwarded main to a119200 (no force push).

## 5. Open points

- 2 Dec has two session messages in the channel (msg 12 at 16:33 from the old workflow, msg 13 at 20:01).
  The founder may delete msg 12 by hand.
- 2 Dec 21:30 solution: skipped by design (no poll that day).
- Next automatic post: Thu 3 Dec, 13:00 poll (first run in its window about 13:02).
- If Cloudflare Pages builds previews for every branch, the `telegram-state` commits (up to 3 a day) may start
  preview builds. Exclude that branch in the Pages settings if it happens.
- The worktree `C:\kampuslink-tg` (branch `fix/telegram-reliable`) can be removed:
  `git worktree remove ../kampuslink-tg`.
- The old branch `telegram-test` is no longer used by the workflow.

## 6. Update 2 Dec (later): content change from the founder (no adverts)

- The 20:00 "session now · 5 new questions in the app" message is REMOVED. The 20:00 slot (20:00-21:29) is now
  «بطاقة اليوم» = "Card of the day".
  - One reviewed flashcard from the published module content: duel-pool entries with `src == 'card'`, the same
    pools as the Daily 5.
  - Same stream alternation as the poll, no repeat within 42 days (separate shuffle salt `telegram-card`).
  - Format: `بطاقة اليوم · <subject> · <stream>`, then `❓ front`, then `✅ back` (all lines of the back).
  - Plain text only: any card whose text contains `\(` or `\[` is skipped. Pools on 2 Dec: m 442, se 400 cards.
  - No link.
- Play Store link: ONLY on Sunday's 21:30 solution (one of the 5 rotating `LINK_LINES`). The Wednesday link is gone.
- State key `session` -> `card` (an old `session` entry counts as the card for that day).
  Dispatch modes: dry-run | auto | poll | card | solution.
- The dry run now shows today and the next 3 days (`--preview-days 4`).
- Glossary: «بطاقة اليوم» = "Card of the day". Lines no longer used: «حصة المراجعة الآن · 5 أسئلة جديدة في التطبيق».
- Dry run: https://github.com/Broeshasha/kampuslinkapp/actions/runs/46954957901 (green; 18 tests OK).

## 7. 3 Dec: merged to main + subject guard

- Main had moved (a736c6d: the Daily 5 pools now include shared `mix_only` subjects such as philosophy and
  history-geography). The channel would have posted them with no subject label, including a Francophonie card.
- Fix: `eligible()` and `eligible_cards()` keep only subjects in `SUBJECT_AR` (maths, physics, SVT); test added
  (19 OK). Main = 0f62184. Dry run from main is green:
  https://github.com/Broeshasha/kampuslinkapp/actions/runs/46992037806
- If a new science subject key is added to the pools, add its official Arabic name to `SUBJECT_AR`, or it
  never reaches the channel.

## Summary for ENGINEER_STATE.md

> 2 Dec: Telegram fixed (main a119200, see docs/claude/TELEGRAM_HANDOVER.md). Cause: GitHub cron fired the 1 Dec
> 19:00/20:30 UTC jobs ~20 h late and never fired the 2 Dec 12:00 poll; the old workflow chose the post by which
> cron fired. Now: every 15 min 06:02-21:47 Algiers, sends only what is due and not yet sent (poll 13:00-17:59,
> session 20:00-21:29, solution 21:30-21:59); state = sent.json on branch telegram-state (never merge); one red run
> if no poll by 18:00; link only Sun solution + Wed session. Test: session msg 13 sent at 20:01.
