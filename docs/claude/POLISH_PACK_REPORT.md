# The Launch Polish Pack: report (21 Dec)

For the founder and the advisor. Plain English.
Branch: `feat/phase2-design`. Nothing went to production: no SQL run, no Worker deploy, no CDN upload,
no switch changed, no merge to main, no Play upload.

**Build:** `build/releases/kampuslink-1.4.1+20.aab` (92,085,129 bytes; 87.8 MB). Version 1.4.1, versionCode 20. Signed with the upload key (SHA1 AF:0A:47:BC:E8:BD:2A:85:80:69:FD:A0:BC:3C:1D:86:ED:85:59:86, same as +19). Flags as +19: FHEMT_CONTENT_V2_RELEASE=true, KL_BRAIN_URL=https://brain.kampus-link.com, NO FHEMT_VIDEO_PATH. Built 21 Dec 06:40 (57 min). NOT uploaded.
**Full test suite:** 1,481 pass, 1 skipped, 1 fail. The fail is the OLD local-only onboarding sign-in Back test: a debug-only red strip covers the Back button in the test. It already failed on 20 Dec (STATE.md), so it is not from tonight. New tests tonight: about 35.

---

## What was done, item by item

| # | Item | Status | Commit |
|---|------|--------|--------|
| 1 | Connected but no data = offline | DONE | c070961 |
| 2 | Android Back goes Home first; "leave?" in games | DONE | fbc8582 |
| 3 | Lesson pictures saved on the phone, with a size cap + Clear | DONE | a792c01 |
| 4 | Brain safety (event id, unsent events kept, stuck items set aside) | DONE | 5a4f159 |
| 5 | No endless spinners | DONE | 6046023 |
| 6 | Lite finishing | DONE | 81b4450 |
| 7 | ONE "Get ready for offline" button | DONE (pictures: see notes) | 1b9dda9 |
| 8 | A real Data saver | DONE | c77a845 |
| 9 | Saved copies reused when fresh (app part) | DONE | a5b23dc |
| 10 | One motion style | DONE | 5b47ef0 |
| 11 | Celebrations | DONE | 8068eb9 |
| 12 | Speed | SAFE PART DONE (2 parts left, see notes) | 84a6c50 |
| 13 | Restyle old screens | SKIPPED (only if time; too risky the night before a build) | none |
| also | p2_* switches in PRODUCTION_SWITCHES.md | DONE (they are already ON) | 9879a9c |
| also | PROPOSALS_SERVER_21DEC.md | DONE | bc28813 |

### 1. Connected but no data
- **Before:** Wi-Fi without internet, or mobile data with 0 balance, looked "online". Screens waited 15–30 s.
- **Now:** after one network error, the app checks our servers (a 3 s probe). If they don't answer, it is "offline":
  - the grey offline line shows;
  - saved copies show at once;
  - it checks again every 30 s and when the app comes back to the front.
- Shorter timeouts: lesson files 30 s (before: none), Daily 5 files 12 s (before: none).

### 2. Back button and "leave?"
- Android Back on Study / Reels / Play now goes to Home first. Back on Home closes the app, as before.
- Night Battle live, Daily 5 and the lesson quiz ask "Leave?" (Stay / Leave) before quitting.

### 3. Lesson pictures
- A picture given as a link is saved on the phone, so it opens offline.
- Total cap: 50 MB (25 MB on lite phones). The oldest go first. Checked at start and every 20 saves.
- Settings has "Clear saved pictures". It only shows when pictures are saved.
- Today's content has 0 picture links, so you will not see this row yet.

### 4. Brain safety
- Every brain event has an id (it is not the account). The server can drop a batch it already stored. That server part is a proposal; today the server ignores the id.
- Events not uploaded yet are never deleted, except:
  - when the phone has less than 200 MB free; or
  - when they are older than 60 days (the server refuses lines older than 45 days anyway).
- An offline item that fails 6 times is "set aside": kept, logged, and retried later. It no longer blocks newer items.

### 5. No endless spinners
- Brain session, placement and the Daily 5 question: if loading fails, words + "Try again".
- Onboarding (names, first match), placement, challenge setup, brain session start and Daily 5 finish:
  - nothing shows for 0.4 s;
  - then a ring;
  - after 5 s, calm words + "Try again".

### 6. Lite finishing (weak phones, or Lite chosen in Settings)
- These are off in lite: the spotlight auto-advance, chapter-art rotation, the figure shimmer, the blur on case answers, and the big confetti.
- Lite chosen by hand also gets the smaller picture memory (40 MB).
- Night Battle: the timer redraws only the ring, not the whole screen, 4 times a second.

### 7. "Get ready for offline"
- Where: Profile (a row under Downloads), Profile > Downloads (a button), and the Me "Download all" tile.
- It shows the size first. "Wi-Fi only" is ON by default (on mobile data nothing starts).
- Then it shows progress per part and a Cancel button.
- It resumes: finished parts are not downloaded again for 7 days, and a part that failed is retried on the next tap.
- At the end: "Ready for offline ✓".
- Parts, in order:
  1. lessons of EVERY semester;
  2. V2 chapters;
  3. brain files + placement banks;
  4. game pools;
  5. the Daily 5 week.
- Not included: lesson pictures, because there are none as links today.

### 8. Data saver
- A real switch in Settings: ON by default on lite phones, OFF elsewhere.
- When it is on AND the phone is on mobile data (or Android's Data Saver is on):
  - no automatic lesson downloads (they wait for Wi-Fi or a tap);
  - brain files are checked weekly instead of daily;
  - chapter pictures are smaller.

### 9. Fresh copies
- Home: saved less than 3 min ago = shown without asking again. Pull-to-refresh still asks.
- Art list: asked at most every 10 min, never offline.
- Daily 5 files: one download per 5 min.
- The server parts (ETag, versions in app_open) are proposals.

### 10. One motion style
- Every page: fade + a small 8 % slide, 280 ms in / 220 ms out. In lite: fade only.
- Lists: the first 4 items come in 45 ms apart.
- The two motion token sets are now one.

### 11. Celebrations
- Win sound + confetti at the end of:
  - Night Battle;
  - a challenge you just played;
  - Daily 5 done;
  - the placement.
- Lite phones get a light confetti (16 plain pieces).
- Placement result: one card per subject, saying where we start in words (basics / middle / further on). Never a number.
- Daily 5 XP counts up.
- A right answer gives a medium vibration (follows the vibration setting).

### 12. Speed
- **Done:**
  - chapter pictures decoded at their size on screen;
  - big brain files decoded in the background;
  - a database index for the brain clean-up;
  - the download message padding mirrors in Arabic.
- **Already fine:** fixed-width digits; brain answers written in one go; lessons built a few blocks per frame.
- **Left for later**, because each needs a data migration or new jump/resume logic:
  - moving big saved copies from settings storage into the database;
  - a fully lazy lesson list.

### 13. Skipped
- Restyling the old screens was "only if time is left". I did not risk it the night before the build.

---

## Switches (your question)
- All p2_* switches have been ON for everyone since SQL 117 (4 Dec).
- **For +20, nothing needs to be switched for your test.**
- Students will only see the brain plan card when brain mode is turned on for them. That is PRODUCTION_SWITCHES step 4.
- PRODUCTION_SWITCHES.md section 0b has the read-only check and the back-off lines.

## New texts (ar / fr / en): NEEDS NATIVE CHECK
- "Leave?" dialog;
- Clear saved pictures;
- Get ready for offline (the whole sheet);
- Data saver;
- the placement words.

---

## Phone test for +20 (Villaon V30)

Write OK or what you saw.

**Offline**
1. With internet: open Home, a lesson, Daily 5, a game world, Reels and the brain plan. Then airplane mode ON, close the app fully and open it again. Which still open, and which are empty?
2. Wi-Fi ON on a router with NO internet (or mobile data with 0 balance). Open the app.
   - Does the grey offline line appear within about 5 s?
   - Does Home show at once (the saved copy)?
   - Open a new lesson: you should get words + "Try again", never an endless spinner.
3. Airplane mode ON: answer 5 questions and finish a lesson. Airplane OFF, wait 1 minute. XP and streak must be the same, not doubled.

**The new button**
4. Profile > "Get ready for offline":
   - it shows a size;
   - on mobile data with "Wi-Fi only" on, it says to connect to Wi-Fi;
   - on Wi-Fi, tap Start: watch the parts, then "Ready for offline ✓".
   Then airplane mode ON and open lessons from ANOTHER semester, a game and Daily 5.
5. Start it again and tap Cancel in the middle. Tap Start again: it continues (the finished parts go fast).

**Data saver**
6. Settings > Data saver: ON by default on the V30 (a lite phone)? On mobile data, Home pictures look a bit smaller. Nothing big downloads by itself.

**Speed**
7. Cold start 3 times (stopwatch from the tap to Home fully shown). Write the 3 times.
8. Scroll Home fast, then Study. Any stutter?
9. A long lesson: scroll to the end. Any stutter or white gap?
10. One Night Battle (or the demo) and one game level: are the timer and the answers smooth?

**Navigation and feel**
11. On Study / Reels / Play, press Back: you should go to Home. On Home, Back closes the app.
12. In Daily 5, a lesson quiz and Night Battle live, press Back: "Leave?" must appear. Stay keeps you in.
13. Open 5 pages: each one fades and slides a little, the same way. Any white flash?
14. Celebrations:
    - finish Daily 5 (confetti + XP counting up);
    - finish a challenge;
    - finish a Night Battle;
    - do the placement (result cards in words, no score).
    - A right answer vibrates a bit stronger.
15. Switch to Arabic, then French. Look for cut-off text, wrong-way arrows or broken maths.

**Memory (laptop + USB)**
16. On a long lesson, send me the "TOTAL PSS" line:
```powershell
C:\Android\Sdk\platform-tools\adb.exe shell dumpsys meminfo com.kampuslink.kampuslink
```
17. The same after 10 minutes of normal use. Above about 400 MB is a problem on a 2 GB phone.

**Storage**
18. Android Settings > Apps > Fhemt > Storage: App size, User data and Cache, before and after "Get ready for offline".

---

STOP here. Nothing goes to Play before your phone test and your OK.
