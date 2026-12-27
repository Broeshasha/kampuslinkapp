# After version 23 (1.4.3) reached 100 %

Telegram sends you the next step by itself ("Keys and release steps", every morning at 08:20, again after 3 days if you did nothing). This page is the same list, with more words.
The job looks and tells. **You** run each SQL. Supabase > SQL Editor > New query > paste > Run.

On 27 December, 02:20, the public Play page already showed 1.4.3. The page does not say the percent: only Play Console does.

## Before step 1
- Play Console > Production: rollout **100 %**.
- Play Console > Quality > Android vitals: no new crash problem. Wait one day if you can.
- Something is wrong? Production > **Halt rollout**, and do none of the steps.

## Step 1: the "New version" card for old versions
```sql
insert into public.app_config (key, value) values ('latest_build', '23'::jsonb) on conflict (key) do update set value = excluded.value, updated_at = now();
```
**Test:** a phone with an old version shows the card when the app is opened again (at most 5 minutes later). A phone with 23 shows nothing.
**Undo:** `update public.app_config set value = '0'::jsonb where key = 'latest_build';`
Never touch `min_supported_build`: it blocks the app.

## Step 2: open GE
```powershell
Get-Content -Raw -Encoding UTF8 C:\kampuslink\backend\sql\229_GE_OPEN.sql | Set-Clipboard
```
Paste, Run. Good = `ready = true`. Then the test:
```powershell
Get-Content -Raw -Encoding UTF8 C:\kampuslink\backend\sql\230_TEST_GE_OPEN.sql | Set-Clipboard
```
Good = a **red** message with `ALL 4 PASSED`.
**On the phone:** a new account on version 23 can choose GE and sees 9 subjects. Open one lesson of accounting.
Students on versions 18 to 21 cannot choose GE: they must update. That is why step 1 comes first.

## Step 3: open LP (one day after GE)
**First the advisor's yes for 272 and 273.** On 26 December the answer was "not yet".
```powershell
Get-Content -Raw -Encoding UTF8 C:\kampuslink\backend\sql\272_LP_OPEN.sql | Set-Clipboard
```
Good = `ready = true`. Then the test:
```powershell
Get-Content -Raw -Encoding UTF8 C:\kampuslink\backend\sql\273_TEST_LP_OPEN.sql | Set-Clipboard
```
Good = a **red** message with `ALL 6 PASSED`.
**On the phone:** a new account can choose LP and sees 9 subjects. **Islamic sciences must not be in the list.**
Students who asked for LP get one notification within minutes.
**Never run 274 or 275:** they open Islamic sciences.

## If a file says STOPPED
Nothing was changed. Do not try to repair it. Copy the line and give it to a developer. The next steps can wait: nothing is urgent.

## Later, in this order
| What | When |
|---|---|
| Big lesson update of 9 subjects: `select public.v2_update_arm();` | any day; it waits by itself until 90 % of active students have version 22 or later |
| Buddy | already ON for version 22 and later. Test it with 2 phones; switch off in runbook part 3 if it is wrong |
| Private notes | OFF since 27 December. ON only after the new privacy page is live (kampus-site pull request 8) |
