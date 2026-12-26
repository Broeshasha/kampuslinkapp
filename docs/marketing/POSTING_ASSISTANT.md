# Daily posting assistant: what it does

**The founder's guide is now `docs/claude/SOCIAL_VIDEOS_RUNBOOK.md`** (26 Dec: sound, repeats, every message).

It sends YOU (only you, on Telegram) ready-to-post drafts. **It never posts anywhere itself.** You post by hand.

| When (Algiers) | What you get |
| --- | --- |
| 12:30 | a video draft, to post at 13:00 |
| 18:00 | a video draft, to post at 18:30 |
| 20:30 | a video draft, to post at 21:00 |
| Tuesday + Friday 09:00 | a LinkedIn draft (English + French, no numbers) |
| 21:30 | a short report: sent, posted, waiting for you |

Every video gets our own music and is checked before sending (`tools/marketing/video_sound.py`); a silent one is not sent.
Each video draft is 2 messages: the video (long-press > Save to gallery), then the French caption, the Arabic caption
(⚠️ needs native check), the hashtags and the platforms. **Tap a grey box to copy it.** Until a native reader has checked
the Arabic, use the French caption.

Buttons: ✅ **Posted** (comes back only as a marked REPEAT, when no new video is left), ⏭ **Skip** (stays for another day), 🔁 **Another one** (sends the next video).

## Commands (type them in the chat with the bot; only your own private chat counts)

| Command | What it does |
| --- | --- |
| `/done FH-A02` | posted (`/undone FH-A02` takes it back). Works for LinkedIn too: `/done LI-01` |
| `/science-ok T-B1` | a teacher said this science video is right: it can be sent now. Several ids are fine |
| `/hold FH-A02`, `/unhold FH-A02` | do not send it / send it again |
| `/status`, `/report` | what is left / the daily report now |
| `/week`, `/week 2` | the next 7 days in one go (3 or 2 a day), to schedule them all |

`/ready` is not needed any more.

## Which video comes next

1. The comedy videos FH-A01 to A20, then the general cartoons and app videos: 36 in all, 12 days at 3 a day.
2. Science videos (71) only after `/science-ok`. The 2 history questions need it too (Q videos marked hold).
3. When no new video is left: one a day at 18:30, marked REPEAT. First the ones never marked as posted, then the posted ones
   (at least 10 days later). `/hold` keeps one away for good.

## How late can it be?

About 1 to 3 minutes. GitHub's own schedule is not good here (on 24 December one run came 7 hours late, another never came).
So the job follows "Telegram daily posts", which the kl-push worker starts exactly every 15 minutes, 06:00 to 21:45.
- If one start fails, the next one (15 min later) sends the draft. A draft is sent up to 2 h 25 min late, then it is skipped
  and the 21:30 report shows "nothing" for it.
- If kl-push stops, only GitHub's slow spare schedule is left: drafts can be hours late or missing.
- Buttons and commands are answered within 15 minutes from 06:00 to 21:45. Later ones wait for the morning.
- Never twice: each send is saved before the video goes out.

## Where things live

| What | Where |
| --- | --- |
| Code | `tools/marketing/posting.py`, `bot_updates.py`; workflow `.github/workflows/daily_posting.yml` |
| French captions, LinkedIn drafts, order, check notes | `tools/marketing/drafts.json` |
| Times, hashtags, platforms | `tools/marketing/config.json` > `posting` |
| Videos + Arabic captions (`social/manifest.json`) | private bucket `fhemt-video-masters` (key: read only) |
| Memory (posted, offers, teacher OK) | private bucket `kl-brain-private`, `social_state/state.json` |

The bucket stays private: the bot sends the file itself, there is no link. The public Actions log shows counts only.

**Stop everything:** GitHub > Settings > Secrets and variables > Actions > Variables > `POSTING_LIVE` = `false`.
**Do something now:** GitHub > Actions > Daily posting assistant > Run workflow > choose (one draft now, report now...).

## Add LinkedIn drafts

There are 12 (6 weeks). When the report says few are left, add entries `LI-13`, `LI-14`... to `drafts.json`. Rules: only true
things, simple tone, no student names, and a number only if the founder or Eagle Eye gave it. The tests refuse any digit
except "bac 2027" and "Daily 5"; change that test on purpose when a real number is used.
