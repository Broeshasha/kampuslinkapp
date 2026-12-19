# Brain R2 cost estimate (advisor 19 Dec, item 5)

Bucket `kl-brain-private`. Students' phones upload events through kl-brain (one R2 object per upload). The
nightly job reads them. Since commit 26dea16, the job reads **one digest per day** plus the raw files of the one day
that has no digest yet (normally yesterday). It then writes that day's digest (`tools/brain/nightly/digest.py`).

## Assumptions (stated so the advisor can change them)
| | value | why |
|---|---|---|
| Active students per day | 40 % of all students | bac year; can be checked later from the founder page |
| Uploads per active student per day | 3 | the phone uploads at most every 30 min while the app is open, plus once when it goes to the background |
| Events per active student per day | 60 | answers + reviews + views of a ~30-minute study day |
| Raw event size | 240 bytes | measured on generated events: 236 B per line |
| Digest size | 25 bytes per event | measured 9 B per event on generated data (gzip); real data is less regular, so ×3 |
| Kept | 60 days | lifecycle rule `brain-events-60d` (raw files + digests) |
| R2 prices | Class A (write/list) $4.50 per million, Class B (read) $0.36 per million, storage $0.015 per GB-month | Cloudflare list prices as I know them; **check developers.cloudflare.com/r2/pricing before deciding**. Free tier each month: 1 M Class A, 10 M Class B, 10 GB, shared with the `kampuslink-uploads` bucket. |

## Per month, BEFORE the free tier
| students | uploads (A) | night reads, OLD = 60 raw days every night (B) | night reads, NEW = digests (B) | lists + digest writes (A) | storage (raw + digest) | **NEW total** | OLD total |
|---|---|---|---|---|---|---|---|
| 1 000 | 36 k = $0.16 | 2.2 M = $0.78 | 38 k = $0.01 | < 1 k ≈ $0 | 0.4 GB = $0.01 | **≈ $0.20** | ≈ $0.95 |
| 10 000 | 360 k = $1.62 | 21.6 M = $7.78 | 362 k = $0.13 | ≈ 1.3 k ≈ $0.01 | 3.9 GB = $0.06 | **≈ $1.80** | ≈ $9.50 |
| 50 000 | 1.8 M = $8.10 | 108 M = $38.90 | 1.8 M = $0.65 | ≈ 3 k ≈ $0.01 | 19 GB = $0.29 | **≈ $9.05** | ≈ $47.30 |

How the numbers are made:
- uploads = students × 0.4 × 3 × 30;
- OLD reads = 60 days × that day's files × 30 nights;
- NEW reads = (one day of files + 59 digests) × 30;
- storage = 60 days × daily events × bytes.

**With the free tier:** 1 k and 10 k students cost $0. At 50 k students it is about $3.60 for uploads above
1 M Class A, plus about $0.14 for storage above 10 GB: **≈ $4 a month**.

## Why the change matters more than the dollars
- **Run time.** The OLD design at 50 k students reads about 3.6 M objects every night. With 8 threads at about
  40 ms each, that is about 5 hours, close to GitHub's 6-hour job limit. The NEW design reads about 60 k objects:
  about 5 minutes.
- **The biggest R2 cost is now the phones' uploads** (Class A), not the job. If that ever matters: upload at most
  every 60 min instead of 30 (halves it), or batch in kl-brain. Not needed below 50 k students.
- **Nothing new is stored** about students. The digest holds the same anonymous ids and fields the models already
  read, sits in the same day folder, and is deleted by the same 60-day rule.

## Not R2, but worth knowing at 50 k students
The nightly job also pages every brain-on student's saved rows from Supabase (`brain_nightly_students_page`,
100 per call: 500 calls a night at 50 k). That is light. Supabase writes are at most one params row and one hint row
per student per night, in batches of 500.
