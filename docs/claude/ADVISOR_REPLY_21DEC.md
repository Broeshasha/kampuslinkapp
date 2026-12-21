# Reply to the advisor's review (21 Dec 2026): short report

Nothing has run on production since your review. There was no build: +20 goes first.
**184 and 185 were already run by the founder on 21 Dec.** 185 = ALL 5 PASSED.

## God mode (branch feat/phase2-design, last commit 41587f6)
Full details, SQL, tests and rollbacks: **`docs/claude/ADVISOR_BUNDLE_GOD_MODE_V2.md`**.

| Your point | Done |
|---|---|
| app_seen cap before the int cast | New file **190** (184 untouched, md5 guard, the rollback restores the 184 text). The test shows 1e20 -> 999 and -5 -> 0, normal values unchanged. Before 190 the test fails with "integer out of range" |
| notif_planner "shadow" | 186: values rules_v1 / shadow / brain_v1, back = shadow. The app sheet shows "now: shadow" (widget test) |
| top_reported content only | 186 now reads only `content_reports`: 7 content kinds, reason only from the fixed list (anything else = "other"), the note never read. **Finding: v1 186 read `public.reports` (reports about people and chat, free-text reason and details) by mistake.** The new 187 T12 proves that v1 would have listed a report about a user. That v1 never ran |
| 188 service_role only | The 3 journey functions are revoked from public, anon and authenticated, and granted to service_role only. The key + chat id checks stay inside. The rollback also revokes from service_role. 189 T1 updated |
| kl_app_seen deleted with the account | **No 191 needed.** delete_my_account (SQL 03) deletes the profile row, and kl_app_seen is `on delete cascade`. Proved locally with the 03 function byte for byte: rows 2 -> 0 |
| Live check | New **read-only 192**: report kinds and reasons on production (counts only), whether the live delete_my_account md5 = 03, and whether the cascade exists. The founder runs it and sends you the result |
| Privacy page + Data safety | kampus-site draft PR #5 (not merged): https://github.com/Broeshasha/kampus-site/pull/5. Data safety answers: `docs/claude/PLAY_DATA_SAFETY_21.md` |

Local runner 184 -> 190: 185 5/5, 187 12/12, 189 10/10, 190 3/3. The 1.4.0 fingerprint, the 74 old functions and the
switch values are IDENTICAL after every step. App: God mode tests 37/37, screenshots 11/11, analyze clean.

**Run order for the founder after your OK:** 192 (read-only, send you the result) -> 186 -> 187 -> 188 -> 189 -> 190 -> 190_TEST.

## Marketing agent (app PR #5 at e21875e, kampus-site PR #4 at 7db583f; nothing merged, no real run)
- Answers 1-3 (site.kampus-link.com/blog, one Arabic MSA + one French article a week, gemini-2.5-flash with flash-lite
  as fallback): already built that way and now recorded as answered.
- **Competitors:** all 11 names, with Arabic spellings, are in COMPETITORS.txt.
  - Matching ignores capitals, spaces, dashes and dots, so Bac-DZ, BacDZ and Deep Bac are all caught.
  - Arabic names are also caught with the prefixes و ف ب ل ك ال.
  - Tests check that look-alikes are not flagged.
  - The word lists stay NEEDS NATIVE CHECK.
  - Note: «الجاد» is also the ordinary word for "serious", so a draft that uses it is flagged and rewritten once.
- **/packs/ never public, automatic:**
  - kampus-site: a CI check on every PR and push fails if `.assetsignore` stops hiding packs/ and *.md, or if a config
    would publish them.
  - After each merge to main, a live check waits 2 minutes, asks the site for every packs/ file, and turns red
    (e-mail to the founder) on anything but 404.
  - The agent: a test proves every file it writes is either a public page or hidden, and that nothing links to
    /packs/.
- **Service_role:** the agent calls the 3 journey functions with the existing `SUPABASE_SECRET_KEY` (headers only,
  never logged, tested). No new secret.
