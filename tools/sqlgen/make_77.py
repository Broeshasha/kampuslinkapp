"""Builds backend/sql/77_STREAK_CORE.sql and its rollback (PLAN_COMEBACK Part A, streak core).

The three live functions it patches (_touch_activity, submit_answer, complete_lesson) are taken from
59_B09_REAL_DATES.sql = the live text (founder's export of 1 Dec 2026; live bodies use CRLF).
Each one is guarded by md5: the file stops, changing nothing, if a live text is not the expected one.

  python tools/sqlgen/make_77.py
"""
import hashlib
import re
from pathlib import Path

root = Path(__file__).resolve().parents[2]
src = (root / 'backend/sql/59_B09_REAL_DATES.sql').read_text(encoding='utf-8')


def grab(name):
    m = re.search(r'CREATE OR REPLACE FUNCTION public\.' + name + r'\((.*?)\)\n(.*?)AS \$function\$(.*?)\$function\$;',
                  src, flags=re.S)
    args, header, body = m.group(1), m.group(2), m.group(3)
    body = body.replace('\r\n', '\n').replace('\n', '\r\n')
    return args, header, body


def md5(s):
    return hashlib.md5(s.encode('utf-8')).hexdigest()


def fn(name, args, header, body):
    return (f'CREATE OR REPLACE FUNCTION public.{name}({args})\n' + header
            + 'AS $function$' + body + '$function$;\n')


def patch(body, anchor, insert, before=True):
    assert body.count(anchor) == 1, anchor
    return body.replace(anchor, insert + anchor if before else anchor + insert)


T = {}
# _touch_activity: the new rule is a separate function; with the switch off the old body runs unchanged.
a, h, b = grab('_touch_activity')
assert b.count("begin\r\n  insert into public.study_stats (user_id)") == 1
nb = b.replace("begin\r\n  insert into public.study_stats (user_id) values (p_user) on conflict (user_id) do nothing;\r\n",
               "begin\r\n"
               "  if public._streak_rule() = 'qualify' then   -- 77: new streak rule (switch app_config.streak_rule)\r\n"
               "    perform public._touch_streak_v2(p_user, p_xp, p_day);\r\n"
               "    return;\r\n"
               "  end if;\r\n"
               "  insert into public.study_stats (user_id) values (p_user) on conflict (user_id) do nothing;\r\n", 1)
T['_touch_activity'] = (a, h, b, nb)

a, h, b = grab('submit_answer')
nb = patch(b, "  perform public._touch_activity(uid, case when ok and not v_right then 3\r\n",
           "  if not v_tried then   -- 77: distinct questions answered that day (streak rule: 5 answers)\r\n"
           "    insert into public.study_daily (user_id, day, answers) values (uid, v_day, 1)\r\n"
           "    on conflict (user_id, day) do update set answers = public.study_daily.answers + 1;\r\n"
           "  end if;\r\n\r\n")
T['submit_answer'] = (a, h, b, nb)

a, h, b = grab('complete_lesson')
nb = patch(b, "  perform public._touch_activity(uid, case when first_time then 10 else 1 end",
           "  -- 77: lessons (episodes) finished that day (streak rule: 1 episode)\r\n"
           "  insert into public.study_daily (user_id, day, episodes) values (uid, (v_at at time zone 'Africa/Algiers')::date, 1)\r\n"
           "  on conflict (user_id, day) do update set episodes = public.study_daily.episodes + 1;\r\n\r\n")
T['complete_lesson'] = (a, h, b, nb)

guard_lines = []
for name, (a, h, b, nb) in T.items():
    guard_lines.append(f"""  select md5(p.prosrc) into h from pg_proc p
   where p.proname = '{name}' and p.pronamespace = 'public'::regnamespace;
  if h is distinct from '{md5(b)}' and h is distinct from '{md5(nb)}' then
    raise exception '77 STOPPED: the live {name} is not the expected version (md5 %). Nothing changed. Send this line to Claude.', h;
  end if;""")
guard = "do $g$\ndeclare h text;\nbegin\n" + "\n".join(guard_lines) + "\nend $g$;\n"

NEW = (root / 'tools/sqlgen/streak_core_body.sql').read_text(encoding='utf-8')

up = f"""-- =====================================================================
-- 77_STREAK_CORE.sql  (Phase 2 backend step 4: streak core, PLAN_COMEBACK Part A)
-- OFF until the founder switches it on (app_config streak_rule = "qualify", with the big update).
-- While it is off, every student keeps today's streak rule exactly (the old code runs unchanged).
--
-- When ON:
--   * a streak day = 5 different quiz answers, OR 1 lesson finished, OR 1 Live session, OR «تحدي اليوم» done
--     (counted on the day the work was DONE, offline ok; late ops fix their day).
--   * freezes: 2 once per student (the switch-day gift), max 3 held, used automatically on a missed day by
--     the nightly close. Earned: 10 answers in a day (max 1 a week), each milestone reached.
--   * repair: within 48 h of a break, a double day (10 answers or 2 lessons) brings the old streak back.
--   * pause days (bac exam, results day): neither count nor break. Filled later by the founder.
--   * milestones 3/7/14/30/50/66/100/200/365: one row each, celebrated once (2 phones ok).
--   * streak_close_day(): nightly batch (server key only), ONE call per night.
--   * get_streak() for the app; celebrate_milestone(n).
-- Counters (answers, lessons) are counted from now on, switch on or off (they change nothing on their own).
-- Patches 3 live functions (texts of the founder's export, 1 Dec 2026), each guarded: the file stops and
-- changes nothing if one is not exactly that version.
-- Safe to run twice. No DROP, no delete. Rollback: 77_ROLLBACK_STREAK_CORE.sql. Test: 78_TEST_STREAK_CORE.sql.
-- =====================================================================
begin;

{guard}
{NEW}
{fn('_touch_activity', *T['_touch_activity'][:2], T['_touch_activity'][3])}
{fn('submit_answer', *T['submit_answer'][:2], T['submit_answer'][3])}
{fn('complete_lesson', *T['complete_lesson'][:2], T['complete_lesson'][3])}
commit;

select '77 streak core ready (switch is ' || public._streak_rule() || ')' as result,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in
          ('_streak_rule', '_streak_qualifies', '_earn_freeze', '_streak_signup', '_touch_streak_v2',
           'streak_close_day', 'get_streak', 'celebrate_milestone')) as new_functions_8,
       has_function_privilege('authenticated', 'public.streak_close_day(date)', 'execute') as students_can_close_day;
"""

down = f"""-- 77_ROLLBACK_STREAK_CORE.sql
-- Switches the new streak rule OFF and puts _touch_activity, submit_answer and complete_lesson back to the live
-- text of 1 Dec 2026. The new tables, columns and their rows stay (no DROP, no delete); the new functions stay
-- but nobody can call them. Safe to run twice.
begin;
update public.app_config set value = '"any"'::jsonb, updated_at = now() where key = 'streak_rule';
{fn('_touch_activity', *T['_touch_activity'][:3])}
{fn('submit_answer', *T['submit_answer'][:3])}
{fn('complete_lesson', *T['complete_lesson'][:3])}
do $r$
declare f text;
begin
  foreach f in array array['public._touch_streak_v2(uuid, integer, date)', 'public.streak_close_day(date)',
                           'public.get_streak()', 'public.celebrate_milestone(integer)'] loop
    if to_regprocedure(f) is not null then
      execute 'revoke all on function ' || f || ' from public, anon, authenticated, service_role';
    end if;
  end loop;
end $r$;
commit;

select bool_and(case p.proname
         when '_touch_activity' then md5(p.prosrc) = '{md5(T['_touch_activity'][2])}'
         when 'submit_answer'   then md5(p.prosrc) = '{md5(T['submit_answer'][2])}'
         when 'complete_lesson' then md5(p.prosrc) = '{md5(T['complete_lesson'][2])}' end) as three_functions_back_to_1_dec,
       count(*) as functions_3
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace and p.proname in ('_touch_activity', 'submit_answer', 'complete_lesson');
"""

(root / 'backend/sql/77_STREAK_CORE.sql').write_text(up, encoding='utf-8', newline='\n')
(root / 'backend/sql/77_ROLLBACK_STREAK_CORE.sql').write_text(down, encoding='utf-8', newline='\n')
for name, (a, h, b, nb) in T.items():
    print(name, 'live', md5(b), 'new', md5(nb))
