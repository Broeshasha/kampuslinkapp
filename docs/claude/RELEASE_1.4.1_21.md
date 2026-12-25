# Release 1.4.1+21 (crash fixes + reminder sheet + Telegram sheet)

File to upload: `C:\kampuslink\build\releases\kampuslink-1.4.1+21.aab`

## 1. Upload to Internal testing
1. Open https://play.google.com/console and click **Fhemt**.
2. Left menu: **Testing** > **Internal testing**.
3. Click **Create new release** (top right).
4. **App bundles** > **Upload** > choose the file above. Wait until it shows **21 (1.4.1)**.
5. **Release name**: leave what Play writes.
6. **Release notes**: paste the block below, all of it, with the `<...>` lines. If Play says a language is not used in your
   store listing, delete only that language's part.
7. Click **Save** (or **Next**), read the page, then **Save and publish** (or **Start rollout to Internal testing**).

A warning about a missing "deobfuscation file" or "native debug symbols" is normal: continue. If you see a red **error**, stop and
send me a screenshot.

```
<fr-FR>
• L'application s'ouvre de façon plus fiable
• Corrections : Défi du jour, pages, liens, téléphone presque plein
• Rappels plus fiables, à l'heure que tu choisis
</fr-FR>
<en-US>
• The app opens more reliably
• Fixes: Today's challenge, pages, links, almost full phones
• More reliable reminders, at the time you choose
</en-US>
```
French and English only for this release (founder + advisor, 25 Dec). If Play asks for Arabic, leave it empty.
The new Arabic texts inside the app are listed in `ARABIC_1.4.1_21.md`: advisor first, then a native reader, before **production**.

## 2. Phone test (5 minutes)
Install the update from the Internal testing link. The Play page can take some minutes to show it.

**Before you start:** turn Fhemt's notifications OFF (phone Settings > Apps > Fhemt > Notifications). If they are already allowed,
the reminder sheet correctly never shows.

| # | Do this | Good result |
|---|---|---|
| 1 | Open the app, close it completely, open it again. 3 times | Opens each time, no crash |
| 2 | Open the Daily 5 (Défi du jour) | The 5 questions load, no endless wheel |
| 3 | Finish it and wait 2 seconds on the result | Sheet "Tu veux un rappel demain à 18:30 ?" (or your own study time) |
| 4 | Tap **Oui** | Android's popup, or the phone's notification page. Allow it |
| 5 | Look for a Telegram sheet the same day | It must NOT appear |
| 6 | Open a lesson, a game and your profile, then press Back each time | Always goes back, no black or empty page |
| 7 | Profile > Notifications | The switches open, and changing one stays after you come back |

Good to know:
- You must do the Daily 5 fresh. If you already did today's, do steps 3 to 5 tomorrow, or use a new account.
- "No Telegram on the first day" is for NEW accounts. On your old account the Telegram sheet may come on **another** day, after a win.
- The "install from Google Play" screen cannot be seen on a normal install. We follow it in Crashlytics.

## 3. Production, 20 %
Only when all 7 lines are good.
1. **Testing** > **Internal testing** > release 21 > **Promote release** > **Production**.
2. Check that the notes are there > **Next**.
3. **Rollout percentage**: type **20** > **Save**.
4. **Publishing overview** > **Send changes for review**. Leave **Automatic protection** OFF.
5. Google's review can take some hours, sometimes days.

## 4. 100 % after one quiet day
Look at Crashlytics and **Monitor and improve** > **Android vitals**, version 21. Quiet = the two old crashes do not come back and there is no new crash.
1. **Production** > release 21 > **Manage rollout** > **Update rollout**.
2. Type **100** > **Update** > send for review if Play asks.

Something wrong? **Production** > **Manage rollout** > **Halt rollout**, then send me the screenshot.
