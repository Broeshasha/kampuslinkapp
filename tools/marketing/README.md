# Fhemt marketing agent (weekly pack)

A weekly drafting tool for the founder. Every Monday 07:00 Algiers (GitHub Actions `marketing_weekly.yml`, or the
"Run workflow" button) it drafts a pack with a free AI, checks it with plain code, and opens ONE Pull Request on
kampus-site. **It never posts or publishes anything.** The founder's merge publishes the blog articles; the founder
posts the social texts by hand.

## Files
| File | What |
|---|---|
| `docs/marketing/PLAYBOOK.md` | The rules and voice (founder pastes the advisor's text). Read every run. |
| `docs/marketing/NUMBERS_WHITELIST.txt` | The only real numbers (%, "N students") the agent may write. Empty = none. |
| `docs/marketing/COMPETITORS.txt` | Names never to write. |
| `docs/marketing/VIDEOS_THIS_WEEK.txt` | Optional: this week's videos (one per line) for captions. |
| `config.json` | AI model, fallback model, limits, rotation, site address. |
| `agent.py` | The run (draft -> check -> redraft once -> PR -> Telegram). |
| `facts.py` | Reads facts from the PUBLIC CDN only (`v2/brain/`). |
| `ai.py` | Gemini API client (free tier) + fake AI for tests. |
| `prompts.py` | What is sent to the AI. |
| `rules.py`, `rules/words.json` | The rule checker (plain code) and its word lists. |
| `site_pages.py` | Blog HTML, index, sitemap, robots; `site_pages.py foundation <folder>` = the one-time setup. |
| `github_site.py` | Opens the PR on kampus-site (never merges). |
| `notify.py` | One Telegram line to the founder. |
| `journey.py` | God mode's PUBLIC journey snapshot (agreed fields only) + decision log calls. |
| `chart.py` | "Building Fhemt - Week N" chart (SVG; PNG with Pillow). |
| `decisions.py` | Monday decision questions with Telegram buttons; answer polling (`--collect-answers`). |


## Daily posting assistant (22 Dec)

`posting.py` + `.github/workflows/daily_posting.yml`. It sends the founder a ready video 30 min before 13:00 / 18:30 /
21:00 (Algiers) on Telegram, with ✅ Posted · ⏭ Skip · 🔁 Another one buttons. It **never posts anywhere**.
- Its videos and `social/manifest.json` come from the private bucket `fhemt-video-masters` (read-only key).
- Its state is `social_state/state.json` in the private bucket `kl-brain-private` (the existing BRAIN_R2 key; the client
  refuses any object outside `social_state/`).
- **Sound:** `video_sound.py` puts our own music (`sound/`, computed by `sound/make_music.py`) under every video, sets about
  -15 LUFS and listens to the result. A silent video is never sent. "sound check (sends nothing)" tests all stored videos.
- `/week` (or `/week 2`) sends the next 7 days in one go.
- `r2.py` is a stdlib S3 SigV4 client. Its signature is tested against AWS's published example.
- `bot_updates.py` is the ONLY reader of the bot's updates. It handles posting buttons, `/ready` `/hold` `/status` `/week`, and
  the Monday decision answers, which the weekly job no longer reads.
- The founder's guide, the secrets and the manifest format are in `docs/marketing/POSTING_ASSISTANT.md`.

## Run it locally (no secrets needed)
```
python -m unittest discover -s tools/marketing -p "test_*.py"
python tools/marketing/agent.py --dry-run --fake-ai --out _marketing_out
```
`--dry-run` sends nothing (no GitHub, no Telegram) and writes the pack to `--out` with `PROMPTS_SENT.txt` (everything
the AI would see). `--local-cdn C:/kampuslink-content/_cdn_out` reads a local copy instead of files.kampus-link.com.

## Switch the AI model
Edit `config.json`: `"model"` (and `"fallback_model"`). Nothing else changes.

## Stop it
GitHub > Actions > "Marketing weekly pack" > "..." (top right) > **Disable workflow**.

## Safety and the Gemini terms
- The founder (an adult) is the Gemini API user. The key is his, from Google AI Studio, stored only as the GitHub
  secret `GEMINI_API_KEY`. This is an **internal drafting tool for the founder**, not a feature inside the app; no
  minor ever talks to Gemini, and nothing from Gemini reaches a student without the founder's review and merge.
- Only public content is sent to the AI: the playbook and public lesson files from files.kampus-link.com/v2/brain/
  (the same files every phone downloads). `facts.py` refuses every other path. No Supabase, no student data, ever.
- Free tier note: Google may use free-tier prompts to improve its products. That is acceptable only because nothing
  private is ever sent. Never add private data to the prompts.
- Failures are calm: at most 3 tries on Monday (07:00, 11:00, 15:00), each a handful of AI calls (about 6). The
  founder gets one Telegram line only from the last try (or a manual run): "pack delayed" when the free quota is used
  up, or "the weekly pack failed (...)".
- `KAMPUS_SITE_TOKEN` is a fine-grained token limited to kampus-site (Contents + Pull requests). The agent creates a
  new branch `pack/<date>` and a PR; it never merges, never pushes to main, never force-pushes.
- God mode (build in public): the 3 functions `god_journey_public`, `god_decision_propose`, `god_decision_answer`
  are service_role ONLY (advisor 21 Dec). The agent calls them with the existing secret `SUPABASE_SECRET_KEY`
  (header `apikey`, plus `authorization: Bearer` only for an old JWT-style key), never the anon key, plus
  `JOURNEY_KEY` in the body as a second lock. Neither key is ever printed, logged or put in a URL (tested).
- Drafts never public: the site's `.assetsignore` hides `packs/` and `*.md`; kampus-site's "Drafts never public"
  check fails on a bad config and checks the live site for 404s after each merge; `test_journey.PacksNeverPublic`
  checks the agent side.

## Advisor review of the first pack (22 Dec): new checks

- `mathcheck.py` (sympy): every chain "A = B = C" in an item is re-computed. Two neighbours must be equal at 6 test
  points (numbers, no slow simplify). The article's own "f(x) = ..." is used for "f(3)" and "f′(x)". A wrong step =
  `math_step_mismatch` -> one redraft, then dropped. Limits: only equalities written with "=" in one line, one-letter
  variables; an equation to solve ("2x + 1 = 7") is not compared (only plain numbers, f(...)/f′(x), or 3+ step chains
  with the same variables); sign tables, limits, inequalities, units and unparsable parts are skipped. Without sympy
  the check is skipped and the pack says so. The workflow installs `sympy==1.14.0` (a few seconds).
- French items must use "tu" (`french_vous`). No real bac session or year for an exercise (`real_bac_claim`:
  "session spéciale 2017", "bac 2019", "دورة 2017"; "used in the bac between 2008 and 2026" stays allowed).
- A "common mistakes" section: every bullet must carry its correction (`mistake_without_fix`).

