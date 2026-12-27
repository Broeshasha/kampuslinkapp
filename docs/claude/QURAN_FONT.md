# Quran font for verse words (27 Dec 2026)

Branch `feat/quran-font`, from e1c015b (version 23). Not merged, not built. Module 3028 stays hidden.

## Choice: Scheherazade New Regular 4.500 (SIL Global)

- Source: https://github.com/silnrsi/font-scheherazade/releases/tag/v4.500 , `ScheherazadeNew-4.500.zip`
  (SHA-512 equal to the publisher's `SHA512SUMS.txt`). Only the font file is used, not changed.
- `assets/fonts/ScheherazadeNew-Regular.ttf`, sha256 `794bac8dc9e83d1d620bc471ea694f5f31d0965ce8006490a79dfc51a2d283b3`.
- Licence: SIL Open Font License 1.1: free to bundle in an app, also a commercial one; not to be sold alone; keep the licence
  text (`assets/fonts/OFL-ScheherazadeNew.txt`, shown in the app's licences page). A changed font may not keep the name:
  do not cut the font down without renaming it.
- Size: 331,504 bytes = 324 KB in the app, about 159 KB compressed (gzip; not measured in a real build).

| Font | Signs of 3028 missing (of 64) | Whole Warsh text (of 70) | Licence |
|---|---|---|---|
| **Scheherazade New 4.500** | **0** | **0** | OFL, clear |
| KFGQPC Warsh 3.0 (King Fahd Complex) | 0 | 0 | **unclear** |
| KFGQPC Warsh 2.1 | 11 | 16 | unclear |
| Amiri Quran 1.003 | 8 | 13 | OFL |
| Amiri Regular 1.003 | 6 | 11 | OFL |

The King Fahd font is the best drawing, but its file says two things: "rights to Use, Copy, Distribute" (not to sell or modify), and
"may not be reproduced ... without the express written approval". The download page has no licence. So it is **not** in the app
or in git. If the Complex gives a written yes (info@qurancomplex.gov.sa), changing to it is small: font file, family name, and
`quranGlyphText` must then return the text unchanged.

## Having every code point was not enough

The official text is written for its own font. That font draws some spellings in another way than Unicode says. With any other
font, a pupil would see a **wrong sign** although nothing is "missing". Found by drawing the same words with both fonts:

| In the official text | King Fahd font shows | Unicode font would show | We give to the font |
|---|---|---|---|
| U+06D1 (النبيين) | yeh with 2 dots | yeh with 3 dots | U+064A |
| 0627 0670 at word start (moved hamza) | a stroke, then alef | alef with small alef | 0640 200C 0627 |
| lam + 0623 0653 (for "la-ayat") | hamza + fatha + alef | hamza with a maddah | lam 0640 0654 064E 0627 |
| 0626 with kasra | hamza under the line | hamza above | 0649 0655 0650 |
| 0650 06E2 | small meem under the line | small meem above | 0650 06ED |

This is done only at drawing time (`quranGlyphText` in `lib/render/quran_text.dart`). Stored text, search and screen readers keep the
original.

## How verses are marked

- Content: `{words of the verse (255)}` inside any Arabic or English text. No block type. Same in lessons, cards, quiz,
  practice, exams, tables. 212 quotations in 3028.
- App: text between braces is a verse only if it has nothing but Quran signs and numbers in round brackets, and is fully vowelled.
  Only the words change font; braces, verse numbers and the rest keep Cairo.
- Checked on the content files on this PC: 212 of 212 found in 3028; 0 of the 294 other Arabic texts between braces (chemistry,
  maths) taken by mistake. Also 4 real verses in 3025 (1) and 3026 (3) now get this font.
- Drawn by `MathText` and `RichBlockText`, used by lessons, tables, cards, quiz, practice, exams, Reels, games and Night Battle. Plain-text
  places (notifications, screen-reader labels) keep the phone's own font: **do not send verses in notifications**.
- Size 1.25 x the text, line height 2.4, measured on the 1,056 different words of the module (highest sign 1.57, lowest 0.87 em).

## Before 3028 can open

1. **The content must be rebuilt with the official signs.** Today the JSON has the simplified signs (`display()` in
   `tools/build/isl/_warsh.py`). This font shows them, but cannot bring back signs that are not in the text. `display()` must return the word
   unchanged, `warsh_check.py` must be adapted, and the line "with simplified reading signs" changed.
2. **Old app versions have no such font**: with the official signs they show empty boxes. Open 3028 only for builds that
   contain this branch, or make everybody update first.
3. Merge this branch, `flutter pub get`, normal release build. No SQL, no new permission.
4. The King Fahd Complex text itself has no licence that we found (see ISLAMIC_CHECKS_26DEC.md): founder's decision.
5. A teacher looks at the pictures and at a phone.

## Pictures (`docs/claude/quran_font/`)

`app_*.png`: the real lesson screen code with 11 hard verses. `reference_king_fahd_font.png`: the same words with the King Fahd font.
`words_*.png`: 146 words that together hold every special form of the module; left King Fahd font, right ours.
Again: `flutter test test_screens/quran_font_shots_test.dart --update-goldens`.

## Phone test (founder)

1. Install the test build. Open Islamic sciences, chapter 1, lesson 1 (test account).
2. Look at a verse. It has a different, book-like writing. The text around it looks as before.
3. Small signs above and below the words must be complete: not cut, no empty box, no grey dotted circle.
4. Make the phone text very big (Settings, Display). Look again. Then dark mode.
5. Open one card, one quiz question and one exam with a verse. Same writing.
6. Open maths and chemistry. Nothing changed there.
7. Send 3 screenshots to the teacher.

## For the teacher

1. The five spellings of the table above, first in 33:4, 2:177, 21:109, 30:21, 3:64, 33:5.
2. The King Fahd Warsh print uses Maghribi letters: feh with its dot below, qaf with one dot above, no dots on final yeh, noon,
   feh and qaf. Ours has the usual school letters. No sign is lost, but it looks different. Acceptable?
3. Signs stand a little higher and the pause sign is smaller than in the print. In "la-ayat" the hamza stands between lam and alef.

## Honest limits

- Not seen on a real phone. The pictures come from Flutter's own text engine on Windows.
- All 1,056 words of the module and all 22,611 different words of the Warsh text were shaped by program: no missing glyph, no
  dotted circle. That does not prove that every sign sits well. By eye: 146 words and 11 verse parts, by an AI, not a teacher.
- The five rules were looked for in the words of 3028 only. For other suras, compare again.
