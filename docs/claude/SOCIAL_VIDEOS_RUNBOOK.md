# Social media videos: your guide (TikTok, Instagram, YouTube Shorts, Facebook)

Written 26 December 2026. It runs without Claude and without your PC. **It never posts anything itself. You post by hand.**
Everything arrives in your private Telegram chat with the Fhemt bot.

## 1. What arrives, and when (Algiers time)

| When | What | You post it at |
|---|---|---|
| every day 12:30 | a video + its captions | 13:00 |
| every day 18:00 | a video + its captions | 18:30 |
| every day 20:30 | a video + its captions | 21:00 |
| Tuesday and Friday 09:00 | a LinkedIn text (English + French) | when you like |
| every day 21:30 | a short report | nothing to post |

Every video has **sound**: our own music, plus sound effects. It is upright (9:16) and small enough for every app.

## 2. What to do with a video (2 minutes)

1. Long-press the video in Telegram, then **Save to gallery**. That is the only place the file lands; nothing is on your PC.
2. Open TikTok (or Instagram, YouTube, Facebook) and choose the video.
3. In Telegram, **tap a grey box**: the caption and hashtags are copied. Paste.
   - There is one French box and one Arabic box. You can paste both, one under the other.
   - No Algerian reader has checked the Arabic yet. Until then, the French one alone is the safe choice.
4. Post. Then press **✅ Posted** in Telegram.

Other buttons: **⏭ Skip** (not today) and **🔁 Another one** (sends another video now).
You may add a trending TikTok sound. If you do, turn the original sound down in TikTok.

To prepare a whole week in one go, send `/week` (3 a day) or `/week 2` (2 a day). Schedule the videos, then press **All scheduled**.

## 3. When do the videos end?

There are 109 videos in storage.

- **36 can be sent now.** At 3 a day from 24 December, the last new one comes around **4 January 2027**
  (sooner if you press "Another one" or use `/week`).
- **71 science videos wait for a teacher.** This is the best thing you can do: it gives about 24 more days.
  1. Send `/status` to see the ids. `/week` and the daily drafts do not show a science video before the OK.
  2. The files are on your PC: `C:\fhemt-video-factory\marketing_v3\out`, `marketing_v2\out` and `marketing_q\out`. Show them to a teacher.
     The copies on the PC of the FH videos are silent; the music is added when they are sent.
  3. Send `/science-ok T-B1 T-B2` (the ids the teacher accepted).
- 2 history questions are on hold. They need the same OK.

**What happens at the end:** three days before, a message tells you. After the last new video you get **one video a day, at 18:00**,
marked **🔁 REPEAT** with the date you got it before. It takes the ones you never marked as posted first, then the oldest posted ones
(never sooner than 10 days). It can run like this for months. Nothing breaks.
The 12 LinkedIn texts end around the beginning of February. One message says so, then they stop.

## 4. Every message it can send, and what to do

| Message | Meaning | What to do |
|---|---|---|
| DRAFT · FH-A05 · post at 13:00 | a video to post | part 2 |
| 🔁 REPEAT ... | you already got this one | post it again, or press Skip. `/hold FH-A05` = never again |
| ⚠️ Check: ... | something to look at in this video | read it; press Skip if you do not like it |
| New videos left: 9 ... | the stock ends in about 3 days | nothing, or ask a teacher (part 3) |
| That was the last new video ... | repeats begin | nothing, or ask a teacher |
| No video draft left to send ... | everything is on hold or was posted a few days ago | nothing; it goes on by itself |
| Video X was NOT sent: it is silent ... | the sound check refused this file; the next video came instead | nothing |
| The sound check cannot run right now ... | the sound tool did not install. **No silent video is sent.** It tries every 15 minutes | nothing. 3 days in a row: see "Sound check" below |
| The connection broke while sending the video ... | maybe the video did not arrive | if you do not see it, press Another one |
| The daily posting assistant failed (link) ... | one run failed (storage, Telegram or GitHub). It tries again in 15 minutes | nothing. 3 days in a row: see below |
| Daily report · ... | what was sent today, what waits | nothing |
| LINKEDIN DRAFT · LI-05 | a LinkedIn text | read it, change it if it is not true for you, post it |
| No LinkedIn draft left ... | the 12 texts are finished | nothing |
| Weekly batch ... / Did you schedule it? | your `/week` | press All scheduled or Cancel the batch |

**Sound check, or a failure, 3 days in a row:**
1. Open https://github.com/Broeshasha/kampuslinkapp/actions/workflows/daily_posting.yml
2. Press **Run workflow**, choose **sound check (sends nothing)**, and press the green button. Wait 10 minutes.
3. Green = the sound and the storage work again. Red = a developer must look. Send them this file and the link of the red run.

**No message at all for a day?** Do the same, but choose **one draft now**. If it works, only the clock is broken: see part 6.

## 5. How to stop it

- Everything: https://github.com/Broeshasha/kampuslinkapp/settings/variables/actions, then set `POSTING_LIVE` to `false`. `true` = on again.
- One video: `/hold FH-A05`. Back: `/unhold FH-A05`.
- Commands: `/status`, `/report`, `/done ID`, `/undone ID`, `/hold ID`, `/unhold ID`, `/science-ok ID`, `/week`. They are answered within
  15 minutes, from 06:00 to 21:45.

## 6. How it works (for a developer)

- GitHub job **Daily posting assistant** (`.github/workflows/daily_posting.yml`, code `tools/marketing/posting.py`). The Cloudflare worker
  kl-push starts "Telegram daily posts" every 15 minutes, 06:00 to 21:45; this job follows it. GitHub's own clock is only a slow spare.
- Videos: private storage `fhemt-video-masters`, folder `social/`. The key can only read. Memory: `kl-brain-private/social_state/state.json`.
- Sound: `tools/marketing/video_sound.py`. It adds the music, sets about -15 LUFS, then listens to the result. The picture is not touched.
  The stored files stay as they are: the sound is added at each sending.
- The music is ours. It is computed by `tools/marketing/sound/make_music.py`: no download, no sample, no voice. The files are in
  `tools/marketing/sound/`; you can play them on the PC. Some cartoons also hold CC0 (free) effects from the video factory.
- No AI is used here. The Gemini key can end: videos and captions still come. (The Monday blog pack does use Gemini; that is another job.)
- The public log shows counts only: no name, no caption, no key.

**Keys that can stop it**

| Key | If it ends |
|---|---|
| `GH_DISPATCH_TOKEN` (in kl-push) | the exact clock stops; drafts come hours late or not at all. The kl-push alert tells you |
| `VIDEO_R2_KEY_ID` / `VIDEO_R2_SECRET`, `BRAIN_R2_...` (GitHub) | no video; the "failed" message comes once a day |
| `TELEGRAM_BOT_TOKEN` (GitHub) | nothing arrives at all; GitHub sends you an e-mail for each red run |

**The 60-day rule:** GitHub switches scheduled jobs off when nobody changes the code for 60 days. The new kl-push switches every such job on
again, this one included. This works only after that kl-push version (branch feat/db-health) is deployed. By hand: open the job's page
(part 4) and press **Enable workflow**.

## 7. Not finished

- Nobody has **listened** to the music yet: it was only measured. The 5 tunes are the `music_...m4a` files in
  `C:\kampuslink-social-video\tools\marketing\sound`: double-click to hear them. Do not like a tune? Delete its `music_...m4a` file
  in `tools/marketing/sound/` on GitHub (keep at least 4 of the 5) and the others are used instead.
- The Arabic captions were not checked by an Algerian reader.
- 71 science videos wait for a teacher.
- FH-A02, A03, A06, A09, A16, A17, FH-C01, T-A2 and T-A4 show an old line "about 25 weeks before the bac" on the phone screen.
- Nobody makes new videos after today.
- Lesson clips inside the app are silent on purpose; they are not these videos.
