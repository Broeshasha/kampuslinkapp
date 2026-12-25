# Update for the lead engineer, 25 Dec 2026 (01:15)

**In short:** the crash hotfix **1.4.1+21 is built** and ready for Internal testing. The social features are **coded, with every
switch OFF**, and their first SQL file is ready for you to review. The daily marketing drafts work but wait for a merge.
As far as I know, +21 is not uploaded yet, and nothing in it was tested on a real phone.

This replaces the update of 24 Dec, 20:45.

## 1. Live on production
| What | Result |
|---|---|
| SQL 196 (check) | On +20: 196 phones blocked notifications, 112 allowed. This is the main reason for missing reminders |
| SQL 194 + 195 | ALL 4 PASSED. Default reminder time is 18:30 |
| SQL 197 + 198 | ALL 10 PASSED. Daily totals for the reminder and Telegram sheets, no student id. The app uses it from +21 |
| kl-push | **Deployed 24 Dec 21:21**, both timers set, health check OK. The reminder fixes also work for +20 students |

kl-push versions, for an exact rollback only:
- Live: `d9b62ef2-48e7-427b-bced-5886de8f2080`
- Before: `b7a9b5bd-57ad-419e-8b0a-196d062cdb45`

Social SQL 200 to 209 has **not** run. Nothing was merged to main for the hotfix or social.

## 2. Hotfix 1.4.1+21: built
- Branch `hotfix/1.4.1-21`, commit 88bb98e, pushed. File: `C:\kampuslink\build\releases\kampuslink-1.4.1+21.aab` (92.2 MB).
- Checked in the file: upload key, version code 21, all 3 processor types, no secret keys.
- Contents: 12 stability fixes (including crash 1 and crash 2), the reminder sheet after a win with a Home card, and the Telegram sheet.
- Full suite: 1,513 passed, 1 skipped, 1 failed (the known old onboarding test). It ran on 8b37eff; after that only the version number changed.
- Secret scan before the push: clean.
- **Not proven:** crash 2 (the "install from Google Play" screen) now compiles, but it was never seen on a real phone.

Next: Internal testing, 5-minute phone test, production at 20 %, then 100 % after one quiet day.
Clicks, release notes and test: `RELEASE_1.4.1_21.md`.

## 3. Social: coded, all OFF (build +22)
Draft PR: https://github.com/Broeshasha/kampuslinkapp/pull/15 (branch `feat/social-phase1`, commit 5127f58, on top of the hotfix).

| Part | SQL | Checks passed on a local database |
|---|---|---|
| Study Buddy + social alerts | 200 to 203 | 20 + 14 |
| Notes, Following, reactions, reports | 204, 205, 208, 209 | 25 + 6 |
| Study Desk (24 h photos) | 206, 207 | 15 |

- The social session reports: full suite 1,581 passed, 3 skipped, 1 failed (same old test); kl-media 13 and kl-push 109 tests passed.
- The local database is a look-alike of production, not a copy.
- Photos go to the existing private bucket `kl-live-private`, under `social/`. I checked it: no public address.
- Students accept the rules once before the first photo. The server refuses a photo without that yes.
- **Never tested:** a real Android build with the new packages, the camera, the face and nudity checks on real photos, a real
  upload, real pushes.

**Watch these points**
1. **App size.** The session estimates about +29 MB (22 for the nudity check, 7 for the face check). That is a lot for weak phones.
   The real number comes with the first build.
2. **The two deletions are OFF** (files of deleted notes and accounts; desks after 24 h). The legal pages promise both, so
   photos must not open before the founder's written OK and both are ON.
3. **Build number.** SQL 202 holds 23 as a guess for the first social build. It must match the real build (+22) at switch-on.
4. **Online checks on PR 15 are red.** "test" stops at 17 small warnings (0 errors), so the online tests never started. The Cloudflare
   website build also fails, cause not known yet. I will look before any merge to main.

## 4. Marketing
- **Daily drafts** (12:30, 18:00, 20:30), LinkedIn (Tuesday and Friday) and a daily report: https://github.com/Broeshasha/kampuslinkapp/pull/14.
  Not merged, so **no drafts are sent yet**. One real draft was sent to the founder as a test. It never posts by itself.
- The marketing session compared all 109 videos with their captions: they fit. 9 videos show an old line "about 25 weeks before the bac". They come last,
  with a warning.
- **Search engines:** the PRs are ready, not merged. App PR 6 and site PR 7 change Arabic text, so they wait for the native check. Site PR 9
  tells Bing and Yandex about page changes.
- Google Search Console: the founder's clicks are in section 4 of `MARKETING_STATE.md` (on PR 14's branch).

## 5. Decided by the founder on 24 Dec
- Build order: +21 hotfix, +22 social. Eagle Eye waits for a later build.
- Photos open for everyone at launch, no chosen accounts first.
- One PR for social. SQL comes to you phase by phase.
- Telegram is a channel where only the admin posts.
- Claude deploys kl-push and kl-media. The founder types the secrets.

## 6. Open pull requests
Nothing goes to main before +21 is in production, unless the founder says yes to one.

| PR | What | State |
|---|---|---|
| App 15 | Social | Draft |
| App 14 | Daily drafts | Waits for the founder's yes |
| App 10 | Eagle Eye web page | Waits |
| App 9 | Eagle Eye name in marketing texts | Has a conflict, needs a refresh |
| App 7 | Marketing agent fixes from your review | Waits |
| App 6 | Search engines, app site | Waits for the Arabic check |
| App 2 | Website never ships a .env file | Waits |
| Site 9 | Bing and Yandex | Waits for the founder's yes |
| Site 8 | Legal pages for social | Draft, **needs your review** |
| Site 7 | Search engines, site | Waits for the Arabic check |
| Site 6 | Weekly pack of 21 Dec | Waits |
| Site 5 | Privacy text for daily feature counts | Draft. Its title says "+21", but those counts come with Eagle Eye, not this +21 |

The site PRs we checked have a red Cloudflare build, but the main site builds fine.

## 7. Waits for the founder
1. Upload +21 to Internal testing and do the phone test.
2. Send you `ADVISOR_SOCIAL_1_BUDDY_200_203.md`. Run nothing before your OK.
3. Say yes or no to app PR 14 and site PR 9.
4. Find a native reader: +21 release notes and new screens **before production**, then social and captions. A teacher for the science videos.
5. Give a written OK, or not, for each of the two deletions.
6. After the release: screenshots of Crashlytics, Android vitals, and the share of Android 7 phones.
7. Before social opens: fill in Play Data safety (the checklist is ready). Camera is a new permission.

## 8. Questions for you
1. **SQL 200 to 203:** OK to run? The file ends its introduction with 4 points to confirm. The most important is the new trigger on
   `blocked_users`: if it failed, a student could not block. Is it safe?
2. **Legal, site PR 8:** can you review the full text now (`LEGAL_PR8_FULL_TEXT.md`)?
3. **App size:** is about +29 MB acceptable, or should we look for a smaller nudity check? *My advice: measure the real download size
   on the first +22 build, then decide before production.*
4. **App PR 14 before +21 is in production?** It has only marketing files, but the merge rebuilds the same web app.
   *My advice: yes. Without it, no drafts are sent.*

## 9. Order from here
1. +21: phone test, 20 %, one quiet day, 100 %.
2. Social SQL part 1: your OK, the founder runs it, then I deploy the social kl-push.
3. SQL parts 2 and 3 the same way, then I deploy kl-media.
4. Build +22 when the founder asks, then the phone test with switches ON for his account only.
5. Legal pages live, Data safety filled in, both deletions ON, then the social switches ON for everyone.
6. Merge the open PRs one by one. Then Eagle Eye.
