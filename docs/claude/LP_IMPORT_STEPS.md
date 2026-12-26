# LP import: exact steps for the lead (26 Dec 2026)

Nothing here has run on production. SQL goes to the advisor first, the founder runs it. Python steps: PowerShell in `C:\kampuslink-content`.
Keys come from the Windows Credential Manager for the publish / export tools; `import_v2.py --write` wants them in the session.

Modules: 3025 Arabic, 3026 philosophy, 3027 maths, 3028 Islamic sciences (HIDDEN), 3029 HG extra, 3030 English extra, 3031 French extra.

## 0. Before the first write
- Both content agents are finished, gates PASS. **The import is insert-only: a corrected file imported again changes nothing.** So fix first, write once.
- `python tools\import_v2.py --module 3025 --module 3026 --module 3027 --module 3028 --module 3029 --module 3030 --module 3031 --plan _cdn_out\lp_plan.json`
  = dry run (default, writes nothing, no network). Must say 0 errors. **Keep these counts: every later count is compared with them.**
  `lessons` is the number of lesson files that become rows, not the "lessons" number of the content report.

## 1. SQL
270 (RUN), 271 (TEST): "LP MODULES TEST: ALL 7 PASSED". Tests 146 T3 and 228 T1 fail from now on: expected.

## 2. Import, one module at a time (rows are written as drafts, no student sees them)
```
$env:KAMPUS_SUPABASE_URL = "https://xxxx.supabase.co"; $env:KAMPUS_SERVICE_KEY = Read-Host
python tools\import_v2.py --module 3027 --write --i-have-advisor-ok --plan _cdn_out\lp_written_3027.json
```
Then 3029, 3030, 3031, 3025, 3026, 3028. Start with 3027 (small). Each chapter is one call and one transaction. If the network cuts: run the same command
again, it adds only what is missing. `--all` never contains these ids. No `--chapters`: with it the exam papers are left out.
Check: `python tools\v2_export.py --dir _cdn_out\lp_draft 3027` (read only) prints lessons, cards, questions, set, practice, exam, skills: same as the dry run.

## 3. Release the six (NOT 3028)
SQL, one block (service function, SQL editor):
```
select public.content_v2_set_state(m, 'v2') from unnest(array[3025, 3026, 3027, 3029, 3030, 3031]) m;
select module_id, state, rev, cdn_rev, counts from public.content_v2_releases where module_id between 3025 and 3031 order by 1;
```
Six are `live`, 3028 stays `draft`. **Never run content_v2_set_state on 3028 now.**
From here LP accounts would get the names. There are none while LP is closed, except test accounts (`lp_accounts` in the result of 270 tells how many exist).

## 4. CDN (build 22+ reads only from here)
Export AFTER step 3, into a new folder: the publish tool refuses chapters that are not live.
```
python tools\v2_export.py --dir _cdn_out\lp_live 3025 3026 3027 3029 3030 3031
python tools\v2_cdn_publish.py --dir _cdn_out\lp_live 3025 3026 3027 3029 3030 3031            (check + sizes only)
python tools\v2_cdn_publish.py --dir _cdn_out\lp_live 3025 3026 3027 3029 3030 3031 --upload
```
It uploads the files, reads each one back, then calls `content_v2_cdn_set` (which refuses another revision). It publishes no list of modules: the phone
gets each path from `content_v2_index`, only for its own subjects.
Check: `select module_id, state, rev, cdn_rev, cdn_path from public.content_v2_releases where module_id between 3025 and 3031;` six with cdn_rev = rev, 3028 with no path.

**3028 and the CDN:** CDN files are public for anyone with the address. So 3028 is not published until it opens. `v2_cdn_publish.py` and `make_v2_pools.py`
refuse 3028. The founder's account reads it from Supabase.

French 3009: 270 only adds the label LP in the database. The files on the CDN have the old label until the next 3009 publish. No app reads the label, so nothing waits for it.

## 5. Test account, Daily 5, opening
1. `276_LP_TEST_ACCOUNT.sql` with a test e-mail: that account has LP while LP is closed (onboarding cannot pick it: `set_bac_profile` answers not_offered).
   Build 22+: Study shows 9 subjects with names and V2 lessons. Islamic sciences is NOT in Study even here (draft); it is in
   Me > "Content V2 preview", which only the founder's account and debug builds have.
2. Daily 5 (branch `feat/daily5-lp`, from main). **First upload the pools, then merge**: a published day is never written again, and without the pools the
   first 60 days would have only History-Geography and English.
```
python tools\v2_export.py --dir _cdn_out\lp_live 3009
python C:\<checkout of feat/daily5-lp>\tools\daily5\make_v2_pools.py --chapters _cdn_out\lp_live --duel-pool C:\kampuslink-content\tools --out _cdn_out\lp_pools 3009 3025 3026 3027 3029 3030 3031
```
   Upload `_cdn_out\lp_pools\v1\daily5\pools\...` to R2 the same way as the TM pools: the `<hash>.json` files first, `manifest.json` last.
   Then the picker as a dry run from the checkout, needs the anon key like the weekly job:
   `python tools\daily5\pick_daily5.py --stream lp --out _daily5_out`. The report must show arabic, philo, hg, eng, french, math and no LEFT OUT line. Then merge,
   and start the workflow "Daily 5 picker" by hand (dry_run first). It writes v1/daily5/lp and v1/starter/lp.json. This can be done before LP opens.
3. OPEN: `272_LP_OPEN.sql` + `273`. **Only when build 22 or later is on Play for everybody.** 272 stops if a module is not live and online, if 233 is missing, or if
   V2 is not at 100 %. Students waiting for LP get their one push within minutes. Close again for new students: 272_ROLLBACK.

## 6. Islamic sciences 3028: ONLY after the founder's written word (and a teacher's reading)
1. `select public.content_v2_set_state(3028, 'v2');` (the lock of 270 still hides it from every student; test accounts now see it in Study too)
2. `python tools\v2_export.py --dir _cdn_out\isl 3028`, then `python tools\v2_cdn_publish.py --dir _cdn_out\isl 3028 --founder-opens 3028 --upload`
   From here its files are public for anyone who has the address (nothing in the app gives it to a student).
3. `274_ISLAMIC_OPEN.sql` + `275`: links to SE, M, TM, GE, LE, Brain coefficient 2, lock removed. Emergency: `274_ROLLBACK_ISLAMIC_OPEN.sql` hides it again at once.
4. Daily 5 for it is a separate later step: pools + extra_sources.json + the HIDDEN lists in the two tools.
If a text of 3028 is corrected after the import: text-fix SQL (225 / 231), not a second import.

## 7. What each build sees
| | build 18-21 | build 22+ |
|---|---|---|
| LP closed | "Soon" list, can ask to be told | same, from the server |
| LP open | not in the three buttons (SE, M, TM) and gone from "Soon": cannot be picked | open button, onboarding and "change my stream" |
| an LP account | names of all 9 subjects; lessons only in History-Geography and English (old type); no Daily 5 | 9 subjects, V2 lessons from the CDN, Daily 5 of LP |
| 3028 | nothing | nothing (founder: preview page) |
