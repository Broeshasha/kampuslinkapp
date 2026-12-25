# Lesson clips (dry run) and answer shuffle: report for the advisor, 25 Dec 2026

Nothing was uploaded and no database was touched. Full lists: C:\kampuslink-content\SHUFFLE_REPORT_25DEC.md.

## 1. Lesson clips: dry run
| Subject | Clips | Placed | Places in lessons |
|---|---|---|---|
| SVT | 97 | 95 | 111 |
| Physics | 34 | 34 | 97 |
| Chemistry | 36 | 36 | 65 |
| Total | 167 | 165 | 273 |

- **Not placed (2):** SVT-C69 and SVT-C79. The paragraph they belong to already has a clip (SVT-C68, SVT-C78).
- **Placed, but not everywhere (2):** PHY-C19 and PHY-C36, for the same reason.
- **Ready for students today: 0.** This list comes from the factory's clips.json. The final manifest is not on R2 yet; 129 clips are not reviewed and
  9 failed the review. Only a clip that is on R2 with its poster and passed the review goes into the file the app reads.
- **Too close together:** 85 warnings, 28 of them the same clip twice within 2 paragraphs. The factory should thin these.
- In V2 lessons some clips are placed by section, because the sentence is not word for word the same. Someone should look at those places.

**How it works.** +20 and +21 do not crash on an unknown block, but show a "needs a newer app" card. So clips are NOT inside the lesson files. They are in a
separate file (lesson-clips/placements.json) that only +22 reads. Switch lesson_clips, OFF.

## 2. Answer shuffle in the content
- 11,166 of 14,883 questions got a new order. A separate check of all 14,883 against the backup: no wrong answer key, no changed option text, and the
  Brain notes on wrong answers still belong to the same option.
- Most common position of the right answer, questions with 3 or more options: before up to 98 % (live chemistry), now 25 to 35 % in every module.
- True/false keeps its order. It stays one-sided in some modules (technology 3016, 3017, 3019: 67 to 76 %). Only new questions can fix that.
- 226 explanations or prompts named a position ("the second one") and were reworded, 90 different Arabic texts among them. **Native check needed.**

## 3. Order for the live modules
1. SQL 219/220 runs (needs your OK). 2. Per module: database and CDN files change together, one module at a time. 3. Daily 5 and the Brain files are
rebuilt with the new option numbers. The Brain list of wrong-answer reasons (10,370 questions) must change in the same step, or it reads the wrong option.

## Questions
1. The same clip twice in one lesson: show it once only (my proposal), or as the factory listed it?
2. Is a clip with no human review allowed, or only the ones the factory marked "pass"? (My proposal: only "pass".)
