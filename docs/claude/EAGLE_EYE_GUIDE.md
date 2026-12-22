# Eagle Eye: the founder's guide (plain English)

Eagle Eye is one page that shows all of Fhemt. You use it to decide fast.
- Phone: Me > Founder tools > **Eagle Eye (founder)**.
- Laptop (best): **https://eagle.kampus-link.com** (its own small page, not the app). Cloudflare first asks your e-mail and a code,
  then **Sign in with Google** with your admin account. Setup steps: `eagle/README.md` on branch feat/eagle-eye-web (PR #10).
- The app's web version (kampus-link.com/#/founder/god) comes with +21 only.

Only accounts with `profiles.is_admin = true` can open it. The server checks again on every call: a student or a signed-out phone gets "not_admin" and sees nothing.

## The privacy rules (users are minors)
- Totals and percentages only. No names, ids, usernames, e-mails, or wilaya.
- A group of 1 to 9 students shows as **"<10"**. A "<10" is never turned into a number.
- A sum that includes a "<10" day ends with **"+"**. It means "at least" (a "<10" day counts as 1).
- A percentage is shown only when at least 10 students are behind it. Otherwise you see "—".
- 0 stays 0. It says that a job is broken, and it names nobody.

## How the numbers arrive
- **Live tiles** (the 5 at the top) are light queries. They are kept 5 minutes. Pull down (or press the round arrow) to refresh now.
- **Daily numbers** (charts, tables, top 10 lists) are computed once a day at 03:50 Algiers by the GitHub job "Eagle Eye daily numbers", into the table `god_daily`.
  - Your button **"Compute now"** (in Growth) does today and yesterday, at most once every 10 minutes.
  - The GitHub job starts only after the next merge to main. Until then, use "Compute now".
- **Each card loads on its own.** If one source is slow, only that card shows "Try again".
- **Offline**, every card shows the last saved numbers with "Offline: saved copy from <date>".
- Plans, placement, "Get ready", Reels cards and challenges are counted only by the new app (build 21 and later), once a day. Older phones count as "Older app".

## 1. Today at a glance (5 tiles)
Arrow up/down = better/worse than last week. No arrow = fewer than 10 students on one side.

| Tile | Meaning | Good | If it is bad |
|---|---|---|---|
| New students today | sign-ups since midnight vs the same time last week | rising in campaign weeks | check the Play listing and the marketing posts |
| Active today | students who did at least 1 learning action today (study time, cards, Daily 5, a quiz answer) vs the whole same day last week | > 30 % of "Active this week" | read Notifications (are pushes sent?) |
| Active this week | learned at least once in the last 7 days | grows every week | look at "Came back after 7 days" |
| Came back after 7 days | of last week's new students, % who learned this week | 30 % or more is good for a study app | onboarding or the first days are weak: talk with Claude |
| System | the worst light of System health | GREEN | read the red line in System health and do "What to do" |

## 2. Growth
- **Sign-ups per day** and **Active per day**: 30 or 90 days. A bar of "<10" is a thin grey line (never a made-up height).
- **By stream**: sign-ups per bac stream over the window.
- **Come back by sign-up week**: D1 = learned the next day, D7 = learned on days 7-13, D30 = learned on days 30-36. Shown only when the window has passed and there are 10+ students. Good: D1 > 40 %, D7 > 25 %, D30 > 15 %.
- **App versions (7 days)**: "1.4.1+21" and later report themselves. "Older app" = 1.4.0 or 1.4.1+20, which do not report.
- **Play installs**: once a week (Monday), open Play Console > Statistics. Type the number of the week, then press Save. Only you can type it, and every save is logged.

## 3. Learning (brain)
- **Plans started / finished**: student-days in the last 7 days. Good: finished is more than half of started.
- **Placement done** and **Offline "Get ready" used**: student-days in the last 7 days.
- **Skills solid per week**: skills that became "solid" (from the session recap).
- **Average success**: the % of quiz answers that were right that day. Good: 55-75 %. Under 50 % means the content is too hard, or the plan gives too-hard items.
- **Top 10 struggle chapters** (30 days, 10+ students each): send this list to the content team.

## 4. Content health
- **Mistake reports per day**: only "Report a mistake" on content (cards, questions, lessons, exams...). Reports about people or chat are never shown here. More than 10 on one day means a broken item. Look at the top list.
- **10 most reported items**: kind + item number + the most common reason (only the app's fixed reasons: wrong answer, typo, unclear, translation, other; a typed note is never shown). Send them to the content team.
- **10 questions most often wrong** (first try, 10+ students): over 70 % wrong is often a wrong key or an unclear question. Ask the content team to check them.
- **Modules live in V2**: how many modules students read in V2.

## 5. Notifications (7 days)
For each kind you see: sent, opened (%), studied within 2 h (%), failed.
- Good: opened 20 % or more, studied 10 % or more, failed under 2 %.
- **Held / paused kinds**: kinds you or the autopilot stopped.
- To send an announcement, open **Notifications (send, history, stats)** at the bottom.

## 6. Features
- Daily 5 done per day.
- Night Battle players per night.
- Challenges sent and played.
- Reels cards seen.

If a line drops to 0 suddenly, look at System health.

## 7. System health (green / amber / red)
| Line | Green | What to do when red |
|---|---|---|
| kl-push heartbeat | under 90 min | Cloudflare > Workers > kl-push > Logs. Then tell Claude. |
| Brain nightly | last run under 30 h, no undo | GitHub > Actions > Brain nightly. Students are not affected. |
| Autopilot daily check | today's check is OK | It retries by itself. If it is red 2 days in a row, tell Claude. |
| Telegram jobs | today's posts are on time | Nothing (they retry). Tomorrow runs normally. |
| Night Battle job | 7+ days ready | GitHub > Actions > Night Battle. Tell Claude. |
| Daily 5 days ready | 30+ days | kl-push restarts the job every hour. If it is still red tomorrow, tell Claude. |
| Database size | under 350 MB of 500 | Tell Claude. Old logs can be cleaned. Lessons are never deleted. |
| Notifications today | under 5 % failed | Switch "Notifications V2" to off (see section 8), then tell Claude. |
| Dashboard daily job | yesterday is saved | Press "Compute now". |
| Telegram alerts today | none open | Read them. Each one says whether you must act. |
| R2 size / Modal spend | grey (the app cannot read them) | Cloudflare > R2 > Overview / modal.com > Usage |

Grey = unknown (you are offline, or the app cannot read it). Grey never counts as red.

The **last 20 Telegram alerts** are listed under the checks.

## 8. Switches: change them, and the way back
Tap a switch to open "Are you sure?". It shows **what will happen** and **the way back**.
- For the 3 dangerous ones, you must type **YES** in capital letters.
- Only the values in the list can be set. The server refuses anything else.
- Every change is saved: who, when, the old value and the new value. The last changes are shown under the switches.
- "Videos" and stage4_models "auto" are **not** settable here (advisor only).

| Switch | Values | Danger | The way back |
|---|---|---|---|
| Content V2 for all students (%) | 0, 1, 5, 10, 25, 50, 75, 100 | YES | Set 0: those students read V1 at the next start. Progress is kept. |
| Brain (study plan) | off / testers / on | YES | Set testers or off. Phones follow within a day. Saved data stays. |
| Brain order on Home | off / on | | Set off. |
| Push times planner | rules_v1 / shadow (now on production) / brain_v1 | | Set shadow (normal rules + a brain log). It acts in 5 minutes. |
| Nightly models | all_shadow only | | Already the safe value. |
| Notifications V2 | off / on | YES | **off = the emergency OFF line**: V2 stops, the old pushes and the old Night Battle reminder come back. on = the same as SQL 157. It acts in 5 minutes. |
| Play rollout % | a note only | | Change the note. Nothing changes for students. |
| Videos | (read-only, CDN file) | | NOTIF_RUNBOOK A7b. |

If Eagle Eye itself is broken, every switch also has its own SQL file in `backend/sql/` (the RUN and its ROLLBACK). Ask Claude or the advisor first.

## 9. Journey + decisions (build in public)
Open it from the bottom of Eagle Eye: **Journey + decisions (what goes public)**.
- **Nothing is public until you tick it.** Off = the marketing agent gets "off" and posts nothing about numbers.
- **Who can read it**: only the marketing job on GitHub. It uses the Supabase secret key that GitHub already has
  (`SUPABASE_SECRET_KEY`; no new secret). Apps, students and signed-out phones cannot call these functions at all.
- **Key (second lock)**: type a long secret (24+ characters), the same one you type as `JOURNEY_KEY` in GitHub for the
  marketing agent. Only a scrambled copy is kept; nobody can read it back. To change it, type a new one (the old one
  stops working).
- **Chat id**: your own Telegram chat id. Only button presses from this chat are accepted (third lock).
- **Ticks**: each number or section you tick goes into the weekly "Building Fhemt" note, for finished weeks only,
  good weeks and bad weeks. 1-9 is always "<10". No costs, no security details, no brain internals ever leave.
- **Milestones**: pick a number and a threshold ("100 students a week"). It is marked reached by the first finished
  week that gets there.
- **Decision log**: every Monday the marketing agent may send you 2-3 questions with buttons in Telegram. Your press
  only writes the log. It never changes the app. You can also write your own decisions here. If you pick a number to
  check, "what happened" fills itself 2 weeks later (before -> after); you can always write it yourself.
- Stop everything at once: switch **Journey feed on** off.

## If Eagle Eye itself breaks
- The page says "Could not load": press Try again. Offline, you still see the saved numbers.
- To turn Eagle Eye off (advisor only): `186_ROLLBACK_GOD_MODE_FUNCTIONS.sql`. Nothing is deleted, and the app simply shows "not available".
- Students never depend on Eagle Eye. The only student-side part is the once-a-day `app_seen` report of the new app, and the app ignores it when it fails.
