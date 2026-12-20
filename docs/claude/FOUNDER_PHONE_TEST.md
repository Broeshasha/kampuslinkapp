# Founder phone test: Fhemt 1.4.1 (19)

For: your Android phone (Villaon V30), after you install 1.4.1 (19) from Internal testing.
Time: about 30-40 minutes. Use your tester account (the brain and Content V2 are on for it).
For each check: do the step, compare with "You should see". Write OK or what was different (a screenshot helps).
If something is wrong, keep going and send me the whole list at the end.

## Morning: upload the build to Internal testing (about 10 minutes)
File: C:\kampuslink\build\releases\kampuslink-1.4.1+19.aab (87.6 MB, signed with the usual key).
1. Open play.google.com/console > Fhemt > Test and release > Testing > Internal testing.
2. Click "Create new release".
3. Under "App bundles", click Upload and choose the file above. Wait until it shows "1.4.1 (19)".
4. Release name: 1.4.1 (19). Release notes (en-US): "Test build: new navigation, study plan, new lessons. Videos off."
5. Click Next (or Save), then Review release. Warnings are OK; errors are not (send me a screenshot).
6. Click "Start rollout to Internal testing" and confirm.
7. On the phone, wait 5-30 minutes, open the Play Store > Fhemt > Update. Then do the checks below.
Do NOT touch Production in Play Console. That comes later, step by step (PRODUCTION_SWITCHES.md).

Before you start: Play Store > Fhemt > the version line under "About this app" says **1.4.1 (19)**.

| # | Do this | You should see |
|---|---|---|
| 1 | Open the app (signed out, or after "Clear data"). Tap Google sign-in. | Sign-in works, no error. You land on Home (or the setup questions the first time). |
| 2 | Look at the bottom bar. | 4 tabs: **Home, Study, Reels, Play**. No "Me" tab. Your round avatar is at the top of every tab. |
| 3 | Home: scroll from top to bottom. | The new Home: **Today's plan** card from the brain, Daily 5, Night Battle, the subject pictures. No video card anywhere. Nothing cut off, no grey error boxes. |
| 4 | Brain placement: if Home asks "**Find your level**", do it (a few questions) - or tap "Skip, I'll start normally". | Short questions, then "We'll start you here" (or Home again after Skip). No crash. |
| 5 | Today's plan card: tap **Start** and answer the questions of the session (get some wrong on purpose). | One question at a time; after a wrong answer: a hint or an easier question. **No "Watch why" video button.** |
| 6 | Finish the whole plan for today. | "**Done for today**" with "Nice work. That was today's plan." The card on Home shows it is done. |
| 7 | Study tab: open a subject that has new content (for example physics or natural sciences). | The subject picture at the top, chapters listed. **No video tile** under a chapter. |
| 8 | Open a lesson in that subject. | The NEW lesson text (Content V2) with its pictures. Arabic reads right to left, no broken letters or boxes. |
| 9 | Do a quiz or exercise in that subject. | Questions open, your answer is marked right/wrong, explanation shows. |
| 10 | Reels tab. | The **swipe cards** (flash cards and questions) as before. **No video player**, no black screen, no "cards" chip. |
| 11 | Play tab: open Daily 5 and finish it. | 5 questions, a result at the end, the streak/XP update. |
| 12 | Play tab: Night Battle. Tap "Remind me" (tonight / every night). | Your choice is saved (it stays when you come back). At game time: the lobby and the game work. |
| 13 | Tap your avatar (top) to open your profile. | Profile opens. **No XP shop** anywhere (no "Shop" button). |
| 14 | In the profile: study reminders / notification settings. Turn reminders off, then on, change the time. | The switch and the time are saved (still there after closing and opening the app). |
| 15 | Phone settings > Apps > Fhemt > Notifications. | Fhemt channels are listed (study reminders, Night Battle). Nothing strange. |
| 16 | Notifications (after the founder runs SQL 157): wait for the next study reminder / Night Battle reminder. | It arrives at a normal time (not at night), **only once** (not twice), and tapping it opens the right screen. |
| 17 | Profile: scroll to the bottom. | "**Delete my account**" is still listed (do NOT tap Delete on your real account; just check it is there). |
| 18 | Turn on airplane mode, open a lesson you opened before and a Reels card. | They open from the phone copy, with an offline note. Turn airplane mode off again. |
| 19 | Change the app language (Arabic / French / English) in the profile. | Home, Study and the brain cards change language. Nothing stays in the wrong language. |
| 20 | Close the app fully and open it again 2-3 times. | Opens fast, no crash, you stay signed in, your plan and progress are still there. |

## After the test

Send me: the 20 lines with OK / not OK, screenshots of anything strange, and the time you did the test.
If all is OK: the next steps are in PRODUCTION_SWITCHES.md (the advisor and you say go, one step at a time).
