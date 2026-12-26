# Automatic posting: your guide

One of our own videos, with sound, goes to **your own** accounts every day by itself. It runs on GitHub, not on your PC.

| Platform | How |
|---|---|
| YouTube Shorts | automatic, once connected and switched on |
| Facebook + Instagram Reels | not ready yet: this guide gets a part for them when they are |
| TikTok | **by hand** (part 6). TikTok's rules do not allow an app that only posts to your own account |

**Everything is OFF until you do parts 1 to 3.** The window you use for all of it:

```
powershell -ExecutionPolicy Bypass -File C:\kampuslink-social-video\tools\marketing\connect_accounts.ps1
```

## 1. Your choices (number 3 in the window)

There is no default. While one is missing, the platform does not post and tells you which one.

| Question | What the platform means | Our proposal |
|---|---|---|
| Made for kids? (YouTube) | Aimed at children. YouTube says content for teens or older is NOT made for kids. It is a legal statement in your name | no |
| Realistic AI content? (YouTube) | A real person, place or event that looks real but is not. Cartoons do not count | no |
| Captions | `fr`, or `fr+ar`. No Algerian reader has checked the Arabic yet, and nobody looks again before an automatic post | `fr` until it is checked |

## 2. Connect YouTube (about 10 minutes, once)

Use the **same Google account** as the one that owns the Fhemt channel.
1. Open https://console.cloud.google.com/auth/overview/personal (Google calls this "Personal mode": only you can use it, no review needed).
2. Create a project, name it `Fhemt posting`. If it asks for the type of app, choose **Desktop app**.
3. Google shows a **Client ID** and a **Client secret**. Leave the page open.
4. Open https://console.cloud.google.com/apis/library/youtube.googleapis.com , check that `Fhemt posting` is chosen at the top, press **Enable**.
5. Run the window, type **1**, and paste the Client ID, then the Client secret (nothing is shown while you paste).
6. Your browser opens. Choose the account and the **Fhemt channel**, then allow. The only right it asks for is to upload videos.
7. The window says "YouTube is connected".

**"7 days":** if the window warns that the key ends soon, the project was not made in Personal mode. Make a new project with step 1.
**Play Store link:** links in a Short's description cannot be clicked. Put the Play link on your channel page too:
YouTube Studio > Customization > Links.

## 3. Test, then switch on

1. Open https://github.com/Broeshasha/kampuslinkapp/actions/workflows/auto_post.yml , press **Run workflow**, keep **dry run**, press the green button.
2. In 3 minutes Telegram shows what would be posted. Nothing is posted.
3. In the window, type **4**: `AUTO_POST_YOUTUBE` on, then `AUTO_POST_LIVE` on.
4. The next video goes out between 16:00 and 22:30. Look at it on YouTube the first day.

**Pause everything:** number 4 in the window, `AUTO_POST_LIVE` off. Without the PC: https://github.com/Broeshasha/kampuslinkapp/settings/variables/actions ,
`AUTO_POST_LIVE` = `false`.

## 4. Which videos

- One a day on each platform, comedy first. **Never the same video twice on a platform.**
- Only videos the Telegram drafts may use too. The science videos wait for your `/science-ok`. `/hold ID` stops a video here too.
- The 9 videos with the old "about 25 weeks before the bac" line are left out. That leaves 27, about 27 days.
- Videos you got on Telegram **before** you switched a platform on: the ones you posted, or never answered, are left out, because they may be online
  already. You never posted some of them? On the GitHub page above (Variables), create `AUTO_POST_NOT_POSTED` with their ids: `FH-A05,FH-A08`.
- After the switch, the Telegram drafts say which platforms are left for you by hand.

## 5. Messages

| Message | What to do |
|---|---|
| YouTube: FH-A01 is online (link) | nothing. The first days, open the link and look |
| ... was uploaded, but it is not public (link) | open the link: Visibility > Public |
| not posting. Please choose first ... | part 1 |
| not connected yet ... / the connection has ended ... | part 2, steps 5 to 7 (new Client ID only if Google refuses the old one) |
| ... was not posted: ... Nothing is online. It tries again | nothing. 3 days in a row: read the reason, then part 2 |
| ... I leave this video out from now on | nothing |
| no clear answer for FH-A01 ... / the last run was cut ... | look in YouTube Studio > Content. It is not there? Post it by hand. The job never sends it there again |
| no video left that it never had | ask a teacher for the science videos: `/status`, then `/science-ok` |
| the sound check cannot run ... | nothing. It tries again |
| Automatic posting failed (link) | nothing. 3 days in a row: switch it off and post by hand (part 6) |
| No message for 2 days | open the GitHub page of part 3 and press **Enable workflow** if you see it, then run the dry run |

**Keys:** the YouTube key has no end date. It dies if you do not post for 6 months or remove the access in your Google account.
The limit is 100 uploads a day; this uses 1.

## 6. By hand (TikTok, or when something is broken)

1. Send `/week 2` to the bot: 14 videos with captions for the next 7 days. In Telegram on your PC, save them in one folder, for example
   `C:\Fhemt-posts`. Then press **All scheduled**. Those videos are then not posted automatically on platforms you switch on later.
2. **TikTok, YouTube:** Buffer (https://buffer.com). Its free plan has 3 accounts and 10 waiting posts for each (buffer.com/pricing, read 26 Dec 2026).
   Add the video, paste the caption, choose the time.
3. **Facebook, Instagram:** Meta Business Suite (https://business.facebook.com), Planner, create a reel, choose the time.
4. A platform that posts by itself: do not add the same videos there by hand.

## 7. For a developer

- `tools/marketing/autopost.py` (common), `ap_youtube.py`, job `.github/workflows/auto_post.yml` at 16:13, 17:43 and 20:27 Algiers; the last two are spares.
- Memory: private bucket `kl-brain-private`, `social_state/auto_post.json`. States: `trying` (written before the upload), `done`, `no` (nothing
  published), `unclear` (never again). It only reads the drafts' memory.
- Number a day, hours and the left-out videos: `tools/marketing/config.json` > `posting` > `auto_post`.
- Tests with fake servers: `python -m unittest test_autopost` in `tools/marketing`. The official pages: `AUTO_POST_DOCS_CHECK.md`.
- The public log shows totals only.
