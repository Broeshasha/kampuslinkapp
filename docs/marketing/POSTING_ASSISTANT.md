# Daily posting assistant: what it does and your steps

It sends YOU (only you, on Telegram) one ready-to-post video before each slot. **It never posts anywhere itself.**
You post by hand on TikTok, Instagram Reels, YouTube Shorts and Facebook.

| Run (Algiers) | For the slot | Lane |
| --- | --- | --- |
| 12:30 | 13:00 | quick_guess |
| 18:00 | 18:30 | toon |
| 20:30 | 21:00 | comedy |
| 09:00 and 23:30 | (no video) | reads your buttons and commands, and your Monday decision answers |

For each slot you get 3 messages:
1. **The video.** Long-press it > **Save to gallery**.
2. **The caption + hashtags** as plain text. Long-press > **Copy**, then paste it into the app.
3. **"Post at 13:00 on TikTok, Instagram Reels, YouTube Shorts, Facebook. Pick a trending sound inside the app when
   posting."** with 3 buttons:
   - ✅ **Posted**: marks it posted. It never comes back.
   - ⏭ **Skip**: nothing changes. It stays in the queue for another day.
   - 🔁 **Another one**: sends the next ready video for the same slot.

Buttons and commands are read at the next run (at most about 13 hours later). The message then changes, for example to "✅ Posted".

Which video: the next video of the slot's lane that is **ready** and **not posted yet**, in the order of the 30-day
calendar in the script bible. If that lane has no ready video, it sends one from another lane and says so.
A posted video is never sent again.

**Commands** (type them in the chat with the bot; only your account counts):
- `/status`: how many are ready / posted / left per lane, and which ids still wait for `/ready`
- `/ready all`: every video not posted yet is ready (after the native check)
- `/ready T-A1 T-B2`: only these
- `/hold T-B2`: take a video out of the queue
- `/week` or `/week 2`: the next 7 days in one go (see below)

When fewer than 7 ready videos are left in total, you get **"Video stock low: N left"** (once a day).

## Privacy (kampuslinkapp is public)

- No video, caption, video name or state is in the repo. Everything private stays in R2.
- The public Actions log shows only counts and lane names, for example "slot 13:00 (quick_guess): 1 video(s) sent".
  It never shows a video name, a caption or a key. Error messages are fixed texts too.
- Captions come ONLY from the video manifest (native-checked). The AI writes no new Darija.

## Hashtags

The manifest's hashtags for that video, plus up to 3 from a fixed list: `#bac2027 #باك_2027 #بكالوريا #فهمت #الجزائر`
(a tag that is already there is not repeated).

Gemini with Google Search grounding was checked on 22 Dec and is **not used**:
- Google's current pricing page describes grounding billing for Gemini 3 models.
- For gemini-2.5-flash, the free-tier allowance and its terms could only be found in forum posts, not in the
  official docs. Our key is on the free tier, so "free on our key" could not be confirmed.
- Grounded answers also come with display rules for Google's search suggestions.

So the fixed list is used. Change it in `tools/marketing/config.json` > `posting` > `extra_hashtags`.

## Where things live (one new key only)

| What | Where | Key |
| --- | --- | --- |
| Videos + `social/manifest.json` | existing private bucket `fhemt-video-masters` | **the one new key**, Object Read only: `VIDEO_R2_KEY_ID` / `VIDEO_R2_SECRET` |
| Memory (posted, ready, weekly plan) | existing private bucket `kl-brain-private`, folder `social_state/` | already in GitHub: `BRAIN_R2_ACCESS_KEY_ID` / `BRAIN_R2_SECRET` |

- **No existing key fits the videos.** The brain key was made for `kl-brain-private` only. `CLOUDFLARE_API_TOKEN` can write
  to several buckets, so it could probably also change or delete masters: the assistant never gets it.
- **Why the brain bucket for the memory:** it is private, its key already writes there every night, no SQL is needed, and
  Supabase stays light. The brain job only reads `brain/events/`, and the 60-day clean-up rule covers only `brain/events/`,
  so neither touches `social_state/`.
- **Limit to know:** R2 keys are per bucket, not per folder. Our code refuses anything outside `social_state/`, and refuses
  every write to the masters (both tested), but the brain key itself could reach the rest of the brain bucket.

## Your steps

Never paste a key in a chat. You type keys only into GitHub's secret boxes.

### Step 1. Merge
https://github.com/Broeshasha/kampuslinkapp/pull/12 > green **Merge pull request** > **Confirm merge**.

### Step 2. The one new key (read only)
1. https://dash.cloudflare.com > left menu **R2 Object Storage** > **Manage API tokens** (it may be under **{ } API**).
2. **Create API token** (if asked, choose an **Account** token).
3. Token name: `fhemt-posting-masters-read`.
4. Permissions: **Object Read only**.
5. **Apply to specific buckets only** > pick `fhemt-video-masters`.
6. TTL: **Forever**. Then **Create API Token**. Keep the page open: the 2 values are shown only once.
7. In a second tab: https://github.com/Broeshasha/kampuslinkapp/settings/secrets/actions > **New repository secret**:
   - Name `VIDEO_R2_KEY_ID`, Secret = the **Access Key ID** > **Add secret**.
   - Again: Name `VIDEO_R2_SECRET`, Secret = the **Secret Access Key** > **Add secret**.
8. Close the Cloudflare page.

### Step 3. Test message
https://github.com/Broeshasha/kampuslinkapp/actions/workflows/daily_posting.yml > **Run workflow** > choose
**test message** > green **Run workflow**. Telegram sends one video marked TEST, its caption, then "TEST OK".
Nothing is marked as posted. A red run = tell Claude.

### Step 4. Switch on
Repo variable `POSTING_LIVE` = `true` (Settings > Secrets and variables > Actions > Variables). To stop: `false`.

### Step 5. Approve videos (after the native check)
In the bot chat: `/ready all`, or `/ready Q-01 T-A1` for some only. Every video starts as **not ready**.
`/ready all` leaves out the videos marked "hold" in the list (2 history questions); you can still approve them by name.

## The weekly batch

- `/week`: the next 7 days, 3 videos a day (21). `/week 2`: 2 a day (14: quick_guess and toon).
- For each video: the video with its day, time and id, then the caption + hashtags alone, ready to copy.
- Schedule them in TikTok, Meta Business Suite and YouTube Studio, then press:
  - ✅ **All scheduled**: they never come back. The next `/week` starts after the last planned day.
  - ↩️ **Cancel the batch**: they all go back in the queue.
- The daily messages stay off for the planned days, so nothing is posted twice.
- **Do not want to wait** for the next reading time? Use **Run workflow** (Step 3 link) > **weekly batch**, or
  **read my buttons and commands now**.
- If a run stops halfway, `/week` again sends only the missing ones.

## GitHub minutes

Each run takes about 20-40 seconds (GitHub bills 1 minute per run):
- Before POSTING_LIVE: 2 runs a day (09:00 and 23:30) = about **60 minutes a month**.
- Live: 5 runs a day = about **150 minutes a month**.

On a **public** repo, these minutes are free. If kampuslinkapp becomes **private** (Free plan: 2,000 minutes a month for
the whole repo), this assistant uses about 150 of them.

The bigger cost would be the repo's other scheduled jobs. Check them before switching. kl-push starts some jobs
again and again until they pass.

## The manifest format (written by the video factory)

`social/manifest.json` in `fhemt-video-masters` (schema `fhemt-social-1`; uploaded 22 Dec with 109 videos). The assistant
only reads it. Fields used: `id`, `lane` (`quick_guess`, `toon`, `comedy`), `file`, `caption_ar`, `hashtags_base`, `ready`,
`posted_at`, `hold`. The older names `key`, `caption`, `hashtags`, `script`, `calendar` also work.
- Each MP4 must be under 50 MB (Telegram's limit for a bot).
- Your `/ready`, `/hold` and ✅ are kept in the memory file and win over the manifest.
