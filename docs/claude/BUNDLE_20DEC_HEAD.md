# ONE bundle for the advisor: 20 Dec 2026

Built by `python tools/make_bundle_20dec.py` from the real files.
- SQL text, diffs, logs and the sim table are copied, not retyped.
- Branch `feat/phase2-design`, pushed.
- **Nothing in this bundle has run on production.**

| Part | What | Your decision |
|---|---|---|
| a | SQL 175/176 `brain_nightly_notif` (push totals for the bandit) | yes / no (Q3) |
| b | SQL 181/182 `autopilot_alert_release` (fix 6) | OK before the kl-push deploy |
| c | The ONE kl-push deploy (brain planner rules_v1 + fixes 3B, 4, 5, 6 + hint minute) | go / no |
| d | PR #3 brain_nightly.yml on main | merge OK |
| e | PR #4 autopilot fixes 1 + 2 + heartbeat reader (KEPT, your Q4) | merge OK |
| f | kampus-site PR #2 legal pages | merge OK |
| g | Brain re-sim after your Q1 + Q2 | read |
| h | Founder steps, in order | OK |

## Your 20 Dec items
1. **Video fixes 1-5:** the videos session is doing them.
   - The full flutter suite runs after the brain re-sim, so that only one heavy job runs at a time.
   - Video factory on hold: the schema doc stays in this repo for now; it is not copied to the factory.
2. **Brain Q1 + Q2:** coded (commit 86127e4) and re-simulated; Python suite 96 pass. Table in part g.
   - **Q1 calibration:**
     - an item moves only with **≥ 30 unhinted first answers**. This is a fixed constant, outside `Rules`, so tests
       and the sim cannot lower it;
     - **step** = sign(D) × max(0, |D| − SE), capped at 0.15. D = fit b − live b; SE = 1/√(1 + Σp(1−p));
     - **hard block:** a night counts as a win only if the converge test passes. The test needs ≥ 100 held-out
       unhinted answers, tonight's b beating the CONTENT b by ≥ 0.002 log-loss per answer, and a live b not worse
       than the content b. A live calibration that fails goes back to shadow the same night.
     - Result: it never drifts, but in the sim (20 and 40 students) it **stays blocked** (no item reaches 30
       unhinted answers in 60 days). It converges only in the 45-student unit-test world (mean error 0.381 →
       0.275). An 80-student sim was not run (laptop time).
   - **Q2 undo:**
     - the residual (observed − predicted success for the same answers) is paired per student on the same weekdays,
       with ≥ 30 students, and the 3 old conditions apply to it;
     - predictions: Rasch p with each student's own theta (separate for hinted and unhinted answers) and FSRS
       recall for reviews.
     - Result: 0 false "drop" nights with 20 and 40 students. Undo on the bad night with 40 students (residual drop
       0.179, SE 0.011).
     - 20 students always give "no decision" (< 30), by your rule.
   - Q3: SQL 175/176 is in part a.
   - Q4: heartbeat reader kept (PR #4, part e).
3. **Our Workers after the founder deleted the store / DropDZ Workers (20 Dec):**
   - Checked from outside. All of our Workers answer from their own code:

     | Worker | Check | Answer |
     |---|---|---|
     | kl-push | `push.kampus-link.com/health` | 200 |
     | kl-brain | `brain.kampus-link.com/health` | 200 |
     | kl-home | `home.kampus-link.com/` | the Worker's own JSON "not_found" (no root path) |
     | kl-challenge | `challenge.kampus-link.com/` | same |
     | kl-channels | `channels.kampus-link.com/` | same |
     | kl-live | `live.kampus-link.com/` | same |
     | kampuslinkapp | `kampus-link.com` | 200, build 16 (`version.json`) |

   - A deleted Worker would give a Cloudflare error page, not our JSON.
   - **Cron slots:** the account is on the Free plan, which has 5 cron triggers. Ours use **2**, both on kl-push
     (`*/5 * * * *` and `10 23 * * *`). No other Worker of ours has a cron: kl-live's config says "the account
     already has its 5 crons", so the other 3 belonged to the store / DropDZ Workers.
   - **So 3 slots should now be free.**
   - I could not confirm this in the dashboard: wrangler's Cloudflare login on this laptop has expired (not renewed;
     it needs the founder to run `npx wrangler login` himself). The founder can see the number on Cloudflare →
     Workers & Pages → each Worker → Settings → Triggers.
   - Deployment ages per Worker need that login too.
   - XP Shop stays removed (in git history). Dispatch token: covered by the founder.
4. **This bundle.**

## Order (part h has the founder's exact steps)
1. Merge legal → PR #4 → PR #3.
2. Nightly dry run.
3. SQL 175/176 (if yes).
4. SQL 181/182.
5. kl-push deploy.
6. Check the 08:00 summary.

No switch changes. The nightly job stays a dry run until the variable `BRAIN_NIGHTLY_LIVE` is set (your go).
