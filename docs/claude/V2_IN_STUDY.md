# Content V2 inside the Study tab (testers) - plan + decisions (17 Dec)

Goal (advisor + founder 16 Dec, priority a): a tester opens a subject in Study and reads the V2 chapters and
lessons in the normal screens, not only on the /content-v2 preview page.

## Who sees it
- Normal release build: `contentV2EnabledProvider` is const false -> `contentV2CallProvider` null -> the module
  page never asks, never reads V2 rows. Exactly today's V1 Study (test: module_page_v2_test "flag off").
- Test build / debug, NOT a tester: one `get_my_content_v2()` call per app session answers `{enabled:false}`
  -> V1. While that call runs the page shows V1 (no spinner, no flash).
- Tester: modules whose V2 release is live (state `v2`, or `draft` for testers) show V2.

## How (one reader, no second copy)
- The V2 payload has the same shape as a V1 bundle lesson (id, position, unit, estimated_minutes, i18n
  {title, summary, blocks}, cards, questions with figure/concept). It is stored with the EXISTING
  `BundleImporter.importLesson` into the local Drift tables under a private module id **-moduleId**
  (3003 -> -3003). So:
  - every V1 query by module id (Study list, games, Daily 5, feed, bac readiness, exams) never sees V2 rows;
  - the existing reader, quiz, "Lock it in" cards, episode cards, reading position, resume bar and
    Mark-as-done all work by lesson / card / question id, which are real server ids -> progress syncs
    through the normal outbox (`lesson_done`, `answer`, `review`, `reading_position`); SQL 141 accepts V2
    rows whose state is `v2`.
  - offline: the rows stay in Drift; the V2 module list + per-chapter rev are cached in `key_values`
    (`cv2:modules`, `cv2:ch:<module>:<chapter>`). After one online visit a V2 module opens offline.
- Module page (tester, V2 module): same list as today (header, practice/exams entries, Swipe cards,
  chapters, lesson tiles), plus each chapter starts with its **wide chapter picture** (ChapterArt, V2 WebP).
- A chapter is re-downloaded only when the module `rev` changes. Old V2 lessons of that chapter are removed.
  A module that is no longer V2 for the account loses its -id rows at the next successful list call.
- Fallback: any error (no net on first visit, server error, `not_available`, a chapter missing) -> V1,
  silently. V2 is shown only when EVERY chapter of the module is on the phone.

## Progress carry-over (decision)
- Lesson "done": a V2 lesson with a `v1_id` counts as done when the V1 lesson is done (module page ticks and
  the reader footer). Display only: nothing is copied or sent; when the student marks the V2 lesson done it
  is saved for the V2 id as usual. Reason: never lose a tick, never write fake progress to the server.
- Reading position: not carried (V2 blocks have new ids); a V2 lesson starts at the top.
- Card boxes (spaced repetition): not carried in the app. V1 boxes stay on the server untouched; V2 card
  reviews start their own rows. If the founder wants boxes carried, that is one SQL later (copy
  learn_card_progress v1_id -> V2 id for testers), not needed now.

## Stays V1 / later
- Practice, exams and "Questions" entries on the module page (AssessEntries) still open the V1 pages.
- V2 sets, practice, exams, glossary (content_v2_items): not shown in Study yet (only the preview page). Later.
- Play tab, Daily 5, Home feed, challenge-a-friend pool, games levels: V1 content. Later.
- "Test yourself" episode game inside a V2 lesson: hidden (the game pool is built from V1 rows). Episode
  cards still open. Later.
- Module card lesson count in the Study list: V1 count. Later (3003: same count, 17).
- V2 progress only syncs for modules in state `v2` (draft modules: server answers card/lesson not available;
  the outbox drops those ops). Testers should test on `v2` modules.

## Founder-only
- A small "V2" chip in the module page title bar, only when founder tools are on (debug or founder account).
  No new student strings.
