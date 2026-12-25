# Release 1.4.2+22 (build steps + phone test)

**Do not start before Claude says "+22 is green".** Needed first: both GitHub checks green, photo server live (you type 1 secret).
Claude sets the version (1.4.2+22) in the code. Easier: write "build +22" and Claude runs part 1 for you.

## 1. Build on your PC (about 16 minutes)
Pause 360 Total Security first. Close other heavy programs. One line at a time in PowerShell:

```powershell
cd C:\kampuslink-social
```
```powershell
Copy-Item C:\kampuslink\.env .env -Force
```
```powershell
Copy-Item C:\kampuslink\android\key.properties android\key.properties -Force
```
```powershell
Copy-Item C:\kampuslink\android\app\google-services.json android\app\google-services.json -Force
```
These 3 files are never in git. The `.env` already in this folder is a test copy: a build with it cannot reach our server.
```powershell
Select-String "^version" pubspec.yaml
```
It must show `version: 1.4.2+22`. If not, stop.
```powershell
flutter build appbundle --release --dart-define=FHEMT_CONTENT_V2_RELEASE=true --dart-define=KL_BRAIN_URL=https://brain.kampus-link.com
```
```powershell
Copy-Item build\app\outputs\bundle\release\app-release.aab C:\kampuslink\build\releases\kampuslink-1.4.2+22.aab
```
Then write "built". Claude checks the signature (must be AF:0A:47...59:86), the version code 22, the size and that no secret is inside.

## 2. Upload to Internal testing (only testers get it)
1. https://play.google.com/console > **Fhemt** > **Testing** > **Internal testing** > **Create new release**.
2. **Upload** `C:\kampuslink\build\releases\kampuslink-1.4.2+22.aab`. Wait for **22 (1.4.2)**.
3. New permission: **CAMERA** only. If Play shows microphone, storage or gallery: stop, send a screenshot.
4. Release notes, then **Next** > **Save and publish**:
```
<fr-FR>
• De petites animations dans les leçons
• Les réponses changent de place à chaque fois
• Ta filière et ton option de technologie, plus faciles à changer
</fr-FR>
<en-US>
• Short animations inside lessons
• Answers change place every time
• Your stream and technology option are easier to change
</en-US>
```

## 3. Phone test, before production
Claude gives you one small SQL that opens clips, Buddy, notes and the rating for YOUR test accounts only.

| # | Do this | Good result |
|---|---|---|
| 1 | Update over +21. Open, close, open again, 3 times | No crash, still signed in, progress still there |
| 2 | Quiz, Brain session, Daily 5, swipe cards | The right answer is not always in the same place; the option you tapped is the one shown right or wrong |
| 3 | Lesson with a clip, on Wi-Fi | Picture at once, then it plays alone, silent. Music from another app goes on |
| 4 | Scroll away, come back, lock the phone, unlock | It stops off screen; only one plays at a time |
| 5 | Same on mobile data | Only the picture; it plays when you tap |
| 6 | "Get ready for offline", airplane mode, open the lesson | Text and pictures are there; only clips you already watched play |
| 7 | Scroll fast through a lesson with 3 clips | Smooth |
| 8 | Me > My studies | All 6 streams; GE, LP, LE say "Bientôt" and can be asked for. Change stream and back: progress stays |
| 9 | TM account: open Study | Asks the technology option once; you can change it in the profile |
| 10 | Buddy, 2 accounts | Code, accept, "Encourager" arrives without a name |
| 11 | Ma bibliothèque | Photo by camera and gallery, save, zoom, delete. The word "Publique" is nowhere. The second account sees nothing |
| 12 | Airplane mode just after "Enregistrer" | The note goes up later by itself |
| 13 | Rating: account with 3 study days and 5 lessons, finish a quiz with 70 % | Google's own sheet may come; Google may also show nothing. Settings > the Play link opens the page |
| 14 | An old phone or the cheapest one you can borrow: lines 1, 3, 7 | Same results |

## 4. Production
Only when all lines are good: promote to **Production, 20 %**, then 100 % after one quiet day (same clicks as RELEASE_1.4.1_21.md).
On that day, in this order, each SQL to the advisor first: 229 + 230 (GE) - clips switch - Buddy and notes (needs legal pages live, Data safety filled in,
your written OK to delete photo files, then SOCIAL_SWITCH_ON.sql) - rating switch last.
