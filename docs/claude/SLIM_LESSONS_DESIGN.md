# Slim lessons (autopilot part 2, skills A, B, C) - 26 Dec 2026

**Conclusion.** Phones on build 22+ read lessons from Cloudflare only, never from the database. So the drawings and long texts can leave the
database without any change in the app: no +23 is needed for it, the gate stays build 22. The archive copy (private, encrypted) is the way back.

**State 26 Dec 2026:** `slim_lessons` (SQL 250/251) is ready. `slim_old_v1` (SQL 252/253) is NOT DONE: do not run 252. The live `get_module_bundle` is not the one
in this repository, so 252 stops by itself. It must be rebuilt on the live text and tested again first. Keep the switch `slim_old_v1` off.

## Who reads lessons, and what they do when a module is slim
| Reader | New lessons (V2) slim | Old lessons (V1) slim |
|---|---|---|
| App 22 and newer | Cloudflare only. Down: the saved copy stays; nothing saved = the old type shows, next start tries again | Cloudflare. Down: clean "try again", the saved copy stays |
| App 18 to 21 | server says `not_available`: the saved copy stays; never opened = the old type shows | same as above |
| Testers (any build) | Cloudflare; the way back through the server is closed for a slim module | same |
| `get_my_content_v2`, `content_v2_export` | patched by SQL 250: refuse a slim module | - |
| `get_module_manifest`, `get_lesson_bundle`, `get_practice`, `get_module_bundle`, `cdn_module_export` | - | patched by SQL 252: `content_on_cdn` instead of half a lesson |
| `submit_answer`, progress, stories, home, search, push texts, Brain, daily 5, reports | use ids, short texts and right answers: never touched | same |
| `_apply_exam_attempt` | - | **needs the exam papers to count points: old exam papers are never slimmed**; slides and glossary also stay |
| `get_exam_paper`, `get_module_extras` | - | unchanged, still full |
| Content tools (import, publish, fix blocks/texts/order) | guards refuse with `content_on_cdn` | same |

Only-new modules (3009, 3015-3020, later LP 3025-3031) have no old type to show on builds 18-21, so they wait for 98 % (30 days) instead of 90 % (7 days). A draft module, or one that is not on Cloudflare (3028), is never slimmed.

## What changes in a row
Only cells of 500 bytes and more: V2 blocks, card/question figures, item bodies; V1 blocks and practice texts. The cell becomes `{"_r2": {"sha256", "bytes"}}`.
Ids, titles, answers, order, points, likes, saves and progress are not touched, and no row is deleted. One module = one transaction.

## Checks, in this order
archive written and read back -> every long and short text equal to the Cloudflare files the phones read -> in the same transaction as the change:
switch, gate, lock, checksum of the rows = checksum in the archive, checksum of everything else unchanged -> after: links counted, archive read again.
While a module is slim, 11 guards stop any edit, delete, unpublish or "Cloudflare off" for it. Hiding a card after reports still works in the database.

## Undo, and correcting a slim lesson
Undo puts the exact text back; the database refuses a text whose checksum is not the one in the link. If the archive file is lost, the Cloudflare files are used.
To correct a slim module: undo it, correct, publish; the new revision is a new unit and gets slim again by itself.
The undo of the big lesson update (v2_update_undo, SQL 280) is refused for a slim module too: put the module back first.

## Room
Measured on a local copy built from the published files: A about 50 MB, B about 26 MB. Postgres keeps freed room inside the table; the 500 MB counter falls only
after a rewrite. The autopilot does NOT rewrite tables (NOT DONE on purpose: the writing line
has a time limit and a rewrite closes the table; 54 MB took 11 s on the laptop). Below 400 MB the freed room simply waits inside the lesson tables: new lessons use it,
student tables cannot. Over 400 MB the nightly report names the table, the MB to win and the one line a person may run at night. It needs free disk of the size of the table for a moment.

## New content
Import as today, publish to Cloudflare; the skill then slims the new module by itself, inside the room freed earlier. The importer does not write links directly:
a lesson that was never complete in the database has no checked original, and builds 18-21 would find nothing during the publish.

## C, leftovers: nothing qualifies today
No archived lesson, no removed card, no hidden row. The only drafts are the 27 old-type lessons of 3009 (about 1 MB, no student data), and the new lessons of 3009
point to all of them (`v1_id`). Strictly read they are in use. So C has no code that deletes; see the report. `slim_leftovers` stays off.
