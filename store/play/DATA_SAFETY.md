# Data safety form: what to tick (Fhemt 1.4.1, versionCode 16)

Play Console > **Policy and programs > App content > Data safety > Manage**. Read from the app code on 6 Dec 2026
(branch feat/phase2-design, 1ff58a8). **NEW** = new or changed since 1.4.0 (production, versionCode 13).

## What changed since 1.4.0 (the reason to update the form)
| What | Where in the code | Form impact |
|---|---|---|
| **NEW: Crashlytics now sends the user id** (the Supabase account uuid) and the **screen name** with each crash. 1.4.0 already sent crash logs, but without the user id. | `lib/core/errors/crash_context.dart`, `lib/core/firebase/firebase_bootstrap.dart` (release builds only) | Tick **Personal info > User IDs** (purpose: App functionality / Analytics) and keep **Crash logs** + **Diagnostics**. |
| **NEW: guest accounts** (Supabase anonymous sign-in) protected by **Cloudflare Turnstile** (bot check in a small web view). | `lib/core/auth/auth_repository.dart` (`signInAnonymously`), `lib/core/auth/guest_auth.dart` | Account creation: "username + guest, or Google". Turnstile = security / fraud prevention by a service provider (see note 3). |
| **NEW: username shown to other students** (Night Battle board, Challenge a friend results). | `lib/features/night_battle/`, `lib/features/challenge/` | Username = **Personal info > Name** (Play counts a nickname as a name). |
| **NEW: Night Battle live game** (answers + score sent live to our Cloudflare worker kl-live). | `lib/features/night_battle/nb_socket.dart` | **App activity > App interactions** (already ticked if you ticked it for progress). |
| **NEW: channels** (emoji reactions, poll answers, mistake reports with a fixed reason). | `lib/data/channels/`, `lib/data/reports/content_reports.dart` | **App activity > App interactions**. No free text, no chat. |
| **NEW: Play install referrer** (reads a friend's challenge code once after install). | `lib/app/install_referrer.dart` | Stays on the phone: nothing to tick. |

## Section 1: Data collection and security
| Question | Answer |
|---|---|
| Does your app collect or share any of the required user data types? | **Yes** |
| Is all of the user data collected by your app encrypted in transit? | **Yes** (Supabase, the CDN and the Workers are HTTPS / WSS only) |
| Which of the following methods of account creation does your app support? | **Username and other authentication** + **OAuth (Sign in with Google)**. Guest start = an anonymous account. |
| Do you provide a way for users to request that their data is deleted? | **Yes**: in the app, Moi > ⚙ > Delete my account (`delete_my_account`, `lib/features/profile/account_actions.dart`). |
| Delete account URL (required) | A web page that explains how to delete the account. **CHECK**: put this on the website (e.g. `https://kampus-link.com/privacy#delete`) before you submit. I could not confirm it exists. |
| Data deletion without deleting the account | Optional. You can say **No**. |

## Section 2: Data types (tick these)
For EVERY type below: **Collected = Yes, Shared = No** (Supabase, Google Firebase and Cloudflare process data for
us: Play calls that "service providers", not sharing), **Processed ephemerally = No**, and the purpose listed.

| Play category > type | What it is in Fhemt | Required or optional | Purposes |
|---|---|---|---|
| Personal info > **Name** | The **username** (shown to other students), and the Google profile name that Google sign-in hands to Supabase Auth (stored in the auth account, never shown). | Required | App functionality, Account management |
| Personal info > **Email address** | Google sign-in email (Supabase Auth). Guests have none. | Optional (guests) | App functionality, Account management |
| Personal info > **User IDs** | Supabase account id; **NEW: also sent to Crashlytics** with crash reports. | Required | App functionality, Analytics, Account management |
| Personal info > **Other info** | Bac stream, school year (3AS), chosen subjects. | Required | App functionality, Personalization |
| Location > **Approximate location** | The **wilaya** (asked by the OLD onboarding of 1.4.0; the new onboarding does not ask it, older accounts keep it). Used only as wilaya averages in Night Battle, never next to a username. Not GPS. | Optional | App functionality |
| App activity > **App interactions** | Lessons done, quiz / game / exam answers and scores, streak, XP, Night Battle answers, channel reactions and poll answers, mistake reports, challenge scores. Firebase Analytics events (codes and numbers only, `lib/core/analytics/analytics.dart`). | Required | App functionality, Analytics |
| App info and performance > **Crash logs** | Firebase Crashlytics (release builds). | Required | App functionality (fix crashes), Analytics |
| App info and performance > **Diagnostics** | Crashlytics device facts (model, Android version, memory), screen name, start-up timings. | Required | App functionality, Analytics |
| Device or other IDs > **Device or other IDs** | Firebase Cloud Messaging push token (sent to our server only when reminders / channel bells are on); Firebase installation id (Analytics + Crashlytics). Advertising ID is **removed** from the manifest. | Required | App functionality (push), Analytics |

**Do NOT tick:** precise location, phone number, address, contacts, photos/videos, audio, files, calendar, messages
(there is no chat), health, financial info / purchase history (nothing is sold), web browsing history, installed
apps, search history.

## Notes
1. **Advertising**: none. `AD_ID` permission removed, ad id / SSAID collection and ad personalisation off in
   `AndroidManifest.xml`. Never say the data is used for "Advertising or marketing".
2. **Local only (not "collected")**: downloaded lessons (Drift database), settings, reminder times, cached Home,
   the offline queue. Play only counts data that leaves the phone.
3. **Cloudflare Turnstile** sees the phone's IP and browser signals for a few seconds to check it is not a bot, as our
   service provider. If you want to be extra careful, add "Device or other IDs > Fraud prevention, security, and
   compliance" as a purpose. It does not change anything for students.
4. **Privacy page** (`https://kampus-link.com/privacy`, linked in the app): make sure it lists the same things,
   especially the NEW ones (Crashlytics user id, guest accounts + Turnstile, usernames visible to others).
5. Users are minors: never add data types "just in case" that the app does not collect, and never tick "shared".
