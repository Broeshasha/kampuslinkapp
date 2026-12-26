# Release a new version of Fhemt, alone (for the founder)

You need: this PC, the charger, internet, about 2 hours (the PC works alone for most of it). You type one number, nothing else.

## 1. Build the file

1. Restart the PC. Open **nothing** else: no Chrome, no Claude. The PC needs its memory.
2. Turn 360 Total Security **off** (right-click its icon near the clock). If RAV Endpoint Protection runs, pause it too.
3. Open the folder `C:\kampuslink-social\tools\release` and double-click **release.cmd**.
4. When it asks, type the **highest version code** you see in Play Console: Fhemt > Test and release > App bundle explorer
   (a small number, for example 22). Look it up on your phone, so Chrome stays closed.
5. Wait about 1 hour. Every 2 minutes it writes "building ... minutes". Do not close the window.
6. At the end you see a green **DONE** and the exact file, for example
   `C:\kampuslink\build\releases\kampuslink-1.4.3+23.aab`. The folder opens by itself.
7. Turn 360 Total Security on again.

| You see | It means | Do |
|---|---|---|
| green OK | good | nothing |
| yellow NOTE | not perfect, it goes on | read it, usually nothing |
| red STOPPED + "What to do" | it stopped, nothing is broken | do the one line, then double-click again |

- You can start it again as often as you want. It never overwrites an old file. A skipped number (23, then 25) is normal.
- To look without building (safe, any time): open PowerShell and type `C:\kampuslink-social\tools\release\release.cmd -CheckOnly`
- Not enough free memory and you cannot close more: `C:\kampuslink-social\tools\release\release.cmd -MinFreeGb 1.5` (slower; if it fails, restart the PC and use the normal way)
- To check a finished file again: `C:\kampuslink-social\tools\release\release.cmd -VerifyFile "C:\kampuslink\build\releases\NAME.aab"`
- **Never delete** `C:\kampuslink`, `C:\kampuslink-social`, `C:\kampuslink-build22`, `C:\src\flutter`, `C:\Android`.
  Do not update Flutter. Keep a copy of the signing key file and `key.properties` on a USB stick at home: without them no update is possible.

## 2. Put it on Internal testing (only testers get it)

1. https://play.google.com/console > **Fhemt** > Testing > **Internal testing** > **Create new release**.
2. **Upload** the file from part 1. Wait until it shows the new number and version, for example **23 (1.4.3)**.
3. If Play shows a **new permission** (microphone, storage, gallery, contacts, location): stop, do not publish.
4. Release notes (paste):

```
<fr-FR>
• Les 5 questions du jour sont toujours là
• De nouveaux exercices et sujets d'examen
• L'application est plus légère et plus stable
</fr-FR>
<en-US>
• Your 5 daily questions are always there
• New exercises and exam papers
• A lighter and more stable app
</en-US>
```

5. **Next** > **Save and publish**. After some minutes the update is in the Play Store of your phone (the tester account).

## 3. Phone test (about 25 minutes)

Update **over** the old version, do not uninstall. Set the app language to French or English.

| # | Do this | You must see |
|---|---|---|
| 1 | Open the app, close it, open it again, 3 times | No crash, still signed in, your streak and progress are there |
| 2 | Home: go down slowly to the end | No empty box, nothing loading for ever |
| 3 | Daily 5: do the 5 questions | 5 questions, a result, no error |
| 4 | Study > a subject > Play (the map) | The map, or a sentence with a button. Never an empty page |
| 5 | Open a lesson, scroll fast, do its quiz | Text, drawings and formulas are complete; the quiz ends with a result |
| 6 | The skills map and the level check of a subject you never studied | Something to do, not only one sentence |
| 7 | Study > French > **Practice** ("Exercices"): open one, show the solution, rate yourself | Statement, solution, your rating stays after you close the app |
| 8 | An account in the Maths or Techno stream: a subject with **Mock exams** ("Examens blancs"), open one paper | The list comes, the paper opens, the solutions show only after you finish |
| 9 | Airplane mode: open the lesson of line 5 and the exercise of line 7 again | Both open |
| 10 | Internet back, wait 1 minute, open the app again | Everything normal |
| 11 | Me > My studies: look at the streams | A closed stream says "Bientôt"; an open one can be chosen |
| 12 | The cheapest phone you can borrow: lines 1, 3, 5 | The same |

**Must NOT be visible** while their switch is off (look on Home, in Me and in a lesson):
- "Étudie avec un ami" (Buddy)
- "Ma bibliothèque" (private notes) and the word "Publique"
- small moving clips in lessons, only if you turned `lesson_clips` off (it was ON on 26 Dec 2026)
- a card "Une nouvelle version de Fhemt est prête"
- Google's stars window
- GE, LP or LE as a stream you can choose, if you did not open it; **Islamic sciences**, nowhere

A line fails: do not go to part 4. Students keep the old version, nothing is lost.

## 4. Production, 100 %

1. Play Console > Testing > Internal testing > your release > **Promote release** > **Production**.
2. Rollout percentage: **100 %**. **Next** > **Save and publish** (Google may check it for some hours or days).
3. Two days later: Play Console > Quality > **Android vitals**. Crash rate under 1 %, ANR rate under 0.4 %: good.
   Much higher: Production > **Halt rollout**. Students who did not update keep the old version.

## 5. Tell students that a new version exists

Only when Production is at **100 %** and Google shows it as available. release.cmd prints this line with the right number; for 23:

```sql
insert into public.app_config (key, value) values ('latest_build', '23'::jsonb) on conflict (key) do update set value = excluded.value, updated_at = now();
```

Run it in Supabase > SQL Editor. Phones with an older version show one small card with a button to Play. It never blocks the app; closed, it stays quiet for a week.
Turn the card off:

```sql
update public.app_config set value = '0'::jsonb where key = 'latest_build';
```

## 6. How fast a switch reaches the phones

A phone asks the server when the app opens or comes back, at most every 5 minutes. So a switch is there after closing and opening the app
5 minutes later. A phone without internet keeps the last value it knew. No new version is needed to turn something on or off.
