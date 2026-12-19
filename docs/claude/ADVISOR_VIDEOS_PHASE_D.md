# Videos in Fhemt - phase D (for the advisor)

Branch feat/phase2-design. Built 19-20 Dec 2026. NOT released, NOT on production, nothing uploaded, no SQL.
Everything sits behind the emergency brake `v2/video/config.json` (starts ON; a missing catalog = no video UI).

## 1. What was built (app code)

| Part | File | What |
|---|---|---|
| Brake | lib/data/video/video_providers.dart (`VideoSwitch`) | Reads `v2/video/config.json` `{"videos":"on"\|"off"}` at most every 6 h (prefs cache). Never read = on. Failed read = keep the last value (retry after 30 min). "off" empties the library -> every video widget renders nothing. No SQL, no tester mode. Runbook: NOTIF_RUNBOOK.md **A7b** (3 lines). |
| Catalog | video_models.dart, video_providers.dart (`VideoLibraryController`) | `v2/video/<module id>.json` for the student's visible (stream) modules, cached in prefs, refreshed every 6 h. 404/403 = no videos for that module. Rows are checked: only our CDN paths (no host, no `..`), known kinds (chapter / skill / mistake), mistake needs `mc`, duplicates dropped. Test path: `--dart-define=FHEMT_VIDEO_PATH=v2/video/_test/TEST1`. |
| Player | lib/features/video/video_player_pool.dart, video_surface.dart | Official `video_player` 2.11.1 (ExoPlayer). Pool: max 2 live players in the whole app (on screen + next), others disposed at once. Autoplay MUTED; speaker icon or hardware volume-up unmutes; stays unmuted until the app closes (memory only). Captions (WebVTT, ar -> fr fallback) on by default, CC toggle, speed 1x / 1.25x, replay at the end, scrub bar. `mixWithOthers` so muted autoplay never stops the student's music. |
| Cache | lib/data/video/video_cache_io.dart (+ stub for web) | Local proxy on 127.0.0.1 only: forwards byte ranges to the CDN and keeps what was PLAYED as a contiguous file (`.part` -> `.mp4` when complete). LRU folder: 200 MB, 100 MB when < 1 GB free. Seeks forward are streamed, not kept. Settings: "Clear video cache". No downloads offered to the student. Android: `network_security_config.xml` allows plain HTTP ONLY for 127.0.0.1. |
| Preload | lib/data/video/video_policy.dart | Wi-Fi + no data saver + phone > 3 GB: next video = live player (720p), 2nd-3rd next = first ~768 KB on disk. Mobile data / data saver / <= 3 GB phone / unknown: only the next one, 480p, no heads. Offline: nothing ahead. Native read-only call `fhemt/device` `network` (metered, data saver, free bytes) in MainActivity.kt. |
| Reels tab | lib/features/video/video_pages.dart (`ReelsTabPage`), video_feed.dart | Videos when the library is not empty, else the swipe cards exactly as before. A small "Cards" chip keeps the cards one tap away. Pauses when another tab/page/sheet is on top. |
| Study | lib/features/modules/module_page.dart | Chapter video tile under each chapter title (nothing when none). Tap = full-screen single video. |
| Wrong answer | lib/features/brain/brain_session_page.dart | "Watch why (30s)" under the misconception panel, only when a mistake video exists for that misconception. |
| Home | lib/ui/fhemt/home/v2/home_v2_view.dart (`videoCard`), fhemt_home_page.dart | One recommended video tile under the plan/hero card; empty until the catalog has videos. |
| Practice this | video_pages.dart (`VideoPracticePage`) | Under every video with a skill (or chapter): 3-5 questions of that skill, ordered by the brain's own `questionP` (closest to p = 0.7 first, the student's Elo states). Answers go through the normal outbox + `Brain.answer` (Elo) like any answer. |
| Recommender | lib/data/video/video_recommender.dart | See 2. |
| Events | video_providers.dart (`VideoHistoryController`) | Brain event pipeline, kind `video` (already in kl-brain's KINDS: no Worker change). item/ref = `<action>:<video id>[:extra]`, actions start, q25, q50, q75, complete, skip (<2 s), unmute, practice_after (`:right/total`, correct = right*2 >= total). Only when the brain is on (same rule as every brain event). Local history on the phone (prefs) for the recommender + counts. |
| Founder | lib/features/video/video_settings.dart, route /founder/videos | Counts of THIS phone: started, completed %, 25/50/75 %, skips, unmutes, practice after a video (right %) vs answers without a video (brain events, 30 days), cache size, switch, catalog path. Row in Settings > founder tools (same gate as the brain inspector). |
| Healthy | video_feed.dart | After every 10 videos (each watched >= 2 s): sheet "Nice session 👏 Practice 5 questions?" with Keep watching. 23:00-05:00: a calm rest line on the feed. No likes, comments, view or share counts, nothing from other users, no streaks in the video screens. |
| Strings | lib/features/video/video_strings.dart | ar / fr / en. **ALL NEED NATIVE CHECK (ar + fr).** |

## 2. Recommender (Reels)

Score = tier x 1e6 + chapter order (earlier first, 1000 per chapter) + bac x 100 + unseen 200; finished = -1e7 (behind all
unfinished); started not finished = -400; each skip under 2 s = -2500.
- Brain on tiers: mistake video of a recent misconception (6) > weak skill (5, level "learning") > today's plan skill (4) >
  current chapter (3, from the last lesson opened) > next chapter (2.5) > earlier chapters / unknown (2) > later (1).
- Brain off: no mistake videos in Reels; chapter order + bac + unseen.
- Mistake video: first time only if the mistake happened in the last 7 days; again only >= 7 days after it was shown AND
  only if the mistake came back after it was shown (brain plan state `mc` history).
- Order rules (greedy): never 3 of one subject in a row (gives way only if one subject is all that is left);
  same style as the previous costs 150 (rotation when scores are close); every 8th slot = discover: a subject not in the
  last 7, else not the previous one.

## 3. Decisions taken here (please check)

1. **Kampus Store (item 8):** the app has NO Kampus Store code (grep for kampus_store / ks_ / advertisers / store
   products / marketplace = 0 hits). The only store-like screen was the XP **Shop** page (`/shop`), unreachable from any
   button but labelled "Kampus Store" in the colour test. Removed: ShopPage, the `/shop` route (old links -> /home), the
   buy / equip code (app + KampusApi). KEPT: the wallet (streak, freezes) and already-equipped themes/skins (motivation
   and Home use them). No server / SQL object touched. If the advisor meant something else by "store", say so.
2. Events need the brain on (existing pipeline rule). Local counts work always.
3. The Home video card shows only when the catalog has videos; it is not a server shelf (no Supabase change).
4. Chapter / Home / Watch why open a full-screen single video (no inline autoplay inside lists: low RAM).
5. Catalog id = module id (`v2/video/3013.json`).

## 4. Server numbers for /founder/videos (design only, NOT built, no SQL)

kl-brain already stores the `video` events in R2 (anonymous). Whole-app numbers belong in the brain nightly job
(not touched here, waiting for advisor review): per day count `start` / `complete` / `skip` / `practice_after` lines,
completion = complete/start, and practice success after a video (practice_after correct share) vs answers of the same
skills without a video in the 24 h before. Written to `brain/digest/videos-<day>.json` (counts only, no ids) and read by
the founder page. No Supabase table needed -> no SQL file.

## 5. Tests

`flutter test -j 1 test/video` (see section 7 for the result): policy (preload by network/RAM, 2-player slots, budgets,
LRU, break, rest time, quartiles), recommender (both brain modes, tiers, mistake 7-day rule, 3-in-a-row, style rotation,
1-in-8 discover, skip, stable order, history cap), catalog + brake (parse, bad rows, 6 h rule, off hides, failed read keeps
off, no catalog = no UI, history counts, practice pick), cache proxy (real local HTTP: play once = cached, range from disk,
head + rest in order, seek not kept, LRU, clear, bad paths), player pool (never > 2 players, reuse, eviction).

**Memory test on a 2 GB emulator: NOT done.** The only emulator here has 3 GB, there are no test videos on the CDN yet,
and an emulator + Gradle build on this 8 GB laptop (shared with other sessions) is not workable. Founder manual check below.

## 6. Founder phone test (Villaon V30, 2 GB) - after a test build with TEST1

Before: upload TEST1 (`python tools/video/make_test_catalog.py --videos <folder with 9 mp4> --module 3013 --module 3012`
then the printed upload line). Build with `--dart-define=FHEMT_VIDEO_PATH=v2/video/_test/TEST1`.

1. Reels tab: a video starts by itself, MUTED, captions visible. Press volume-up: sound comes. Go to Home and back,
   open another video: still with sound. Close the app fully and open it: muted again.
2. Speaker icon mutes / unmutes. CC icon hides / shows captions. "1x" -> "1.25x" plays faster.
3. Swipe up 3 times quickly, then back: no freeze, no black screen longer than ~2 s on Wi-Fi.
4. Watch a video to the end: "Watch again" appears and works.
5. "Practice this": 3-5 questions open; answer; "Done" returns to the video.
6. Watch 10 videos (each a few seconds+): the "Nice session 👏" sheet comes; "Keep watching" continues.
7. Study: the first module given to the tool shows a video tile under chapters 1 and 3, the second module under chapter 2;
   tap plays it full screen; X closes.
8. Home: one "A video for you" tile.
9. A brain session wrong answer with a known mix-up: "Watch why (30s)" shows (TEST1 videos 8-9 use the `--mc` id: give the
   tool a real misconception id from the ladder file of that subject, Claude can pick one).
10. Settings: "Clear video cache" shows a size; tap -> 0 MB.
11. Mobile data on (Wi-Fi off): videos still play (480p); Wi-Fi back: fine.
12. Memory: with the Reels tab playing for 2 minutes, run
    `C:\Android\Sdk\platform-tools\adb.exe shell dumpsys meminfo com.kampuslink.kampuslink | findstr TOTAL`
    3 times (start, after 20 swipes, after 2 min). Send the 3 numbers. Good = it does not keep growing (< ~350 MB PSS).
13. Brake: founder runs NOTIF_RUNBOOK A7b with "off". After at most 6 h (faster: Android Settings > Apps > Fhemt >
    Storage > Clear data, then sign in again) the Reels tab shows the cards again and no video tile is anywhere.
    Then the same with "on".

## 7. Results

- `flutter test -j 1 test/video`: **44/44 pass** (5 files: policy 13, recommender 11, catalog/brake/providers 12, cache proxy 6, pool 2).
- Existing screens touched by the hooks: shell_nav, module_page, module_page_v2, home_v2_view, me_page, no_hard_coded_colours,
  shop_models: **48/48 pass**.
- Not run: the full suite (8 GB laptop, other sessions working), `flutter analyze` (hangs here), a device build.
- TEST1 tool (tools/video/make_test_catalog.py) checked with 9 dummy files: 2 catalogs written, kinds as described.
  No real TEST1 mp4 files exist yet (only C:\kampuslink-content\video_scripts): someone must give 9 short mp4 files.
- Note for anyone on this checkout: after the `video_player` pub get, the first `flutter test` must run OUTSIDE the
  sandbox once (the sqlite3 build hook downloads its DLL again); after that it is cached.

## 8. Files

New: lib/data/video/{video_models,video_policy,video_history,video_recommender,video_providers,video_cache,video_cache_io,video_cache_stub}.dart,
lib/features/video/{video_strings,video_player_pool,video_surface,video_feed,video_pages,video_settings}.dart, test/video/*.dart (5),
tools/video/make_test_catalog.py, android/app/src/main/res/xml/network_security_config.xml.
Changed: pubspec.yaml/.lock (video_player), AndroidManifest.xml (networkSecurityConfig), MainActivity.kt ('network'),
router.dart, module_page.dart, home_v2_view.dart, fhemt_home_page.dart, brain_session_page.dart, profile_page.dart,
shop_providers.dart + kampus_api.dart + analytics.dart (shop buy/equip removed), no_hard_coded_colours_test.dart,
NOTIF_RUNBOOK.md (A7b), STATE.md. Deleted: lib/features/shop/shop_page.dart.

