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

## Why two R2 keys (and a second, small bucket)

The assistant must **remember** things: what was offered today, what you marked posted, what you set ready or on
hold. That is the "state" (`social/state.json`). Remembering means **writing**.

R2 keys can be limited to a bucket, but not to a folder inside a bucket. Only short-lived "temporary credentials"
can be limited to a folder, and those need a stronger parent key plus extra code.

If the state lived in `fhemt-video-masters`, its key would need Read & Write on the WHOLE masters bucket. A bug or a
leaked key could then delete or replace the masters.

So the safe design is:
- `fhemt-video-masters`: key **VIDEO_R2_...** = **Object Read only**. The assistant can never change a master.
- A new tiny bucket `fhemt-social-state`: key **STATE_R2_...** = **Object Read & Write**, on that bucket only. It
  holds one small JSON file.

## Your steps (slow, click by click)

Never paste a key in a chat. You type keys only into GitHub's secret boxes.

### Step 1. Make the small state bucket
1. https://dash.cloudflare.com > log in > left menu **R2 Object Storage**.
2. **Create bucket**. Name: `fhemt-social-state` (exactly). Location: Automatic. Storage class: Standard. **Create bucket**.
3. Do NOT turn on public access, the r2.dev subdomain or a custom domain. It stays private.

### Step 2. Key 1: read only, masters bucket only
1. Back on the **R2 Object Storage** overview, on the right: **Manage API tokens** (it may be under **{ } API**).
2. **Create API token** (if asked, choose an **Account** token).
3. Token name: `fhemt-posting-masters-read`.
4. Permissions: **Object Read only**.
5. **Apply to specific buckets only** > pick `fhemt-video-masters`.
6. TTL: **Forever** or 1 year (your choice; if it expires, the assistant sends one failure line a day).
7. **Create API Token**. Keep the page open. It shows the **Access Key ID** and the **Secret Access Key** only once.
8. In a second browser tab: https://github.com/Broeshasha/kampuslinkapp/settings/secrets/actions > **New repository secret**.
   - Name `VIDEO_R2_KEY_ID`, Secret = the Access Key ID > **Add secret**.
   - **New repository secret** again: Name `VIDEO_R2_SECRET`, Secret = the Secret Access Key > **Add secret**.
9. Close the Cloudflare page.

### Step 3. Key 2: read & write, state bucket only
Same as Step 2, but:
- Token name: `fhemt-posting-state-rw`
- Permissions: **Object Read & Write**
- Bucket: `fhemt-social-state` only
- GitHub secret names: `STATE_R2_KEY_ID` and `STATE_R2_SECRET`

(`CLOUDFLARE_ACCOUNT_ID`, `TELEGRAM_BOT_TOKEN` and `FOUNDER_CHAT_ID` are already in GitHub. Nothing to add for them.)

### Step 4. The video manifest
The video factory must write `social/manifest.json` (format below) into `fhemt-video-masters`, next to the videos.
Until it exists, a run says "the video manifest is not in the private bucket yet" and sends nothing.

### Step 5. Try it without sending anything (dry run)
1. https://github.com/Broeshasha/kampuslinkapp/actions > left list **Daily posting assistant** > **Run workflow**.
2. Leave **Dry run** ticked > green **Run workflow**.
3. Open the run. The last line says, for example, "DRY RUN, nothing sent or saved. posting: no slot due ...".
   A red run = tell Claude.

### Step 6. Native check, then switch it on (only when you decide)
1. In the bot chat: `/status`, then `/ready all` (or `/ready <ids>`) for the videos whose captions passed the
   native check. The bot answers at the next run (09:00, 12:30, 18:00, 20:30 or 23:30).
2. https://github.com/Broeshasha/kampuslinkapp/settings/variables/actions > **New repository variable**:
   Name `POSTING_LIVE`, Value `true` > **Add variable**.
3. From then on, the 12:30, 18:00 and 20:30 runs send videos.
   Stop: change `POSTING_LIVE` to `false` (or delete it).

## GitHub minutes

Each run takes about 20-40 seconds (GitHub bills 1 minute per run):
- Before POSTING_LIVE: 2 runs a day (09:00 and 23:30) = about **60 minutes a month**.
- Live: 5 runs a day = about **150 minutes a month**.

On a **public** repo, these minutes are free. If kampuslinkapp becomes **private** (Free plan: 2,000 minutes a month for
the whole repo), this assistant uses about 150 of them.

The bigger cost would be the repo's other scheduled jobs. Check them before switching. kl-push starts some jobs
again and again until they pass.

## The manifest format (contract for the video factory)

`social/manifest.json` in `fhemt-video-masters`, UTF-8 JSON. The factory writes it; the assistant only reads it.

```json
{
  "version": 1,
  "calendar": ["A1", "B1", "D1"],
  "videos": [
    {
      "id": "T-A1",
      "script": "A1",
      "lane": "comedy",
      "key": "social/T-A1.mp4",
      "caption": "Darija caption, already native-checked",
      "hashtags": ["#فهمت", "#Spark"],
      "ready": false,
      "posted_at": null
    }
  ]
}
```

- **id**: letters, digits, `-` or `_`, at most 40 characters.
- **lane**: `quick_guess`, `toon` or `comedy`.
- **key**: the video's object name in the bucket. It must be an MP4 under 50 MB (Telegram's limit for a bot upload;
  the current videos are 1-8 MB).
- **calendar** is optional. Without it, the script bible's 30-day order in `config.json` is used.
- **ready** and **posted_at** in the manifest are starting values only. Your `/ready`, `/hold` and ✅ Posted are
  kept in the state file and win.
