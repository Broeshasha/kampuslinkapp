# Google Play: what the founder ticks when the social features open

Do this on the day the first social build goes to Play, not before. Read on 24 Dec 2026 from Google's own pages (User Generated Content,
Child Safety Standards, Data safety). Menu names in Play Console can move a little.

## 1. App content > Data safety (add to what is already ticked; remove nothing)

| Data type | Collected | Shared | Optional? | Purpose |
|---|---|---|---|---|
| Photos and videos > **Photos** | Yes | No | Yes, the student chooses | App functionality |
| App activity > **Other user-generated content** (buddy link, reactions, follows, reports) | Yes | No | Yes | App functionality; Fraud prevention, security and compliance |

- **Photos, box by box:** Collected = yes. Shared = no. Processed ephemerally = no (they are stored). Required or optional = **optional**.
  Purpose = **App functionality** only. Not: analytics, advertising, personalization.
- **Deletion:** the student deletes one photo in the app, or the account in the app or on the web page. The files are really deleted only when
  `social_file_delete` and `desk_expiry` are ON (founder's written OK), so do that before you send this form.
- "Shared" = No: Supabase and Cloudflare only work for us, and showing a public photo is the student's own action.
- Encrypted in transit -> **Yes**. Users can ask for deletion -> **Yes**, https://site.kampus-link.com/delete-account
- The photo check (nudity, face, personal information) runs on our server at Cloudflare, only for photos the student wants to show to others.
  It is part of the same "Photos" line: Cloudflare works for us and stores nothing from the check, so "Shared" stays No.
  If you want to be complete, tick also the purpose **Fraud prevention, security and compliance** for Photos.
- No Google ML Kit any more (25 Dec 2026): nothing to tick for it.

## 2. App content > Content rating
Fill the questionnaire again: users can share content (photos) = **Yes**; users can chat = **No**; location shared = **No**; report and block exist = **Yes**.
The rating can change.

## 3. App content > Target audience
Do not change the ages without the advisor. If 13-15 is ticked, ask the advisor before opening public photos.

## 4. User-generated content rules (all built)
- [x] Rules accepted before the first photo (rules page)
- [x] Every public photo is checked by the server before others see it
- [x] Report a photo, report a student, block a student
- [x] The founder can remove a photo and pause an account
- [ ] Somebody looks at the reports EVERY day (founder)

## 5. Child Safety Standards
Google asks this from apps in the category **Social** or **Dating**, and random chat apps. Fhemt is Education: keep that category.
The guidelines page still has the zero-tolerance words. If Play asks anyway: page = https://site.kampus-link.com/community-guidelines,
contact = the support mailbox.

## 6. App permissions
**CAMERA is new** (App content > check that nothing asks for a declaration; the camera is only used when the student takes a photo of notes or of the desk). No microphone, no storage, no gallery permission. If Play shows one of these, stop and tell the engineer.
