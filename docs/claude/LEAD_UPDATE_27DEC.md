# FHEMT: WHERE EVERYTHING STANDS (27 December 2026, 02:00)

The live switches and lesson releases below were read from the database tonight. Other points come from today's work notes.

## 1. NEEDS A DECISION FIRST

**Buddy and Private notes are ON for every phone with version 22 or later.** Our plan said OFF.
- `social_buddy = true`, `social_notes = true`, and the Google rating window `review_prompt_on = true`. They are open to all, not only to test accounts.
- Few people see it today: 7 of 282 active students had version 22 or later at the last count. **When version 23 goes to 100 % on Play, all students get it.**
- The problem is Private notes: they can hold photos, but our public privacy page says we do not collect photos. The users are minors.
- My advice: switch Private notes off now, and on again after the privacy page is changed (kampus-site pull request 8). Buddy: off until it is tested with 2 phones.
```sql
update public.app_config set value = 'false'::jsonb, updated_at = now() where key in ('social_notes','social_buddy');
```
**Update 02:13:** Private notes are switched off (founder's order). Buddy is still on, and our public privacy page does not explain yet what a buddy sees. Question for you: Buddy off too, until that page is live?

## 2. LIVE AND WORKING

| Part | State |
|---|---|
| Lessons on Cloudflare | 25 subjects live and up to date (19 bac subjects + 6 LP) |
| LP | on Cloudflare, Daily 5 ready for 60 days. **Closed for students** |
| Lesson clips | on, version 22 and later |
| Daily 5, nightly brain job, push messages | on |
| Database backup | on every night. By hand it worked, with a real restore test. The first automatic night is tonight |
| Instagram | **on since tonight**: 1 video a day, about 16:15 to 22:30. First one 28 December. Test post is public: https://www.instagram.com/reel/Dhbp_-wuecC/ |
| Telegram drafts for posting by hand | on |
| Blog | 9 articles online, a new one each Wednesday. First automatic one: 30 December |
| Website | live, with search engine files and the privacy page |

**Instagram details:** the captions are French + Arabic, with the AI label on (founder's choice). About 26 comedy videos are left for Instagram, so about 26 days. The order is mixed: one cartoon with its own sound effects, then two videos with our own music. No Algerian reader has checked the Arabic captions yet. Pull request 28 is merged.

## 3. READY, BUT OFF

| Part | What it waits for |
|---|---|
| Version 23 (1.4.3) | on Internal testing. The founder's phone test is not reported yet. Then Production 100 %, then `latest_build = 23` |
| Big update of 9 subjects | the check says SAFE: yes. The founder must run `select public.v2_update_arm();` (still off). Then it waits until 90 % of active students have version 22 or later |
| Database autopilot | reports only, changes nothing: 1 of 7 clean nights. The database was 207.8 MB at the last report |
| LP opening (272-275) and GE opening (229, 230) | your OK, and version 22 or later at 100 % on Play |
| Lighter new lessons (250, 251) | the founder's answer from the read-only query |
| SQL 276 (LP test account) | approved, not run yet |
| 71 science videos | the founder's `/science-ok` in Telegram |

SQL 248, 249, 260, 261, 280 and 281 ran on 26 December and all their tests passed.

## 4. NOT DONE

- **Islamic sciences (3028):** hidden. It needs an app version with a proper Quran font.
- **SQL 252, 253:** do not run. The live function is different from our files, so they must be made again.
- **Facebook Page posting:** Meta does not give the right `pages_manage_posts` now. By hand.
- **YouTube:** the choices are saved, but the account is not connected.
- **TikTok:** by hand, or with free Buffer (guide in the runbook).
- **Parked by your decision:** public notes, following, Study Desk.
- **Tests on the working branch** (`feat/phase2-design`) are red because of one unused line in a store file. I do not touch the store. Version 23's branch is green.

## 5. TO DO BY THE FOUNDER, IN THIS ORDER

1. Decide point 1 with you.
2. Phone test of version 23.
3. Check the end date of the GitHub key for the automatic jobs (`GH_DISPATCH_TOKEN`). It may end between 31 December and 3 January.
4. Copy the app signing key and the backup password to a USB stick.
5. Run the read-only query and send the answer. Run SQL 276.
6. Run `select public.v2_update_arm();`
7. Send `/science-ok` for the science videos.
8. Connect YouTube.

## 6. QUESTIONS FOR YOU

1. Private notes and Buddy: switch both off now (point 1)?
2. The rating window is already on. Keep it on when 23 goes to everybody, or wait 2 to 3 days as planned?
3. LP: do you approve 272-275 once version 23 is at 100 %?

The Claude plan ends today, 27 December. The daily work is explained in `docs/claude/FOUNDER_RUNBOOK.md`.
