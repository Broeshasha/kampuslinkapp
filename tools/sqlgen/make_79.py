"""Builds backend/sql/79_SURPRISE_FREEZE.sql and its rollback.

Surprise reward (founder: at most one bonus freeze a week): the 3rd «تحدي اليوم» finished in a week
(Monday-Sunday, Algiers) gives a bonus freeze, if the student holds fewer than the cap. Deterministic (no
chance, never a loot box), so the phone can show it at once, offline too; the server confirms.
Only when the new streak rule is on (freezes are part of it).

Patches 3 of OUR functions (texts from 75 / 77, md5-guarded): _apply_daily5_done, _earn_freeze, get_streak.
  python tools/sqlgen/make_79.py
"""
import hashlib
import re
from pathlib import Path

root = Path(__file__).resolve().parents[2]
s75 = (root / 'backend/sql/75_DAILY5_DONE.sql').read_text(encoding='utf-8')
s77 = (root / 'tools/sqlgen/streak_core_body.sql').read_text(encoding='utf-8')


def grab(src, name):
    m = re.search(r'(create or replace function public\.' + name + r'\(.*?\n)as \$\$(.*?)\$\$;', src, flags=re.S)
    if not m:  # get_streak / _earn_freeze style: "returns ... as $$" on the same line
        m = re.search(r'(create or replace function public\.' + name + r'\(.*? as )\$\$(.*?)\$\$;', src, flags=re.S)
    return m.group(1), m.group(2)


def md5(x):
    return hashlib.md5(x.encode('utf-8')).hexdigest()


def fn(head, body):
    return head + ('as $$' if head.endswith('\n') else '$$') + body + '$$;\n'


def patch(body, anchor, new):
    assert body.count(anchor) == 1, anchor
    return body.replace(anchor, new)


F = {}
h, b = grab(s75, '_apply_daily5_done')
nb = patch(b, "  if found then\n    perform public._touch_activity(p_uid, 50, v_day);           -- XP (capped) + streak day\n  end if;\n",
           "  if found then\n    perform public._touch_activity(p_uid, 50, v_day);           -- XP (capped) + streak day\n"
           "    -- 79: surprise reward = the 3rd «تحدي اليوم» of the week gives a bonus freeze (max 1 a week, new rule only)\n"
           "    if public._streak_rule() = 'qualify'\n"
           "       and (select count(*) from public.kl_daily5_results r where r.user_id = p_uid\n"
           "              and r.day >= date_trunc('week', v_day::timestamp)::date\n"
           "              and r.day < date_trunc('week', v_day::timestamp)::date + 7) = 3 then\n"
           "      perform public._earn_freeze(p_uid, 'surprise', v_day);\n"
           "    end if;\n  end if;\n")
F['_apply_daily5_done'] = (h, b, nb)

h, b = grab(s77, '_earn_freeze')
nb = patch(b, "  if p_reason = 'answers10' and exists (select 1 from public.kl_freeze_ledger l\n"
              "       where l.user_id = p_user and l.reason = 'answers10' and l.week = v_week) then\n",
           "  if p_reason in ('answers10', 'surprise') and exists (select 1 from public.kl_freeze_ledger l\n"
           "       where l.user_id = p_user and l.reason = p_reason and l.week = v_week) then   -- 79: both weekly\n")
F['_earn_freeze'] = (h, b, nb)

h, b = grab(s77, 'get_streak')
nb = patch(b, "    'next_milestone', v_next,\n",
           "    'next_milestone', v_next,\n"
           "    'surprise_week', exists (select 1 from public.kl_freeze_ledger l where l.user_id = uid and l.reason = 'surprise'\n"
           "                              and l.week = date_trunc('week', today::timestamp)::date),   -- 79\n"
           "    'daily5_week', (select count(*) from public.kl_daily5_results r where r.user_id = uid\n"
           "                     and r.day >= date_trunc('week', today::timestamp)::date and r.day <= today),\n")
F['get_streak'] = (h, b, nb)

guard = "do $g$\ndeclare h text;\nbegin\n" + "\n".join(f"""  select md5(replace(p.prosrc, chr(13), '')) into h from pg_proc p   -- line ends: the SQL editor may store CRLF
   where p.proname = '{n}' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{md5(b)}' and h is distinct from '{md5(nb)}' then
    raise exception '79 STOPPED: {n} is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;""" for n, (h_, b, nb) in F.items()) + "\nend $g$;\n"

up = f"""-- =====================================================================
-- 79_SURPRISE_FREEZE.sql  (Phase 2 backend step 5: surprise reward)
-- The 3rd «تحدي اليوم» finished in a week (Monday-Sunday, Algiers) gives a bonus freeze ("Surprise! A bonus
-- freeze"), if the student holds fewer than 3. At most one a week. No chance, no loot box, never money.
-- Only while the new streak rule is on (app_config streak_rule = "qualify"); with it off nothing changes.
-- get_streak also returns surprise_week (given this week?) and daily5_week (challenges done this week).
-- Changes 3 functions added by 75 / 77 (guarded: stops, changing nothing, if one is not the expected text).
-- Safe to run twice. No DROP, no delete. Rollback: 79_ROLLBACK_SURPRISE_FREEZE.sql. Test: 80_TEST_SURPRISE_FREEZE.sql.
-- =====================================================================
begin;

{guard}
create unique index if not exists kl_freeze_ledger_surprise_once on public.kl_freeze_ledger (user_id, week)
  where reason = 'surprise';

{fn(F['_apply_daily5_done'][0], F['_apply_daily5_done'][2])}
{fn(F['_earn_freeze'][0], F['_earn_freeze'][2])}
{fn(F['get_streak'][0], F['get_streak'][2])}
commit;

select '79 surprise freeze ready' as result,
       position('surprise' in (select prosrc from pg_proc where proname = '_apply_daily5_done'
                                and pronamespace = 'public'::regnamespace)) > 0 as daily5_gives_it,
       has_function_privilege('authenticated', 'public._earn_freeze(uuid, text, date)', 'execute') as students_can_earn_directly;
"""

down = f"""-- 79_ROLLBACK_SURPRISE_FREEZE.sql - ONLY if 79 causes a problem. Puts the 3 functions back as 75 / 77 left
-- them. The index and any freezes already given stay (no DROP, no delete). Safe to run twice.
begin;
{fn(F['_apply_daily5_done'][0], F['_apply_daily5_done'][1])}
{fn(F['_earn_freeze'][0], F['_earn_freeze'][1])}
{fn(F['get_streak'][0], F['get_streak'][1])}
commit;

select bool_and(case p.proname
         when '_apply_daily5_done' then md5(replace(p.prosrc, chr(13), '')) = '{md5(F['_apply_daily5_done'][1])}'
         when '_earn_freeze'       then md5(replace(p.prosrc, chr(13), '')) = '{md5(F['_earn_freeze'][1])}'
         when 'get_streak'         then md5(replace(p.prosrc, chr(13), '')) = '{md5(F['get_streak'][1])}' end) as three_functions_back_to_77
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname in ('_apply_daily5_done', '_earn_freeze', 'get_streak');
"""

(root / 'backend/sql/79_SURPRISE_FREEZE.sql').write_text(up, encoding='utf-8', newline='\n')
(root / 'backend/sql/79_ROLLBACK_SURPRISE_FREEZE.sql').write_text(down, encoding='utf-8', newline='\n')
for n, (h_, b, nb) in F.items():
    print(n, md5(b), md5(nb))
