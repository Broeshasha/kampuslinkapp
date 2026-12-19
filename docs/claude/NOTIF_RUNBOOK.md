# Notifications V2 - runbook (for the founder)

When a Telegram message from the Fhemt bot starts with "Notifications", find its block below.
Each block says what it means and the ONE thing to copy into Supabase > SQL Editor > Run.
Only run a block when the message tells you to, or when Claude asks you to.

Table and function names are the final ones from SQL 151 / 153 / 155 / 157 and NOTIF_V2_INTERFACE.md (15 Dec 2026).
R1 / R2 are the same lines as in the header of 157_NOTIF_V2_ON.sql.

---

## R1 - Stop all new notifications NOW (notifications OFF)

Use it when: something looks wrong and you want everything stopped at once.
What happens: the old system (the one before V2) works again like before. Your test buttons still work.

```sql
update public.app_config set value = value || '{"mode": "off"}'::jsonb, updated_at = now() where key = 'notif_v2';
select value ->> 'mode' as mode from public.app_config where key = 'notif_v2';
```
Expected result: `mode = off`.

## R2 - Shadow mode (plan + log, send nothing)

Use it when: Claude asks for the one-day shadow test (decisions: ONE day, while you test with the test buttons).
What happens: V2 plans and writes its log; it sends nothing except your test buttons. The old system still sends.

```sql
update public.app_config set value = value || '{"mode": "shadow"}'::jsonb, updated_at = now() where key = 'notif_v2';
select value ->> 'mode' as mode from public.app_config where key = 'notif_v2';
```
Expected result: `mode = shadow`. To end the shadow day: run R1 (off), or R3 (on) after Claude checked the log.

## R3 - Notifications ON

Run the whole file `backend/sql/157_NOTIF_V2_ON.sql` (then `158_TEST_NOTIF_V2_ON.sql`), only with your yes, after the
shadow day and the phone proof. It switches V2 on AND turns off the old Night Battle push in the same step, so
nobody gets two. Do not type it by hand. Expected result: `mode = on | nb_server_reminder_off = true | ready = true`.
To go back: R1 (off) - or `157_ROLLBACK_NOTIF_V2_ON.sql` (also turns the old Night Battle push back on).

## R4 - Pause ONE kind (hold it)

Kinds: `study`, `channels`, `broadcast`, `nb` (Night Battle), `challenge`.
Use it when: one kind looks wrong (for example the study push text). The other kinds keep going.
Held pushes are kept, never sent. Replace `study` with the kind.

```sql
select public.notif_hold_kind('study', 'founder');
```

## R5 - Resume ONE kind

Use it when: an alert said a kind was PAUSED and Claude says it is fixed. Replace `study` with the kind from the alert.

```sql
select public.notif_release_kind('study');
```
Expected result: `"held"` no longer lists that kind.

## R6 - Send an announcement without the founder page

Use it when: the founder page is not ready. Change the texts, the times (Algiers time, `+01`), the route and the
audience. Max 50 characters for a title, 140 for a text, never `{name}`. One push announcement a day.
Audience examples: `{"all": true}` or `{"streams": ["se", "m"]}` or `{"langs": ["ar"]}`.

```sql
insert into public.kl_broadcasts (title, body, route, audience, starts_at, ends_at, push, card, status, confirmed_at, created_by)
select '{"ar": "فهمت", "fr": "Fhemt", "en": "Fhemt"}'::jsonb,
       '{"ar": "TEXT IN ARABIC", "fr": "TEXTE EN FRANCAIS", "en": "TEXT IN ENGLISH"}'::jsonb,
       '/daily5', '{"all": true}'::jsonb,
       timestamptz '2026-12-20 17:00+01', timestamptz '2026-12-20 21:00+01',
       true, true, 'scheduled', now(),
       (select user_id from public.kl_notif_admins order by added_at limit 1)
returning id, status, starts_at, ends_at;
```
Pushes start within 2 hours after `starts_at` (each student at a different minute, never in quiet time, inside the
2-a-day budget). The Home card shows from `starts_at` to `ends_at`.

To CANCEL it (replace 42 with the id the insert showed):
```sql
update public.kl_broadcasts set status = 'cancelled', cancelled_at = now(), updated_at = now() where id = 42 returning id, status;
```
The card disappears within 5 minutes; pushes not sent yet are skipped.

## R7 - Announcements list / log clean-up (only if Claude asks)

The founder page lists announcements with `notif_broadcast_list`. Without the page (SQL editor):
```sql
select id, status, starts_at, ends_at, confirmed_n, title ->> 'en' as title from public.kl_broadcasts order by id desc limit 20;
```
The 90-day log clean-up (`notif_retention`, logs only) runs by pg_cron if installed and by kl-push at 00:10. Running
twice is harmless. To stop the kl-push call (Claude decides):
```sql
update public.app_config set value = value || '{"retention_worker": false}'::jsonb, updated_at = now() where key = 'notif_v2';
```

---

## Alerts (Telegram) -> what they mean -> what to do

| Alert starts with | Means | Do |
|---|---|---|
| `Notifications - Yesterday: ...` (08:00 every day) | The daily summary. "paused kinds: none" = all fine. After the kl-push deploy of the health fixes (ADVISOR_KLPUSH_DEPLOY.md) it comes in EVERY mode; while V2 is off or shadow it has one more line: "Notifications V2 is OFF; the old system sends. old reminder pushes: about N a day". Before that deploy it comes only in mode shadow / on. | Nothing. No summary by 09:30 = see A4. |
| `"<kind>" pushes failed too often in one run` | More than 20 % of at least 20 pushes of that kind failed. The kind is PAUSED (held, nothing lost). | Tell Claude. After Claude's check: **R5** with that kind (the alert shows the exact line). |
| `too many "<kind>" pushes today` | More than 3x the normal number of that kind. Looks like a bug. The kind is PAUSED. | Tell Claude. After the fix: **R5**. |
| `a student would have received more than 2 unasked pushes` | A bug was caught before sending. The kind is PAUSED. | Tell Claude. After the fix: **R5**. |
| `yesterday N student(s) got more than 2 unasked pushes` | A bug got through yesterday. | Tell Claude. If it repeats: **R1**. |
| `tonight's Night Battle push time falls in quiet time` | The season time in nb_schedule.json is wrong for that date; the Night Battle pushes were not planned. | Tell Claude (R8). Nothing to run. |
| `app_config notif_v2 has an unknown mode` | The mode was mistyped. Nothing new is sent. | **R1** (the alert shows the line). |
| `the prayer-times table ends on ...` | Less than 60 days of Maghrib times left. | Tell Claude to add the next year (R9). Nothing to run now. |
| `school calendar gaps in the next 60 days` | The calendar has no days marked for the coming 60 days (summer, post-bac). Those days may count as school days. | Tell Claude (R10). Nothing to run now. |
| `N phones were removed yesterday as "gone"` | Many phone tokens died in one day. Firebase may be broken. | Tell Claude. If it repeats: **R1**. |
| `the kl-push Worker had N errors yesterday` | The Worker failed some steps. Some pushes may be missing. | Tell Claude. If pushes look wrong: **R1**. |

R8 / R9 / R10 are jobs for Claude (no SQL for you): R8 = fix `seasons` in tools/autopilot/data/nb_schedule.json and
re-run the Night Battle build; R9 = add the next prayer-times year (SQL); R10 = add the missing calendar days (SQL,
founder gives the dates).

## Where to look

- Supabase > Table editor > `kl_notif_sends`: every planned / sent / skipped / held push (with the reason).
- Supabase > SQL: `select public.notif_watch((now() at time zone 'Africa/Algiers')::date);` = today's numbers.
- Cloudflare > Workers > kl-push > Logs: the "kl-push v2" lines of each 5-minute run.

---

# Part 2 - the whole autopilot (added 19 Dec 2026, after the health check AUTOPILOT_HEALTH.md)

For when no Claude is there. Every message from the Fhemt bot starts with "Fhemt autopilot". **⚠** = a problem.
**✅ Fixed itself** = it already fixed itself, so there is nothing to do. Each problem is sent at most ONCE a day
(after PR 4 and the kl-push deploy). When the same message comes again the next day, it is real.

Note (19 Dec): the Kampus Store was removed. There are no store Workers or tables to protect any more.

## A1 - GitHub job failed (message has a github.com/.../actions/runs/... link)

| Message starts with | Means | Do |
|---|---|---|
| `The daily check job failed` | The 09:00 check of tomorrow and the day after broke (the content may still be fine). It restarts every hour. | Nothing today. Two days in a row: open the link, then **A5** (run it by hand). If it is red again, tell Claude. |
| `The weekly preparation job (Daily 5 + channels...) failed` | The Sunday job that prepares 60 days of Daily 5 and channels failed. Weeks are already prepared. | Nothing today. Two days in a row: **A5** with "Daily 5 picker". |
| `The Night Battle job failed` | Tonight's games were maybe not armed. It runs again at 14:00. | If it comes after 14:00: **A5** with "Night Battle games". If tonight's game does not open: **A6**. |
| `A Telegram channel run failed` | One channel post run failed. Nothing broken was posted. The next run is in 15 min. | Nothing. Many days in a row: tell Claude. |
| `The brain nightly job failed` | The nightly brain models failed. Students are not affected (the app falls back to today's rules). | Nothing. Many days in a row: **A7** (brain off) if Claude is not there. |
| `kl-push (pushes, alerts and the job starter) has been silent for N hours` | The kl-push Worker is dead. Its own alerts cannot reach you. | **A4**. |

## A2 - kl-push autopilot messages

| Message starts with | Means | Do |
|---|---|---|
| `Content is prepared only until ...` | Less than 30 days of Daily 5 are ready. The preparation job restarts every hour. | Nothing. Still there tomorrow: **A5** with "Daily 5 picker". |
| `The 09:00 check of the coming days did not pass` | The check found a problem (it is listed) or did not run. Backup content is used tomorrow. | Nothing. Two days in a row: tell Claude. |
| `Today's Daily 5 file for stream X is not on the CDN` | Students of that stream see "not available". | Wait 2 hours (the check puts backup questions). Still there: **A5** with "Autopilot daily check". |
| `Telegram: today's 13:00 poll / 20:00 card / 21:30 solution was not posted` | The channel post did not go out. | Nothing (it retries). Many days: tell Claude. |
| `No reminder push was sent today` | The reminders may be broken. | Look at **A4** (is kl-push alive?). Tell Claude. |
| `The Home service (kl-home) answers HTTP N` | Home is down. The app shows the last saved Home. | Still there after 1 hour: Cloudflare > Workers > kl-home > Deployments: roll back to the version before the last change (by its id, never "previous", see A9). |
| `Guest sign-ups spike` | Many new guest accounts in one hour. Maybe bots. | Supabase > Authentication. If it looks like abuse, turn captcha back on (the message says how). |
| `Push spike: N "<kind>" pushes in one 15-min run` | The OLD push system paused that kind (nothing was sent). | Tell Claude. When Claude says it is fixed, run **A3**. |
| `kl-push could not start GitHub jobs ... GH_DISPATCH_TOKEN has probably expired` | The GitHub key ran out. Jobs now run only on GitHub's late timer. | **A8** (renew the key). |
| `kl-push could not start GitHub jobs ... A job file may be missing` | A workflow is missing on main. | Tell Claude. |
| `Weekly summary` (Sunday 09:00) | The week in numbers. "All good ✅" = fine. | Nothing. |

## A3 - Resume a kind paused by the OLD push system (Push spike)

Replace `daily5` with the kind named in the message:

```sql
update public.app_config set value = coalesce((select jsonb_agg(k) from jsonb_array_elements_text(value) k where k <> 'daily5'), '[]'::jsonb), updated_at = now() where key = 'push_paused_kinds';
select value from public.app_config where key = 'push_paused_kinds';
```
Expected: the kind is no longer in the list (`[]` = nothing paused).

## A4 - No message at all for 2 days, or "kl-push silent"

Silence is NOT always good news: when kl-push is dead, all of its alerts stop too.
1. Cloudflare > Workers & Pages > **kl-push** > Logs (or "Cron events"): are there runs in the last hour? Red runs?
2. GitHub > Broeshasha/kampuslinkapp > **Actions**: the last runs of "Telegram daily posts" and "Night Battle games":
   do they start at :00 / :15 / :30 / :45 ("workflow_dispatch")? If they all say "schedule" and are hours late,
   kl-push is not starting them (see A8).
3. Supabase > SQL: run `backend/sql/180_CHECK_AUTOPILOT_HEALTH.sql` (read only). Section "2 alerts" shows what kl-push
   tried to send each day.
4. kl-push dead and no Claude: Cloudflare > kl-push > Deployments: roll back to the last version that worked (by id).

## A5 - Run a GitHub job by hand

GitHub > Broeshasha/kampuslinkapp > Actions > click the job name on the left (for example "Night Battle games") >
**Run workflow** (right) > branch **main** > Run workflow. It is safe to run twice: every job checks what is already done.
Green tick = done. Red = open it, take a photo of the red step for Claude.

## A6 - Night Battle: switch it off

1. GitHub > the file `tools/autopilot/data/nb_schedule.json` on **main** > pencil > change `"enabled": true` to
   `"enabled": false` > Commit changes.
2. **A5** with "Night Battle games". kl-live then gets an empty schedule, and no new game can start. Games already
   armed for tonight may still open. To stop one at once, Claude uses the kl-live admin (not for the founder alone).
To switch it back on: the same steps with `true`.

## A7 - Brain: switch it off (when it is live and something looks wrong)

Run the whole file `backend/sql/166_ROLLBACK_BRAIN_MODE_TESTERS.sql`. Expected: `mode = off`. The phones go back to
the old boxes at their next daily check. Nothing is deleted. The kl-push planner stays on `rules_v1` unless Claude changed it.

## A7b - Videos: emergency brake (turn ALL videos off)

1. PowerShell: `cd C:\kampuslink\backend\workers\kl-brain; Set-Content -Encoding ascii $env:TEMP\video_config.json '{"videos":"off"}'`
2. Then: `npx wrangler r2 object put "kampuslink-uploads/v2/video/config.json" --file $env:TEMP\video_config.json --content-type application/json --cache-control "max-age=300" --remote`
3. Wait: every phone hides all video screens within 6 hours (nothing is deleted). To turn videos back on: the same 2 lines with `"on"`.

## A8 - Keys and when they end

Never paste a key in a chat. Type it only into the prompt that asks for it.

| Key | Used by | Where it lives | Ends | Renew |
|---|---|---|---|---|
| `GH_DISPATCH_TOKEN` | kl-push starts the GitHub jobs | Cloudflare secret of kl-push | fine-grained GitHub token: **has an end date** (check it) | github.com > your photo > Settings > Developer settings > Personal access tokens > Fine-grained tokens > the kl-push one > **Regenerate** (1 year). Then in PowerShell, in `C:\kampuslink\backend\workers\kl-push`: `wrangler secret put GH_DISPATCH_TOKEN --config wrangler.toml` and paste it at the prompt. |
| `CLOUDFLARE_API_TOKEN` | GitHub jobs upload to R2 / deploy | GitHub > repo > Settings > Secrets and variables > Actions | Cloudflare > My Profile > API Tokens shows it | Roll it there (same permissions), then GitHub secret > Update, and paste it there. |
| `TELEGRAM_BOT_TOKEN`, `FOUNDER_CHAT_ID`, `TELEGRAM_CHANNEL` | all alerts + channel posts | GitHub secrets AND kl-push secrets (the same values) | no end date | Only if the bot was reset in @BotFather: update both places. |
| `SUPABASE_ANON_KEY` (GitHub) | Daily 5, check, Night Battle, Telegram posts | GitHub secret | the legacy key ends when you turn legacy keys off | **Before** turning legacy keys off: paste the **publishable** key here (KEY_MIGRATION.md step 3). If you do it the wrong way round, all 4 jobs stop. |
| `SUPABASE_SECRET_KEY` / `SB_SECRET` | kl-push, kl-live | Cloudflare secrets | same | `wrangler secret put SUPABASE_SECRET_KEY --config wrangler.toml` in each Worker folder, before legacy keys go off. |

Write the end dates in your calendar one week before each one.

## A9 - Website rollback warning

Cloudflare > Workers > **kampuslinkapp** > Deployments: **never click "Rollback to previous version"**. Branch preview
builds are in that list, and on 18-19 Dec that put a test build on the live site. Roll back only to the version **id**
written in `docs/claude/STATE.md` ("Production now").

## A10 - Health check (read only, any time)

Supabase > SQL editor > paste the whole `backend/sql/180_CHECK_AUTOPILOT_HEALTH.sql` > Run. Good looks like:
- `1 cron`: each job `active=true`, last success today or yesterday (`bump-academic-years-august` only in August),
  `failures 7d 0`;
- `2 alerts`: one line per day; `notif_summary` every day after the kl-push deploy; few other keys;
- `3 config`: `notif_v2 mode` = what you set; `notif_v2_held` = `{}`; `push_paused_kinds` = `[]`;
- `4 pushes`: numbers every day (a day with 0 = tell Claude).
