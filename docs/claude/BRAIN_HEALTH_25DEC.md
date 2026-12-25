# Brain health check, 25 Dec 2026 (for the advisor)

**Short answer: the nightly job works and the data grows, but the Brain is not "training" yet.** It follows each student's level and card memory with the
fixed rules. The 4 learning models only watch (shadow) and have too little data. Nothing was changed for this check.
Parts marked **[212]** need the read-only SQL 212 (I have no production key here).

## 1. Nightly job
Live since 21 Dec, 16:11 Algiers. It ran **every night since then: 4 of 4, no failure.**

| Night | Mode | Start (Algiers) | Length | Students read | Answers read (all days so far) | Active students | Hints written |
|---|---|---|---|---|---|---|---|
| 21 Dec | dry run (before the switch) | 09:46 | 43 s | 0 | 0 | 0 | 0 |
| 22 Dec | live | 09:46 | 59 s | 52 | 555 | 32 | 52 |
| 23 Dec | live | 09:41 | 63 s | 80 | 1,633 | 69 | 80 |
| 24 Dec | live | 09:44 | 66 s | 94 | 2,242 | 85 | 94 |
| 25 Dec | live | 09:55 | 63 s | 115 | 2,704 | 98 | 115 |

**Problem: it starts 6 h 30 late.** It is planned for 03:10, but GitHub starts it between 09:41 and 09:55. Notifications are planned at 06:30, so they use
the hints of the day before. Fix: let one of our Cloudflare timers start it at 03:10.

## 2. What has it learned?
- **Per student: working.** The phone updates a level per skill and a memory per card after each answer, and saves it. How many estimates, and whether they
  move over time: **[212]**.
- **From all students together: nothing yet.** All 4 models say "eligible 0":

| Model | Needs | Today |
|---|---|---|
| Question difficulty | 30 first answers without hint on the same question | no question has 30 |
| Card memory per student | 1,000 reviews by one student | nobody |
| Best notification text | 200 sends of every text | far away |
| Risk of leaving | 500 students with 30 days of history | the data is only a few days old |

With about 460 to 1,100 new answers a day over thousands of questions, the first model needs weeks, not days. This is normal and safe.

## 3. home_ranker (Home order)
- The app has the code and uses the Brain order only if the Brain is on for the account and the switch is on. The switch value and its start date: **[212]**.
- **We cannot prove yet that it helps: the app does not count Home taps.** No version sends them, +21 included. SQL 212 compares study minutes,
  answers and Daily 5 per day before and after, but that is only a hint: exam weeks and new students change the numbers too.
- To know: one small counter, "tapped the first Home card", in +22 (totals only).

## 4. notif_planner (shadow)
- The hints are written every live night. The day-by-day shadow comparison is only in kl-push's own memory and the 08:00 Telegram summary (line
  "Brain pushes (shadow)"); it is not in the database, so I can't read the last 7 days from here.
- SQL 212 rebuilds it: for each study push of the last 7 days, was the rules time or the Brain time closer to when the student really started? **[212]**
  (It uses today's hint for past days, which flatters the Brain a little.)
- **Recommendation: wait.** Only 4 nights of hints exist, and they come late in the morning. Decide after 7 full nights with the job on time (about 2 January),
  and switch only if the Brain times are clearly better. It can never send more pushes than the rules.

## 5. Broken, stuck or missing
1. Nightly job 6 h 30 late (part 1).
2. No Home tap counter (part 3).
3. The Brain session, placement test and Challenge a friend do not shuffle the options. In SE chemistry and maths the right answer is first in about 3 of 4
   questions, so a student who always taps the first one looks strong. **This gives the Brain wrong data. Fix it first, in +22.**
4. The shadow comparison is not stored. Save its daily totals in the database.
5. Read errors, skipped rows and failed writes in the live night of 25 Dec: 0.
