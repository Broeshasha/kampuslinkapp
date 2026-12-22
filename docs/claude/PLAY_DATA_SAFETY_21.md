# Play Console: Data safety answers for build 1.4.1+21 (Eagle Eye counters), 21 Dec 2026

Do this **before +21 goes to Play**, in the same session as the privacy page merge (kampus-site PR #5,
https://github.com/Broeshasha/kampus-site/pull/5). Advisor review of 21 Dec, point 4b.

## What is new in +21
Once a day the app sends `app_seen(build, counts)` (SQL 184, table `kl_app_seen`): the app's build number and
up to 8 daily counts (study plans started / finished, placement done, offline "Get ready", skills solid, Reels cards,
challenges sent / played).
- The data is linked to the student's account (user id), one row per day. Nothing typed by the student is sent. There
  is no device id and no location.
- It is kept 60 days (a fixed delete in the nightly job). It is deleted with the account: `delete_my_account` deletes
  the profile, and the rows go with it. This was tested locally with the exact 03 function text.
- Only the team sees it, and only as totals for all students (groups under 10 shown as "<10").
- It is not shared with anyone and not used for ads.

## Play Console > App content > Data safety > Edit: what to change
Keep every answer you already gave. Add or check only these:

| Question | Answer |
|---|---|
| Does your app collect or share any of the required user data types? | Yes (unchanged) |
| Is all of the user data collected by your app encrypted in transit? | Yes |
| Do you provide a way for users to request that their data is deleted? | Yes (in the app: Me > Delete account; web: kampus-site delete-account.html) |
| **App activity > App interactions** | **Collected** (already ticked for Firebase Analytics: keep it) |
|   - Is this data shared? | No |
|   - Is this data processed ephemerally? | No |
|   - Is collection required or optional? | Required (the app sends it by itself) |
|   - Why is it collected? | **Analytics** (and keep App functionality if it is already ticked) |
| **App info and performance > Other app performance data** (the app version per account) | **Collected** |
|   - Shared? | No |
|   - Processed ephemerally? | No |
|   - Required or optional? | Required |
|   - Why? | Analytics |

Notes:
- "Shared" means sent to another company for its own use. Supabase only stores data for us, so it is a service
  provider and this is not "sharing" in Play's meaning.
- No new data types: no location, no contacts, no personal info, no device id, no messages.
- If Play shows "Diagnostics" instead of "Other app performance data" for a version number, either is honest. Pick one
  and keep the privacy page wording as it is.

## Order on the day +21 goes to Play
1. Advisor OK on the Eagle Eye SQL (bundle v2) and on this page.
2. Founder runs the SQL (see ADVISOR_BUNDLE_GOD_MODE_V2.md).
3. Merge kampus-site PR #5 and change "Last updated" to that day. Check privacy.html on the live site.
4. Update the Data safety form as above and save it (Play reviews it with the release).
5. Upload +21.
