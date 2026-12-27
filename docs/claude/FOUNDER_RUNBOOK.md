# Fhemt: founder runbook

Written 26 December 2026, last change 27 December 2026. For you, alone, without Claude and without coding.

**The main rule: when in doubt, do nothing.** Students keep learning even when a job stops. Lessons are on Cloudflare, and every night job can miss days without harm.

All the detailed guides are in this folder: `C:\kampuslink\docs\claude`.

| You want to | Read |
|---|---|
| know what runs, what is on, what is off | this file |
| **do the steps after version 23 is at 100 %** | `RELEASE_CHECKLIST.md` |
| **renew a key or the domain** | `KEYS_RENEW.md` |
| build and publish a new app version | `RELEASE_FOR_FOUNDER.md` |
| understand a database message, use a backup, renew a key | `AUTOPILOT_RUNBOOK.md` |
| handle the social videos | `SOCIAL_VIDEOS_RUNBOOK.md` |
| connect YouTube, Facebook and Instagram for automatic posting | `AUTO_POST_RUNBOOK.md` |
| stop or change the blog | `BLOG_FOR_FOUNDER.md` |
| stop or pause notifications | `NOTIF_RUNBOOK.md` |
| get found on Google and Bing | `SEARCH_CONSOLE_STEPS.md` |
| understand the automatic lesson update | `V2_AUTO_UPDATE.md` |

**How to run a SQL line:** Supabase > your project > SQL Editor > New query > paste > Run. Paste one block at a time. Never run a file with ROLLBACK in its name.

---

## 1. Do these first (this week)

1. **Read the end date of the GitHub key `GH_DISPATCH_TOKEN`** and renew it: `KEYS_RENEW.md`, part 2 (5 minutes). It worked on 27 December. The date is on the GitHub page; an old note says it may end between 31 December and 3 January. From 7 days before the end, Telegram tells you every morning. Nothing stops for students if it ends.
2. **The domain kampus-link.com ends on 6 February 2027** (read on 27 December in the official register; seller: GoDaddy). Turn on automatic renewal with a card that works, or better, renew it now for 2 years: `KEYS_RENEW.md`, part 1. If the domain ends, the app loses its lessons.
3. **Keep three things on paper or on a USB stick, in 2 places:** the backup passphrase (`BACKUP_PASSPHRASE`), the app signing key file with `key.properties`, and your account passwords. Without the passphrase every backup is lost. Without the signing key no app update is possible.
4. Read the end dates of the three storage keys (R2) and write them in `KEY_DATES`: `KEYS_RENEW.md`, parts 5 and 10. Our jobs cannot read them.

---

## 2. What runs by itself (Algiers time)

| When | What | If it fails |
|---|---|---|
| every 5 minutes | Cloudflare `kl-push`: reminders, alarms, starts the other jobs | no reminders, no morning report |
| 02:40 | database backup (GitHub, private Cloudflare folder) | message "No good database backup" |
| 04:50 | database autopilot, report only | the morning report says it |
| 03:10 and 03:50 | Brain numbers and Eagle Eye numbers | the app uses yesterday's numbers |
| 04:00 Sunday | Daily 5 and channels, prepared about 60 days ahead | weeks of content are already ready |
| 05:40 and 14:00 | Night Battle questions | it tries again at 14:00 |
| 08:00 | your morning report on Telegram | 2 days of silence = something is wrong |
| 08:20 | keys that end soon, and the next step of the release | nothing: it tries again at 11:50 |
| 09:00 and 15:00 | check that tomorrow's content is complete | it uses backup content and tells you |
| 07:00 Monday | marketing pack: a pull request "Weekly pack" in kampus-site. **Copy the texts you like, but do not merge it**: it would overwrite the page that points to the new blog | no pack that week |
| Wednesday about 10:23 | one new blog article (`BLOG_LIVE` = `true` since 26 December) | nothing is published, one Telegram line |
| 16:13 | Instagram: one video, then the next 10 are made ready (YouTube too, when it is connected) | it tries again at 17:43 and 20:27, one Telegram line |
| 12:30, 18:00, 20:30 | a social video with captions on Telegram | it tries again every 15 minutes |
| Sunday | test that the backup can be restored | a message |

GitHub is sometimes hours late. That is normal.

---

## 3. Switches

**How fast:** a phone sees a change when the app opens again, at most 5 minutes later. No new app version is needed.

**To switch ON,** use the line in the table. **To switch OFF,** use the same line with `'false'::jsonb`.

| Feature | Now | When to switch on | Line for ON |
|---|---|---|---|
| Lesson clips | **ON** | already on. Switch off if lessons become slow | `insert into public.app_config (key, value) values ('lesson_clips', 'true'::jsonb) on conflict (key) do update set value = excluded.value, updated_at = now();` |
| Rating window (Google stars) | **ON** (seen 27 Dec), version 22 and later | 2 or 3 days after the version is at 100 % on Play with no crash problem | `insert into public.app_config (key, value) values ('review_prompt_on', 'true'::jsonb) on conflict (key) do update set value = excluded.value, updated_at = now();` |
| Buddy | **ON** (seen 27 Dec), version 22 and later | when build 22 or later is on Play for everybody and you tested it with 2 phones | `insert into public.app_config (key, value) values ('social_buddy', 'true'::jsonb) on conflict (key) do update set value = excluded.value, updated_at = now();` |
| Private notes | **OFF** since 27 December, 02:13 | **not before the privacy page is changed.** It says today that we do not collect photos, and private notes can hold photos | `insert into public.app_config (key, value) values ('social_notes', 'true'::jsonb) on conflict (key) do update set value = excluded.value, updated_at = now();` |
| Practice and exams of the new subjects | **ON** in build 23 | already on | key `v2_practice_exams` |
| "New version" card | off | only when the new version is at 100 % on Play | in `RELEASE_FOR_FOUNDER.md`, part 5 |
| Old logs delete | **ON** since 26 December | already on | key `auto_delete_logs` |

**See all switches:**
```sql
select key, value, updated_at from public.app_config
where key in ('lesson_clips','review_prompt_on','social_buddy','social_notes','social_notes_public','v2_practice_exams','latest_build','auto_delete_logs','slim_autopilot','v2_big_update') order by key;
```
A key that is not in the list was never set: the feature is off (practice and exams: on).

**Never switch on:** `social_notes_public`, `social_follow`, `social_desk`, `social_file_delete`. These parts are not finished or not approved.

### Open a stream or a subject

| What | When | How |
|---|---|---|
| **GE** | when build 22 or later is on Play at 100 % | run `229_GE_OPEN.sql`, then `230_TEST_GE_OPEN.sql` |
| **LP** | the same, and after its 6 subjects are on Cloudflare | run `272_LP_OPEN.sql`, then `273_TEST_LP_OPEN.sql` |
| **Islamic sciences** | **stays hidden.** Three conditions, all needed: 1) an app version with a proper Quran font for the verses is on Play at 100 %, 2) a teacher read the 45 points, 3) your written word | not possible alone: a developer must build an app with the font, put the official signs back in the lesson files and publish them (`LP_IMPORT_STEPS.md`, part 6) |

The files are in `C:\kampuslink\backend\sql`. Copy a file like this in PowerShell, then paste it in the SQL Editor:
```powershell
Get-Content -Raw -Encoding UTF8 C:\kampuslink\backend\sql\272_LP_OPEN.sql | Set-Clipboard
```
A RUN file must end with `ready = true`. A TEST file ends with a **red message on purpose**: good is `ALL ... PASSED`. If a file says STOPPED, nothing was changed.

Opening GE or LP sends one notification to the students who asked for it.

---

## 4. Stop something

| Stop | How |
|---|---|
| all new notifications | `NOTIF_RUNBOOK.md`, R1 |
| the database autopilot | `update public.app_config set value = 'false'::jsonb where key = 'slim_autopilot';` |
| the automatic lesson update | `update public.app_config set value = '"off"' where key = 'v2_big_update';` |
| the old logs delete | `update public.app_config set value = 'false'::jsonb where key = 'auto_delete_logs';` |
| the social videos | GitHub > kampuslinkapp > Settings > Secrets and variables > Actions > Variables: `POSTING_LIVE` = `false` |
| one video | send `/hold` and its ID to the bot |
| all automatic posting (YouTube, Facebook, Instagram) | the same page: `AUTO_POST_LIVE` = `false` |
| the weekly blog article | the same page: `BLOG_LIVE` = `false` |
| any GitHub job | GitHub > Actions > the job > "..." > Disable workflow. kl-push does not switch on again a job that you stopped |
| a bad app version | Play Console > Production > Halt rollout |

Do not stop the backup.

---

## 5. Telegram messages

| Message | What to do |
|---|---|
| `Database: 210 MB of 500` | nothing below 70 % |
| `Size forecast: ...` | below 8 weeks: section 7 |
| `Autopilot: report only ...` | nothing |
| `SAFE TO SWITCH ON ...: no` | nothing |
| `SAFE TO SWITCH ON ...: yes ... SQL: ...` | you may run that line, one skill at a time, one week apart. You may also leave it off |
| `... STOPPED itself` | nothing is urgent. Leaving it off is safe |
| `No good database backup for ... hours` | GitHub > Actions > "Database backup (private)" > Run workflow > `backup`. Red again: section 6 |
| `The GitHub key ... ends in ... days`, `The key ... ends in ... days`, `The key ... does not work any more`, `The domain ends in ...` | renew it: `KEYS_RENEW.md` |
| `GitHub switched jobs off ...` | GitHub > Actions > open the named job > Enable workflow |
| `Release 1.4.3, STEP ...` | do that step: `RELEASE_CHECKLIST.md` |
| `Instagram: only ... videos left, the rule is 10` | send `/science-ok` with the ids of videos that a teacher checked, or make new videos |
| `Your keys today: ...` | once a month. Look for "does not work" |
| `kl-push has been silent ...` | Cloudflare > Workers > kl-push. Look for an unpaid bill. Go back only to version `c361f8ee-a2f1-496c-9ca8-1a9f55ecd612`, never "previous version" |
| `Cloudflare is near a free limit` | watch it 2 or 3 days. If it stays, look at the Workers Paid plan |
| `Notifications ...` | find the block in `NOTIF_RUNBOOK.md` |
| `The brain nightly job failed`, `Eagle Eye: ... failed`, `The Night Battle job failed`, `The weekly preparation job ... failed` | nothing the first time. 3 days in a row: open the link, Run workflow again. Still red: a developer must look |
| `Tomorrow had a problem, backup content is in place` | nothing |
| `DRAFT ...`, `REPEAT ...`, `New videos left ...` | `SOCIAL_VIDEOS_RUNBOOK.md` |

Some older messages end with "Claude looks at it". From now on this means: do nothing, and act only if it comes 3 days in a row.

---

## 6. Is the backup good?

1. GitHub > kampuslinkapp > Actions > **Database backup (private)**. The newest run must be green and from last night.
2. Once a month: Run workflow > mode `restore-test`. Good = the last line says `RESTORE TEST: PASSED`.

Nightly backups are kept for 14 days. To put a whole backup back you need a developer and the passphrase. No student can do it and no button does it by mistake.

**When a subject is "light"** (its big texts are only on Cloudflare; not before the switch `slim_lessons` is on):
- `content_on_cdn` in an error means: this subject is light, so nobody can change it. A developer puts it back first (undo), corrects it, publishes it. It becomes light again by itself.
- Never delete lesson files on Cloudflare, and leave `cdn_percent` at 100.
- LP, French, philosophy and technology wait until 98 % of students have build 22 or later.
- The undo of the big lesson update does not work for a subject that is light.

---

## 7. Limits and costs

**Supabase, free plan: 500 MB database, 5 GB of data out per month.**
- The database had 203 MB before the LP lessons (26 December).
- **Above 400 MB:** `AUTOPILOT_RUNBOOK.md`, section 9.
- **Before 480 MB, or when Supabase says the data out is near 5 GB:** take the Pro plan. It starts at **$25 a month** (price read on 26 December 2026). Supabase > Organization > Billing. The app does not change. Keep the spend cap on.
- See the data out: Supabase > Organization > Usage > Egress. Students on old versions use much more of it, so getting students to update is the best saving.

**Cloudflare:** free today. The morning report warns at 70 %.

---

## 8. Never do these

- Never paste a key or password in a chat, a file or a message. Only in the prompt or the settings page that asks for it.
- Never delete rows of `study_modules`, `specialities`, `universities` or lessons.
- Never cancel kampus-link.com and never rename `files.kampus-link.com`.
- Never switch off "legacy keys" in Supabase: old apps would stop.
- Never delete the folders `C:\kampuslink`, `C:\kampuslink-social`, `C:\kampuslink-build22`, `C:\kampuslink-content`, `C:\kampuslink-content-lp`.
- Never change `BACKUP_PASSPHRASE` or `BRAIN_ID_KEY`.
- Never run SQL 205 or 209 again.
- Do not import LP lessons a second time. A correction needs a developer.

---

## 9. What is NOT finished

This list is updated at the end of the last day.

| Part | State on 27 December, night |
|---|---|
| App version 23 (1.4.3) | in Production since the night of 27 December. The Play page shows 1.4.3. Next: `RELEASE_CHECKLIST.md` |
| Release script | works: it made version 23 from start to end |
| LP | its 6 subjects are on Cloudflare and Daily 5 is ready for 60 days (26 December). Closed for students. Do not run 272 and 273 before the advisor approves them |
| Islamic sciences | hidden draft. Text = official Warsh of the King Fahd Quran Complex (212 quotations, 0 different letters). The advisor accepts it with the source named. **The Quran font is ready in the branch `feat/quran-font`, in no app version yet** (tests green, not seen on a phone). Still to do by a developer: put the official signs back in the lesson files, then build. A teacher must look at the pictures (`QURAN_FONT.md` in that branch). We found no licence for the text itself: your decision |
| Database autopilot | its SQL ran on 26 December. It reports each night at 04:50 and changes nothing: 1 of 7 clean nights. When Telegram says `SAFE TO SWITCH ON ...: yes`, see section 5 |
| Lighter new lessons (SQL 250, 251) | the advisor approves them after the read-only query. Not run yet. After it ran: 7 clean test nights, then the switch, then look at one light subject on your phone |
| Lighter old lessons (SQL 252, 253) | not done. Do not run them: the live function `get_module_bundle` is different from our files |
| Automatic update of 9 subjects | ready, the check said yes for all 9 on 27 December. It starts only after you run `select public.v2_update_arm();` and waits until 90 % of active students have build 22 or later |
| First automatic night backup | not proven before the night of 27 December |
| Private notes | OFF. They can hold photos, and the privacy page does not say it yet. First the new privacy page (kampus-site pull request 8), then the switch |
| Blog | online: 9 articles, and one new article every Wednesday (35 are prepared, about 8 months). An Algerian reader has not checked the Arabic yet. The first real Wednesday run is not proven: look for the Telegram line on 30 December |
| Automatic posting | Instagram: ON since 27 December, one video a day (118 videos ready to go out, 43 science videos locked: `SCIENCE_VIDEOS_FOR_TEACHER.md`), French + Arabic captions, AI label on. Pause: variable `AUTO_POST_LIVE` = `false` (window `connect_accounts.ps1`, number 4). Facebook Page: off, Meta does not give the right now, post by hand. YouTube: ready to connect in one step (`AUTO_POST_RUNBOOK.md`, part 2) |
| Automatic TikTok | not built: TikTok's rules refuse apps for private use. Post by hand or with Buffer (section 10) |
| Bac 2027 date in the weekly plan article | no official date found. The sentence must change when the ONEC announces it |

---

## 10. TikTok with Buffer (free)

Buffer puts your video on TikTok at the hour you choose. The free plan has 3 accounts and 10 waiting posts for each (read on 26 December 2026).

**Once, about 5 minutes**
1. Open https://buffer.com and make an account.
2. Choose to connect a channel, take **TikTok**, sign in with the Fhemt account and allow.

**Once a week, about 15 minutes**
1. Send `/week 2` to the Telegram bot. It sends 14 videos with their captions and hours: 2 a day for 7 days.
2. Save the videos on the PC in one folder.
3. In Buffer: new post > TikTok > add the video > paste the caption > choose the day and hour > schedule. Do the first 10. The free plan holds 10 at a time, so add the last 4 about three days later.
4. Back in Telegram, press **All scheduled** when all 14 are in Buffer, so the bot does not send these videos again.

**The next day:** look on TikTok that the video is there **with sound**. If Buffer sends a reminder to your phone instead of posting, open it and finish the post there.

- If TikTok asks whether the video is made with AI, answer truthfully: yes, mark it.
- Do not add YouTube, Facebook or Instagram in Buffer when they already post by themselves: the same video would go out twice.
- Buffer closed or paid only one day? Post in the TikTok app by hand. Nothing else depends on Buffer.
