# Automatic posting: your guide

One of our own videos, with sound, goes to **your own** accounts every day by itself. It runs on GitHub, not on your PC.

| Platform | How |
|---|---|
| YouTube Shorts | automatic, once connected and switched on |
| Facebook + Instagram Reels | automatic, once connected and switched on (one connection for both) |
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
| Created with AI? (Facebook) | Meta asks to mark videos made with AI | yes |
| Created with AI? (Instagram) | the same | yes |
| Captions | `fr`, or `fr+ar`. No Algerian reader has checked the Arabic yet, and nobody looks again before an automatic post | `fr` until it is checked |

## 2. Connect YouTube (about 10 minutes, once)

Use the **same Google account** as the one that owns the Fhemt channel.
1. Open https://console.cloud.google.com/auth/overview/personal (Google calls this "Personal mode": only you can use it, no review needed).
2. Create a project, name it `Fhemt posting`. If it asks for the type of app, choose **Desktop app**.
3. Google shows a **Client ID** and a **Client secret**. Leave the page open.
4. Open https://console.cloud.google.com/apis/library/youtube.googleapis.com , check that `Fhemt posting` is chosen at the top, press **Enable**.
5. Run this one step, and paste the Client ID, then the Client secret (nothing is shown while you paste):
```
powershell -ExecutionPolicy Bypass -File C:\kampuslink-social-video\tools\marketing\connect_accounts.ps1 -YouTube
```
6. Your browser opens. Choose the account and the **Fhemt channel**, then allow. The only right it asks for is to upload videos.
7. Go back to the window. Two questions (your old answers were **no** and **no**; Enter keeps them). It says **CONNECTED**.
8. "Post one Short a day by itself?" Type **yes**. Finished: the first Short goes out the same day or the next, between 16:00 and 22:30.
   Look at it once: it must be **public** and have sound.

**"7 days":** if the window warns that the key ends soon, the project was not made in Personal mode. Make a new project with step 1.
**Play Store link:** links in a Short's description cannot be clicked. Put the Play link on your channel page too:
YouTube Studio > Customization > Links.

## 2b. Connect Facebook + Instagram (one step)

Made on 27 December 2026 in the Meta business portfolio: the Page Fhemt with the Instagram account linked to it, the app `Fhemt Poster`, and the **system user**
`fhemt-poster` with full control of both. Its token has no end date.

```
powershell -ExecutionPolicy Bypass -File C:\kampuslink-social-video\tools\marketing\connect_accounts.ps1 -SystemUser
```
1. Paste the token of the system user (nothing is shown). It finds the Page and the Instagram account itself.
2. Answer the questions (part 1). It says **CONNECTED**.

**Instagram only (since 27 December):** Meta does not give the app `pages_manage_posts` now. Then the window connects Instagram alone and switches Facebook off
(`AUTO_POST_FACEBOOK` = `false`). Post on the Facebook Page by hand (part 6), unless Instagram's own "share to Facebook" does it. When Meta gives the right one day: make a
new token and do the step again.

**When the token does not work any more** (Telegram says it): Meta Business settings > Users > System users > `fhemt-poster` > Generate token > app `Fhemt Poster`,
expiry **Never**, with `pages_show_list`, `pages_read_engagement`, `pages_manage_posts`, `instagram_basic`, `instagram_content_publish`. Then the step above again.

**One post now, as a test:** https://github.com/Broeshasha/kampuslinkapp/actions/workflows/auto_post.yml > Run workflow > `ONE post on Instagram now`.
It is a real, public post. It works while the switches are off, at most once a day.

**One thing Meta does not say clearly.** An app starts in "Development" mode. Meta writes that posts made in that mode are seen only by people who have a
role on the app: **you would see the video, students would not.** The way out is to switch the app to **Live**. One Meta page says an app used only by
its own team needs no review; another says to go Live only after a review. So:
- Switch the app to **Live** (the switch at the top of the app page) before you turn on automatic posting.
- After the first post, open the video from an account that has **no role** on the app (a friend's phone, or a private browser window). They see it: all is
  well. They do not: number 4 in the window, `AUTO_POST_FACEBOOK` and `AUTO_POST_INSTAGRAM` off, and post there by hand (part 6).
- If Meta asks for a review, describe the app exactly as it is. If Meta refuses, post by hand.

## 3. Test, then switch on

1. Open https://github.com/Broeshasha/kampuslinkapp/actions/workflows/auto_post.yml , press **Run workflow**, keep **dry run**, press the green button.
2. In 3 minutes Telegram shows what would be posted. Nothing is posted.
3. In the window, type **4**: switch on the platforms you connected (`AUTO_POST_YOUTUBE`, `AUTO_POST_FACEBOOK`, `AUTO_POST_INSTAGRAM`),
   then `AUTO_POST_LIVE`.
4. The next video goes out between 16:00 and 22:30. Look at it on each platform the first day.

**Pause everything:** number 4 in the window, `AUTO_POST_LIVE` off. Without the PC: https://github.com/Broeshasha/kampuslinkapp/settings/variables/actions ,
`AUTO_POST_LIVE` = `false`.

## 4. Which videos

- One a day on each platform, comedy first. **Never the same video twice on a platform.**
- Only videos the Telegram drafts may use too. The science videos wait for your `/science-ok`. `/hold ID` stops a video here too.
- The 9 videos with the old "about 25 weeks before the bac" line are left out. That leaves 27, about 27 days.
- Videos you got on Telegram **before** you switched a platform on: the ones you posted, scheduled or never answered are left out, because they may be
  online already. The same after a pause of more than 3 days. You never posted some of them? On the GitHub page above (Variables), create `AUTO_POST_NOT_POSTED` with their ids: `FH-A05,FH-A08`.
- After the switch, the Telegram drafts say which platforms are left for you by hand.

**Always 10 ready (since 27 December):** after each daily post, the next 10 videos of the platform are finished and kept: sound added and checked, caption in your
languages, AI answer set. Fewer than 10 left: Telegram says it (every 3 days, and every day when 3 or fewer are left). More videos = `/science-ok` or new ones from the factory.

## 5. Messages

| Message | What to do |
|---|---|
| YouTube: FH-A01 is online (link) | nothing. The first days, open the link and look |
| ... was uploaded, but it is not public (link) | open the link: Visibility > Public |
| not posting. Please choose first ... | part 1 |
| not connected yet ... / the connection has ended ... | YouTube: part 2, steps 5 to 7. Facebook + Instagram: part 2b |
| Facebook + Instagram: the key ends on ... / the access to your data ends on ... | before that day: part 2b |
| Meta says a permission is missing | part 2b: make the token again with all five |
| Meta has blocked this action for now | open your Page, read Meta's message. Switch both off until it is solved |
| ... was not posted: ... Nothing is online. It tries again | nothing. 3 days in a row: read the reason, then part 2 |
| ... I leave this video out from now on | nothing |
| no clear answer for FH-A01 ... / the last run was cut ... | look on the platform (YouTube Studio > Content, your Page > Reels, your Instagram profile). It is not there? Post it by hand. The job never sends it there again |
| no video left that it never had | ask a teacher for the science videos: `/status`, then `/science-ok` |
| Instagram: only ... videos left, the rule is 10 | send `/science-ok` with checked videos, or make new ones |
| ... the next videos could not be made ready ... | nothing. 3 days in a row: a developer |
| the sound check cannot run ... | nothing. It tries again |
| Automatic posting failed (link) | nothing. 3 days in a row: switch it off and post by hand (part 6) |
| No message for 2 days | open the GitHub page of part 3 and press **Enable workflow** if you see it, then run the dry run |

**Keys:** the YouTube key has no end date. It dies if you do not post for 6 months or remove the access in your Google account.
The limit is 100 uploads a day; this uses 1.
The Facebook + Instagram key has no end date. It stops if the system user, the app or its rights on the Page are removed.

## 6. By hand (TikTok, or when something is broken)

1. Send `/week 2` to the bot: 14 videos with captions for the next 7 days. In Telegram on your PC, save them in one folder, for example
   `C:\Fhemt-posts`. Then press **All scheduled**.
2. **TikTok, YouTube:** Buffer (https://buffer.com). Its free plan has 3 accounts and 10 waiting posts for each (buffer.com/pricing, read 26 Dec 2026).
   Add the video, paste the caption, choose the time.
3. **Facebook, Instagram:** Meta Business Suite (https://business.facebook.com), Planner, create a reel, choose the time.
4. A platform that posts by itself: do not add the same videos there by hand.

## 7. For a developer

- `tools/marketing/autopost.py` (common), `ap_youtube.py`, `ap_meta.py`, job `.github/workflows/auto_post.yml` at 16:13, 17:43 and 20:27 Algiers; the last two are spares.
- Memory: private bucket `kl-brain-private`, `social_state/auto_post.json`. States: `trying` (written before the upload), `done`, `no` (nothing
  published), `unclear` (never again). It only reads the drafts' memory.
- Number a day, hours and the left-out videos: `tools/marketing/config.json` > `posting` > `auto_post`.
- Tests with fake servers: `python -m unittest test_autopost test_ap_meta` in `tools/marketing`. The official pages: `AUTO_POST_DOCS_CHECK.md`.
- The public log shows totals only.
