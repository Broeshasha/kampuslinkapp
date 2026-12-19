# For the advisor: results of your 19 Dec night review

Branch `feat/phase2-design` @ 5d4a16c, pushed. **Nothing on production changed. Nothing merged. Nothing deployed.**

## Your items, one by one

| # | Your item | Status |
|---|---|---|
| 1 | SQL 169-174 approved | Founder steps 9-11 marked approved. He runs them; results to come. Switches untouched. |
| 2 | Simulator decisions (1)-(4), doc line, re-sim | Done (commit 03c3354 + 5d4a16c). New table below. **2 new questions for you.** |
| 3 | Only brain_nightly.yml on main | **PR #3** https://github.com/Broeshasha/kampuslinkapp/pull/3 (one file). See note below. |
| 4 | Autopilot fix 1 + 2 to main | **PR #4** https://github.com/Broeshasha/kampuslinkapp/pull/4 (not merged). It has an extra 2nd commit, easy to drop: the daily check reads the kl-push heartbeat and alerts after 3 h of silence (the heartbeat of fix 5 needs a reader outside kl-push). |
| 5 | ONE kl-push deploy | Built, NOT deployed: `docs/claude/ADVISOR_KLPUSH_DEPLOY.md` (diff summary, deploy order). SQL 113 is unchanged; fix 6 is a NEW function in **SQL 181** (+ rollback, test 182; local all pass). Also in this deploy: the hint-minute change from 2(3) (below). node 98 pass, notif_day_sim all pass. |
| 6 | Runbook | `NOTIF_RUNBOOK.md` part 2: all 9 items + store removed + 08:00 summary in every mode after the deploy. |
| 7 | Store workers | Waiting for the founder's list. |
| 8 | PR #2 (.env) | Waiting for the founder's build command + build variables. |
| 9 | Legal pages | **kampus-site PR #2** https://github.com/Broeshasha/kampus-site/pull/2 (+18 −23 in 4 pages: chat + AI translation wording removed, Kampus Store wording removed, one support mailbox). Not merged. |

**PR #3 note.** GitHub runs schedules only from main, but the code is still on the branch. So:
- the workflow checks out `vars.BRAIN_CODE_REF` (default `feat/phase2-design`);
- the 02:10 run is ALSO a dry run until the repo variable `BRAIN_NIGHTLY_LIVE = true` (your go).

Missing secrets or SQL 171 not run gives one line and exit 0. The same file is on the branch.

## Simulator after your decisions (20 students, 60 days, same seeds)

| Rule | First run | Now |
|---|---|---|
| Notification rules never broken | PASS | PASS |
| Learned minute moved <= 30 min/day | PASS | PASS (1884 moves, 0 over) |
| Home order rules | PASS | PASS |
| Shadow changes nothing | PASS 60/60 | PASS 60/60 |
| Limits never exceeded | PASS | PASS |
| Live only after 7 winning nights + auto | PASS | PASS (4 go-lives) |
| Undo on the bad night, 20 students | PASS (old test) | NO DECISION: 16 paired students < 30 (your rule) |
| Undo on the bad night, **40 students** (extra run, undo row only) | not run | PASS (night 52, dropout undone, 36 paired) |
| **Calibration converges** | FAIL | **FAIL** (see Q1) |
| Digest = raw events | PASS | PASS 20/20 |
| Old stage-2 rows unchanged | PASS | PASS |
| No undo without a bad day | FAIL (undo night 39) | PASS (0 undos) |
| Hint m before the usual start | FAIL (median +5 min) | PASS (median −20 min) |
| Bandit gets data per kind + form | FAIL (no notif rows) | PASS |

**What changed:**
1. Calibration uses only first answers WITHOUT a hint, in the fit and in the held-out score.
2. Undo is a paired per-student comparison on the same weekdays. It needs ≥ 30 students in both windows; otherwise
   there is no decision and it is logged. Your 3 old conditions still apply on top.
3. Hint m = median of each day's first event minute − 20, clamped 07:00-21:44 in the nightly job.
   - The day windows (school, Maghrib, Ramadan) exist only in SQL/kl-push.
   - So kl-push now moves a **brain** minute that lands in a blocked time EARLIER: the latest allowed minute in the
     hour before, else forward as today.
   - rules_v1 students are unchanged (5d4a16c, tested).
4. Bandit: one group per kind + form.
   - `io_live` fills `notif` from a NEW read-only function **SQL 175** `brain_nightly_notif(p_days)`: per day,
     kind, form and variant, sent and opened, counts only, service role only. The reason: SQL 171 read only
     `kl_notif_daily_stats`, which only gets rows older than 90 days, so the live job never had bandit data.
   - 175 + rollback + test 176 pass on local Postgres (run twice, rollback twice).
   - Without 175, `io_live` falls back to the old source.
5. The FSRS doc line now says 0.01, as the code does. NightLoop accepts digest events.
6. Python suite: 85 tests pass (13 new).

## Questions for you
- **Q1, calibration.**
  - Dropping hinted answers removed the bias: the "often hinted = too hard" split is gone.
  - But the fit beats the content b by only 0.004.
  - In the all-auto run, the LIVE b moves away from the true b (0.424 → 0.564): the 0.15 nightly steps follow
    early fits made on few answers.
  - Proposal: a minimum of 30 unhinted first answers per item before it moves, and a step that shrinks with the
    item's standard error. Then re-sim.
  - Until then calibration MUST stay shadow. Note: the "7 winning nights" rule does not know about convergence, so
    only the switch keeps it shadow. Proposal: hard-block calibration in code until a converge test passes.
- **Q2, undo can still fire without a bad day.**
  - With 40 students, the paired test saw a "real drop" on 6 nights with no bad day. Nothing was undone only
    because no model had gone live in the 7 nights before.
  - Cause: in the sim the questions get harder over the weeks. Pairing removes the change in *who* studies, not the
    change in *what* is studied.
  - Options: (a) compare observed success with the success the model PREDICTED (residual), or (b) pair on the same
    module.
  - My advice: (a), because it also adjusts for difficulty.
- **Q3:** OK to add SQL 175 (+176 test) to the founder's run list, after 173/174?
- **Q4:** PR #4: keep or drop the heartbeat-reader commit?

Full detail: `docs/claude/BRAIN_SIM_REPORT.md` section 11 (11.0 = changes and old vs new table).
