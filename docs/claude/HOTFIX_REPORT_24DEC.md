# Hotfix report, 24 Dec 2026 (for the founder and the advisor)

Branch `hotfix/1.4.1-21`, made from the exact +20 production code. Nothing from Eagle Eye is in it.
**No app was built. kl-push is not deployed.** On 24 Dec the founder ran SQL 196 (the check, first called 193), 194 and 195
(ALL 4 PASSED): the default reminder time 18:30 is live.

## Not known yet
- **Crashlytics and Play Console numbers.** Both need the founder's Google sign-in. The order below is my estimate from
  reading the code, not measured users.
- **Nothing was tested on a phone or emulator**, because that needs a build. The Android part (point 2) was read, not compiled.

## Why so many students get no reminder: answered (SQL 196, production, 24 Dec)
| Joined | Got a reminder | Notifications blocked | No phone token |
|---|---|---|---|
| 21 Dec | 46 | 71 | 4 |
| 22 Dec | 39 | 92 | 7 |

All phones on +20: 196 blocked, 112 allowed. So the main reason is the permission, not crash 1. Additions A and B below answer it.

## Addition A: asking at a happy moment
- After the first Daily 5 (any score), later only after a win (Daily 5 with 4/5 or more, a streak milestone, a Night Battle top 3):
  "Tu veux un rappel demain à 18:30 ?" [Oui] [Plus tard]. Only "Oui" opens Android's popup. Never at app start.
- The time shown is the student's own study time if there is one (22:00 in Ramadan). "Oui" also saves it.
- At most every 3 days and 5 times in all (my choice, no limit was given).
- When Android refuses to show its popup again: a small Home card "Active les rappels" that opens the phone's page for Fhemt.
  Every 3 days, 5 times in all, gone when notifications are allowed. Android never says this clearly. The app knows it from a
  "no" that comes back at once, or from two refusals. So a student who refused before +21 sees the card after one more "Oui".
- Every app start sends the real permission to the server once.
- Totals per day (shown / accepted / refused), no student id: SQL 197, `prompt_totals`. The Eagle Eye page shows them in +22.

## Addition B: Telegram
- "Rejoins la chaîne Fhemt sur Telegram" [Rejoindre] [Plus tard], only after a win. Never on the first day, 3 times in a lifetime,
  14 days apart, never after "Rejoindre", never the same day as a notification sheet, never two sheets in one session.
- The link and the switch are on the server: `telegram_url`, `telegram_prompt_on`. Without SQL 197 the sheet never shows.
- **Check once:** the link must open a *channel* where only the admin can post, not a group (users are minors: no chat).

## What was fixed

| # | Problem | What the student saw | Fix | Test |
|---|---|---|---|---|
| 1 | Crash 1: the push token sync ran while its own provider was still being created | Nothing. The app stayed open, but that token upload was lost | It waits until the provider is ready. Errors are logged, never thrown. A failed upload is tried again after 30 s, 1 min and 2 min | Failed on +20 with the exact Crashlytics error, passes now |
| 2 | Crash 2: shared copy of the app without `libflutter.so` | App closes at opening | A simple screen: "Please install Fhemt from Google Play" + button (ar, fr, en) | None yet: needs a build |
| 3 | Firebase slower than 5 s on weak phones | Tapping a reminder opened Home. No banner. Crash reports of that session were lost | Everything is connected when Firebase is ready | Yes |
| 4 | Home read every joined channel's full file (50 to 80 KB each) at every redraw | Stutter, possible freeze | Read once, again only when it changed | Yes |
| 5 | Channel page closed while loading | Nothing (error recorded) | Stops cleanly | Yes |
| 6 | Daily 5 opened from a reminder before the stream was known | A Maths student could get the Science questions | Waits for the student's profile while it loads (3 s at most) | Yes |
| 7 | Daily 5 end with full phone storage | Endless loading, "Try again" did nothing | Try again works, answers saved once | Yes |
| 8 | Home / Back buttons after opening from a notification | Dead button | Goes Home | Yes |
| 9 | Banner while the app is open | The whole app was rebuilt twice | Only the banner changes | Yes |
| 10 | Automatic sync, saving answers, lesson opening, week freeze: phone errors not caught | Nothing, or endless loading in a lesson | Caught and logged. The lesson shows Try again | Sync, saving and lesson: yes. Week freeze: no own test |
| 11 | No app for a link (mail, Telegram, update button) | Nothing happens | No error. The update button falls back to the Play Store | Yes |
| 12 | Unexpected async errors were counted as "fatal" although the app kept running | Nothing | Counted as non-fatal. Real crashes are still counted | Yes |

**Note on 12:** after this version the crash-free number in Crashlytics will go up partly because of counting. Look at the
non-fatal list too.

## Test results (final code, commit 8b37eff, pushed)
- Full suite with additions A and B: **1,513 passed, 1 failed, 1 skipped**. The failure is the old known one (onboarding sign-in
  Back, also on +20). The skipped test needs a content folder that is not set here.
- Code check: no errors. 2 small warnings (unused code).
- kl-push: 99 of 99. SQL 198: 10 of 10 on a local copy.
- Secret scan of every commit before the push: nothing found.
- **Still not tested: the Android part of crash 2**, and anything on a real phone. That needs the build.

## Crash 1 and the missing reminders
The test shows when crash 1 happens: a **weak phone** (the first sync waits 2 s), on a **later opening the same day**. On the
first opening of the day another check wakes the server connection earlier, and the error does not happen. So crash 1 is
**not** the main reason why new students had no reminder: it is the permission (numbers above). Until now the app only asked
when a student picked a study time, joined a channel, sent a challenge or tapped "Remind me".

## Notifications
- High priority: already on for study reminders.
- Life of a reminder: was 1 hour. Now until 23:00 Algiers.
- Tap: "regular", "comeback" and "fresh start" opened Home. Now every daily reminder opens the Daily 5 (or its question).
- Default time: 18:30 (SQL 194). Ramadan stays 22:00.
- These are server changes: they work for +20 students too, without an app update. Worker tests: 99 of 99.

## Automatic protection (Play Console): not now
It adds a check at opening. If the app did not come from Google Play, the student is asked to get it there. Google's page
does not say it covers an incomplete copy like crash 2, and it warns that crashes can rise. It can also stop students who got
a complete copy from a friend. Our own screen covers crash 2. If you want it later: alone, on Internal testing first.
Source: https://support.google.com/googleplay/android-developer/answer/10183279

## Found, not fixed (rare or not live for most students)
- Google sign-in and guest linking have no time limit on a stalled network (the button stays busy).
- If the server connection fails at start, sign-in does not work until the app is reopened.
- A signed-in student without the "onboarding done" mark can see onboarding again after a failed start (very few).
- Video loading and pre-download have no time limit. Brain session page: errors after leaving the page (now logged, non-fatal).

## Steps
1. **Founder:** send screenshots of Crashlytics (issues list) and Play Console > Android vitals.
2. **Advisor:** review `ADVISOR_197_198.md`. **Founder:** then run 197, then 198 (ALL 10 PASSED).
3. **Founder:** deploy kl-push (advisor said OK). Live version before it, for an exact rollback:
   `b7a9b5bd-57ad-419e-8b0a-196d062cdb45`.
4. Check once that the Telegram link opens a channel, not a group.
5. **Founder:** native check of the Arabic and French text of the new screen (`GetFromPlayActivity.kt`).
6. **Founder says "build":** Claude builds `1.4.1+21` with the same settings as +20. Eagle Eye then becomes +22.
7. Play Console > Testing > Internal testing > Create new release > upload > Save > Review > Start rollout.
8. Phone test: update over +20, open the app twice the same day, open in airplane mode, answer the Daily 5 offline then go
   online, tap a reminder with the app closed, guest to Google. New: finish a Daily 5 with notifications off (reminder sheet), refuse
   twice (Home card), and on another day finish one with 4/5 or more (Telegram sheet).
9. If all is OK: the same release > Promote to Production, start at 20 %, look at Crashlytics for one day, then 100 %.

## Built (24 Dec 22:52)
- 1.4.1+21 = 88bb98e. File: build/releases/kampuslink-1.4.1+21.aab. Signature, version code and contents checked.
- kl-push live = d9b62ef2-48e7-427b-bced-5886de8f2080 (before: b7a9b5bd-57ad-419e-8b0a-196d062cdb45).
- Steps for the founder: RELEASE_1.4.1_21.md.
