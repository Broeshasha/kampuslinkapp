# Content rating (IARC), target audience, ads: answers for Fhemt 1.4.1

Read from the app code on 6 Dec 2026. Redo the questionnaire now because 1.4.1 shows **usernames to other students**
(Night Battle board and podium, Challenge a friend results) and has **emoji reactions** in channels. 1.4.0 had none
of that.

## 1. Content rating questionnaire
Play Console > **Policy and programs > App content > Content rating > Edit / Start new questionnaire**.

- Email: the founder's contact email.
- **Category: "Reference, News, or Educational"** (Fhemt is a study app; the games are quizzes about lessons).
  Do not pick "Game": that adds gaming questions that do not fit and can raise the rating.

| Question (short) | Answer | Why (code) |
|---|---|---|
| Violence (any kind, cartoon, realistic, blood) | **No** | Lessons and quiz questions only. |
| Fear / horror | **No** | |
| Sexuality, nudity | **No** | SVT lessons are school science (biology diagrams), not sexual content. |
| Language (swearing, crude humour) | **No** | Username filter on the server (`username_not_allowed`). |
| Controlled substances (drugs, alcohol, tobacco) | **No** | Chemistry exercises name medicines as school science (e.g. a naproxen exercise), no use or promotion. |
| Gambling (real or simulated) | **No** | No betting, no loot boxes. Stars / XP are earned by studying. |
| **Do users interact with each other?** (user-to-user interaction, user-generated content shared) | **Yes** | Students see each other's **username, avatar and score** in Night Battle (live top 10, podium) and in Challenge a friend; they can send **fixed emoji reactions** (no free text) in Night Battle and channels; a challenge is shared by link. |
| Is there chat / free text between users? | **No** | No chat, no comments, no private messages. Reactions are a fixed emoji list (`nbReactions`). |
| Can users share their location with other users? | **No** | No GPS. The wilaya is only shown as an average per wilaya, never next to a username. |
| Does the app share personal information with third parties? | **No** | Service providers only (Supabase, Google Firebase, Cloudflare). |
| Digital purchases (in-app purchases) | **No** | See section 4 (Kampus Store). |
| Unrestricted internet / web browser | **No** | The only web view is the Cloudflare Turnstile check for guests. |

Expected result: a low age rating (PEGI 3 / ESRB Everyone or similar) with the interactive element **"Users
Interact"**. That is correct and honest; do not answer "No" to user interaction to avoid it.

## 2. Target audience and content
Play Console > **App content > Target audience and content**.

- **Target age groups: 13-15, 16-17, 18 and over.** (Lycée 3AS students are mostly 17-19; some are 16; repeaters and
  "candidats libres" are older.)
- **Do NOT tick any group under 13.** If you did, the app would fall under the **Families policy** (Designed for
  Families rules: certified ad SDKs only, stricter data rules, teacher-approved review). Fhemt is not made for
  children under 13.
- "Could your store listing unintentionally appeal to children?" **No** (bac preparation, no cartoon mascots aimed at
  young children; the robot pictures are for the bot and are labelled).
- Because teens (13-17) are in the audience, Google checks that the app follows the rules for minors. What Fhemt
  already does: username only (no real name asked), no chat, no ads, no purchases, no location, a parent/tutor
  consent line for under-18s (`bacConsent`), bots always labelled as bots, no fake people or counts.

## 3. Ads
Play Console > **App content > Ads**: **"No, my app does not contain ads."**
(No ad SDK in `pubspec.yaml`; the advertising-ID permission is removed in `AndroidManifest.xml`.)

## 4. Kampus Store (checked, NOT modified)
- The store page (`lib/features/shop/shop_page.dart`, route `/shop`) sells items (streak freezes, cosmetics) for
  **XP only**. XP is earned by studying. The app text says: "Earn XP by studying and spend it here. Nothing here can
  be bought with money." (`shopHint`).
- **No real money**: no Google Play Billing library, no in-app purchase package, no price in currency anywhere.
- The lead's notes say the shop is hidden in 1.4.1 ("Shop: hidden outright").
- So: **In-app purchases = No**, **Financial features = No**.

## 5. Other App content forms (quick answers)
| Form | Answer |
|---|---|
| Government app | No |
| Financial features | No |
| Health | No |
| News app | No |
| COVID-19 contact tracing | No |
| Data safety | See `DATA_SAFETY.md` |
| Privacy policy URL | `https://kampus-link.com/privacy` (the one linked in the app). Update it for the NEW items in `DATA_SAFETY.md`. |
| App access (login needed?) | "All or some functionality is restricted": give Google a **test account** only if guest start is OFF on launch day; with guest start ON, say "No special access needed" (a reviewer can tap Start). Never put the founder's personal account here. |
