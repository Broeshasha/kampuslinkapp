# Fhemt video catalog - schema v1 (the ONE format)

Shared by the app (lib/data/video/video_models.dart) and the video factory (C:\fhemt-video-factory).
Written 20 Dec 2026 after the advisor review of phase D. Change it only together with the app parser and its tests
(test/video/video_catalog_test.dart).

## 1. Files on the CDN (bucket kampuslink-uploads, served at https://files.kampus-link.com/)

| Path | What |
|---|---|
| `v2/video/config.json` | The emergency brake. Always this path. |
| `v2/video/<module id>.json` | One catalog per module (e.g. `v2/video/3013.json`). |
| `v2/video/f/<video id>/720.mp4` | Main file (H.264 + AAC, 720p, faststart). |
| `v2/video/f/<video id>/480.mp4` | Lite file (480p) for mobile data, data saver and phones with <= 3 GB RAM. |
| `v2/video/f/<video id>/ar.vtt` | Arabic captions (WebVTT, UTF-8). |
| `v2/video/f/<video id>/poster.webp` | Optional still picture (<= 480 px wide). |
| `v2/video/_test/<SET>/...` | Test sets (e.g. TEST1): same layout under the set folder. Only test builds read them (`--dart-define=FHEMT_VIDEO_PATH=v2/video/_test/TEST1`). |

All paths inside a catalog are RELATIVE to `https://files.kampus-link.com/` (no host, no `..`, no `?`, only
`A-Z a-z 0-9 _ . / -`). A full URL or any other host = the row is dropped. The phone streams only from our CDN host.

## 2. config.json (the brake)

```json
{"videos": "on"}
```
`"on"` or `"off"` (any case). Anything else / unreadable = the phone keeps its last value. Never read = on.
Read at most every 6 hours. "off" hides every video screen; nothing is deleted.

## 3. Catalog `<module id>.json`

```json
{
  "v": 1,
  "module": 3013,
  "generated": "2026-12-20T10:00:00Z",
  "videos": [
    {
      "id": "CH-3003-01",
      "kind": "chapter",
      "chapter": 1,
      "skill": "C-OX-03",
      "mc": null,
      "style": "whiteboard",
      "title": {"ar": "…", "fr": "…", "en": "…"},
      "dur": 104,
      "bac": 0.7,
      "hd": "v2/video/f/CH-3003-01/720.mp4",
      "sd": "v2/video/f/CH-3003-01/480.mp4",
      "cc": {"ar": "v2/video/f/CH-3003-01/ar.vtt"},
      "poster": "v2/video/f/CH-3003-01/poster.webp",
      "sizes": {"hd": 12345678, "sd": 6543210},
      "hash": {"hd": "<sha256 hex>", "sd": "<sha256 hex>"},
      "qa": {"status": "pass", "checked": "2026-12-20", "by": "factory-qa"}
    }
  ]
}
```

| Field | Type | Required | Rule |
|---|---|---|---|
| `v` | int | yes | 1. |
| `module` | int | yes | The module id of the file name. |
| `generated` | ISO time | no | Information only. |
| `id` | string | yes | 1-48 chars `A-Z a-z 0-9 _ -`. Unique in the whole catalog set (the same video may sit in two module files with the same id). |
| `kind` | string | yes | `chapter` (top of a chapter in Study), `skill` (Reels), `mistake` (after a wrong answer + Reels when the brain is on). Factory kinds map: `key_idea` -> `skill`; `mistake` / `mkt_*` with a misconception -> `mistake`. Unknown kind = row dropped. |
| `chapter` | int | chapter: yes; others: recommended | Chapter number 1.. (factory `chapter_03` -> 3). |
| `skill` | string | skill: yes | The brain skill id (e.g. `S-IMM-09`). Alias accepted by the app: `key`. Needed for "Practice this". |
| `mc` | string | mistake: yes | The misconception id, EXACTLY as in `v2/brain/misconceptions/<subject>.json` and the ladder (e.g. `MC-SVT-002`). Alias accepted: `misconception_ids` = array, the FIRST id is used. A mistake row without one is dropped. |
| `style` | string | no | `whiteboard`, `kinetic`, `notebook`, `wrong_right`, … (Reels rotate styles). |
| `title` | object | yes | `ar` required; `fr`, `en` optional. |
| `dur` | int | yes | Seconds. |
| `bac` | number | no | 0..1 bac frequency (recommender tie-break). Default 0. |
| `hd` | path | yes | 720p mp4. |
| `sd` | path | recommended | 480p mp4. Missing = the phone streams `hd` everywhere. |
| `cc` | object | recommended | `{"ar": path}`. The app shows ARABIC captions only (other keys are ignored). |
| `poster` | path | no | webp/jpg. |
| `sizes` | object | yes for production | Bytes of `hd` / `sd` (factory checks; the app ignores). |
| `hash` | object | yes for production | sha256 hex of `hd` / `sd` (factory checks the upload; the app ignores). |
| `qa` | object | yes for production | `status`: `pass` or `review`. A row with a `qa.status` other than `pass` is NOT shown. A row without `qa` is shown (test sets). |

Unknown fields are ignored. A file that is not JSON, or has no `videos` list, = no videos for that module.
404 = no videos for that module (no video UI at all when no module has a catalog).

## 4. Captions (ar.vtt)

```
WEBVTT

00:00.150 --> 00:04.900
هل «إذن» ظرف؟
```
One cue per scene, short lines (<= 42 characters), UTF-8, no styling tags.

## 5. Events (what the phone sends, for the factory's QA loop)

kl-brain kind `video`, item = `<action>:<video id>[:extra]`, actions `start`, `q25`, `q50`, `q75`, `complete`,
`skip` (left before 2 s), `unmute`, `practice_after:<right>/<total>`. Anonymous (kl-brain id), only when the brain is on.
