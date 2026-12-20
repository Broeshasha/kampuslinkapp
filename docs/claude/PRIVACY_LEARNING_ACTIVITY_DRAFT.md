# Privacy page: "Learning activity" paragraph (DRAFT for the advisor, 20 Dec)

Advisor 20 Dec item 4: needed before PRODUCTION (testers are fine without it). "Send me the text first."
No PR yet. After the advisor's OK: one small PR to kampus-site (privacy page, English; FR/AR pages if they exist:
NEEDS NATIVE CHECK).

## Where it goes

Section 2 "What we collect", right after "Your study activity". One line in section 7 "How long we keep data".

## Text (English)

**Learning activity (to personalise your studying):** when you study, the app records what you do with each
question and lesson: your answer and whether it was right, how long you took, whether you used a hint, which
lessons you opened, the videos you watched, and your study plan for the day. We use this only to choose what you
should study next, when to review, and when to remind you. It is linked to an anonymous ID, not to your name or
email. The detailed records are deleted after 60 days; only the summary the app needs (for example "this skill is
solid") is kept while your account exists. We never sell it and never use it for ads. You can turn study
reminders off, or choose when they come, in the app's notification settings.

Section 7, new line:

- Detailed learning-activity records: 60 days. Then only the summary of your progress is kept.

## Facts behind each sentence (checked in the code)

| Sentence | Where |
|---|---|
| answer, right/wrong, time, hint, lessons opened | brain events in the app (`brain_events` table, kinds answer / view), sent in batches to kl-brain |
| videos watched | `VideoHistoryController` events (kind 'video'), only when the brain is on. Videos are OFF for launch, so none today |
| study plan | brain plan (`brain_plan_service.dart`) |
| anonymous ID | kl-brain keys events with a hashed id (BRAIN_ID_KEY secret), not the user id or email |
| deleted after 60 days | R2 lifecycle rule `brain-events-60d` on `kl-brain-private/brain/events/` (README of kl-brain; founder set it 19 Dec) |
| not sold, no ads | already in the short version and section 4 |
| notification settings | the app's reminder settings (on/off and times; exact screen name to match the build) |

## Two other lines on the page that are now out of date (advisor to decide; same PR?)

1. Section 2 and 4 mention the **XP shop** ("items you unlock in the XP shop", "your avatar from the XP shop").
   The XP Shop is removed in the next build (founder yes 20 Dec). Old app versions still have it, so maybe keep
   the words until most phones update, or change to "your avatar".
2. Section 3: "Reminders are scheduled on your phone." Since notif v2 (kl-push), some reminders are sent by our
   server (Cloudflare) at a time chosen from your study habits. Suggested: "Some reminders are scheduled on your
   phone, others are sent by our server at the time you study best. You can turn them off."
