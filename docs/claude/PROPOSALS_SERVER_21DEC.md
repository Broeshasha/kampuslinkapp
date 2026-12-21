# Server proposals, 21 Dec (from the Launch Polish Pack)

For the ADVISOR. Nothing here is built, deployed or run. Build +20 works without any of it.
Each part says: what, why, the risk, and what the app already does.

---

## 1. Brain events: drop a batch the server already stored (dedupe by `eid`)

**What the app does now (+20, polish 4).** Every brain line carries `eid` = `<install id>.<row id>`.
- The install id is 12 random hex letters, kept on the phone. It is not the account and not the device id.
- The same event always gets the same eid, also when it is sent again.
- kl-brain today ignores `eid` (`cleanEvent` keeps only known fields), so nothing changes on the server.

**The problem.** When the phone sends a batch and the answer is lost (bad network), the phone sends the
batch again. Today the server stores it twice (one R2 object per request).

**Proposal (kl-brain only, no Supabase):**
1. `cleanEvent`: keep `eid` when it matches `^[0-9a-f]{12}\.[0-9]{1,12}$` (else drop the field, keep the line).
2. On a request: take the first and the last eid of the batch, plus the line count.
   Key = `brain/seen/<anon>/<sha256(first|last|count) first 16 hex>`.
   If that key exists in R2, answer `{ok:true, duplicate:true}` and store nothing.
   Else store the batch as today, then `put` the seen key (empty body).
   The R2 lifecycle rule removes it after 7 days (`brain/seen/` prefix, a second rule).
3. The nightly job that reads `brain/events/` can also skip a line whose eid it has already seen that day (belt and braces).

**Cost.** One extra R2 `head` and one tiny `put` per batch (a few per student per day). No Supabase load.
**Risk.** Low. If the seen key is missing (lifecycle), we only lose the dedupe, never data.

---

## 2. Home / app_open: "nothing changed" answers (ETag / version)

**What the app does now (+20, polish 9).**
- Home: a copy saved less than 3 min ago is shown without asking again.
- Art list: asked at most every 10 min, and never offline.
- Daily 5 files: one download per 5 min.

**Proposal A: kl-home sends an ETag.**
- kl-home already caches `home.json` 15 min per student (`kl-home.cache/v1/home/<uid>/<lang>`).
- Add `ETag: "<sha1 of the body, 16 hex>"` to the answer.
- When the request carries `If-None-Match` with the same value, answer `304` with no body.
- App side (next build, small): keep the ETag next to the saved Home and send it. On a 304, keep the saved copy and update its time.
- Saves about 5–20 KB per Home open on mobile data. No Supabase change.

**Proposal B: one "versions" line in `app_open`.**
- `app_open` (sync_progress kind, SQL 141) could return `{versions: {home, art, channels, daily5}}`.
  These are small integers or dates, bumped when the matching thing changes.
- The app would then only fetch what changed.
- Supabase cost: one tiny read of `app_config` per app open, which it already does.
- This needs a numbered SQL file and the advisor's review. **Not written yet**: it waits for the advisor's yes on the idea.

---

## 3. One-language downloads (item [4], not tonight)

**Today.** A lesson download carries all the languages the student may switch to.

**Proposal.**
- The CDN keeps one file per language, next to the current file: `v1/lessons/<id>.<lang>.json`, made by `cdn_publish.py` in the content repo.
- The app asks for the student's language first. It fetches the others only when the student switches language.
- It falls back to the current file when a per-language file is missing.

**Why.** About 40–55 % smaller downloads for most students. Old app versions are not touched (same old files stay).
**Risk.** Content pipeline work (C:\kampuslink-content), plus a CDN upload, plus an app change.
**Order.** Content first, a check that every file exists, then the app.

---

## 4. Also noticed (no action tonight)
- terms.html still mentions the XP shop (it was removed). It needs a website text fix.
- The lesson-picture disk cache is ready, but today's content has 0 picture links. When pictures arrive as links, they will be saved on the phone (50 MB cap, 25 MB on lite phones).
