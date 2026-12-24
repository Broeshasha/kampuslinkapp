# Hotfix report, 24 Dec 2026 (for the founder and the advisor)

Branch `hotfix/1.4.1-21`, made from the exact +20 production code. Nothing from Eagle Eye is in it.
**No app was built. Nothing was deployed. No SQL was run.**

## Not known yet
- **Crashlytics and Play Console numbers.** Both need the founder's Google sign-in. The order below is my estimate from
  reading the code, not measured users.
- **Why 76 of 133 students had no reminder.** SQL 193 will answer it (advisor first).
- **Nothing was tested on a phone or emulator**, because that needs a build. The Android part (point 2) was read, not compiled.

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

## Test results
- Full suite on the hotfix: 1,494 passed, 3 failed. One is the old known failure (onboarding sign-in Back, also on +20). Two came
  from fix 6 (Daily 5 offline). Fix 6 was corrected, and the affected tests then passed (55 of 55). The full suite was not run
  again after that small correction.
- Two tests were skipped in the full run (a sample file was missing in this folder); they ran and passed afterwards.
- Code check: no errors.

## Crash 1 and the missing reminders
The test shows when crash 1 happens: a **weak phone** (the first sync waits 2 s), on a **later opening the same day**. On the
first opening of the day another check wakes the server connection earlier, and the error does not happen. So crash 1 is
probably **not** the main reason why new students had no reminder. More likely: notifications not allowed yet. The app
only asks for that when a student picks a study time, joins a channel, sends a challenge or taps "Remind me". SQL 193 will confirm or not.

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
1. **Founder:** sign in to Firebase in the Browser pane, so Claude can read the crash numbers.
2. **Advisor:** review `ADVISOR_193_195.md` and the kl-push change (commit 69640de).
3. **Founder:** run 193, send the table back. Then 194, then 195.
4. **Founder:** deploy kl-push (Claude gives the command after the advisor's OK).
5. **Founder:** native check of the Arabic and French text of the new screen (`GetFromPlayActivity.kt`).
6. **Founder says "build":** Claude builds `1.4.1+21` with the same settings as +20. Eagle Eye then becomes +22.
7. Play Console > Testing > Internal testing > Create new release > upload > Save > Review > Start rollout.
8. Phone test: update over +20, open the app twice the same day, open in airplane mode, answer the Daily 5 offline then go
   online, tap a reminder with the app closed, guest to Google.
9. If all is OK: the same release > Promote to Production, start at 20 %, look at Crashlytics for one day, then 100 %.
